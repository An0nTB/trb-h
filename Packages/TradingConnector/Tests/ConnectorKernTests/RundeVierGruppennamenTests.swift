import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befund E16 an der Erweiterung: Die Trades ohne Setup waren
/// hier schon eine eigene Gruppe. Ein Setup, das selbst „ohne Angabe“ heißt, trug aber denselben Namen wie sie: zwei
/// Zeilen mit einem Namen. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, tag: String, schluss: Decimal) -> Trade {
    Trade(id: id, symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit("\(tag)T09:00:00"),
          closeTime: zeit("\(tag)T10:00:00"), openPrice: 100, closePrice: schluss, profit: schluss - 100)
}

/// Drei Trades im März 2026: A +10, B −5, C +1. Das Journal und die Karten gibt der Test.
private func anfrage(_ journal: [String: Journalangaben], karten: [String] = []) throws -> Anfrage {
    let trades = [trade("TEST-A", tag: "2026-03-02", schluss: 110), trade("TEST-B", tag: "2026-03-03", schluss: 95),
                  trade("TEST-C", tag: "2026-03-04", schluss: 101)]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, journal: journal)
    let export = JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt,
                               playbook: karten.map { JournalExport.Playbookkarte(name: $0) })
    return try Anfrage.lies(["monat": "2026-03"], export: export)
}

@Test func r4E16SetupOhneAngabeHeisstAndersAlsDieTradesOhneSetup() throws {
    // A mit dem Setup „ohne Angabe“, B ohne Setup, C mit „Day“: drei Gruppen mit drei Namen und je einem Trade.
    let a = try anfrage(["TEST-A": Journalangaben(setup: "ohne Angabe"), "TEST-C": Journalangaben(setup: "Day")])
    let gruppen = a.gruppen(a.auswertung().trades, nach: .setup)
    #expect(gruppen.map(\.name) == ["Day", "„ohne Angabe“", "ohne Angabe"])
    #expect(gruppen.map(\.kennzahlen.netto) == [1, 10, -5])
    #expect(gruppen.map(\.kennzahlen.anzahl) == [1, 1, 1])
    // So steht es auch in der Antwort: das Setup in Anführungszeichen, die Trades ohne Setup wie bisher.
    let text = Ausgabe.aufschluesselung(a, nach: .journal(.setup))
    #expect(text.contains("| „ohne Angabe“ | 1 | 10,00 |"))
    #expect(text.contains("| ohne Angabe | 1 | -5,00 |"))
}

@Test func r4E16GrossGeschriebenUndSchonInAnfuehrungszeichenBleibtEindeutig() throws {
    // Die Karte „Ohne Angabe“ gibt A den Namen; neben der Gruppe „ohne Angabe“ läse sie sich wie dieselbe Zeile.
    let karte = try anfrage(["TEST-A": Journalangaben(setup: "ohne angabe")], karten: ["Ohne Angabe"])
    #expect(karte.gruppen(karte.auswertung().trades, nach: .setup).map(\.name) == ["„Ohne Angabe“", "ohne Angabe"])
    // Ein Setup heißt „ohne Angabe“, eines trägt die Anführungszeichen schon im Namen, B hat keines: drei Namen.
    let beide = try anfrage(["TEST-A": Journalangaben(setup: "ohne Angabe"),
                             "TEST-C": Journalangaben(setup: "„ohne Angabe“")])
    let namen = beide.gruppen(beide.auswertung().trades, nach: .setup).map(\.name)
    #expect(namen == ["„ohne Angabe“", "„„ohne Angabe““", "ohne Angabe"])
    #expect(Set(namen).count == 3)
    // Auch drei Setups, die sich nur in den Anführungszeichen unterscheiden, behalten drei Namen.
    let drei = try anfrage(["TEST-A": Journalangaben(setup: "ohne Angabe"),
                            "TEST-B": Journalangaben(setup: "„ohne Angabe“"),
                            "TEST-C": Journalangaben(setup: "„„ohne Angabe““")])
    #expect(drei.gruppen(drei.auswertung().trades, nach: .setup).map(\.name)
        == ["„ohne Angabe“", "„„ohne Angabe““", "„„„ohne Angabe“““"])
}

@Test func r4E16AndereNamenUndAndereMerkmaleBleibenWieSieSind() throws {
    // Kontrolle: Ein Name, der „ohne Angabe“ nur enthält, bekommt keine Anführungszeichen; Regeltreue und Zustand
    // heißen wie bisher.
    let a = try anfrage(["TEST-A": Journalangaben(setup: "Day ohne Angabe", regeltreue: true, zustand: 4),
                         "TEST-C": Journalangaben(setup: "„Day“", regeltreue: false)])
    let trades = a.auswertung().trades
    #expect(a.gruppen(trades, nach: .setup).map(\.name) == ["Day ohne Angabe", "„Day“", "ohne Angabe"])
    #expect(a.gruppen(trades, nach: .regeltreue).map(\.name) == ["Regel gebrochen", "nach Regeln", "ohne Angabe"])
    #expect(a.gruppen(trades, nach: .zustand).map(\.name) == ["4 von 5", "ohne Angabe"])
}
