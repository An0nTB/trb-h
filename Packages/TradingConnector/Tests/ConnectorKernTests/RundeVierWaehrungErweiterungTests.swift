import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E13, E14 und E17: Eine Antwort der Erweiterung mit
/// gewählter oder fremder Währung zeigt nur einen Teil des Kontos. Das Urteil über jeden gezeigten Trade bleibt das
/// der App: Regeln und Prop-Firm-Grenzen sind über das ganze Konto in Kontowährung geprüft. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func trade(_ id: String, _ symbol: String, auf: String, zu: String, von: Decimal, nach: Decimal,
                   waehrung: String? = nil, stop: Decimal? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, stopLoss: stop, profit: nach - von, produktart: .krypto, waehrung: waehrung)
}

/// EUR-Konto in UTC; mit `usdJeEuro` ein Kurs am 15.10.2026, der bis zum 19.10. gilt (höchstens vier Tage zurück).
private func datei(_ trades: [Trade], regeln: Handelsregeln? = nil, usdJeEuro: String? = nil) throws -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, ziele: [], regeln: regeln)
    let kurse = try usdJeEuro.map {
        [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-10-15")), kurse: ["USD": zahl($0)])]
    } ?? []
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, referenzkurse: kurse, anzeigewaehrung: nil)
}

private func zeile(_ text: String, beginnt: String) -> String? {
    text.split(separator: "\n").map(String.init).first { $0.hasPrefix(beginnt) }
}

// MARK: E13 `waehrung=EUR` nimmt einen bewertbaren Verlust aus der Regelprüfung

/// 15.10.2026, Tagesverlust höchstens 50 EUR, 1,25 USD je EUR. ETH/USD 09:00 bis 09:30: −75 USD = −60 EUR.
/// BTC/EUR 10:00 bis 11:00: +10 EUR.
private func tagMitUSDVerlust() throws -> JournalExport {
    let eth = trade("TEST-ETH", "ETH/USD", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 2000, nach: 1925,
                    waehrung: "USD")
    let btc = trade("TEST-BTC", "BTC/EUR", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 50000,
                    nach: 50010)
    return try datei([eth, btc], regeln: Handelsregeln(maxTagesverlust: 50), usdJeEuro: "1.25")
}

@Test func r4E13TagesverlustZaehltDasGanzeKontoAuchMitWaehrungswahl() throws {
    let export = try tagMitUSDVerlust()
    // Ohne Wahl rechnet die Erweiterung wie die App: Der Einstieg in BTC kommt nach −60 EUR.
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(ganz.verstoesse(ganz.auswertung().trades).filter { $0.art == .tagesverlust }.map(\.trade) == ["TEST-BTC"])
    // Mit `waehrung=EUR` zeigt die Antwort nur BTC. Das Urteil über BTC bleibt dasselbe.
    let gewaehlt = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: export)
    #expect(gewaehlt.auswertung().trades.map(\.id) == ["TEST-BTC"])
    #expect(gewaehlt.verstoesse(gewaehlt.auswertung().trades).filter { $0.art == .tagesverlust }.map(\.trade)
        == ["TEST-BTC"])
    #expect(gewaehlt.bericht().regelverstoesse.map(\.trade) == ["TEST-BTC"])
    #expect(gewaehlt.bericht().disziplin.verletzt == 1)
    #expect(gewaehlt.bericht().auswertung.kennzahlen.netto == 10)
}

/// Die Antwort nennt den Verstoß und sagt, worüber geprüft ist: Die Summen gelten nur den Trades in EUR, das Urteil
/// dem ganzen Konto.
@Test func r4E13AntwortNenntDenVerstossUndDenPruefweg() throws {
    let gewaehlt = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: try tagMitUSDVerlust())
    let text = Ausgabe.auswertung(gewaehlt)
    #expect(text.contains("| Tagesverlust | 1 | 1 (15.10.2026) | 10,00 |"))
    #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 1"))
    #expect(text.contains("Geprüft wie in der App über alle Trades des Kontos in der Kontowährung EUR: Beträge in "
        + "anderer Währung zählen zum EZB-Kurs am Schlusstag an den Betragsgrenzen mit. Genannt sind die Verstöße an "
        + "den Trades dieser Antwort; ihr Netto steht in EUR."))
    // Ohne Wahl zeigt die Antwort das ganze Konto: kein Satz dazu.
    let ganz = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10"], export: try tagMitUSDVerlust()))
    #expect(ganz.contains("| Tagesverlust | 1 | 1 (15.10.2026) | 10,00 |"))
    #expect(!ganz.contains("Geprüft wie in der App über alle Trades des Kontos"))
}

