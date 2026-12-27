import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Vierte ChatGPT-Prüfung vom 24.12.2026, Befunde E13, E14 und E17, Texte der Teilantwort: Eine Antwort mit
/// gewählter oder fremder Währung prüft über das ganze Konto und zeigt nur einen Teil davon. Sie sagt deshalb, was
/// außerhalb liegt: Verstöße an Trades, die sie nicht zeigt, und Trades ohne Kurs, deren Beträge an den Grenzen
/// fehlen. Dazu das Urteil je Trade für weitere Regelarten, westlich von UTC und bei gleichgesetzter Währung.
/// Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func trade(_ id: String, _ tag: String, _ auf: String, _ zu: String, _ ergebnis: Decimal,
                   waehrung: String? = nil, stop: Decimal? = nil) -> Trade {
    Trade(id: id, symbol: waehrung == nil ? "BTC/EUR" : "ETH/\(waehrung!)", side: .buy, lots: 1,
          openTime: zeit("\(tag)T\(auf):00"), closeTime: zeit("\(tag)T\(zu):00"), openPrice: 2000,
          closePrice: 2000 + ergebnis, stopLoss: stop, profit: ergebnis, produktart: .krypto, waehrung: waehrung)
}

/// Konto in `waehrung` mit einem Kurs am 15.10.2026 (gilt bis zum 19.10.), wenn `usdJeEuro` gesetzt ist.
private func datei(_ trades: [Trade], regeln: Handelsregeln? = nil, usdJeEuro: String? = "1.25",
                   waehrung: String = "EUR", zone: TimeZone = utc, offen: [OffenerTrade] = [],
                   playbook: [JournalExport.Playbookkarte] = []) throws -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: waehrung,
                                         trades: trades, ziele: [], regeln: regeln, offen: offen)
    let kurse = try usdJeEuro.map {
        [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-10-15")), kurse: ["USD": zahl($0)])]
    } ?? []
    return JournalExport(konten: [konto], zeitzone: zone, erstellt: erstellt, referenzkurse: kurse,
                         anzeigewaehrung: nil, playbook: playbook)
}

/// Dasselbe Konto wie in `RundeVierWaehrungErweiterungTests`: Tagesverlust 50 EUR, höchstens drei Trades je Tag,
/// Risiko je Trade höchstens 100 EUR. Am 26.10. hat USD keinen Kurs (U5, U6).
private func gemischtesKonto(propFirm: PropFirmRegeln? = nil) throws -> JournalExport {
    func usd(_ id: String, _ tag: String, _ auf: String, _ zu: String, _ ergebnis: Decimal,
             stop: Decimal? = nil) -> Trade {
        trade(id, "2026-10-\(tag)", auf, zu, ergebnis, waehrung: "USD", stop: stop)
    }
    func eur(_ id: String, _ tag: String, _ auf: String, _ zu: String, _ ergebnis: Decimal) -> Trade {
        trade(id, "2026-10-\(tag)", auf, zu, ergebnis)
    }
    let trades = [
        usd("U1", "15", "09:00", "09:30", -75), eur("E1", "15", "10:00", "11:00", 10),
        usd("U2", "15", "12:00", "12:30", 5), eur("E2", "15", "13:00", "13:30", 1),
        usd("U3", "16", "09:00", "09:30", 10, stop: 1870), usd("U4", "16", "10:00", "10:30", 10, stop: 1880),
        usd("U5", "26", "09:00", "09:30", -500), eur("E3", "26", "10:00", "11:00", 1),
        usd("U6", "26", "11:30", "11:45", 2), eur("E4", "26", "12:00", "12:30", 1)]
    return try datei(trades, regeln: Handelsregeln(maxTagesverlust: 50, maxTradesJeTag: 3, maxRisikoJeTrade: 100,
                                                   propFirm: propFirm))
}

/// Anfrage über den Oktober 2026, wahlweise mit `waehrung`.
private func oktober(_ export: JournalExport, waehrung: String? = nil) throws -> Anfrage {
    var argumente = ["monat": "2026-10"]
    argumente["waehrung"] = waehrung
    return try Anfrage.lies(argumente, export: export)
}

