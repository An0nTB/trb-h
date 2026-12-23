import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D15, D16 und AÜ2 an der Erweiterung: Regeltreue im
/// Score, Regeln nur an geltenden Karten, ein Name je Setup in den Gruppen. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

/// 30 Trades am `tag`, alle zwei Minuten einer, je eine Minute offen, 1 × 100 → `schluss`.
private func dreissig(_ tag: String, symbol: String, schluss: Decimal) -> [Trade] {
    (0..<30).map { i in
        let auf = zeit("\(tag)T09:00:00").addingTimeInterval(Double(i) * 120)
        return Trade(id: "TEST-\(i)", symbol: symbol, side: .buy, lots: 1, openTime: auf,
                     closeTime: auf.addingTimeInterval(60), openPrice: 100, closePrice: schluss, profit: schluss - 100)
    }
}

private func datei(_ trades: [Trade], journal: [String: Journalangaben] = [:],
                   playbook: [JournalExport.Playbookkarte] = []) -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, journal: journal)
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, playbook: playbook)
}

// MARK: D15 Die Journalbewertung an einem Trade ohne Kurs schaltet die Regeltreue ein

@Test func d15ScoreMitBewertungNurAmTradeOhneKurs() throws {
    // 30 Gewinner in Kontowährung, dazu ein Trade in USD ohne Kurs. Nur er trägt „nicht regeltreu“. Keine Regeln.
    let ohneKurs = Trade(id: "TEST-USD", symbol: "BTC/USD", side: .buy, lots: 1, openTime: zeit("2026-05-05T11:00:00"),
                         closeTime: zeit("2026-05-05T12:00:00"), openPrice: 100, closePrice: 101, profit: 1,
                         waehrung: "USD")
    let export = datei(dreissig("2026-05-05", symbol: "ETH/EUR", schluss: 101) + [ohneKurs],
                       journal: ["TEST-USD": Journalangaben(regeltreue: false)])
    let anfrage = try Anfrage.lies(["monat": "2026-05"], export: export)
    // Die Quote zählt 31 Trades und einen Verstoß.
    #expect(anfrage.bericht().disziplin.quote == Decimal(30) / Decimal(31))
    let text = Ausgabe.tiefenanalyse(anfrage)
    // Fünf Teile mit 100 Punkten, Regeltreue 93,5 Punkte mit Gewicht 15: 99,03. Vorher fehlte die Regeltreue: 100.
    #expect(text.contains("Gesamt 99 aus 30 Trades."))
    #expect(text.contains("| Regeltreue |"))
    #expect(!text.contains("Ohne Regeltreue"))

    // Ohne die Bewertung bleibt es bei fünf Teilen.
    let ohne = try Anfrage.lies(["monat": "2026-05"],
                                export: datei(dreissig("2026-05-05", symbol: "ETH/EUR", schluss: 101) + [ohneKurs]))
    let ohneText = Ausgabe.tiefenanalyse(ohne)
    #expect(ohneText.contains("Gesamt 100 aus 30 Trades."))
    #expect(ohneText.contains("Ohne Regeltreue: keine Handelsregeln und keine Journalangabe dazu."))
}

// MARK: D16 Die Grenze einer zweiten Altkarte gleicher Schreibweise ist keine Regel

@Test func d16ZweiteAltkarteSchaltetWederRegeltreueNochRegelnEin() throws {
    // 30 Verlierer mit dem Setup „Day“. Karten „Day“ ohne Grenze und „day“ mit Haltedauer: Es gilt die erste.
    let trades = dreissig("2026-03-02", symbol: "BEISPIEL", schluss: 99)
    let journal = Dictionary(uniqueKeysWithValues: trades.map { ($0.id, Journalangaben(setup: "Day")) })
    let zweite = JournalExport.Playbookkarte(name: "day", haltedauer: Setup.Haltedauer.gleicherTag.rawValue)
    let export = datei(trades, journal: journal, playbook: [JournalExport.Playbookkarte(name: "Day"), zweite])
    let anfrage = try Anfrage.lies(["monat": "2026-03"], export: export)
    #expect(anfrage.playbookRegeln.map(\.name) == ["Day"])
    let score = Ausgabe.tiefenanalyse(anfrage)
    // Ohne wirksame Regel keine Regeltreue: 0 von 85 statt 15 von 100.
    #expect(score.contains("Gesamt 0 aus 30 Trades."))
    #expect(score.contains("Ohne Regeltreue: keine Handelsregeln und keine Journalangabe dazu."))
    #expect(!score.contains("| Regeltreue |"))
    // Die Antwort beschreibt die Grenze der zweiten Karte nicht als Regel.
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("- Handelsregeln: keine in der App eingetragen."))
    #expect(!text.contains("## Eigene Handelsregeln"))
    #expect(!text.contains("am selben Tag schließen"))
}