/// Eine Antwort in fremder Währung behält die Betragsgrenzen: Gemessen wird in der Kontowährung. ETH −75 USD sind
/// −60 EUR, der Einstieg in SOL danach verstößt. Mit −60 USD (= −48 EUR) verstößt er nicht; an rohen USD gemessen
/// wäre die Grenze von 50 gerissen.
@Test func r4E13FremdeAntwortMisstBetragsgrenzenInKontowaehrung() throws {
    func antwort(ethSchluss: Decimal) throws -> Anfrage {
        let eth = trade("TEST-ETH", "ETH/USD", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 2000,
                        nach: ethSchluss, waehrung: "USD")
        let sol = trade("TEST-SOL", "SOL/USD", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 150,
                        nach: 155, waehrung: "USD")
        let export = try datei([eth, sol], regeln: Handelsregeln(maxTagesverlust: 50), usdJeEuro: "1.25")
        return try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export)
    }
    let ueber = try antwort(ethSchluss: 1925)
    #expect(ueber.konto.waehrung == "USD" && ueber.konto.regeln?.maxTagesverlust == 50)
    #expect(kurz(ueber.verstoesse(ueber.auswertung().trades)) == ["TEST-SOL tagesverlust"])
    #expect(kurz(ueber.bericht().regelverstoesse) == ["TEST-SOL tagesverlust"])
    #expect(ueber.bericht().disziplin.verletzt == 1)
    #expect(ueber.bericht().auswertung.kennzahlen.netto == -70)
    let text = Ausgabe.auswertung(ueber)
    #expect(text.contains("Beträge in USD. Kontowährung ist EUR; Ziele gelten dort und fehlen hier. Handelsregeln sind "
        + "wie in der App über das ganze Konto in EUR geprüft. "))
    #expect(text.contains("Regeln (Beträge in EUR): Tagesverlust höchstens 50,00."))
    #expect(text.contains("| Tagesverlust | 1 | 1 (15.10.2026) | 5,00 |"))
    #expect(text.contains("Genannt sind die Verstöße an den Trades dieser Antwort; ihr Netto steht in USD."))
    let unter = try antwort(ethSchluss: 1940)
    #expect(kurz(unter.verstoesse(unter.auswertung().trades)) == [])
    #expect(unter.bericht().disziplin.verletzt == 0)
}

/// Ein Konto mit beiden Währungen über drei Tage: Tagesverlust 50 EUR, höchstens drei Trades je Tag, Risiko je
/// Trade höchstens 100 EUR. Der Kurs gilt bis zum 19.10.; am 26.10. hat USD keinen Kurs.
private func gemischtesKonto(propFirm: PropFirmRegeln? = nil) throws -> JournalExport {
    func usd(_ id: String, _ tag: String, _ auf: String, _ zu: String, _ ergebnis: Decimal,
             stop: Decimal? = nil) -> Trade {
        trade(id, "ETH/USD", auf: "2026-10-\(tag)T\(auf):00", zu: "2026-10-\(tag)T\(zu):00", von: 2000,
              nach: 2000 + ergebnis, waehrung: "USD", stop: stop)
    }
    func eur(_ id: String, _ tag: String, _ auf: String, _ zu: String, _ ergebnis: Decimal) -> Trade {
        trade(id, "BTC/EUR", auf: "2026-10-\(tag)T\(auf):00", zu: "2026-10-\(tag)T\(zu):00", von: 50000,
              nach: 50000 + ergebnis)
    }
    let trades = [
        // 15.10.: −75 USD sind −60 EUR. Jeder Einstieg danach verstößt gegen den Tagesverlust, E2 ist der vierte.
        usd("U1", "15", "09:00", "09:30", -75), eur("E1", "15", "10:00", "11:00", 10),
        usd("U2", "15", "12:00", "12:30", 5), eur("E2", "15", "13:00", "13:30", 1),
        // 16.10.: Stop 130 USD unter dem Kauf sind 104 EUR Risiko, 120 USD sind 96 EUR.
        usd("U3", "16", "09:00", "09:30", 10, stop: 1870), usd("U4", "16", "10:00", "10:30", 10, stop: 1880),
        // 26.10. ohne Kurs: −500 USD zählen an keiner Betragsgrenze, als Trade des Tages zählen sie. E4 ist der vierte.
        usd("U5", "26", "09:00", "09:30", -500), eur("E3", "26", "10:00", "11:00", 1),
        usd("U6", "26", "11:30", "11:45", 2), eur("E4", "26", "12:00", "12:30", 1)]
    return try datei(trades, regeln: Handelsregeln(maxTagesverlust: 50, maxTradesJeTag: 3, maxRisikoJeTrade: 100,
                                                   propFirm: propFirm),
                     usdJeEuro: "1.25")
}