private func firma(_ grenze: Decimal) -> PropFirmRegeln {
    PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: grenze)
}

// MARK: Was außerhalb der Antwort liegt

/// Tagesgrenze der Firma 50 EUR: U1 mit −60 EUR reißt sie am 15.10. Die Antwort in EUR zeigt U1 nicht. Sie meldet
/// keinen Verstoß an ihren vier Trades und nennt den Trade des Kontos, der einen trägt. Vorher stand dort „kein
/// Verstoß im Zeitraum … über alle Trades des Kontos“, während die App den Verstoß zeigt.
@Test func r4TPropFirmZeileNenntVerstoesseAusserhalbDerAntwort() throws {
    let eur = try oktober(try gemischtesKonto(propFirm: firma(50)), waehrung: "EUR")
    #expect(eur.bericht().propFirmVerstoesse.isEmpty)
    let text = Ausgabe.auswertung(eur)
    #expect(text.contains("Prop-Firm-Regeln: kein Verstoß an den 4 geprüften Trades dieser Antwort. Geprüft wie in "
        + "der App in der Kontowährung EUR über alle Trades des Kontos. Im Zeitraum tragen weitere Trades des Kontos "
        + "einen Verstoß, die diese Antwort nicht zeigt: 1 (Tagesverlust). Ohne EZB-Kurs am Schlusstag nicht geprüft: 0 Trades "
        + "dieser Antwort, 2 weitere im Konto; ihre Ergebnisse fehlen in den Salden."))
    #expect(!text.contains("kein Verstoß im Zeitraum"))
    // Die Antwort in USD zeigt U1 selbst; außerhalb liegt dann kein Verstoß.
    let usd = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"],
                                                  export: try gemischtesKonto(propFirm: firma(50))))
    #expect(usd.contains("maßgeblich ist die Prüfung der Firma. Geprüft wie in der App in der Kontowährung EUR über "
        + "alle Trades des Kontos. Ohne EZB-Kurs am Schlusstag nicht geprüft: 2 Trades dieser Antwort, 0 weitere im "
        + "Konto; ihre Ergebnisse fehlen in den Salden."))
    #expect(zeile(usd, beginnt: "Prop-Firm-Regeln")?.contains("die diese Antwort nicht zeigt") == false)
    // Über das ganze Konto in EUR bleibt die Zeile, wie sie war.
    let ganz = Ausgabe.auswertung(try oktober(try gemischtesKonto(propFirm: firma(50))))
    #expect(ganz.contains("Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1. Tages- und Gesamtverlust nur auf "
        + "realisierten Salden, offene Verluste fehlen; maßgeblich ist die Prüfung der Firma."))
    #expect(!ganz.contains("Geprüft wie in der App in der Kontowährung"))
    #expect(!ganz.contains("die diese Antwort nicht zeigt"))
}

