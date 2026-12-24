import Foundation
import Testing
@testable import TradingCore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D1 und D2 am Rechenkern: offene Positionen
/// zählen. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "KENNUNG-" + name, name: name, seite: .buy,
                menge: menge, preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "KENNUNG-" + name, name: name, seite: .sell,
                menge: menge, preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func offene(_ bildung: Positionsbildung.Ergebnis, geplant: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in geplant })
}

// MARK: D1 Ein Nachkauf wird gegen die Zahl offener Positionen geprüft

@Test func d1NachkaufUeberDerPositionsgrenzeIstEinVerstoss() {
    let bildung = Positionsbildung.bilde([kauf("KA1", "2026-10-15T09:00:00Z", menge: 1, preis: 100, name: "A"),
                                          kauf("KB", "2026-10-15T10:00:00Z", menge: 1, preis: 50, name: "B"),
                                          kauf("KA2", "2026-10-15T11:00:00Z", menge: 1, preis: 110, name: "A"),
                                          verkauf("SA", "2026-10-15T12:00:00Z", menge: 2, preis: 120, name: "A"),
                                          verkauf("SB", "2026-10-15T13:00:00Z", menge: 1, preis: 60, name: "B")])
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc)
    // 10:00: A und B offen, B ist die zweite. 11:00: Nachkauf in A, während B noch offen ist.
    #expect(kurz(verstoesse) == ["SB offenePositionen", "SA offenePositionen"])
}

@Test func d1NachkaufAnDerGrenzeIstKeinVerstoss() {
    // Grenze 2: A und B offen, der Nachkauf in A macht keine dritte Position.
    let bildung = Positionsbildung.bilde([kauf("KA1", "2026-10-15T09:00:00Z", menge: 1, preis: 100, name: "A"),
                                          kauf("KB", "2026-10-15T10:00:00Z", menge: 1, preis: 50, name: "B"),
                                          kauf("KA2", "2026-10-15T11:00:00Z", menge: 1, preis: 110, name: "A"),
                                          verkauf("SA", "2026-10-15T12:00:00Z", menge: 2, preis: 120, name: "A"),
                                          verkauf("SB", "2026-10-15T13:00:00Z", menge: 1, preis: 60, name: "B")])
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 2), zeitzone: utc)
    #expect(kurz(verstoesse) == [])
}

@Test func d1OffenerNachkaufUeberDerGrenzeTraegtDenVerstoss() {
    // A und B offen, dann ein Nachkauf in A, der noch offen ist: Den Verstoß trägt der offene Nachkauf.
    let bildung = Positionsbildung.bilde([kauf("KA1", "2026-10-15T09:00:00Z", menge: 1, preis: 100, name: "A"),
                                          kauf("KB", "2026-10-15T10:00:00Z", menge: 1, preis: 50, name: "B"),
                                          kauf("KA2", "2026-10-16T11:00:00Z", menge: 1, preis: 110, name: "A")])
    let verstoesse = Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                          offene: offene(bildung), jetzt: zeit("2026-10-16T12:00:00Z"))
    #expect(kurz(verstoesse) == ["KB offenePositionen", "KA2 offenePositionen"])
    #expect(verstoesse.first { $0.trade == "KA2" }?.tag == zeit("2026-10-16T00:00:00Z"))
}

// MARK: D2 Offene Käufe eines Werts sind eine Position

@Test func d2ZweiOffeneKaeufeEinesWertsSindEinePosition() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S", "2026-10-15T11:00:00Z", menge: 5, preis: 120),
                                          kauf("KY", "2026-10-15T12:00:00Z", menge: 1, preis: 50, name: "Y")])
    let offen = offene(bildung)
    // Drei Einträge: der Rest von K1, K2 und KY. Zwei Positionen: X und Y.
    #expect(offen.map(\.id) == ["K1", "K2", "KY"])
    #expect(OffenerTrade.positionen(offen) == 2)
    // Die Prüfung zählt genauso: Grenze 2 hält, Grenze 1 reißt mit Y.
    let jetzt = zeit("2026-10-15T13:00:00Z")
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 2), zeitzone: utc,
                                      offene: offen, jetzt: jetzt)) == [])
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                      offene: offen, jetzt: jetzt)) == ["KY offenePositionen"])
}

@Test func d2EintraegeOhneSchluesselZaehlenJeFuerSich() {
    // Hand-Trades und Exporte vor 0.31.0 tragen keinen Positionsschlüssel.
    let offen = [OffenerTrade(id: "a", openTime: zeit("2026-10-15T09:00:00Z")),
                 OffenerTrade(id: "b", openTime: zeit("2026-10-15T09:00:00Z"))]
    #expect(OffenerTrade.positionen(offen) == 2)
    #expect(OffenerTrade.positionen([]) == 0)
}

@Test func d2OhneRisikoZaehltPositionenNichtKaeufe() {
    let jetzt = zeit("2026-10-15T13:00:00Z")
    let zwei = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                       kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110)])
    // Zwei offene Käufe einer Position ohne Stop und ohne Plan: eine Position ohne Risiko.
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offene(zwei), zeitzone: utc, jetzt: jetzt) == 1)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offene(zwei, geplant: 50), zeitzone: utc, jetzt: jetzt) == 0)
    // Plan nur am verkauften Teil: Er gilt für den offenen Rest (N6).
    let teil = Positionsbildung.bilde([kauf("K", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                       verkauf("S", "2026-10-15T10:00:00Z", menge: 4, preis: 110)])
    #expect(Regelpruefung.offeneOhneRisiko(teil.trades, offene: offene(teil), zeitzone: utc, jetzt: jetzt) == 1)
    let mitPlan = teil.trades.map { $0.mitGeplantemRisiko(100) }
    #expect(Regelpruefung.offeneOhneRisiko(mitPlan, offene: offene(teil), zeitzone: utc, jetzt: jetzt) == 0)
    #expect(Regelpruefung.offenesRisiko(mitPlan, offene: offene(teil), zeitzone: utc, jetzt: jetzt) == 60)
}