/// Das Urteil über einen Trade hängt nicht davon ab, welche Währung die Antwort zeigt: Mit `waehrung` stehen genau
/// die Verstöße der Antwort ohne Wahl an den gezeigten Trades, im Regelabschnitt, im Bericht und in der Disziplin.
@Test(arguments: ["EUR", "USD"])
func r4E13UrteilJeTradeIstMitUndOhneWaehrungswahlGleich(waehrung: String) throws {
    let export = try gemischtesKonto()
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: export)
    let alle = ganz.verstoesse(ganz.auswertung().trades, ohneKurs: ganz.ohneKurs)
    #expect(kurz(alle) == ["E1 tagesverlust", "E2 tagesverlust", "E2 tradesJeTag", "E4 tradesJeTag",
                           "U2 tagesverlust", "U3 risikoJeTrade"])
    #expect(kurz(ganz.bericht().regelverstoesse) == kurz(alle))

    let gewaehlt = try Anfrage.lies(["monat": "2026-10", "waehrung": waehrung], export: export)
    let gezeigt = gewaehlt.auswertung().trades
    let ids = Set(gezeigt.map(\.id))
    #expect(ids == Set(waehrung == "EUR" ? ["E1", "E2", "E3", "E4"] : ["U1", "U2", "U3", "U4", "U5", "U6"]))
    let soll = kurz(alle.filter { ids.contains($0.trade) })
    #expect(soll == (waehrung == "EUR" ? ["E1 tagesverlust", "E2 tagesverlust", "E2 tradesJeTag", "E4 tradesJeTag"]
                                       : ["U2 tagesverlust", "U3 risikoJeTrade"]))
    #expect(kurz(gewaehlt.verstoesse(gezeigt)) == soll)
    #expect(kurz(gewaehlt.bericht().regelverstoesse) == soll)
    #expect(gewaehlt.bericht().disziplin.verletzt == (waehrung == "EUR" ? 3 : 2))
    #expect(gewaehlt.bericht().disziplin.regeltreu == (waehrung == "EUR" ? 1 : 4))
}

/// Die Antwort in USD sagt, welche ihrer Trades ohne Kurs an keiner Betragsgrenze geprüft sind.
@Test func r4E13FremdeAntwortNenntTradesOhneKurs() throws {
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: try gemischtesKonto())
    let text = Ausgabe.auswertung(usd)
    #expect(text.contains("Trades mit mindestens einem Verstoß: 2 von 6"))
    #expect(text.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum: 2 Trades dieser Antwort, 0 weitere im Konto. Sie "
        + "zählen bei Anzahl und Verstößen mit; ihre Beträge fehlen an den Betragsgrenzen, etwa im Tagesverlust."))
    // In EUR gewählt hat kein Trade der Antwort einen fehlenden Kurs; die zwei in USD nennt sie als weitere.
    let inEur = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: try gemischtesKonto())
    let eur = Ausgabe.auswertung(inEur)
    #expect(eur.contains("Trades mit mindestens einem Verstoß: 3 von 4"))
    #expect(eur.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum: 0 Trades dieser Antwort, 2 weitere im Konto."))
}

