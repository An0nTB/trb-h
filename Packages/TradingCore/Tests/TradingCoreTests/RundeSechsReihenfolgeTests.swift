import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 2: Reihenfolge wie der Kern.
/// G8: „Neueste zuerst“ folgt der Schlussfolge des Kerns. G2: Die Teile einer Position stehen nach ihrem Beginn im
/// Kalender des Nutzers; den Vergleich mit der Erweiterung führt `RundeSechsReihenfolgeErweiterungTests`.
/// Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ wert: String, _ menge: Decimal, zu preis: Decimal,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(wert)", name: wert, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", sparplan: false, produktart: .aktie)
}

// MARK: G8 Neueste zuerst

/// Sechs Werte, je ein Stück zu 100 am 13.10. gekauft. Verkäufe am 15.10.: A nur mit Datum zu 110, B um 02:00 UTC
/// zu 90, C bis F um 08:00, 09:00, 10:00 und 11:00 UTC zu 100.
private func sechsVerkaeufe() -> [Trade] {
    var buchungen: [Ausfuehrung] = []
    for wert in ["A", "B", "C", "D", "E", "F"] {
        buchungen.append(buchung("K\(wert)", "2026-10-13T12:00:00", .buy, wert, 1, zu: 100))
    }
    buchungen.append(buchung("A", "2026-10-15T00:00:00", .sell, "A", 1, zu: 110, nurDatum: true))
    buchungen.append(buchung("B", "2026-10-15T02:00:00", .sell, "B", 1, zu: 90))
    for (wert, stunde) in [("C", "08"), ("D", "09"), ("E", "10"), ("F", "11")] {
        buchungen.append(buchung(wert, "2026-10-15T\(stunde):00:00", .sell, wert, 1, zu: 100))
    }
    return Positionsbildung.bilde(buchungen).trades
}

/// In UTC−7 steht A am Tagesbeginn des Nutzers (07:00 UTC), B am Vorabend (02:00 UTC): Folge B, A, C, D, E, F.
/// Die letzten fünf, neueste zuerst: F, E, D, C, A. Nach gespeicherter Zeit stand B an fünfter Stelle.
@Test func r6G8NeuesteZuerstImKalenderDesNutzers() {
    let trades = sechsVerkaeufe()
    let west: [String] = Trade.neuesteZuerst(trades, zeitzone: phoenix).map(\.id)
    #expect(west == ["F", "E", "D", "C", "A", "B"])
    let fuenfter = Trade.neuesteZuerst(trades, zeitzone: phoenix)[4]
    #expect(fuenfter.netProfit == 10)
}

/// Kontrolle in UTC: A steht um 00:00 vor B um 02:00. Neueste zuerst: F, E, D, C, B, A.
@Test func r6G8NeuesteZuerstInUTCKontrolle() {
    let mitte: [String] = Trade.neuesteZuerst(sechsVerkaeufe(), zeitzone: utc).map(\.id)
    #expect(mitte == ["F", "E", "D", "C", "B", "A"])
}

/// Die Reihenfolge hängt nicht von der Reihenfolge der Eingabe ab, und an derselben Stelle entscheidet die ID:
/// zwei Schlüsse zur selben Sekunde stehen neueste zuerst mit der größeren ID vorn.
@Test func r6G8NeuesteZuerstAnDerselbenStelleNachID() {
    let trades = sechsVerkaeufe()
    let vorwaerts: [String] = Trade.neuesteZuerst(trades, zeitzone: phoenix).map(\.id)
    let rueckwaerts: [String] = Trade.neuesteZuerst(trades.reversed(), zeitzone: phoenix).map(\.id)
    #expect(vorwaerts == rueckwaerts)
    let gleich = [
        Trade(id: "TEST-1", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
              closeTime: zeit("2026-10-15T10:00:00"), openPrice: 100, closePrice: 101, profit: 1),
        Trade(id: "TEST-2", symbol: "Y", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:30:00"),
              closeTime: zeit("2026-10-15T10:00:00"), openPrice: 100, closePrice: 102, profit: 2)]
    let ids: [String] = Trade.neuesteZuerst(gleich, zeitzone: utc).map(\.id)
    #expect(ids == ["TEST-2", "TEST-1"])
    #expect(Trade.neuesteZuerst([], zeitzone: utc).isEmpty)
}

// MARK: G2 Teile einer Position nach ihrem Beginn

/// Nutzer in UTC−7. X: zwei Stück nur mit Datum und ein Stück um 07:00 UTC, dem Tagesbeginn des Nutzers; Y: ein
/// Stück nur mit Datum. Beide Positionen eröffnen an derselben Stelle. Vorn steht in X der Teil mit dem frühesten
/// Beginn und der kleinsten ID (P, nicht A mit dem Kauf mit Uhrzeit): Y mit M steht damit vor X.
@Test func r6G2ErsterTeilIstDerMitDemFruehestenBeginn() {
    let buchungen = [
        buchung("KX1", "2026-10-15T00:00:00", .buy, "X", 2, zu: 100, nurDatum: true),
        buchung("KY1", "2026-10-15T00:00:00", .buy, "Y", 1, zu: 100, nurDatum: true),
        buchung("KX2", "2026-10-15T07:00:00", .buy, "X", 1, zu: 100),
        buchung("Z", "2026-10-15T10:00:00", .sell, "X", 1, zu: 110),
        buchung("P", "2026-10-15T10:30:00", .sell, "X", 1, zu: 110),
        buchung("A", "2026-10-15T11:00:00", .sell, "X", 1, zu: 100),
        buchung("M", "2026-10-15T12:00:00", .sell, "Y", 1, zu: 90)]
    let trades = Positionsbildung.bilde(buchungen).trades
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = phoenix
    // Zwei Eingaben in verschiedener Folge: einmal A zuerst (so ordnet die gespeicherte Zeit, wenn das Datum schon
    // auf 07:00 UTC gerückt ist), einmal A zuletzt (so ordnet sie in der App).
    let aZuerst = trades.sorted { ($0.id == "A" ? 0 : 1, $0.id) < ($1.id == "A" ? 0 : 1, $1.id) }
    let aZuletzt = trades.sorted { ($0.id == "A" ? 1 : 0, $0.id) < ($1.id == "A" ? 1 : 0, $1.id) }
    for eingabe in [aZuerst, aZuletzt] {
        let positionen = Regelpruefung.regelpositionen(eingabe, offene: [], ohneBetrag: [], kalender: kalender)
        let folge: [[String]] = positionen.map { $0.teile.map(\.id) }
        #expect(folge == [["M"], ["P", "Z", "A"]], "Eingabe \(eingabe.map(\.id))")
    }
    let regeln = Handelsregeln(maxOffenePositionen: 1)
    let verstoesse: [String] = Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: phoenix,
                                                    jetzt: zeit("2026-12-01T20:00:00"))
        .filter { $0.art == .offenePositionen }.map(\.trade).sorted()
    #expect(verstoesse == ["A", "P", "Z"])
}
