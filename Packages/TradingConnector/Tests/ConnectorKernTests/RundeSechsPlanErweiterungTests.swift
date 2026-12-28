import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 3 (G6): „Plan vor dem Handel“ in der Auswertung der
/// Erweiterung nimmt die Notiz des Eröffnungstags, auch wenn er vor dem Zeitraum liegt. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal) -> Trade {
    Trade(id: id, symbol: "SAP", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, profit: nach - von)
}

private func plan(_ tag: String, um iso: String) -> JournalExport.Notiz {
    .init(tag: Journaltag(tag)!, plan: "Nur Ausbruch", planErstellt: zeit(iso))
}

private func zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

/// Die Anfrage für Oktober 2026 über Datei und Tageslage, wie die Erweiterung sie liest.
private func oktober(_ trades: [Trade], _ notizen: [JournalExport.Notiz], zone: TimeZone = utc) throws -> Anfrage {
    let datei = JournalExport(
        konten: [.init(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades)], zeitzone: zone,
        erstellt: erstellt, tagesnotizen: notizen)
    return try Anfrage.lies(["monat": "2026-10"], export: try JournalExport.lese(try datei.json()).mitTageslage())
}

/// A eröffnet am 30.09. um 09:00 mit Plan von 08:00 und schließt am 01.10.; B handelt am 02.10. mit Plan von 08:00.
/// Beide Schlüsse liegen im Oktober, beide Pläne vor dem ersten Trade ihres Tags: 2 Tage, 2 Trades, 30 / 2 = 15.
/// Vorher: mit Plan 1 | 1 | 20,00, ohne Plan 1 | 1 | 10,00.
@Test func r6G6PlanVomVormonatZaehltInDerAuswertung() throws {
    let trades = [trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", von: 100, nach: 110),
                  trade("TEST-B", "2026-10-02T09:00:00", "2026-10-02T10:00:00", von: 100, nach: 120)]
    let anfrage = try oktober(trades, [plan("2026-09-30", um: "2026-09-30T08:00:00"),
                                       plan("2026-10-02", um: "2026-10-02T08:00:00")])
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("| mit Plan vor dem ersten Trade | 2 | 2 | 30,00 | 15,00 |"), "\(zeilen(text, mit: "Plan"))")
    #expect(text.contains("| ohne Plan | 0 | 0 | 0,00 | – |"), "\(zeilen(text, mit: "Plan"))")
}

/// Kontrolle: Beide Trades eröffnen im Oktober. 2 Tage, 2 Trades, 15 je Tag.
@Test func r6G6BeidePlaeneImMonatKontrolle() throws {
    let trades = [trade("TEST-A", "2026-10-01T09:00:00", "2026-10-01T10:00:00", von: 100, nach: 110),
                  trade("TEST-B", "2026-10-02T09:00:00", "2026-10-02T10:00:00", von: 100, nach: 120)]
    let anfrage = try oktober(trades, [plan("2026-10-01", um: "2026-10-01T08:00:00"),
                                       plan("2026-10-02", um: "2026-10-02T08:00:00")])
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("| mit Plan vor dem ersten Trade | 2 | 2 | 30,00 | 15,00 |"), "\(zeilen(text, mit: "Plan"))")
}

/// Der Plan vom 30.09. entstand erst um 10:00, nach dem Einstieg um 09:00: A zählt als ohne Plan, B mit Plan.
@Test func r6G6PlanNachDemEinstiegAmVortagZaehltNicht() throws {
    let trades = [trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", von: 100, nach: 110),
                  trade("TEST-B", "2026-10-02T09:00:00", "2026-10-02T10:00:00", von: 100, nach: 120)]
    let anfrage = try oktober(trades, [plan("2026-09-30", um: "2026-09-30T10:00:00"),
                                       plan("2026-10-02", um: "2026-10-02T08:00:00")])
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("| mit Plan vor dem ersten Trade | 1 | 1 | 20,00 | 20,00 |"), "\(zeilen(text, mit: "Plan"))")
    #expect(text.contains("| ohne Plan | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(text, mit: "Plan"))")
}

