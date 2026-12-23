import Foundation
import GRDB
import Testing
import TradingCore
@testable import TradingStore

/// Befunde der ChatGPT-Nachprüfung vom 23.12.2026 am Speicher (N1, N12, N13, N21), als Tests. Erfundene Daten.
private let seit = ISO8601DateFormatter().date(from: "2026-09-01T08:00:00Z")!
private let jetzt = ISO8601DateFormatter().date(from: "2026-10-02T08:00:00Z")!
private let utc = TimeZone(secondsFromGMT: 0)!
private let zeit = ISO8601DateFormatter().date(from: "2026-10-05T15:30:00Z")!

private func konto(_ journal: Journal, _ nummer: String = "100001") throws -> Konto {
    try journal.schreibe {
        try Journal.konto($0, broker: "Beispiel Broker", nummer: nummer, name: "Test", waehrung: "EUR")
    }
}

/// Zweite Karte wie vor 0.34.0 angelegt: an der Namensprüfung vorbei.
private func altkarte(_ journal: Journal, _ setup: Setup) throws {
    try journal.schreibe { db in
        var zeile = SetupZeile(setup)
        try zeile.insert(db)
    }
}

// MARK: N1 Ein fremder Ordner mit dem Namen einer Kopie bleibt liegen

@Test func n1FremderOrdnerMitKopienamenBleibt() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("VorMigration-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let pfad = dir.appendingPathComponent("journal.sqlite").path
    let alt = try DatabaseQueue(path: pfad)
    try Schema.migrator.migrate(alt, upTo: "v8 Tagesnotiz, verpasste Trades, Bilder")
    try alt.close()
    for name in ["journal.vor-v8-2026-02-01-100000.sqlite", "journal.vor-v8-2026-03-01-100000.sqlite"] {
        try Data("alt".utf8).write(to: dir.appendingPathComponent(name))
    }
    let fremd = dir.appendingPathComponent("journal.vor-v8-2026-01-01-100000.sqlite")
    try FileManager.default.createDirectory(at: fremd, withIntermediateDirectories: true)
    try Data("Notiz".utf8).write(to: fremd.appendingPathComponent("Notiz.txt"))

    _ = try Journal(pfad: pfad, jetzt: zeit, zeitzone: utc)
    #expect(FileManager.default.fileExists(atPath: fremd.appendingPathComponent("Notiz.txt").path))
    // Ein Ordner ist keine Kopie: Die Liste nennt ihn nicht, und er verdrängt keine echte Kopie aus den letzten drei.
    let kopien = Journal.kopienVorMigration(pfad: pfad).map(\.lastPathComponent)
    #expect(!kopien.contains(fremd.lastPathComponent))
    #expect(kopien.count == Journal.kopienVorMigrationBehalten)
}

// MARK: N12 Zwei Altkarten gleicher Schreibweise: überall gilt dieselbe

