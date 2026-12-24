import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E9 bis E12 über die Erweiterung: Sie rückt eine
/// Buchung nur mit Datum westlich von UTC auf den Tagesbeginn des Nutzers, die App rechnet mit der Zeit aus der
/// Datenbank. Fehlermuster, Kapitalverlauf, Drawdown und Serien kommen aus beiden gleich heraus, in jeder Zeitzone.
/// Dazu „Verbilligen“ nur in einer Kurswährung, auch wenn die Antwort eine Währung wählt. Nur erfundene Daten.

private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private let utc = TimeZone(identifier: "UTC")!
private let phoenix = TimeZone(identifier: "America/Phoenix")!

private func kalender(_ zone: TimeZone) -> Calendar {
    var k = Calendar(identifier: .gregorian)
    k.timeZone = zone
    return k
}

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal, name: String,
                     waehrung: String = "EUR", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/\(waehrung)", name: name,
                seite: seite, menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis,
                gebuehr: 0, waehrung: waehrung, produktart: .krypto)
}

/// Von Hand eingetragen: ein Stück, keine Währungsangabe (Kontowährung). Ohne Ausstiegszeit speichert die App den
/// Schluss zur Einstiegszeit und setzt `nurDatum` (`ManuellerTrade.position`): dann `zu` wie `auf`.
private func vonHand(_ id: String, _ symbol: String, auf: String, zu: String, von: Decimal, nach: Decimal,
                     nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, profit: nach - von, produktart: .krypto, nurDatum: nurDatum)
}

/// Die Abfrage des Oktobers 2026 über die Datei, wie die App sie schreibt und die Erweiterung sie lädt
/// (`Exportdatei`): als JSON geschrieben, gelesen und in den Kalender des Nutzers gerückt. Konto in EUR.
private func abfrage(_ trades: [Trade], _ argumente: [String: String] = [:], zone: TimeZone = utc,
                     usdJeEuro: String? = nil) throws -> Anfrage {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades)
    let kurse = try usdJeEuro.map {
        [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-10-15")), kurse: ["USD": zahl($0)])]
    } ?? []
    let datei = try JournalExport(konten: [konto], zeitzone: zone, erstellt: erstellt, referenzkurse: kurse).json()
    return try Anfrage.lies(argumente.merging(["monat": "2026-10"]) { wahl, _ in wahl },
                            export: try JournalExport.lese(datei).mitTageslage().mitPositionenWieImExport())
}

private func treffer(_ muster: Fehlermuster, _ befunde: [Befund]) -> [String]? {
    befunde.first { $0.muster == muster }?.trades
}

/// Drei Schlüsse wie im Kern (`RundeVierKapitalverlaufTests`): A −50 am 14.10. um 17:00 UTC, B +100 nur mit Datum
/// 15.10., C −50 am 15.10. um 06:30 UTC.
private func dreiSchluesse() -> [Trade] {
    Positionsbildung.bilde([buchung("KA", "2026-10-13T12:00:00", .buy, 10, zu: 100, name: "A"),
                            buchung("KB", "2026-10-13T12:10:00", .buy, 10, zu: 100, name: "B"),
                            buchung("KC", "2026-10-13T12:20:00", .buy, 10, zu: 100, name: "C"),
                            buchung("SA", "2026-10-14T17:00:00", .sell, 10, zu: 95, name: "A"),
                            buchung("SB", "2026-10-15T00:00:00", .sell, 10, zu: 110, name: "B", nurDatum: true),
                            buchung("SC", "2026-10-15T06:30:00", .sell, 10, zu: 95, name: "C")]).trades
}

/// Nachkauf vor dem Verkauf nur mit Datum (E10): 1 X zu 100, Nachkauf zu 90 am 15.10. um 06:30 UTC, der erste
/// Verkauf trägt nur das Datum 15.10.
private func nachkaufVorDemVerkaufNurMitDatum() -> [Trade] {
    Positionsbildung.bilde([buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100, name: "X"),
                            buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 90, name: "X"),
                            buchung("S1", "2026-10-15T00:00:00", .sell, 1, zu: 95, name: "X", nurDatum: true),
                            buchung("S2", "2026-10-16T12:00:00", .sell, 1, zu: 92, name: "X")]).trades
}

