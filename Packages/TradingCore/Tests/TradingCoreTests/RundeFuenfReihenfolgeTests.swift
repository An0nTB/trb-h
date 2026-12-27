import Foundation
import Testing
@testable import TradingCore

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „App neben dem Kern“, Teil Rechenkern (FÜ1): Die
/// Trade-Nummer am Tag mit Sammelgruppe rechnet der Kern (`Kennzahlen.tradeNummernAmTag`), damit die Karte der App
/// sie nicht nachzählt. Die Karte zählte je Trade statt je Eröffnung. Kontrollen (Name endet auf „Kontrolle“)
/// zeigen den Fall daneben, der schon stimmte. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC+5 ohne Sommerzeit: Der Tag beginnt dort um 19:00 UTC des Vortags.
private let plusFuenf = TimeZone(secondsFromGMT: 5 * 3600)!

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     wert: String = "X", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(wert)/EUR", name: wert,
                seite: seite, menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", sparplan: false, produktart: .aktie)
}

/// Ein Stück eines eigenen Werts, gekauft zu 100 und eine halbe Stunde später zu 101 verkauft: ein Trade mit +1.
private func rundgang(_ wert: String, um iso: String) -> [Ausfuehrung] {
    [buchung("K-\(wert)", iso, .buy, 1, zu: 100, wert: wert),
     buchung("S-\(wert)", iso.replacingOccurrences(of: ":00:00", with: ":30:00"), .sell, 1, zu: 101, wert: wert)]
}

/// Schlüssel, Anzahl und Netto je Gruppe, in der Reihenfolge der Ausgabe.
private func kurz(_ gruppen: [Gruppe]) -> [String] {
    gruppen.map { "\($0.schluessel): \($0.kennzahlen.anzahl) Trades, netto \($0.kennzahlen.netto)" }
}

private func nummern(_ buchungen: [Ausfuehrung], in zone: TimeZone = utc, sammelnAb: Int = 8) -> [String] {
    kurz(Kennzahlen.tradeNummernAmTag(Positionsbildung.bilde(buchungen).trades, zeitzone: zone, sammelnAb: sammelnAb))
}

// MARK: FÜ1 Trade-Nummer am Tag je Eröffnung

/// Zwei Stück um 09:00 gekauft, eines um 10:00 mit +10 und eines um 11:00 mit −5 verkauft: zwei Trades, eine
/// Eröffnung. Beide stehen unter Nummer 1 mit zusammen +5. Die Karte der App führte sie unter Nummer 1 (+10) und
/// Nummer 2 (−5) und las daraus einen Verlust des zweiten Trades am Tag, den es nicht gab.
@Test func r5FUE1TeilverkaeufeTragenEineTradeNummer() {
    let buchungen = [buchung("K1", "2026-10-15T09:00:00", .buy, 2, zu: 100),
                     buchung("S1", "2026-10-15T10:00:00", .sell, 1, zu: 110),
                     buchung("S2", "2026-10-15T11:00:00", .sell, 1, zu: 95)]
    #expect(Positionsbildung.bilde(buchungen).trades.count == 2)
    #expect(nummern(buchungen) == ["1: 2 Trades, netto 5"])
}

/// Derselbe Tag, dazu um 12:00 ein zweiter Wert: Er ist die zweite Eröffnung des Tages, nicht die dritte.
@Test func r5FUE1ZweiteEroeffnungNachTeilverkaeufenIstNummerZwei() {
    let buchungen = [buchung("K1", "2026-10-15T09:00:00", .buy, 2, zu: 100),
                     buchung("S1", "2026-10-15T10:00:00", .sell, 1, zu: 110),
                     buchung("S2", "2026-10-15T11:00:00", .sell, 1, zu: 95)] + rundgang("Y", um: "2026-10-15T12:00:00")
    #expect(nummern(buchungen) == ["1: 2 Trades, netto 5", "2: 1 Trades, netto 1"])
}

/// Zehn Eröffnungen von 08:00 bis 17:00 und ein Trade nur mit Datum. Ab dem achten stehen die Trades des Tages
/// unter „8“ (hier der achte, neunte und zehnte), der Trade ohne Uhrzeit zuletzt unter seinem Platzhalter.
@Test func r5FUE1AbDerSammelnummerEineGruppe() {
    var buchungen: [Ausfuehrung] = []
    for stunde in 8...17 {
        buchungen += rundgang("W\(stunde)", um: "2026-10-15T\(stunde < 10 ? "0" : "")\(stunde):00:00")
    }
    buchungen += [buchung("K-D", "2026-10-15T00:00:00", .buy, 1, zu: 100, wert: "D", nurDatum: true),
                  buchung("S-D", "2026-10-16T00:00:00", .sell, 1, zu: 103, wert: "D", nurDatum: true)]
    #expect(nummern(buchungen) == [
        "1: 1 Trades, netto 1", "2: 1 Trades, netto 1", "3: 1 Trades, netto 1", "4: 1 Trades, netto 1",
        "5: 1 Trades, netto 1", "6: 1 Trades, netto 1", "7: 1 Trades, netto 1", "8: 3 Trades, netto 3",
        "\(Gruppe.ohneUhrzeit): 1 Trades, netto 3"])
    // Eine andere Sammelnummer verschiebt nur die Grenze.
    #expect(nummern(buchungen, sammelnAb: 3) == [
        "1: 1 Trades, netto 1", "2: 1 Trades, netto 1", "3: 8 Trades, netto 8",
        "\(Gruppe.ohneUhrzeit): 1 Trades, netto 3"])
}

/// Liegt die Sammelnummer über allen Nummern, ist das Ergebnis die Aufteilung nach Trade-Nummer selbst.
@Test func r5FUE1OhneSammelgruppeWieDieAufteilungKontrolle() {
    var buchungen: [Ausfuehrung] = []
    for stunde in 10...13 { buchungen += rundgang("W\(stunde)", um: "2026-10-15T\(stunde):00:00") }
    let trades = Positionsbildung.bilde(buchungen).trades
    let aufteilung = Kennzahlen.aufschluesseln(trades, nach: .tradeNummerAmTag, zeitzone: utc)
    #expect(aufteilung.map(\.schluessel) == ["1", "2", "3", "4"])
    #expect(Kennzahlen.tradeNummernAmTag(trades, zeitzone: utc, sammelnAb: 100) == aufteilung)
}

/// Einstiege um 18:00 und 20:00 UTC am 15.10. In UTC ein Tag: Nummer 1 und 2. In UTC+5 liegt der zweite am 16.10.
/// um 01:00: Beide sind dort der erste Trade ihres Tages.
@Test func r5FUE1TagesgrenzeInDerZeitzoneDesNutzers() {
    let buchungen = rundgang("A", um: "2026-10-15T18:00:00") + rundgang("B", um: "2026-10-15T20:00:00")
    #expect(nummern(buchungen) == ["1: 1 Trades, netto 1", "2: 1 Trades, netto 1"])
    #expect(nummern(buchungen, in: plusFuenf) == ["1: 2 Trades, netto 2"])
}
