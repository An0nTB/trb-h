import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D1 und D2 an der Erweiterung: Der Regelabschnitt
/// zählt offene Positionen wie der Kern, nicht offene Käufe. Nur erfundene Daten.

private let utc = TimeZone(secondsFromGMT: 0)!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "TEST0000-" + name, name: name, seite: .buy,
                menge: menge, preis: preis, betrag: -menge * preis, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "TEST0000-" + name, name: name, seite: .sell,
                menge: menge, preis: preis, betrag: menge * preis, waehrung: "EUR")
}

/// Export eines Kontos mit den Trades und offenen Käufen aus `buchungen`. Ohne `regeln` gilt: höchstens eine
/// offene Position. `geplant` ist das geplante Risiko jedes offenen Kaufs.
private func anfrage(_ buchungen: [Ausfuehrung], regeln: Handelsregeln = Handelsregeln(maxOffenePositionen: 1),
                     geplant: Decimal? = nil) throws -> Anfrage {
    let bildung = Positionsbildung.bilde(buchungen)
    var konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: regeln)
    konto.offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                      geplant: { _ in geplant })
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit("2026-10-20T14:00:00"))
    return try Anfrage.lies(["monat": "2026-10"], export: try JournalExport.lese(try datei.json()))
}

// MARK: D2 Offene Käufe eines Werts sind eine Position

@Test func d2RegelabschnittZaehltOffenePositionenImNenner() throws {
    // X: Rest nach Teilverkauf und ein offener Nachkauf, danach Y. Drei offene Käufe, zwei Positionen.
    let a = try anfrage([kauf("TEST-K1", "2026-10-15T09:00:00", menge: 10, preis: 100),
                         kauf("TEST-K2", "2026-10-15T10:00:00", menge: 10, preis: 110),
                         verkauf("TEST-S", "2026-10-15T11:00:00", menge: 5, preis: 120),
                         kauf("TEST-KY", "2026-10-15T12:00:00", menge: 1, preis: 50, name: "Y")])
    #expect(a.offen.count == 3)
    #expect(a.offeneVerstoesse().map { "\($0.trade) \($0.art.rawValue)" } == ["TEST-KY offenePositionen"])
    let text = a.regelabschnitt(a.auswertung().trades).joined(separator: "\n")
    #expect(text.contains("1 von 2 offenen Positionen mit Verstoß (Offene Positionen)"))
}

/// Y zuerst, dann X mit Kauf und Nachkauf. Z ist vorher geschlossen und nur dabei, damit das Konto einen Trade im
/// Monat hat.
private func yDannXMitNachkauf() -> [Ausfuehrung] {
    [kauf("TEST-KZ", "2026-10-14T09:00:00", menge: 1, preis: 10, name: "Z"),
     verkauf("TEST-SZ", "2026-10-14T10:00:00", menge: 1, preis: 11, name: "Z"),
     kauf("TEST-KY", "2026-10-15T08:00:00", menge: 1, preis: 50, name: "Y"),
     kauf("TEST-K1", "2026-10-15T09:00:00", menge: 10, preis: 100),
     kauf("TEST-K2", "2026-10-16T10:00:00", menge: 10, preis: 110)]
}

@Test func d2RegelabschnittZaehltOffenePositionenImZaehler() throws {
    // Höchstens 100 offenes Risiko, je Position 80 geplant: Beide Käufe von X reißen die Grenze (80 für Y und 40
    // für die halbe Position, dann 80 und 80). Zwei Einträge mit Verstoß, eine Position.
    let a = try anfrage(yDannXMitNachkauf(), regeln: Handelsregeln(maxOffenesRisiko: 100), geplant: 80)
    #expect(Set(a.offeneVerstoesse().map { "\($0.trade) \($0.art.rawValue)" })
        == ["TEST-K1 offenesRisiko", "TEST-K2 offenesRisiko"])
    let text = a.regelabschnitt(a.auswertung().trades).joined(separator: "\n")
    #expect(text.contains("1 von 2 offenen Positionen mit Verstoß (Offenes Risiko)"))
}

// MARK: D1 Ein Nachkauf wird gegen die Zahl offener Positionen geprüft

@Test func d1OffenerNachkaufUeberDerPositionsgrenzeStehtImRegelabschnitt() throws {
    // Höchstens eine offene Position: X geht neben Y auf (Verstoß), der Nachkauf in X ist ein weiterer Einstieg
    // über der Grenze. Beide Käufe von X tragen den Verstoß, gezählt wird eine Position.
    let a = try anfrage(yDannXMitNachkauf())
    #expect(Set(a.offeneVerstoesse().map { "\($0.trade) \($0.art.rawValue)" })
        == ["TEST-K1 offenePositionen", "TEST-K2 offenePositionen"])
    let text = a.regelabschnitt(a.auswertung().trades).joined(separator: "\n")
    #expect(text.contains("1 von 2 offenen Positionen mit Verstoß (Offene Positionen)"))
}
