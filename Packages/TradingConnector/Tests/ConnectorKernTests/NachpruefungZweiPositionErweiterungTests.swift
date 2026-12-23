import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// ChatGPT-Nachprüfung vom 23.12.2026 (main ab29cd3), Befund N10 an der Erweiterung, als Tests.
/// Nur erfundene Daten.

private let newYork = TimeZone(identifier: "America/New_York")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

/// Buchung nur mit Datum, wie Trade Republic sie liefert: 00:00 UTC.
private func buchung(_ id: String, _ tag: String, _ seite: Side, menge: Decimal, preis: Decimal) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(tag + "T00:00:00"), nurDatum: true, kennung: "TEST0000", name: "SAP", seite: seite,
                menge: menge, preis: preis, betrag: seite == .buy ? -menge * preis : menge * preis, waehrung: "EUR")
}

/// Export eines Kontos mit den Trades und offenen Käufen aus `buchungen`, Zeitzone New York.
private func export(_ buchungen: [Ausfuehrung], regeln: Handelsregeln) -> JournalExport {
    let bildung = Positionsbildung.bilde(buchungen)
    var konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: regeln)
    konto.offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                      geplant: { _ in nil })
    return JournalExport(konten: [konto], zeitzone: newYork, erstellt: zeit("2026-10-20T14:00:00"))
}

// MARK: - N10 Westlich von UTC bleiben Teilverkauf und offener Rest eine Position

@Test func n10TeilverkaufUndOffenerRestWestlichVonUTC() throws {
    let roh = export([buchung("TEST-K", "2026-10-15", .buy, menge: 2, preis: 100),
                      buchung("TEST-V", "2026-10-16", .sell, menge: 1, preis: 110)],
                     regeln: Handelsregeln(maxTradesJeTag: 1, maxOffenePositionen: 1))
    // Wie die App sie schrieb und wie die Erweiterung sie nach dem Laden rechnet.
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.bericht().regelverstoesse.map { "\($0.trade) \($0.art)" } == [])
        #expect(anfrage.offeneVerstoesse().map { "\($0.trade) \($0.art)" } == [])
    }
}

@Test func n10NachkaufWestlichVonUTCZaehltAnSeinemTag() throws {
    // Kauf am 15., Nachkauf am 16., am 19. gehen drei von vier Stück: eine Position, je Tag ein Einstieg.
    let buchungen = [buchung("TEST-K1", "2026-10-15", .buy, menge: 2, preis: 100),
                     buchung("TEST-K2", "2026-10-16", .buy, menge: 2, preis: 110),
                     buchung("TEST-V", "2026-10-19", .sell, menge: 3, preis: 120)]
    let roh = export(buchungen, regeln: Handelsregeln(maxTradesJeTag: 1, maxOffenePositionen: 1))
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.bericht().regelverstoesse.map { "\($0.trade) \($0.art)" } == [])
        #expect(anfrage.offeneVerstoesse().map { "\($0.trade) \($0.art)" } == [])
    }
    // Beide Käufe am selben Tag gebucht: ohne Uhrzeit ein Einstieg (Näherung), mit der Tagesgrenze 1 kein Verstoß.
    let amSelbenTag = export([buchung("TEST-K1", "2026-10-15", .buy, menge: 2, preis: 100),
                              buchung("TEST-K2", "2026-10-15", .buy, menge: 2, preis: 110),
                              buchung("TEST-V", "2026-10-19", .sell, menge: 3, preis: 120)],
                             regeln: Handelsregeln(maxTradesJeTag: 1, maxOffenePositionen: 1))
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: amSelbenTag.mitTageslage())
    #expect(anfrage.bericht().regelverstoesse.isEmpty && anfrage.offeneVerstoesse().isEmpty)
}