/// Der Regelabschnitt der Antwort in EUR: drei Trades mit Verstoß hier, zwei weitere im Konto (U2 Tagesverlust, U3
/// Risiko je Trade). U5 und U6 haben keinen Kurs; ihre Beträge fehlen an den Betragsgrenzen, und die Antwort sagt
/// es, obwohl sie beide nicht zeigt. Vorher „auch an den Betragsgrenzen“ ohne Hinweis auf die beiden.
@Test func r4TRegelabschnittNenntVerstoesseUndFehlendeKurseAusserhalb() throws {
    let eur = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: try gemischtesKonto())
    let text = Ausgabe.auswertung(eur)
    #expect(text.contains("Regeln: höchstens 3 Trades je Tag; Tagesverlust höchstens 50,00; "))
    #expect(text.contains("Geprüft wie in der App über alle Trades des Kontos in der Kontowährung EUR: Beträge in "
        + "anderer Währung zählen zum EZB-Kurs am Schlusstag an den Betragsgrenzen mit. Genannt sind die Verstöße an "
        + "den Trades dieser Antwort; ihr Netto steht in EUR."))
    #expect(text.contains("Trades mit mindestens einem Verstoß: 3 von 4"))
    #expect(text.contains("Im Zeitraum tragen weitere Trades des Kontos einen Verstoß, die diese Antwort nicht "
        + "zeigt: 2 (Tagesverlust, Risiko je Trade)."))
    #expect(text.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum: 0 Trades dieser Antwort, 2 weitere im Konto. Sie "
        + "zählen bei Anzahl und Verstößen mit; ihre Beträge fehlen an den Betragsgrenzen, etwa im Tagesverlust."))
    #expect(!text.contains("auch an den Betragsgrenzen"))
    // In USD: zwei eigene Trades ohne Kurs, außerhalb drei Trades mit Verstoß (E1, E2, E4).
    let usd = Ausgabe.auswertung(try oktober(try gemischtesKonto(), waehrung: "USD"))
    #expect(usd.contains("Regeln (Beträge in EUR): höchstens 3 Trades je Tag; Tagesverlust höchstens 50,00; "))
    #expect(usd.contains("Im Zeitraum tragen weitere Trades des Kontos einen Verstoß, die diese Antwort nicht "
        + "zeigt: 3 (Tagesverlust, Trades am Tag)."))
    #expect(usd.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum: 2 Trades dieser Antwort, 0 weitere im Konto."))
    #expect(usd.contains("ihr Netto steht in USD."))
}

/// Ohne Verstoß an den gezeigten Trades sagt die Teilantwort „an den Trades dieser Antwort“; über das ganze Konto
/// bleibt „im Zeitraum“. Was außerhalb des Zeitraums liegt, zählt nicht mit: Im September ist U00 der zweite Trade
/// seines Tages (höchstens einer je Tag) und hat wie U0 keinen Kurs; die Antwort über den Oktober nennt beides nicht.
@Test func r4TKeinVerstossGiltNurDenGezeigtenTrades() throws {
    let u0 = trade("U0", "2026-09-15", "09:00", "09:30", -75, waehrung: "USD")
    let u00 = trade("U00", "2026-09-15", "10:00", "10:30", 5, waehrung: "USD")
    let u1 = trade("U1", "2026-10-15", "09:00", "09:30", -75, waehrung: "USD")
    let e1 = trade("E1", "2026-10-16", "10:00", "11:00", 10)
    let export = try datei([u0, u00, u1, e1], regeln: Handelsregeln(maxTagesverlust: 50, maxTradesJeTag: 1))
    let konto = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: export)
    #expect(kurz(konto.kontoverstoesse) == ["U00 tradesJeTag"])
    let eur = Ausgabe.auswertung(konto)
    #expect(eur.contains("Kein Verstoß an den 1 Trades dieser Antwort."))
    #expect(!eur.contains("die diese Antwort nicht zeigt"))
    #expect(!eur.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum"))
    let ganz = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10"], export: export))
    #expect(ganz.contains("Kein Verstoß im Zeitraum (2 Trades geprüft)."))
}

// MARK: Kopf, Datenlage und Score

/// Der Kopf nennt den Prüfweg der Regeln nur, wenn es Regeln gibt: am Konto oder als Grenze einer Karte.
@Test func r4TKopfNenntDenPruefwegNurMitRegeln() throws {
    let u1 = trade("U1", "2026-10-15", "09:00", "09:30", -75, waehrung: "USD")
    let satz = "Handelsregeln sind wie in der App über das ganze Konto in EUR geprüft."
    let ohne = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: try datei([u1]))
    #expect(Ausgabe.kopf(ohne).contains("Kontowährung ist EUR; Ziele gelten dort und fehlen hier. "))
    #expect(!Ausgabe.kopf(ohne).contains("Handelsregeln"))
    #expect(!Ausgabe.auswertung(ohne).contains(satz))
    #expect(Ausgabe.auswertung(ohne).contains("- Handelsregeln: keine in der App eingetragen."))
    let mit = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"],
                               export: try datei([u1], regeln: Handelsregeln(maxTagesverlust: 50)))
    #expect(Ausgabe.kopf(mit).contains("Ziele gelten dort und fehlen hier. " + satz + " "))
    let karte = JournalExport.Playbookkarte(name: "Day", maxTradesJeTag: 1)
    let mitKarte = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: try datei([u1], playbook: [karte]))
    #expect(Ausgabe.kopf(mitKarte).contains(satz))
}

