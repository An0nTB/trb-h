import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E3, E4 und E6 über die Erweiterung: Sie kommt zum
/// selben Urteil wie der Rechenkern in der App, auch wenn sie Buchungen nur mit Datum auf den Tagesbeginn des Nutzers
/// rückt. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func buchung(_ id: String, _ iso: String, _ seite: Side, menge: Decimal, preis: Decimal, name: String = "X",
                     waehrung: String = "EUR", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/\(waehrung)", name: name,
                seite: seite, menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: waehrung)
}

private func offene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

/// Die Datei, wie die Erweiterung sie nach dem Laden hält (`Exportdatei`).
private func geladen(_ konto: JournalExport.Kontodaten, zone: TimeZone, erstellt: String,
                     kurse: [JournalExport.Tageskurse] = []) -> JournalExport {
    JournalExport(konten: [konto], zeitzone: zone, erstellt: zeit(erstellt), referenzkurse: kurse)
        .mitTageslage().mitPositionenWieImExport()
}

// MARK: E3 Verluste in Folge: ein Teil mit Kurs, ein Teil ohne

/// EUR-Konto, Stopp nach einem Verlust. 2 ETH/USD zu 2.000: ein Verkauf am 01.04.2026 zu 2.100 (Kurs 1,25, also
/// +80 EUR), einer am 08.04. zu 1.910 ohne Kurs (−90 USD). Die Position bringt +10 USD: kein Verlust, der offene
/// BTC-Kauf um 11:00 verstößt nicht. Vorher rechnete auch die Erweiterung 80 − 90 = −10.
@Test func r4E3ErweiterungMischtBeiVerlustenInFolgeKeineWaehrungen() throws {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-04-01T09:00:00Z", .buy, menge: 2, preis: 2000, name: "ETH", waehrung: "USD"),
        buchung("S1", "2026-04-01T10:00:00Z", .sell, menge: 1, preis: 2100, name: "ETH", waehrung: "USD"),
        buchung("S2", "2026-04-08T10:00:00Z", .sell, menge: 1, preis: 1910, name: "ETH", waehrung: "USD"),
        buchung("KB", "2026-04-08T11:00:00Z", .buy, menge: zahl("0.01"), preis: 60000, name: "BTC")])
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: Handelsregeln(stoppNachVerlusten: 1),
                                         offen: offene(bildung))
    let kurse = [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-04-01")), kurse: ["USD": zahl("1.25")])]
    let export = geladen(konto, zone: TimeZone(identifier: "UTC")!, erstellt: "2026-04-09T00:00:00Z", kurse: kurse)
    let anfrage = try Anfrage.lies(["monat": "2026-04"], export: export)
    #expect(anfrage.ohneKurs.map(\.id) == ["S2"])
    #expect(anfrage.konto.trades.map(\.id) == ["S1"])
    #expect(kurz(anfrage.offeneVerstoesse()) == [])
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades, ohneKurs: anfrage.ohneKurs)) == [])
}

// MARK: E4 Datum und Uhrzeit zur selben Zeit