/// Der einzige Plan liegt am 30.09., im Oktober steht keine Notiz: Der Abschnitt erscheint trotzdem, weil der Trade
/// des Oktobers an einem Tag mit Plan eröffnet hat. Die Zeile zur Datenlage zählt weiter nur Notizen im Zeitraum.
@Test func r6G6AbschnittErscheintMitPlanNurAmEroeffnungstag() throws {
    let trades = [trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", von: 100, nach: 110)]
    let anfrage = try oktober(trades, [plan("2026-09-30", um: "2026-09-30T08:00:00")])
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("## Plan vor dem Handel (Tagesnotizen)"))
    #expect(text.contains("| mit Plan vor dem ersten Trade | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(text, mit: "Plan"))")
    #expect(text.contains("- Tagesnotizen und verpasste Trades: keine im Zeitraum eingetragen."),
            "\(zeilen(text, mit: "Tagesnotizen"))")
    #expect(anfrage.notizenImZeitraum().isEmpty)
}

/// Eine Notiz vor dem Zeitraum, an deren Tag kein gezeigter Trade eröffnet, bleibt draußen: Ohne Plan an einem
/// Eröffnungstag und ohne Plan im Zeitraum gibt es keinen Abschnitt.
@Test func r6G6NotizOhneEroeffnungVorDemZeitraumBleibtDraussen() throws {
    let trades = [trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", von: 100, nach: 110),
                  trade("TEST-C", "2026-09-10T09:00:00", "2026-09-10T10:00:00", von: 100, nach: 105)]
    let anfrage = try oktober(trades, [plan("2026-09-10", um: "2026-09-10T08:00:00"),
                                       plan("2026-09-29", um: "2026-09-29T08:00:00")])
    let tage: [String] = anfrage.notizenZumPlan(anfrage.auswertung().trades).map(\.tag.description)
    #expect(tage.isEmpty)
    #expect(!Ausgabe.auswertung(anfrage).contains("## Plan vor dem Handel"))
}

/// Nutzer in UTC−7, Kauf nur mit Datum am 30.09., Verkauf am 01.10.: Der Eröffnungstag ist der Buchungstag 30.09.
/// Der Plan vom Vorabend (29.09. 20:00 Ortszeit = 30.09. 03:00 UTC) steht vor Tagesbeginn und zählt.
@Test func r6G6KaufNurMitDatumWestlichVonUTC() throws {
    let kauf = Ausfuehrung(id: "K1", zeit: zeit("2026-09-30T00:00:00"), nurDatum: true, kennung: "KENNUNG-X", name: "X",
                           seite: .buy, menge: 1, preis: 100, betrag: -100, gebuehr: 0, waehrung: "EUR",
                           sparplan: false, produktart: .aktie)
    let verkauf = Ausfuehrung(id: "TEST-V", zeit: zeit("2026-10-01T00:00:00"), nurDatum: true, kennung: "KENNUNG-X",
                              name: "X", seite: .sell, menge: 1, preis: 110, betrag: 110, gebuehr: 0, waehrung: "EUR",
                              sparplan: false, produktart: .aktie)
    let trades = Positionsbildung.bilde([kauf, verkauf]).trades
    let anfrage = try oktober(trades, [plan("2026-09-30", um: "2026-09-30T03:00:00")], zone: phoenix)
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("| mit Plan vor dem ersten Trade | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(text, mit: "Plan"))")
}

// MARK: Erster Trade des Tages über die Zeitraumgrenze (Durchsicht zu Paket 3)

/// S handelt am 30.09. von 08:00 bis 08:30, A eröffnet um 09:00 und schließt am 01.10. Der Plan für den 30.09.
/// entstand um 08:45, nach dem ersten Trade des Tages. Im Oktober zählt nur A, und zwar ohne Plan; mit der Notiz
/// des Eröffnungstags und nur den Trades des Zeitraums stand A unter „mit Plan“.
@Test func r6G6ErsterTradeDesTagesAusDemVormonatInDerAuswertung() throws {
    let trades = [trade("TEST-S", "2026-09-30T08:00:00", "2026-09-30T08:30:00", von: 100, nach: 105),
                  trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", von: 100, nach: 110)]
    let spaet = Ausgabe.auswertung(try oktober(trades, [plan("2026-09-30", um: "2026-09-30T08:45:00")]))
    #expect(spaet.contains("| mit Plan vor dem ersten Trade | 0 | 0 | 0,00 | – |"), "\(zeilen(spaet, mit: "Plan"))")
    #expect(spaet.contains("| ohne Plan | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(spaet, mit: "Plan"))")
    // Kontrolle: Der Plan stand um 07:45, vor beiden.
    let frueh = Ausgabe.auswertung(try oktober(trades, [plan("2026-09-30", um: "2026-09-30T07:45:00")]))
    #expect(frueh.contains("| mit Plan vor dem ersten Trade | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(frueh, mit: "Plan"))")
}