/// Ohne Kurse in der Datei bleibt es bei den Anzahl-Regeln: Ein Betrag in USD lässt sich an keiner Grenze in EUR
/// messen, und roh gemessen wird er nicht.
@Test func r4E13OhneKursBleibenBetragsgrenzenOhneUrteil() throws {
    let eth = trade("TEST-ETH", "ETH/USD", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 2000, nach: 1500,
                    waehrung: "USD")
    let sol = trade("TEST-SOL", "SOL/USD", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 150, nach: 155,
                    waehrung: "USD")
    let regeln = Handelsregeln(maxTagesverlust: 50, maxTradesJeTag: 1)
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: try datei([eth, sol], regeln: regeln))
    #expect(kurz(usd.verstoesse(usd.auswertung().trades)) == ["TEST-SOL tradesJeTag"])
    #expect(kurz(usd.bericht().regelverstoesse) == ["TEST-SOL tradesJeTag"])
    // Ohne Wahl nimmt die Erweiterung hier die häufigste Währung (USD): dasselbe Urteil.
    let ohneWahl = try Anfrage.lies(["monat": "2026-10"], export: try datei([eth, sol], regeln: regeln))
    #expect(ohneWahl.konto.waehrung == "USD" && !ohneWahl.waehrungGewaehlt)
    #expect(kurz(ohneWahl.verstoesse(ohneWahl.auswertung().trades)) == ["TEST-SOL tradesJeTag"])
    #expect(kurz(ohneWahl.bericht().regelverstoesse) == ["TEST-SOL tradesJeTag"])
    #expect(Ausgabe.auswertung(ohneWahl).contains("Ohne EZB-Kurs am Schlusstag im Zeitraum: 2 Trades dieser "
        + "Antwort, 0 weitere im Konto."))
}

// MARK: E14 Prop-Firm-Grenze in EUR, Antwort in USD

/// 30 Trades ETH/USD am 15.10.2026, je einer alle zwei Minuten, Ergebnis je Trade `jeTrade` USD. Tagesgrenze der
/// Firma 100 EUR bei 10.000 EUR Startkapital, 1,25 USD je EUR.
private func propFirmKonto(jeTrade: Decimal, kurs: String? = "1.25") throws -> JournalExport {
    let start = zeit("2026-10-15T09:00:00")
    let trades = (0..<30).map { i in
        Trade(id: "TEST-\(String(format: "%02d", i))", symbol: "ETH/USD", side: .buy, lots: 1,
              openTime: start.addingTimeInterval(Double(i) * 120),
              closeTime: start.addingTimeInterval(Double(i) * 120 + 60),
              openPrice: 2000, closePrice: 2000 + jeTrade, profit: jeTrade, produktart: .krypto, waehrung: "USD")
    }
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)
    return try datei(trades, regeln: Handelsregeln(propFirm: firma), usdJeEuro: kurs)
}

@Test func r4E14PropFirmGrenzeMisstNichtAnRohenUSDBetraegen() throws {
    // Je −4 USD = −3,20 EUR: zusammen −96 EUR, unter der Tagesgrenze von 100 EUR.
    let export = try propFirmKonto(jeTrade: -4)
    // In Kontowährung (wie die App): kein Verstoß.
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(ganz.bericht().propFirmVerstoesse.isEmpty)
    #expect(ganz.bericht().disziplin.verletzt == 0)
    // Mit `waehrung=USD` dieselben 30 Trades in USD: Die Grenze von 100 EUR darf nicht an −120 USD messen.
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export)
    #expect(usd.bericht().auswertung.kennzahlen.netto == -120)
    #expect(usd.bericht().propFirmVerstoesse.isEmpty)
    #expect(usd.bericht().disziplin.verletzt == 0)
}

/// Je −4,20 USD = −3,36 EUR: Nach 29 Trades sind es −97,44 EUR, der 30. reißt die Grenze (−100,80 EUR). An rohen
/// USD gemessen riss sie schon der 24. (−100,80 USD).
@Test func r4E14PropFirmVerstossStehtAmSelbenTradeWieInDerApp() throws {
    let export = try propFirmKonto(jeTrade: zahl("-4.2"))
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(ganz.bericht().propFirmVerstoesse.map(\.trade) == ["TEST-29"])
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export)
    #expect(usd.bericht().auswertung.kennzahlen.netto == -126)
    #expect(usd.bericht().propFirmVerstoesse.map(\.trade) == ["TEST-29"])
    #expect(usd.bericht().disziplin.verletzt == 1)
    let text = Ausgabe.auswertung(usd)
    #expect(text.contains("Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1. Tages- und Gesamtverlust nur auf "
        + "realisierten Salden, offene Verluste fehlen; maßgeblich ist die Prüfung der Firma. Geprüft wie in der App "
        + "in der Kontowährung EUR über alle Trades des Kontos."))
    #expect(!text.contains("ihre Prüfung zeigt die App"))
}

