import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 4 (G3; Doc 02 Nr. 108): Der Satz „Jetzt offen“ der Erweiterung
/// zählt zum Stand des Exports nur Positionen, die bis dahin eröffnet haben, wie die Ampel der App.
/// Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

/// Zwei offene Hand-Trades in verschiedenen Werten, A um 09:00, B um 14:00, höchstens eine Position. Dazu ein
/// geschlossener Trade vom 01.10., damit der Monat Trades hat.
private func anfrage(erstellt: String) throws -> Anfrage {
    let trade = Trade(id: "TEST-C", symbol: "SAP", side: .buy, lots: 1, openTime: zeit("2026-10-01T09:00:00"),
                      closeTime: zeit("2026-10-01T10:00:00"), openPrice: 100, closePrice: 110, profit: 10)
    let offen = [OffenerTrade(id: "A", openTime: zeit("2026-10-15T09:00:00"), risiko: 20),
                 OffenerTrade(id: "B", openTime: zeit("2026-10-15T14:00:00"), risiko: 60)]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [trade],
                                         regeln: Handelsregeln(maxOffenePositionen: 1), offen: offen)
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit(erstellt))
    return try Anfrage.lies(["monat": "2026-10"], export: try JournalExport.lese(try datei.json()).mitTageslage())
}

/// Export um 12:00: B eröffnet erst um 14:00 und ist noch keine offene Position. Kein Satz, kein Verstoß einer
/// jetzt offenen Position. Vorher: „1 von 2 offenen Positionen mit Verstoß“.
@Test func r6G3ExportVorDemEinstiegNenntDiePositionNicht() throws {
    let a = try anfrage(erstellt: "2026-10-15T12:00:00")
    let offen: [String] = a.offenZumStand.map(\.id)
    #expect(offen == ["A"])
    #expect(a.offeneVerstoesse().isEmpty)
    #expect(a.jetztOffenSatz() == nil)
    #expect(!Ausgabe.auswertung(a).contains("Jetzt offen (Stand des Exports"))
    // Auch die Prüfung meldet den Einstieg von B erst, wenn seine Zeit da ist (Tim 28.12.2026, Doc 02 Nr. 115).
    // Bis zum Paket „Bewertung und Zählung“ meldete sie ihn schon, und nur der Satz ließ ihn weg.
    #expect(!a.kontoverstoesse.contains { $0.trade == "B" })
}

/// Export um 15:00: Beide sind offen, B trägt den Verstoß.
@Test func r6G3ExportNachDemEinstiegNenntDenVerstoss() throws {
    let a = try anfrage(erstellt: "2026-10-15T15:00:00")
    let offen: [String] = a.offenZumStand.map(\.id)
    #expect(offen == ["A", "B"])
    let satz = try #require(a.jetztOffenSatz())
    #expect(satz.contains("1 von 2 offenen Positionen mit Verstoß"), "\(satz)")
    #expect(Ausgabe.auswertung(a).contains("Jetzt offen (Stand des Exports"))
    #expect(a.kontoverstoesse.contains { $0.trade == "B" && $0.art == .offenePositionen })
}