/// In fremder Währung trägt kein Trade ein geplantes Risiko: Es steht in Kontowährung und gäbe gegen Ergebnisse in
/// USD ein falsches R. Die Datenlage sagt das, statt R aus dem Plan anzukündigen. EUR-Konto, ETH/USD ohne Stop mit
/// Plan 10 EUR und +20 USD: in der Antwort in USD kein R, in der Antwort ohne Wahl 16 EUR / 10 EUR = 1,6 R angenommen.
@Test func r4TDatenlageInFremderWaehrungKuendigtKeinRAusDemPlanAn() throws {
    let ohneStop = trade("U1", "2026-10-15", "09:00", "09:30", 20, waehrung: "USD").mitGeplantemRisiko(10)
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: try datei([ohneStop]))
    #expect(usd.auswertung().kennzahlen.anzahlMitR == 0)
    let text = Ausgabe.auswertung(usd)
    #expect(text.contains("- R aus dem Stop: Ein im Journal nachgetragener Stop beim Einstieg gilt; sonst der Stop aus "
        + "dem Export, bei MetaTrader der letzte Stand (nachgezogene Stops verfälschen R). Ohne Risiko aus einem Stop "
        + "(etwa kein Stop, ein Stop am Einstieg oder im Gewinn) hat ein Trade hier kein R: Ein geplantes Risiko "
        + "lautet auf die Kontowährung EUR und fehlt in dieser Antwort."))
    #expect(!text.contains("rechnet R aus dem geplanten Risiko"))
    // In Kontowährung (umgerechnet, 20 USD = 16 EUR) rechnet R aus dem Plan, und der Satz kündigt es an.
    let eur = try Anfrage.lies(["monat": "2026-10"], export: try datei([ohneStop]))
    #expect(eur.auswertung().kennzahlen.anzahlRAngenommen == 1)
    #expect(eur.auswertung().kennzahlen.erwartungswertR == zahl("1.6"))
    #expect(Ausgabe.auswertung(eur).contains("Ohne Risiko aus einem Stop (etwa kein Stop, ein Stop am Einstieg oder "
        + "im Gewinn) rechnet R aus dem geplanten Risiko, wenn eines eingetragen ist; sonst hat der Trade kein R."))
}

/// 30 Trades in USD ohne Kurs, einzige Regel Tagesverlust 50 EUR: Kein Trade lässt sich an der Grenze messen. Die
/// Regeltreue zählt sie wie die App als regeltreu; der Score-Abschnitt der Antwort in USD sagt, dass sie an
/// Betragsgrenzen nicht geprüft sind. Mit Kurs fehlt der Satz.
@Test func r4TScoreNenntTradesOhneKursInDerRegeltreue() throws {
    let start = zeit("2026-10-15T09:00:00")
    let trades = (0..<30).map { i in
        Trade(id: "TEST-\(String(format: "%02d", i))", symbol: "ETH/USD", side: .buy, lots: 1,
              openTime: start.addingTimeInterval(Double(i) * 120),
              closeTime: start.addingTimeInterval(Double(i) * 120 + 60),
              openPrice: 2000, closePrice: 2001, profit: 1, produktart: .krypto, waehrung: "USD")
    }
    let regeln = Handelsregeln(maxTagesverlust: 50)
    let hinweis = "30 Trades dieser Antwort ohne EZB-Kurs am Schlusstag sind an Betragsgrenzen nicht geprüft; die "
        + "Regeltreue zählt sie wie in der App als regeltreu, solange sie keine andere Regel verletzen."
    let ohneKurs = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"],
                                                          export: try datei(trades, regeln: regeln, usdJeEuro: nil)))
    #expect(zeile(ohneKurs, beginnt: "| Regeltreue |")?.hasPrefix("| Regeltreue | 100,0 % | 100 |") == true)
    #expect(ohneKurs.contains(hinweis))
    let mitKurs = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"],
                                                         export: try datei(trades, regeln: regeln)))
    #expect(zeile(mitKurs, beginnt: "| Regeltreue |")?.hasPrefix("| Regeltreue | 100,0 % | 100 |") == true)
    #expect(!mitKurs.contains("ohne EZB-Kurs am Schlusstag sind an Betragsgrenzen nicht geprüft"))
}