/// Die Regeltreue im Score der Antwort in USD ist die der Prüfung in Kontowährung: 30 von 30, dieselbe Zeile wie
/// ohne Wahl. Vorher 29 von 30 und ein Punkt weniger im Score.
@Test func r4E14ScoreDerFremdenAntwortNimmtDieRegeltreueDerKontopruefung() throws {
    let export = try propFirmKonto(jeTrade: -4)
    let ganz = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-10"], export: export))
    let usd = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export))
    let soll = try #require(zeile(ganz, beginnt: "| Regeltreue |"))
    #expect(soll.hasPrefix("| Regeltreue | 100,0 % | 100 |"))
    #expect(zeile(usd, beginnt: "| Regeltreue |") == soll)
    let antwort = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export))
    #expect(antwort.contains("Prop-Firm-Regeln: kein Verstoß an den 30 geprüften Trades dieser Antwort. Geprüft wie "
        + "in der App in der Kontowährung EUR über alle Trades des Kontos."))
}

/// Ohne Kurs lässt sich kein Trade an der Grenze in EUR messen: Die Antwort meldet keinen Verstoß aus rohen USD und
/// sagt, dass nichts geprüft ist.
@Test func r4E14OhneKursIstDiePropFirmGrenzeNichtGeprueft() throws {
    let export = try propFirmKonto(jeTrade: -4, kurs: nil)
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export)
    #expect(usd.bericht().propFirmVerstoesse.isEmpty)
    #expect(usd.bericht().disziplin.verletzt == 0)
    #expect(Ausgabe.auswertung(usd).contains("Prop-Firm-Regeln: nicht geprüft. Kein Trade dieser Antwort hat einen "
        + "EZB-Kurs am Schlusstag; die Grenzen der Firma lauten auf EUR."))
}

/// Die Prop-Firm-Prüfung steht in App und Erweiterung am selben Trade, auch wenn die Erweiterung ein Datum rückt.
/// Nutzer in UTC−7, Firma in UTC, Tagesgrenze 100. T schließt am 15.10. um 02:00 UTC mit +50, D trägt nur das Datum
/// 15.10. und bringt −120. Im Kalender des Nutzers steht D am Tagesbeginn dort (07:00 UTC), also nach T: tiefster
/// Stand −70, kein Verstoß. Nach der gespeicherten Zeit (00:00 UTC) stünde D vor T: −120, Verstoß. Vorher rechnete
/// die App mit der gespeicherten Zeit und die Erweiterung mit der gerückten.
@Test func r4E14PropFirmIstInAppUndErweiterungGleich() {
    let zone = TimeZone(secondsFromGMT: -7 * 3600)!
    let mitUhrzeit = trade("TEST-T", "BEISPIEL", auf: "2026-10-15T01:00:00", zu: "2026-10-15T02:00:00", von: 100,
                           nach: 150)
    let nurDatum = Trade(id: "TEST-D", symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit("2026-10-14T00:00:00"),
                         closeTime: zeit("2026-10-15T00:00:00"), openPrice: 200, closePrice: 80, profit: -120,
                         produktart: .aktie, nurDatum: true)
    let app = [mitUhrzeit, nurDatum]
    let erweiterung = app.map { JournalExport.tageslage($0, zone) }
    #expect(erweiterung[1].closeTime == zeit("2026-10-15T07:00:00"))
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)
    let inApp = PropFirmPruefung.pruefe(app, regeln: firma, zeitzone: zone)
    #expect(inApp.verstoesse.isEmpty)
    #expect(inApp.tage.map(\.tiefsterSaldo) == [9930])
    #expect(PropFirmPruefung.pruefe(erweiterung, regeln: firma, zeitzone: zone) == inApp)
}