/// Nutzer in UTC−4, Plan 100, höchstens 70 offenes Risiko. K1 nur mit Datum und K2 um 04:00Z mit Uhrzeit, je ein
/// Stück; die Erweiterung rückt K1 auf 04:00Z. Das Datum steht zuerst: Nur K2 reißt die Grenze, den Verstoß trägt
/// nur der Verkauf seiner Stücke (S2). Vorher trugen ihn S1 und S2.
@Test func r4E4ErweiterungSiehtDatumUndUhrzeitAlsZweiEinstiege() throws {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let app = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00Z", .buy, menge: 1, preis: 100, nurDatum: true),
        buchung("K2", "2026-10-15T04:00:00Z", .buy, menge: 1, preis: 100),
        buchung("S1", "2026-10-15T15:00:00Z", .sell, menge: 1, preis: 100),
        buchung("S2", "2026-10-15T16:00:00Z", .sell, menge: 1, preis: 100)]).trades.map { $0.mitGeplantemRisiko(100) }
    let regeln = Handelsregeln(maxOffenesRisiko: 70)
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: app,
                                         regeln: regeln)
    let anfrage = try Anfrage.lies(["monat": "2026-10"],
                                   export: geladen(konto, zone: zone, erstellt: "2026-10-16T12:00:00Z"))
    // Gerückt: Der Kauf nur mit Datum steht in der Erweiterung auf 04:00Z, zur selben Zeit wie K2.
    #expect(anfrage.konto.trades.first { $0.id == "S1" }?.openTime == zeit("2026-10-15T04:00:00Z"))
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades)) == ["S2 offenesRisiko"])
    // Dasselbe Urteil wie in der App, die nicht rückt.
    #expect(kurz(Regelpruefung.pruefe(app, regeln: regeln, zeitzone: zone)) == ["S2 offenesRisiko"])
}

/// Zwei Werte, höchstens eine offene Position, Nutzer in UTC−4: ein offener Kauf nur mit Datum und einer um 04:00Z
/// mit Uhrzeit. Das Datum steht zuerst, der Kauf mit Uhrzeit ist die zweite Position, in App und Erweiterung.
@Test func r4E4ErweiterungOrdnetOffeneKaeufeWieDieApp() throws {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T04:00:00Z", .buy, menge: 1, preis: 100, name: "A"),
        buchung("K2", "2026-10-15T00:00:00Z", .buy, menge: 1, preis: 100, name: "B", nurDatum: true),
        // Ein geschlossener Trade im Monat, damit die Anfrage einen Zeitraum hat.
        buchung("K3", "2026-10-01T10:00:00Z", .buy, menge: 1, preis: 100, name: "C"),
        buchung("S3", "2026-10-01T11:00:00Z", .sell, menge: 1, preis: 101, name: "C")])
    let regeln = Handelsregeln(maxOffenePositionen: 1)
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: regeln, offen: offene(bildung))
    let anfrage = try Anfrage.lies(["monat": "2026-10"],
                                   export: geladen(konto, zone: zone, erstellt: "2026-10-15T12:00:00Z"))
    #expect(anfrage.offen.first { $0.id == "K2" }?.openTime == zeit("2026-10-15T04:00:00Z"))
    #expect(kurz(anfrage.offeneVerstoesse()) == ["K1 offenePositionen"])
    let inDerApp = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: zone, offene: offene(bildung),
                                        jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(inDerApp) == ["K1 offenePositionen"])
}

// MARK: E6 Offenes Ticket mit Stop am Einstand

/// Die Datei führt das offene Ticket mit Risiko 0 aus dem Stop (am Einstand) und dem Plan 100 daneben; so schreibt
/// es auch eine App vor diesem Stand. Höchstens 70 offenes Risiko: Die Erweiterung nimmt den Plan und meldet den
/// Einstieg. Vorher zählte das Ticket mit 0.
@Test func r4E6ErweiterungNimmtBeiStopAmEinstandDenPlan() throws {
    let bildung = Positionsbildung.bilde([
        // Ein geschlossener Trade im Monat, damit die Anfrage einen Zeitraum hat.
        buchung("K3", "2026-10-01T10:00:00Z", .buy, menge: 1, preis: 100, name: "C"),
        buchung("S3", "2026-10-01T11:00:00Z", .sell, menge: 1, preis: 101, name: "C")])
    let ticket = OffenerTrade(id: "T1", openTime: zeit("2026-10-15T09:00:00Z"), risiko: 0, menge: 1,
                              risikoAngenommen: false, plan: 100)
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: Handelsregeln(maxOffenesRisiko: 70),
                                         offen: [ticket])
    let export = geladen(konto, zone: TimeZone(identifier: "UTC")!, erstellt: "2026-10-15T12:00:00Z")
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(kurz(anfrage.offeneVerstoesse()) == ["T1 offenesRisiko"])
}