private func zeile(_ text: String, beginnt: String) -> String? {
    text.split(separator: "\n").map(String.init).first { $0.hasPrefix(beginnt) }
}

// MARK: Dasselbe Urteil für weitere Regeln, Zonen und Währungen

/// Monatsverlust 100 EUR, Prozentgrenze 2 % von 5.000 EUR (= 100 EUR Tagesverlust), höchstens eine offene Position,
/// offenes Risiko höchstens 50 EUR. U1 verliert 150 USD = 120 EUR; jeder Einstieg danach verstößt gegen Tages- und
/// Monatsverlust, auch die der offenen Positionen O1 und O2. E2 öffnet, während O1 offen ist; O2 ist die zweite
/// offene Position und hebt das offene Risiko auf 80 EUR. Mit `waehrung` stehen dieselben Verstöße an den gezeigten
/// Trades wie ohne, und die offenen Positionen sind in jeder Antwort dieselben.
@Test(arguments: ["EUR", "USD"])
func r4TUrteilGiltAuchFuerMonatsverlustProzentUndOffenePositionen(waehrung: String) throws {
    let stand = Kontostandbezug(betrag: 5_000, seit: zeit("2026-10-01T00:00:00"))
    let regeln = Handelsregeln(maxTagesverlustProzent: 2, maxMonatsverlust: 100, maxOffenePositionen: 1,
                               maxOffenesRisiko: 50, kontostand: stand)
    let trades = [trade("U1", "2026-10-15", "09:00", "09:30", -150, waehrung: "USD"),
                  trade("E1", "2026-10-15", "10:00", "11:00", 10),
                  trade("U2", "2026-10-16", "09:00", "09:30", 5, waehrung: "USD"),
                  trade("E2", "2026-10-16", "13:00", "13:30", 1)]
    let offen = [OffenerTrade(id: "O1", openTime: zeit("2026-10-16T12:00:00"), risiko: 40),
                 OffenerTrade(id: "O2", openTime: zeit("2026-10-17T08:00:00"), risiko: 40)]
    let export = try datei(trades, regeln: regeln, offen: offen)
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: export)
    let alle = ganz.verstoesse(ganz.auswertung().trades)
    #expect(kurz(alle) == ["E1 monatsverlust", "E1 tagesverlust", "E2 monatsverlust", "E2 offenePositionen",
                           "U2 monatsverlust"])
    let gewaehlt = try Anfrage.lies(["monat": "2026-10", "waehrung": waehrung], export: export)
    let ids = Set(gewaehlt.auswertung().trades.map(\.id))
    #expect(ids == Set(waehrung == "EUR" ? ["E1", "E2"] : ["U1", "U2"]))
    #expect(kurz(gewaehlt.verstoesse(gewaehlt.auswertung().trades)) == kurz(alle.filter { ids.contains($0.trade) }))
    #expect(kurz(gewaehlt.bericht().regelverstoesse) == kurz(alle.filter { ids.contains($0.trade) }))
    #expect(kurz(gewaehlt.kontoverstoesse) == kurz(ganz.kontoverstoesse))
    #expect(kurz(gewaehlt.offeneVerstoesse()) == kurz(ganz.offeneVerstoesse()))
    #expect(kurz(ganz.offeneVerstoesse()) == ["O1 monatsverlust", "O2 monatsverlust", "O2 offenePositionen",
                                              "O2 offenesRisiko"])
}

