import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (Stand 9ca0096), Befunde H6 und H10 in den Texten der Erweiterung: Der
/// Regelabschnitt zählt als geprüft nur Trades, von denen zum Stand des Exports ein Einstieg da ist, und der Satz
/// „Jetzt offen“ kennt auch einen Trade, dessen Schluss erst danach liegt. Jeder Test `r7H<Nr>…` war am Stand
/// 9ca0096 rot; Kontrollen (Name endet auf „Kontrolle“) prüfen den Fall daneben. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, symbol: String = "SAP",
                   waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, profit: nach - von, waehrung: waehrung)
}

private func zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

/// Die Datei, wie die Erweiterung sie liest: einmal durch JSON und mit der Tageslage des Nutzers.
private func gelesen(_ datei: JournalExport) throws -> JournalExport {
    let daten = try datei.json()
    return try JournalExport.lese(daten).mitTageslage()
}

// MARK: H10 Zahl der geprüften Trades vor dem zweiten Einstieg

/// 15.10.2026: A 09:00 bis 09:30, B 14:00 bis 14:30, je +1. Regel: höchstens `grenze` Trades je Tag.
private func h10Anfrage(exportUm: String, grenze: Int) throws -> Anfrage {
    let trades = [trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T09:30:00", von: 100, nach: 101),
                  trade("TEST-B", "2026-10-15T14:00:00", "2026-10-15T14:30:00", von: 100, nach: 101)]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: Handelsregeln(maxTradesJeTag: grenze))
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit(exportUm))
    let export = try gelesen(datei)
    return try Anfrage.lies(["monat": "2026-10"], export: export)
}

/// Export um 12:00, Grenze 1: Der Einstieg von B um 14:00 ist noch nicht gekommen (V20). Der Kern prüft nur A und
/// meldet nichts. Der Regelsatz nennt deshalb einen geprüften Trade und sagt, dass einer noch aussteht.
/// Am Stand 9ca0096: „Kein Verstoß im Zeitraum (2 Trades geprüft).“
@Test func r7H10RegelsatzZaehltNurGekommeneEinstiege() throws {
    let anfrage = try h10Anfrage(exportUm: "2026-10-15T12:00:00", grenze: 1)
    // Voraussetzung des Falls: beide Trades stehen in den Kennzahlen, die Prüfung meldet um 12:00 keinen Verstoß.
    let gezeigt: [String] = anfrage.auswertung().trades.map { $0.id }.sorted()
    #expect(gezeigt == ["TEST-A", "TEST-B"])
    let verletzt: [String] = anfrage.kontoverstoesse.map { $0.trade }
    #expect(verletzt.isEmpty, "Verstöße an \(verletzt)")
    let text = Ausgabe.auswertung(anfrage)
    #expect(!text.contains("(2 Trades geprüft)"), "\(zeilen(text, mit: "Trades geprüft"))")
    #expect(text.contains("Kein Verstoß im Zeitraum (1 Trades geprüft)."), "\(zeilen(text, mit: "Trades geprüft"))")
    #expect(text.contains("Noch nicht geprüft: 1 Trades mit Einstieg nach dem Stand des Exports"),
            "\(zeilen(text, mit: "geprüft"))")
}

/// Kontrolle: Export um 20:00, beide Einstiege sind gekommen. Mit Grenze 2 sind zwei Trades geprüft und ohne
/// Verstoß; mit Grenze 1 trägt B den Verstoß „Trades am Tag“, 1 von 2.
@Test func r7H10BeideEinstiegeGekommenKontrolle() throws {
    let ohne = try h10Anfrage(exportUm: "2026-10-15T20:00:00", grenze: 2)
    let textOhne = Ausgabe.auswertung(ohne)
    #expect(textOhne.contains("Kein Verstoß im Zeitraum (2 Trades geprüft)."), "\(zeilen(textOhne, mit: "geprüft"))")
    #expect(!textOhne.contains("Noch nicht geprüft"))
    let mit = try h10Anfrage(exportUm: "2026-10-15T20:00:00", grenze: 1)
    let verletzt: [String] = mit.kontoverstoesse.map { $0.trade }
    #expect(verletzt == ["TEST-B"])
    let textMit = Ausgabe.auswertung(mit)
    #expect(textMit.contains("Trades mit mindestens einem Verstoß: 1 von 2"), "\(zeilen(textMit, mit: "Verstoß"))")
}

