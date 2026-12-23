import Foundation
import GRDB
import Testing
import TradingCore
@testable import TradingStore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313) am Speicher, Befunde AÜ1 und AÜ3: Die Vorschau des
/// Standard-Risikos und der Import einer Journal-Sicherung nehmen die Karte, die gilt. Erfundene Daten.
private let seit = ISO8601DateFormatter().date(from: "2026-02-01T08:00:00Z")!
private let jetzt = ISO8601DateFormatter().date(from: "2026-03-05T08:00:00Z")!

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

private func sicherung(setup: String, liste: [String] = []) -> Data {
    let namen = liste.map { "\"\($0)\"" }.joined(separator: ",")
    return Data("""
        {"trades":[{"id":"1","datum":"2026-03-03","uhrzeit":"11:00","asset":"Z","richtung":"Long","groesse":1,\
        "entry":100,"exit":110,"setup":"\(setup)"}],"setups":[\(namen)]}
        """.utf8)
}

// MARK: AÜ1 Die Vorschau eines neuen Hand-Trades nimmt die Karte, die nach dem Speichern gilt

@Test func aue1VorschauNimmtDasRisikoDerErstenAltkarte() throws {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    try journal.setzeStandardRisiko(20, konto: k)
    try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try altkarte(journal, Setup(name: "day", statusSeit: seit))
    for karte in try journal.playbook() {
        try journal.setzeStandardRisiko(karte.name == "Day" ? 50 : 100, setupId: try #require(karte.id))
    }
    // Im Formular ist die zweite Karte „day“ gewählt. Es gilt die erste, „Day“ mit Plan 50: 100 / 50 = 2 R.
    let vorschau = try journal.standardRisiko(setup: "day", konto: k)
    #expect(vorschau == WirksamesRisiko(betrag: 50, herkunft: .setup))
    // Dieselbe Angabe wie nach dem Speichern des Trades.
    try journal.setzeCheckliste(Checkliste(setup: "day"), konto: k, ticket: "1", jetzt: jetzt)
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1") == vorschau)

    // Neues Konto: nur die Vorgabe des Setups. Ohne Setup oder ohne Karte gilt das Konto, ohne Konto nichts.
    #expect(try journal.standardRisiko(setup: "DAY ", konto: nil) == WirksamesRisiko(betrag: 50, herkunft: .setup))
    #expect(try journal.standardRisiko(setup: "", konto: nil) == nil)
    #expect(try journal.standardRisiko(setup: "Swing", konto: nil) == nil)
    #expect(try journal.standardRisiko(setup: "", konto: k) == WirksamesRisiko(betrag: 20, herkunft: .konto))
    #expect(try journal.standardRisiko(setup: "Swing", konto: k) == WirksamesRisiko(betrag: 20, herkunft: .konto))
}

@Test func aue1VorschauOhneRisikoDerErstenKarteNimmtDasKonto() throws {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    try journal.setzeStandardRisiko(20, konto: k)
    try journal.speichereSetup(Setup(name: "Day", statusSeit: seit))
    try altkarte(journal, Setup(name: "day", statusSeit: seit))
    let zweite = try #require(try journal.playbook().first { $0.name == "day" }?.id)
    try journal.setzeStandardRisiko(100, setupId: zweite)
    // Die erste Karte „Day“ hat kein Standard-Risiko: Es gilt das des Kontos, nicht das der zweiten Karte.
    #expect(try journal.standardRisiko(setup: "day", konto: k) == WirksamesRisiko(betrag: 20, herkunft: .konto))
    #expect(try journal.standardRisiko(setup: "day", konto: nil) == nil)
    try journal.setzeCheckliste(Checkliste(setup: "day"), konto: k, ticket: "1", jetzt: jetzt)
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1")
        == journal.standardRisiko(setup: "day", konto: k))
}

// MARK: AÜ3 Der Import einer Journal-Sicherung legt neben einer vorhandenen Karte keine zweite an

@Test func aue3SicherungMitAndererSchreibweiseLegtKeineKarteAn() throws {
    let journal = try Journal.imSpeicher()
    let k = try konto(journal)
    try journal.setzeStandardRisiko(20, konto: k)
    let karte = try journal.speichereSetup(Setup(name: "day", statusSeit: seit))
    try journal.setzeStandardRisiko(50, setupId: try #require(karte.id))
    try journal.setzeCheckliste(Checkliste(setup: "day"), konto: k, ticket: "1", jetzt: jetzt)
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1")?.betrag == 50)

    // Sicherung aus dem Browser mit dem Setup „Day“, in ein anderes Konto.
    let ergebnis = try journal.importiereJournalSicherung(datei: sicherung(setup: "Day"),
                                                          dateiname: "journal-sicherung-2026-03-04.json",
                                                          kontonummer: "TEST-0002", jetzt: jetzt)
    #expect(ergebnis.status == .gespeichert)
    #expect(ergebnis.geschlosseneNeu == 1 && ergebnis.journaleintraegeNeu == 1)
    #expect(ergebnis.setupsNeu == 0)
    #expect(try journal.playbook().map(\.name) == ["day"])
    // Der alte Trade behält das Standard-Risiko seiner Karte: 10 × (110 − 100) / 50 = 2 R. Mit einer zweiten Karte
    // „Day“ ohne Standard-Risiko vor „day“ hätte der Kontoplan gegolten: 100 / 20 = 5 R.
    #expect(try journal.risikoquellen(konto: k).wirksam(ticket: "1") == WirksamesRisiko(betrag: 50, herkunft: .setup))
    // Der Trade aus der Sicherung hängt mit „Day“ an derselben Karte.
    let neu = try #require(try journal.konten().first { $0.kontonummer == "TEST-0002" })
    #expect(try journal.journaleintraege(konto: neu)["js-1"]?.setup == "Day")
    #expect(try journal.risikoquellen(konto: neu).wirksam(ticket: "js-1")
        == WirksamesRisiko(betrag: 50, herkunft: .setup))
}

@Test func aue3ZweiSchreibweisenInEinerSicherungSindEineKarte() throws {
    let journal = try Journal.imSpeicher()
    try journal.speichereSetup(Setup(name: "Ausbruch", statusSeit: seit))
    // Liste „Pullback“, „pullback“, „ausbruch “; am Trade „PULLBACK“. Neu ist nur „Pullback“, einmal.
    let ergebnis = try journal.importiereJournalSicherung(
        datei: sicherung(setup: "PULLBACK", liste: ["Pullback", "pullback", "ausbruch "]),
        dateiname: "journal-sicherung-2026-03-04.json", kontonummer: "TEST-0002", jetzt: jetzt)
    #expect(ergebnis.setupsNeu == 1)
    #expect(try journal.playbook().map(\.name) == ["Ausbruch", "Pullback"])
}