// MARK: E10 und E12: App und Erweiterung westlich von UTC

/// Der Kern mit den Trades der App und mit denen der Erweiterung (gerückt): dasselbe Muster. Vorher meldete nur die
/// Erweiterung den Nachkauf.
@Test func r4E10VerbilligenIstInAppUndErweiterungGleich() {
    let app = nachkaufVorDemVerkaufNurMitDatum()
    let erweiterung = app.map { JournalExport.tageslage($0, phoenix) }
    #expect(erweiterung.first?.closeTime == zeit("2026-10-15T07:00:00"))
    #expect(treffer(.verbilligen, Fehlermuster.pruefe(app, zeitzone: phoenix)) == ["S2"])
    #expect(treffer(.verbilligen, Fehlermuster.pruefe(erweiterung, zeitzone: phoenix)) == ["S2"])
}

/// Über die Datei: Die Antwort der Erweiterung nennt den Nachkauf, und die Auswertung der App über dieselben
/// Trades auch.
@Test func r4E10VerbilligenUeberDieDatei() throws {
    let app = nachkaufVorDemVerkaufNurMitDatum()
    let anfrage = try abfrage(app, zone: phoenix)
    #expect(treffer(.verbilligen, anfrage.auswertung().befunde) == ["S2"])
    #expect(treffer(.verbilligen, anfrage.bericht().auswertung.befunde) == ["S2"])
    let inDerApp = Auswertung(trades: app, zeitraum: anfrage.zeitraum, zeitzone: phoenix, kontowaehrung: "EUR")
    #expect(inDerApp.befunde == anfrage.auswertung().befunde)
}

/// Kapitalverlauf, Drawdown und Serien: Die App ordnet im Kalender des Nutzers wie die Erweiterung. Vorher
/// Drawdown 50 und Verlustserie 1 in der App, 100 und 2 in der Erweiterung.
@Test func r4E12KapitalverlaufIstInAppUndErweiterungGleich() throws {
    let app = dreiSchluesse()
    let anfrage = try abfrage(app, zone: phoenix)
    let erweiterung = anfrage.auswertung()
    #expect(erweiterung.trades.map(\.id) == ["SA", "SC", "SB"])
    #expect(erweiterung.kapitalverlauf.maxDrawdown == 100)
    #expect(erweiterung.kapitalverlauf.laengsteVerlustserie == 2)
    let inDerApp = Auswertung(trades: app, zeitraum: anfrage.zeitraum, zeitzone: phoenix, kontowaehrung: "EUR")
    #expect(inDerApp.trades.map(\.id) == ["SA", "SC", "SB"])
    #expect(inDerApp.kapitalverlauf == erweiterung.kapitalverlauf)
    #expect(Kapitalverlauf(trades: app, kalender: kalender(phoenix)) == erweiterung.kapitalverlauf)
    // „Rückgang und Serien“ der Erweiterung und die Karte „Drawdown und Serien“ der App: Werte und Zeiten gleich.
    #expect(Tiefenanalyse.drawdown(app, zeitzone: phoenix)
        == Tiefenanalyse.drawdown(erweiterung.trades, zeitzone: phoenix))
    let abschnitt = Ausgabe.drawdownAbschnitt(erweiterung.trades, phoenix).joined(separator: "\n")
    #expect(abschnitt.contains("Längste Serien: 2 Verluste, zusammen"))
}

// MARK: Dauerprobe: jede Zeitzone