/// Im gemischten Konto haben zwei der sechs Trades in USD keinen Kurs. Die Zeile der Prop-Firm zählt nur die vier
/// geprüften und nennt die zwei anderen, mit und ohne Verstoß. Tagesgrenze 1.000 EUR: kein Verstoß. Tagesgrenze
/// 50 EUR: U1 mit −60 EUR reißt sie.
@Test func r4E14PropFirmZeileZaehltNurGepruefteTrades() throws {
    func firma(_ grenze: Decimal) -> PropFirmRegeln {
        PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: grenze)
    }
    let ohne = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"],
                                export: try gemischtesKonto(propFirm: firma(1000)))
    #expect(ohne.auswertung().trades.count == 6)
    #expect(ohne.bericht().propFirmVerstoesse.isEmpty)
    #expect(Ausgabe.auswertung(ohne).contains("Prop-Firm-Regeln: kein Verstoß an den 4 geprüften Trades dieser "
        + "Antwort. Geprüft wie in der App in der Kontowährung EUR über alle Trades des Kontos. Ohne EZB-Kurs am "
        + "Schlusstag nicht geprüft: 2 Trades dieser Antwort, 0 weitere im Konto; ihre Ergebnisse fehlen in den "
        + "Salden."))
    let mit = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"],
                               export: try gemischtesKonto(propFirm: firma(50)))
    #expect(mit.bericht().propFirmVerstoesse.map(\.trade) == ["U1"])
    #expect(Ausgabe.auswertung(mit).contains("maßgeblich ist die Prüfung der Firma. Geprüft wie in der App in der "
        + "Kontowährung EUR über alle Trades des Kontos. Ohne EZB-Kurs am Schlusstag nicht geprüft: 2 Trades dieser "
        + "Antwort, 0 weitere im Konto; ihre Ergebnisse fehlen in den Salden."))
    // Die Antwort über das ganze Konto in EUR zeigt die Trades ohne Kurs nicht in den Summen und zählt sie hier nicht.
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: try gemischtesKonto(propFirm: firma(1000)))
    #expect(Ausgabe.auswertung(ganz).contains("Prop-Firm-Regeln: kein Verstoß im Zeitraum (8 Trades geprüft)."))
    #expect(!Ausgabe.auswertung(ganz).contains("Geprüft wie in der App in der Kontowährung"))
}

// MARK: E17 Datenlage: „R nur für Trades mit Stop“ neben R aus dem Plan

@Test func r4E17DatenlageWidersprichtSichNichtBeiRAusDemPlan() throws {
    let ohneStop = trade("TEST-X", "BEISPIEL", auf: "2026-10-15T09:00:00", zu: "2026-10-15T10:00:00", von: 100,
                         nach: 120).mitGeplantemRisiko(10)
    let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10"], export: try datei([ohneStop])))
    #expect(text.contains("- Bei 1 von 1 Trades mit R kommt es nicht aus einem Stop, sondern aus dem geplanten Risiko"))
    #expect(!text.contains("R nur für Trades mit Stop"))
    #expect(text.contains("- R aus dem Stop: Ein im Journal nachgetragener Stop beim Einstieg gilt; sonst der Stop aus "
        + "dem Export, bei MetaTrader der letzte Stand (nachgezogene Stops verfälschen R). Ohne Risiko aus einem Stop "
        + "(etwa kein Stop, ein Stop am Einstieg oder im Gewinn) rechnet R aus dem geplanten Risiko, wenn eines "
        + "eingetragen ist; sonst hat der Trade kein R."))
}

/// Mit Stop und ohne Plan bleibt es bei einem Satz; die Zeile „Bei … kommt es nicht aus einem Stop“ fehlt.
@Test func r4E17DatenlageMitStopNenntKeineAnnahme() throws {
    let mitStop = trade("TEST-Y", "BEISPIEL", auf: "2026-10-15T09:00:00", zu: "2026-10-15T10:00:00", von: 100,
                        nach: 120, stop: 90)
    let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10"], export: try datei([mitStop])))
    #expect(text.contains("- R aus dem Stop: Ein im Journal nachgetragener Stop beim Einstieg gilt;"))
    #expect(!text.contains("kommt es nicht aus einem Stop") && !text.contains("angenommenes R"))
}