@Test func n12StandardRisikoNimmtDieKarteDerRegelpruefung() throws {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try altkarte(journal, Setup(name: "day", statusSeit: seit))
    for karte in try journal.playbook() {
        try journal.setzeStandardRisiko(karte.name == "Day" ? 50 : 100, setupId: try #require(karte.id))
    }
    try journal.setzeCheckliste(Checkliste(setup: "day"), konto: k, ticket: "1", jetzt: jetzt)
    // Die Regelprüfung nimmt die erste Karte des Playbooks (nach Namen: „Day“).
    #expect(try journal.playbook().map(\.name) == ["Day", "day"])
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1")?.betrag == 50)
}

@Test func n12ErsteKarteOhneStandardRisikoLaesstDasKontoGelten() throws {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    try journal.setzeStandardRisiko(20, konto: k)
    try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try altkarte(journal, Setup(name: "day", statusSeit: seit))
    let zweite = try #require(try journal.playbook().first { $0.name == "day" }?.id)
    try journal.setzeStandardRisiko(100, setupId: zweite)
    try journal.setzeCheckliste(Checkliste(setup: "day"), konto: k, ticket: "1", jetzt: jetzt)
    // Es gilt die erste Karte „Day“; sie hat kein Standard-Risiko, also das des Kontos.
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1") == WirksamesRisiko(betrag: 20, herkunft: .konto))
    // Die Bearbeitung der zweiten Karte liest ihr eigenes Standard-Risiko weiter über den Namen.
    #expect(try journal.risikoquellen(konto: k).setups == ["day": 100])
}

// MARK: N13 Umbenennen nimmt auch anders geschriebene Journaleinträge mit

@Test func n13UmbenennenNimmtAndersGeschriebeneEintraegeMit() throws {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    var karte = try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try journal.setzeStandardRisiko(50, setupId: try #require(karte.id))
    try journal.setzeCheckliste(Checkliste(setup: "day"), konto: k, ticket: "1", jetzt: jetzt)
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1")?.betrag == 50)
    karte.name = "Daytrade"
    try journal.speichereSetup(karte)
    #expect(try journal.checklisten(konto: k)["1"]?.setup == "Daytrade")
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1")?.betrag == 50)
}

/// Altbestand: Karten „Day“ und „day“, drei Trades mit „Day“, „day“ und „DAY“ im Journal.
private func zweiAltkarten() throws -> (Journal, Konto) {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try altkarte(journal, Setup(name: "day", statusSeit: seit))
    for (ticket, name) in [("1", "Day"), ("2", "day"), ("3", "DAY")] {
        try journal.setzeCheckliste(Checkliste(setup: name), konto: k, ticket: ticket, jetzt: jetzt)
    }
    return (journal, k)
}

@Test func n13ErsteAltkarteUmbenanntNimmtIhreEintraegeMit() throws {
    let (journal, k) = try zweiAltkarten()
    var erste = try #require(try journal.playbook().first { $0.name == "Day" })
    erste.name = "Daytrade"
    try journal.speichereSetup(erste)
    // „DAY“ gehörte zur ersten Karte (sie gilt bei gleicher Schreibweise); „day“ heißt genau wie die zweite.
    #expect(try journal.checklisten(konto: k).mapValues(\.setup) == ["1": "Daytrade", "2": "day", "3": "Daytrade"])
}

@Test func n13ZweiteAltkarteUmbenanntNimmtNurGenauGleicheMit() throws {
    let (journal, k) = try zweiAltkarten()
    var zweite = try #require(try journal.playbook().first { $0.name == "day" })
    zweite.name = "Scalp"
    try journal.speichereSetup(zweite)
    #expect(try journal.checklisten(konto: k).mapValues(\.setup) == ["1": "Day", "2": "Scalp", "3": "DAY"])
}

@Test func n13UmbenennenNimmtVerpassteTradesMit() throws {
    let journal = try Journal.imSpeicher()
    var karte = try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    for (id, name) in [("TEST-V1", "Day"), ("TEST-V2", "day "), ("TEST-V3", "Range")] {
        try journal.speichereVerpasstenTrade(VerpassterTrade(id: id, zeit: jetzt, symbol: "BEISPIEL", seite: .buy,
                                                             setup: name, grund: .zoegern))
    }
    karte.name = "Daytrade"
    try journal.speichereSetup(karte)
    let verpasst = try journal.verpassteTrades(von: seit, bis: zeit)
    #expect(Dictionary(uniqueKeysWithValues: verpasst.map { ($0.id, $0.setup) })
        == ["TEST-V1": "Daytrade", "TEST-V2": "Daytrade", "TEST-V3": "Range"])
}

// MARK: N21 Eine von zwei Altkarten gleicher Schreibweise lässt sich ändern

@Test func n21AltkarteLaesstSichAendern() throws {
    let journal = try Journal.imSpeicher()
    let erste = try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try altkarte(journal, Setup(name: "day", statusSeit: seit))
    var geaendert = erste
    geaendert.notiz = "nur vormittags"
    #expect(try journal.speichereSetup(geaendert).notiz == "nur vormittags")
    // Nur die Schreibweise geändert: bleibt bei ihrem Schlüssel, also erlaubt; genau wie die andere heißen nicht.
    geaendert.name = "DAY"
    #expect(try journal.speichereSetup(geaendert).name == "DAY")
    geaendert.name = "day"
    #expect(throws: SpeicherFehler.ungueltigerWert("Setup „day“ gibt es schon")) { try journal.speichereSetup(geaendert) }
    // Eine neue Karte in dritter Schreibweise und das Umbenennen einer fremden Karte auf den Schlüssel bleiben abgelehnt.
    #expect(throws: SpeicherFehler.self) { try journal.speichereSetup(Setup(name: "dAY", statusSeit: seit)) }
    var fremd = try journal.speichereSetup(Setup(name: "Range", statusSeit: seit))
    fremd.name = "Day"
    #expect(throws: SpeicherFehler.self) { try journal.speichereSetup(fremd) }
}