/// Gemischte Buchungen eines Kontos: mit Uhrzeit, Kauf nur mit Datum, Verkauf nur mit Datum, beides, ein Nachkauf
/// vor einem Verkauf nur mit Datum, ein Verlust mit einem größeren Einstieg fünf Minuten danach und zwei Trades
/// von Hand, einer ohne Ausstiegszeit (Schluss zur Einstiegszeit, wie die App ihn speichert). H ist mit Uhrzeit
/// gekauft und nur mit Datum verkauft; der zweite Hand-Trade steigt in dieser Haltezeit tiefer ein. F ist am 19.10.
/// nur mit Datum gekauft, I am 19.10. um 03:00 UTC: Nach der gespeicherten Zeit beginnt F zuerst, westlich von UTC
/// im Kalender des Nutzers I. So prüft die Dauerprobe auch die Reihenfolge der Trades in einem Befund.
private func gemischt() -> [Trade] {
    dreiSchluesse() + nachkaufVorDemVerkaufNurMitDatum() + Positionsbildung.bilde([
        buchung("KD", "2026-10-16T00:00:00", .buy, 1, zu: 100, name: "D", nurDatum: true),
        buchung("SD", "2026-10-17T10:00:00", .sell, 1, zu: 80, name: "D"),
        buchung("KE", "2026-10-17T10:05:00", .buy, 30, zu: 100, name: "E"),
        buchung("SE", "2026-10-18T00:00:00", .sell, 30, zu: 101, name: "E", nurDatum: true),
        buchung("KF", "2026-10-19T00:00:00", .buy, 2, zu: 50, name: "F", nurDatum: true),
        buchung("SF", "2026-10-20T00:00:00", .sell, 2, zu: 45, name: "F", nurDatum: true),
        buchung("KG", "2026-10-19T23:30:00", .buy, 2, zu: 50, name: "G"),
        buchung("SG", "2026-10-20T03:00:00", .sell, 2, zu: 60, name: "G"),
        buchung("KI", "2026-10-19T03:00:00", .buy, 2, zu: 50, name: "I"),
        buchung("SI", "2026-10-19T05:00:00", .sell, 2, zu: 51, name: "I"),
        buchung("KH", "2026-10-20T04:00:00", .buy, 1, zu: 100, name: "H"),
        buchung("SH", "2026-10-21T00:00:00", .sell, 1, zu: 90, name: "H", nurDatum: true)]).trades
        + [vonHand("TEST-1", "J", auf: "2026-10-20T04:30:00", zu: "2026-10-20T04:30:00", von: 100, nach: 90,
                   nurDatum: true),
           vonHand("TEST-2", "H", auf: "2026-10-20T05:00:00", zu: "2026-10-20T08:00:00", von: 95, nach: 97)]
}

/// App (Zeiten wie gespeichert) und Erweiterung (gerückt) ordnen und urteilen in jeder Zeitzone gleich: westlich
/// und östlich von UTC, auch mit halben und Viertelstunden. Die Zahlen der Erweiterung ändern sich durch den
/// Kalender nicht: Gerückt steht jede Buchung schon an ihrer Stelle. Tage mit Zeitumstellung prüft der Kern
/// (`r4TagesendeIstInBeidenDarstellungenGleich`).
@Test(arguments: ["Pacific/Pago_Pago", "America/Phoenix", "America/St_Johns", "UTC", "Europe/Berlin",
                  "Asia/Kathmandu", "Asia/Tokyo", "Pacific/Tongatapu"])
func r4MusterAppUndErweiterungInJederZeitzoneGleich(_ name: String) throws {
    let zone = try #require(TimeZone(identifier: name))
    let k = kalender(zone)
    let app = gemischt()
    let erweiterung = app.map { JournalExport.tageslage($0, zone) }
    #expect(Kapitalverlauf(trades: app, kalender: k) == Kapitalverlauf(trades: erweiterung, kalender: k))
    #expect(Kapitalverlauf(trades: erweiterung, kalender: k) == Kapitalverlauf(trades: erweiterung))
    #expect(Tiefenanalyse.drawdown(app, zeitzone: zone) == Tiefenanalyse.drawdown(erweiterung, zeitzone: zone))
    #expect(Tiefenanalyse.drawdown(erweiterung, zeitzone: zone) == Tiefenanalyse.drawdown(erweiterung))
    #expect(Fehlermuster.pruefe(app, zeitzone: zone, kontowaehrung: "EUR")
        == Fehlermuster.pruefe(erweiterung, zeitzone: zone, kontowaehrung: "EUR"))
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: zone))
    let inDerApp = Auswertung(trades: app, zeitraum: oktober, zeitzone: zone, kontowaehrung: "EUR")
    let inDerErweiterung = Auswertung(trades: erweiterung, zeitraum: oktober, zeitzone: zone, kontowaehrung: "EUR")
    #expect(inDerApp.trades.map(\.id) == inDerErweiterung.trades.map(\.id))
    #expect(inDerApp.kapitalverlauf == inDerErweiterung.kapitalverlauf)
    #expect(inDerApp.befunde == inDerErweiterung.befunde)
    // Die ganze Disziplin-Kurve, auch die Zeit je Punkt.
    #expect(Disziplin(trades: app, verstoesse: [], kalender: k)
        == Disziplin(trades: erweiterung, verstoesse: [], kalender: k))
    // Jede Aufteilung der Kennzahlen, auch „nach dem vorherigen Trade“ (Karte „Reihenfolge-Effekte“, Muster-Finder).
    for aufteilung in Aufteilung.allCases {
        #expect(Kennzahlen.aufschluesseln(app, nach: aufteilung, zeitzone: zone)
            == Kennzahlen.aufschluesseln(erweiterung, nach: aufteilung, zeitzone: zone))
    }
    #expect(MusterFinder.finde(app, zeitzone: zone, mindestanzahl: 2)
        == MusterFinder.finde(erweiterung, zeitzone: zone, mindestanzahl: 2))
    let scoreApp = Leistungsscore(trades: app, zeitzone: zone, mindestanzahl: 3)
    #expect(scoreApp == Leistungsscore(trades: erweiterung, zeitzone: zone, mindestanzahl: 3))
    #expect(scoreApp != nil)
}