@Test func d16RegelnBeschreibenNurDieGeltendeKarte() throws {
    // „Day“ mit Haltedauer gilt; die Grenze der zweiten Karte „day“ wendet die Prüfung nie an.
    let a = Trade(id: "TEST-A", symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit("2026-05-05T09:00:00"),
                  closeTime: zeit("2026-05-05T10:00:00"), openPrice: 100, closePrice: 101, profit: 1)
    let erste = JournalExport.Playbookkarte(name: "Day", haltedauer: Setup.Haltedauer.gleicherTag.rawValue)
    let export = datei([a], journal: ["TEST-A": Journalangaben(setup: "day")],
                       playbook: [erste, JournalExport.Playbookkarte(name: "day", maxTradesJeTag: 1)])
    let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-05"], export: export))
    #expect(text.contains("Regeln: keine Grenzen je Konto eingetragen; je Setup: Day am selben Tag schließen."))
    #expect(!text.contains("höchstens 1 Trades je Tag"))
}

// MARK: AÜ2 Dieselbe Setup-Bezeichnung ist eine Gruppe, gleich wie sie geschrieben ist

@Test func aue2JournalgruppenTrennenNichtNachSchreibweise() throws {
    // Karte „Ausbruch“. Gewinner +10 mit „Ausbruch“, Verlierer −5 mit „ausbruch“: eine Gruppe mit 2 Trades, +5, 50 %.
    let a = Trade(id: "TEST-A", symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit("2026-03-02T09:00:00"),
                  closeTime: zeit("2026-03-02T10:00:00"), openPrice: 100, closePrice: 110, profit: 10)
    let b = Trade(id: "TEST-B", symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit("2026-03-03T09:00:00"),
                  closeTime: zeit("2026-03-03T10:00:00"), openPrice: 100, closePrice: 95, profit: -5)
    let c = Trade(id: "TEST-C", symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit("2026-03-04T09:00:00"),
                  closeTime: zeit("2026-03-04T10:00:00"), openPrice: 100, closePrice: 101, profit: 1)
    let journal = ["TEST-A": Journalangaben(setup: "Ausbruch"), "TEST-B": Journalangaben(setup: "ausbruch"),
                   "TEST-C": Journalangaben(setup: "  ")]
    let export = datei([a, b, c], journal: journal, playbook: [JournalExport.Playbookkarte(name: "Ausbruch")])
    let anfrage = try Anfrage.lies(["monat": "2026-03"], export: export)
    let gruppen = anfrage.gruppen(anfrage.auswertung().trades, nach: .setup)
    #expect(gruppen.map(\.name) == ["Ausbruch", Journalgruppe.ohneAngabe])
    #expect(gruppen[0].kennzahlen.anzahl == 2)
    #expect(gruppen[0].kennzahlen.netto == 5)
    #expect(gruppen[0].kennzahlen.trefferquote == Decimal(string: "0.5"))

    // Ohne Karte heißt die Gruppe nach der ersten Schreibweise aller Einträge des Kontos, hier „Ausbruch“.
    let ohneKarte = try Anfrage.lies(["monat": "2026-03"], export: datei([a, b, c], journal: journal))
    #expect(ohneKarte.gruppen(ohneKarte.auswertung().trades, nach: .setup).map(\.name)
        == ["Ausbruch", Journalgruppe.ohneAngabe])
    // Die Karte gibt den Namen, auch wenn niemand ihn so geschrieben hat.
    let andereKarte = try Anfrage.lies(["monat": "2026-03"],
                                       export: datei([a, b, c], journal: journal,
                                                     playbook: [JournalExport.Playbookkarte(name: "AUSBRUCH")]))
    #expect(andereKarte.gruppen(andereKarte.auswertung().trades, nach: .setup).map(\.name)
        == ["AUSBRUCH", Journalgruppe.ohneAngabe])
}

@Test func aue2StaerkenZaehlenEinSetupUeberBeideSchreibweisen() throws {
    // Zwölf Gewinner, je ein anderes Symbol, ein anderer Tag und eine andere Stunde; sechs mit „Ausbruch“, sechs
    // mit „ausbruch“. Gruppen zählen ab zehn Trades: Zusammen ist das Setup eine Stärke, getrennt wäre es keine.
    var trades: [Trade] = []
    var journal: [String: Journalangaben] = [:]
    for i in 0..<12 {
        let auf = zeit("2026-03-02T00:00:00").addingTimeInterval(Double(i) * 86_400 + Double(i) * 3_600)
        trades.append(Trade(id: "TEST-\(i)", symbol: "BEISPIEL-\(i)", side: .buy, lots: 1, openTime: auf,
                            closeTime: auf.addingTimeInterval(60), openPrice: 100, closePrice: 101, profit: 1))
        journal["TEST-\(i)"] = Journalangaben(setup: i < 6 ? "Ausbruch" : "ausbruch")
    }
    let anfrage = try Anfrage.lies(["monat": "2026-03"], export: datei(trades, journal: journal))
    let text = Ausgabe.tiefenanalyse(anfrage)
    #expect(text.contains("| Setup | Ausbruch | stark | 12 |"))
    #expect(!text.contains("| Setup | ausbruch |"))
}