/// 15.10.2026, Grenze 1 Trade je Tag: A 09:00 bis 09:30, B 10:00 bis 10:30, C 14:00 bis 14:30, Export um 12:00. B
/// trägt den Verstoß, C ist noch nicht geprüft und zählt deshalb auch nicht unter „Ohne Verstoß“.
@Test func r7H10MitVerstossZaehltDerSpaetereTradeNichtAlsOhneVerstoss() throws {
    let trades = [trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T09:30:00", von: 100, nach: 101),
                  trade("TEST-B", "2026-10-15T10:00:00", "2026-10-15T10:30:00", von: 100, nach: 101),
                  trade("TEST-C", "2026-10-15T14:00:00", "2026-10-15T14:30:00", von: 100, nach: 150)]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: Handelsregeln(maxTradesJeTag: 1))
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit("2026-10-15T12:00:00"))
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: try gelesen(datei))
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 2"), "\(zeilen(text, mit: "Verstoß"))")
    #expect(text.contains("Ohne Verstoß: 1 Trades, netto 1,00"), "\(zeilen(text, mit: "Ohne Verstoß"))")
    #expect(text.contains("Noch nicht geprüft: 1 Trades mit Einstieg nach dem Stand des Exports"))
}

// MARK: H6 Satz „Jetzt offen“ mit einem Trade, dessen Schluss noch nicht da ist

/// 15.10.2026, höchstens eine offene Position: A um 08:00 gekauft und offen (Eintrag der Datei), B von 09:00 bis
/// 14:30 als geschlossener Trade.
private func h6Anfrage(exportUm: String) throws -> Anfrage {
    let b = trade("TEST-B", "2026-10-15T09:00:00", "2026-10-15T14:30:00", von: 100, nach: 101)
    let a = OffenerTrade(id: "TEST-A", openTime: zeit("2026-10-15T08:00:00"))
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [b],
                                         regeln: Handelsregeln(maxOffenePositionen: 1), offen: [a])
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit(exportUm))
    return try Anfrage.lies(["monat": "2026-10"], export: try gelesen(datei))
}

/// Export um 12:00: B ist gekauft und noch nicht verkauft, also offen neben A. Der Einstieg von B hat die Grenze
/// gerissen; der Satz nennt zwei offene Positionen, eine mit Verstoß. Am Stand 9ca0096 fehlte der Satz: Die Liste
/// der offenen Einträge kennt B nicht.
@Test func r7H6JetztOffenKenntDenTradeMitSpaeteremSchluss() throws {
    let anfrage = try h6Anfrage(exportUm: "2026-10-15T12:00:00")
    #expect(anfrage.offenJetzt.positionen == 2)
    let anOffenen: [String] = anfrage.offeneVerstoesse().map { $0.trade }
    #expect(anOffenen == ["TEST-B"])
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("1 von 2 offenen Positionen mit Verstoß (Offene Positionen)"),
            "\(zeilen(text, mit: "Jetzt offen"))")
}

/// Kontrolle: Export um 15:00, B ist verkauft. Offen ist nur A, an ihm steht kein Verstoß, der Satz entfällt. Der
/// Verstoß an B bleibt in der Tabelle des Zeitraums.
@Test func r7H6NachDemSchlussKontrolle() throws {
    let anfrage = try h6Anfrage(exportUm: "2026-10-15T15:00:00")
    #expect(anfrage.offenJetzt.positionen == 1)
    #expect(anfrage.offeneVerstoesse().isEmpty)
    let text = Ausgabe.auswertung(anfrage)
    #expect(!text.contains("Jetzt offen"))
    #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 1"), "\(zeilen(text, mit: "Verstoß"))")
}