/// In der Dauerprobe stecken die Muster wirklich: In UTC−7 meldet der Kern den Nachkauf (E10) und den größeren
/// Einstieg fünf Minuten nach dem Verlust (E9: Kauf des Verlierers und Verkauf des Einstiegs tragen nur ein Datum).
/// Der zweite Hand-Trade zu 95 fällt in die Haltezeit von H zu 100, das erst am 21.10. schließt: auch
/// „Verbilligen“. Der Hand-Trade ohne Ausstiegszeit hält für die Muster keine Position offen: Sein Schluss steht
/// zur Einstiegszeit.
@Test func r4MusterDauerprobeEnthaeltDieMuster() {
    let befunde = Fehlermuster.pruefe(gemischt(), zeitzone: phoenix, kontowaehrung: "EUR")
    #expect(treffer(.verbilligen, befunde) == ["S2", "TEST-2"])
    #expect(treffer(.revancheTrade, befunde) == ["SE"])
    // Ohne Stop sind alle, nach Eröffnung im Kalender des Nutzers: I (03:00 UTC) vor F (Datum 19.10.).
    let ohneStop = treffer(.ohneStop, befunde) ?? []
    #expect(ohneStop.count == 13)
    #expect(ohneStop.filter { ["SF", "SI"].contains($0) } == ["SI", "SF"])
    #expect(treffer(.ohneStop, Fehlermuster.pruefe(gemischt(), zeitzone: utc))?.filter { ["SF", "SI"].contains($0) }
        == ["SF", "SI"])
}

/// Kontrolle zu „Größe nach Gewinnserie“ (die Dauerprobe hat keine Stops): Zwei Gewinner schließen am 15.10. um
/// 02:00 und 03:00 UTC, beim Nutzer in UTC−7 am Abend des 14.10. Der Einstieg mit vierfachem Risiko trägt nur das
/// Datum 15.10.: dort sicher danach, in UTC am selben Tag und damit offen. App und Erweiterung urteilen gleich.
@Test func r4E9GewinnserieIstInAppUndErweiterungGleich() {
    var app = Positionsbildung.bilde([
        buchung("K1", "2026-10-14T20:00:00", .buy, 1, zu: 100, name: "A"),
        buchung("S1", "2026-10-15T02:00:00", .sell, 1, zu: 110, name: "A"),
        buchung("K2", "2026-10-14T21:00:00", .buy, 1, zu: 100, name: "B"),
        buchung("S2", "2026-10-15T03:00:00", .sell, 1, zu: 110, name: "B"),
        buchung("K3", "2026-10-15T00:00:00", .buy, 1, zu: 100, name: "C", nurDatum: true),
        buchung("S3", "2026-10-16T12:00:00", .sell, 1, zu: 105, name: "C")]).trades
    #expect(app.map(\.id) == ["S1", "S2", "S3"])
    for (i, stop) in [Decimal(90), 90, 60].enumerated() { app[i].stopLoss = stop }
    #expect(app.compactMap(\.stopRisiko) == [10, 10, 40])
    let erweiterung = app.map { JournalExport.tageslage($0, phoenix) }
    #expect(erweiterung[2].openTime == zeit("2026-10-15T07:00:00"))
    #expect(treffer(.groesseNachGewinnserie, Fehlermuster.pruefe(app, zeitzone: phoenix)) == ["S3"])
    #expect(treffer(.groesseNachGewinnserie, Fehlermuster.pruefe(erweiterung, zeitzone: phoenix)) == ["S3"])
    #expect(treffer(.groesseNachGewinnserie, Fehlermuster.pruefe(app, zeitzone: utc)) == nil)
}