/// Westlich von UTC entscheidet der Tag des Nutzers. Nutzer in Denver (UTC−6 im Oktober, mit Sommerzeit): U1 schließt
/// am 15.10. um 05:30 UTC, dort noch der 14.10.; E1 öffnet um 06:30 UTC, dort der 15.10. Kein Tagesverlust an E1.
/// E2 öffnet um 05:45 UTC am selben Tag wie U1: Verstoß. Mit `waehrung=EUR` dasselbe Urteil wie ohne.
@Test func r4TUrteilWestlichVonUTCNachDemTagDesNutzers() throws {
    let denver = try #require(TimeZone(identifier: "America/Denver"))
    let trades = [trade("U1", "2026-10-15", "05:00", "05:30", -75, waehrung: "USD"),
                  trade("E2", "2026-10-15", "05:45", "05:50", 1),
                  trade("E1", "2026-10-15", "06:30", "07:00", 10)]
    let export = try datei(trades, regeln: Handelsregeln(maxTagesverlust: 50), zone: denver)
    let ganz = try Anfrage.lies(["von": "2026-10-14", "bis": "2026-10-15"], export: export)
    #expect(kurz(ganz.verstoesse(ganz.auswertung().trades)) == ["E2 tagesverlust"])
    let eur = try Anfrage.lies(["von": "2026-10-14", "bis": "2026-10-15", "waehrung": "EUR"], export: export)
    #expect(eur.auswertung().trades.map(\.id).sorted() == ["E1", "E2"])
    #expect(kurz(eur.verstoesse(eur.auswertung().trades)) == ["E2 tagesverlust"])
    #expect(kurz(eur.bericht().regelverstoesse) == ["E2 tagesverlust"])
    // In UTC liegen alle drei am 15.10.: Dort verstieße auch E1.
    let inUTC = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"],
                                 export: try datei(trades, regeln: Handelsregeln(maxTagesverlust: 50)))
    #expect(kurz(inUTC.verstoesse(inUTC.auswertung().trades)) == ["E1 tagesverlust", "E2 tagesverlust"])
}

/// Gleichgesetzte Währung: USD-Konto mit Trades in USDT, ohne Kurse in der Datei. USDT zählt wie USD eins zu eins,
/// auch in der Regelprüfung der Antwort mit `waehrung`. A verliert 60 USD, B in USDT öffnet danach: Tagesverlust
/// 50 USD verletzt, in der Antwort in USDT wie in der über das ganze Konto.
@Test func r4TGleichgesetzteWaehrungZaehltInDerRegelpruefungEinsZuEins() throws {
    let a = Trade(id: "A", symbol: "ETH/USD", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                  closeTime: zeit("2026-10-15T09:30:00"), openPrice: 2000, closePrice: 1940, profit: -60,
                  produktart: .krypto)
    let b = trade("B", "2026-10-15", "10:00", "11:00", 5, waehrung: "USDT")
    let export = try datei([a, b], regeln: Handelsregeln(maxTagesverlust: 50), usdJeEuro: nil, waehrung: "USD")
    let ganz = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(kurz(ganz.verstoesse(ganz.auswertung().trades)) == ["B tagesverlust"])
    let usdt = try Anfrage.lies(["monat": "2026-10", "waehrung": "USDT"], export: export)
    #expect(usdt.auswertung().trades.map(\.id) == ["B"])
    #expect(kurz(usdt.verstoesse(usdt.auswertung().trades)) == ["B tagesverlust"])
    #expect(usdt.ohneKursGezeigt(usdt.auswertung().trades).isEmpty)
    let text = Ausgabe.auswertung(usdt)
    #expect(text.contains("| Tagesverlust | 1 | 1 (15.10.2026) | 5,00 |"))
    #expect(!text.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum"))
}