// MARK: E9 über die Datei

/// Der Verlierer ist nur mit Datum gekauft und um 10:00 Uhr verkauft, der dreifache Einstieg folgt um 10:05 Uhr und
/// wird nur mit Datum verkauft. Beide Trades tragen „nur Datum“; Schluss und Kauf haben trotzdem eine Uhrzeit, und
/// die steht in der Datei. Vorher: keine Revanche.
@Test func r4E9RevancheUeberDieDatei() throws {
    let trades = Positionsbildung.bilde([
        buchung("KA", "2026-10-14T00:00:00", .buy, 1, zu: 100, name: "A", nurDatum: true),
        buchung("SA", "2026-10-15T10:00:00", .sell, 1, zu: 90, name: "A"),
        buchung("KB", "2026-10-15T10:05:00", .buy, 3, zu: 100, name: "B"),
        buchung("SB", "2026-10-16T00:00:00", .sell, 3, zu: 101, name: "B", nurDatum: true),
        buchung("KC", "2026-10-15T11:00:00", .buy, 1, zu: 100, name: "C"),
        buchung("SC", "2026-10-15T11:30:00", .sell, 1, zu: 101, name: "C")]).trades
    #expect(trades.map(\.nurDatum) == [true, false, true])
    for zone in [utc, phoenix] {
        let anfrage = try abfrage(trades, zone: zone)
        #expect(treffer(.revancheTrade, anfrage.auswertung().befunde) == ["SB"])
        #expect(treffer(.revancheTrade, anfrage.bericht().auswertung.befunde) == ["SB"])
    }
}

// MARK: E11 über die Erweiterung

/// ETH/USD zu 2.000 USD (1.600 EUR) von 09:00 bis 11:00, ETH/EUR zu 1.700 EUR von 10:00 bis 12:00, Konto in EUR.
private func ethInZweiWaehrungen() -> [Trade] {
    Positionsbildung.bilde([buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 2000, name: "ETH", waehrung: "USD"),
                            buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 2025, name: "ETH", waehrung: "USD"),
                            buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 1700, name: "ETH"),
                            buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 1710, name: "ETH")]).trades
}

/// Der zweite Kauf ist in Euro teurer als der erste: kein Verbilligen, gleich wie die Antwort rechnet. Vorher
/// verglich der Kern 1.700 mit 2.000 und meldete den Euro-Trade: umgerechnet, mit `waehrung=EUR` und ohne Kurse.
@Test func r4E11ErweiterungVergleichtNurKurseEinerWaehrung() throws {
    let trades = ethInZweiWaehrungen()
    let umgerechnet = try abfrage(trades, usdJeEuro: "1.25")
    #expect(umgerechnet.auswertung().trades.map(\.id) == ["S1", "S2"])
    #expect(treffer(.verbilligen, umgerechnet.auswertung().befunde) == nil)
    #expect(treffer(.verbilligen, umgerechnet.bericht().auswertung.befunde) == nil)
    for argumente in [["waehrung": "EUR"], [:]] {
        let nurEuro = try abfrage(trades, argumente, usdJeEuro: argumente.isEmpty ? nil : "1.25")
        #expect(nurEuro.auswertung().trades.map(\.id) == ["S2"])
        #expect(treffer(.verbilligen, nurEuro.auswertung().befunde) == nil)
        #expect(treffer(.verbilligen, nurEuro.bericht().auswertung.befunde) == nil)
    }
}

/// Die Antwort zeigt mit `waehrung=USD` nur den Dollar-Trade. Ein Trade von Hand ohne Währungsangabe steht in der
/// Kontowährung Euro, nicht in der gewählten: Sein Kurs von 2.000 EUR ist kein Maß für den Kauf zu 1.900 USD.
@Test func r4E11GewaehlteWaehrungIstNichtDieDerTradesOhneAngabe() throws {
    let dollar = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T10:00:00", .buy, 1, zu: 1900, name: "ETH", waehrung: "USD"),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 1910, name: "ETH", waehrung: "USD")]).trades
    let euro = vonHand("TEST-1", "ETH", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 2000, nach: 2010)
    let anfrage = try abfrage(dollar + [euro], ["waehrung": "USD"])
    #expect(anfrage.auswertung().trades.map(\.id) == ["S1"])
    #expect(anfrage.andereTrades.map(\.id) == ["TEST-1"])
    #expect(treffer(.verbilligen, anfrage.auswertung().befunde) == nil)
    #expect(treffer(.verbilligen, anfrage.bericht().auswertung.befunde) == nil)
}

/// Kontrolle: Zwei Käufe in Dollar, der zweite billiger, während der erste läuft. Das Muster bleibt, umgerechnet
/// in die Kontowährung wie mit `waehrung=USD`.
@Test func r4E11ErweiterungMeldetVerbilligenInEinerWaehrung() throws {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 2000, name: "ETH", waehrung: "USD"),
        buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 1900, name: "ETH", waehrung: "USD"),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 2025, name: "ETH", waehrung: "USD"),
        buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 1950, name: "ETH", waehrung: "USD")]).trades
    let umgerechnet = try abfrage(trades, usdJeEuro: "1.25")
    #expect(umgerechnet.umgerechnet == ["USD": 2])
    #expect(treffer(.verbilligen, umgerechnet.auswertung().befunde) == ["S2"])
    #expect(treffer(.verbilligen, umgerechnet.bericht().auswertung.befunde) == ["S2"])
    let inDollar = try abfrage(trades, ["waehrung": "USD"], usdJeEuro: "1.25")
    #expect(treffer(.verbilligen, inDollar.auswertung().befunde) == ["S2"])
    #expect(treffer(.verbilligen, inDollar.bericht().auswertung.befunde) == ["S2"])
}

/// Ein Hand-Trade ohne Währungsangabe und ein importierter Trade in EUR stehen im Euro-Konto in derselben Währung.
/// Die Erweiterung reicht die Kontowährung bis zur Prüfung durch, in `auswertung()` und im Bericht.
@Test func r4E11ErweiterungKenntDieWaehrungDerTradesOhneAngabe() throws {
    let trades = [vonHand("TEST-1", "X", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100, nach: 101)]
        + Positionsbildung.bilde([buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90, name: "X"),
                                  buchung("S2", "2026-10-15T11:00:00", .sell, 1, zu: 91, name: "X")]).trades
    let anfrage = try abfrage(trades)
    #expect(treffer(.verbilligen, anfrage.auswertung().befunde) == ["S2"])
    #expect(treffer(.verbilligen, anfrage.bericht().auswertung.befunde) == ["S2"])
}

// MARK: „Nach dem vorherigen Trade“ über die Datei (unabhängige Gegenprüfung des Pakets)

/// Die Karte „Reihenfolge-Effekte“ der App und die Aufschlüsselung der Erweiterung über dieselben drei Schlüsse:
/// In UTC−7 folgen C und B auf einen Verlust. Vorher ordnete die App nach der gespeicherten Zeit (B zwischen A und
/// C) und nannte „nach Verlust“ 1 Trade mit +100 und „nach Gewinn“ 1 Trade mit −50, die Erweiterung 2 Trades mit +50.
@Test func r4E12NachVorherigemIstInAppUndErweiterungGleich() throws {
    let app = dreiSchluesse()
    let anfrage = try abfrage(app, zone: phoenix)
    let inDerApp = Kennzahlen.aufschluesseln(app, nach: .nachVorherigem, zeitzone: phoenix)
    let inDerErweiterung = Kennzahlen.aufschluesseln(anfrage.auswertung().trades, nach: .nachVorherigem,
                                                     zeitzone: phoenix)
    #expect(inDerErweiterung.map(\.schluessel) == ["erster", "nachVerlust"])
    #expect(inDerErweiterung.map(\.kennzahlen.netto) == [-50, 50])
    #expect(inDerApp == inDerErweiterung)
}
