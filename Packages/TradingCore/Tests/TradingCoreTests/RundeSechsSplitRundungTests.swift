import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 1, Fälle aus der Durchsicht ohne Vorwissen: Rundung nach einem
/// Split darf weder einen Nachkauf zum selben Kurs als „Verbilligen“ melden noch Stücke zwischen den Beständen
/// zweier Währungen verschieben. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     waehrung: String = "EUR", kennung: String = "KENNUNG-X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: kennung, name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: waehrung, sparplan: false, produktart: .aktie)
}

private func split(_ iso: String, zusatz: Decimal, id: String = "SPLIT-TEST") -> Kapitalmassnahme {
    Kapitalmassnahme(id: id, zeit: zeit(iso), art: .split, vorgang: "SPLIT", kennung: "KENNUNG-X", menge: zusatz)
}

private func verbilligt(_ trades: [Trade]) -> [Trade.ID]? {
    Fehlermuster.pruefe(trades, zeitzone: utc, kontowaehrung: "EUR").first { $0.muster == .verbilligen }?.trades
}

private func dezimal(_ text: String) -> Decimal { Decimal(string: text)! }

// MARK: Gleicher Kurs bleibt gleich

/// K1 ein Stück, K2 zwei, K3 eins, alle zu 100. S1 verkauft K1, dann Zusammenlegung 3 zu 1: K2 wird 0,6666666667
/// Stück mit Einstand 200, je Stück 299,999999985. K1 kostet in gleichen Stücken 300. Kein Verbilligen.
@Test func r6G5GleicherKursUngleicheStueckzahlNachZusammenlegung() throws {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-12T10:00:00", .buy, 2, zu: 100),
        buchung("K3", "2026-10-12T10:30:00", .buy, 1, zu: 100), buchung("S1", "2026-10-12T11:00:00", .sell, 1, zu: 105),
        buchung("S2", "2026-10-14T10:00:00", .sell, 1, zu: 330)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)]).trades
    let netto: [Decimal] = trades.map(\.netProfit)
    #expect(netto == [5, 30])
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
    // Über die Datei: Der Faktor ein Drittel steht als Text darin und kommt gleich zurück.
    let gelesen = try JSONDecoder().decode([Trade].self, from: try JSONEncoder().encode(trades))
    let faktoren: [Decimal?] = gelesen.map(\.splitfaktor), vorher: [Decimal?] = trades.map(\.splitfaktor)
    #expect(faktoren == vorher)
    #expect(faktoren[1] == nil && faktoren[0] != nil)
    #expect(verbilligt(gelesen) == nil, "Verbilligen meldet \(verbilligt(gelesen) ?? [])")
}

/// Vier Käufe zu je einem Stück zu 100, S1 verkauft K1, Zusammenlegung 3 zu 1: K3 wird 0,3333333334 Stück, je
/// Stück 299,99999994, K2 und K4 0,3333333333 (300,00000003). Kein Verbilligen.
@Test func r6G5GleicherKursMitAusgleichNachZusammenlegung() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-12T10:00:00", .buy, 1, zu: 100),
        buchung("K3", "2026-10-12T10:10:00", .buy, 1, zu: 100), buchung("K4", "2026-10-12T10:20:00", .buy, 1, zu: 100),
        buchung("S1", "2026-10-12T11:00:00", .sell, 1, zu: 105), buchung("S2", "2026-10-14T10:00:00", .sell, 1, zu: 330)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)]).trades
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
}

/// Zusammenlegung vor beiden Verkäufen: drei Käufe zu je zwei Stück zu 50, aus 6 werden 2. Die Käufe halten
/// 0,6666666667, 0,6666666666 und 0,6666666667 Stück; der Einstand je Stück unterscheidet sich danach in der
/// zehnten Stelle. S1 und S2 verkaufen je ein Stück: kein Verbilligen.
@Test func r6G5GleicherKursZusammenlegungVorBeidenVerkaeufen() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 2, zu: 50), buchung("K2", "2026-10-12T10:00:00", .buy, 2, zu: 50),
        buchung("K3", "2026-10-12T10:10:00", .buy, 2, zu: 50),
        buchung("S1", "2026-10-14T10:00:00", .sell, 1, zu: 160), buchung("S2", "2026-10-14T11:00:00", .sell, 1, zu: 160)]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -4)])
    let lots: [Decimal] = bildung.trades.map(\.lots)
    #expect(lots == [1, 1])
    #expect(bildung.offen.isEmpty && bildung.reste.isEmpty && bildung.ohneBestand.isEmpty)
    #expect(verbilligt(bildung.trades) == nil, "Verbilligen meldet \(verbilligt(bildung.trades) ?? [])")
}

/// K1 ein Stück, K2 zwei zu 400; Zusammenlegung 3 zu 1; zwei Verkäufe zu je 0,5: K1 0,3333333333 Stück
/// (1200,00000012 je Stück), K2 0,6666666667 (1199,99999994). Kein Verbilligen.
@Test func r6G5GleicherKursTeilverkaeufeNachZusammenlegung() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 400), buchung("K2", "2026-10-12T10:00:00", .buy, 2, zu: 400),
        buchung("S1", "2026-10-14T10:00:00", .sell, dezimal("0.5"), zu: 1300),
        buchung("S2", "2026-10-14T11:00:00", .sell, dezimal("0.5"), zu: 1300)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)]).trades
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
}

/// Ohne Split: zwei Käufe zu je drei Stück zu 100, S1 verkauft fünf, S2 das letzte. Der Rest von K2 trägt ein
/// Drittel von 300; ein Drittel ist keine endliche Dezimalzahl. Kein Verbilligen.
@Test func r6G5GleicherKursTeilverkaufOhneSplit() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 3, zu: 100), buchung("K2", "2026-10-12T10:00:00", .buy, 3, zu: 100),
        buchung("S1", "2026-10-12T11:00:00", .sell, 5, zu: 110), buchung("S2", "2026-10-12T12:00:00", .sell, 1, zu: 110)]
    let trades = Positionsbildung.bilde(buchungen).trades
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
}

/// Kontrolle: Ein Nachkauf einen Cent unter dem ersten Kauf bleibt ein Treffer, mit und ohne Zusammenlegung.
@Test func r6G5EinCentTieferBleibtVerbilligenKontrolle() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100),
        buchung("K2", "2026-10-12T10:00:00", .buy, 2, zu: dezimal("99.99")),
        buchung("K3", "2026-10-12T10:30:00", .buy, 1, zu: 100), buchung("S1", "2026-10-12T11:00:00", .sell, 1, zu: 105),
        buchung("S2", "2026-10-14T10:00:00", .sell, 1, zu: 330)]
    let mit = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)]).trades
    #expect(verbilligt(mit) == ["S2"])
    let ohneSplit = Array(buchungen.dropLast()) + [buchung("S2", "2026-10-14T10:00:00", .sell, 3, zu: 110)]
    #expect(verbilligt(Positionsbildung.bilde(ohneSplit).trades) == ["S2"])
}

// MARK: Zwei Bestände

/// Ein zweiter Bestand gleichen Namens (andere Kennung), nie geteilt: KB1 zu 150 liegt über KA1 zu 100. Der Split
/// von A nach dem Verkauf SA1 sagt nichts über die Stücke von B: kein Verbilligen.
@Test func r6G5SplitEinesAnderenBestandsGleichenNamens() {
    let buchungen = [
        buchung("KA1", "2026-09-01T09:00:00", .buy, 2, zu: 100), buchung("KA2", "2026-09-02T12:00:00", .buy, 2, zu: 120),
        buchung("SA1", "2026-09-03T10:00:00", .sell, 2, zu: 110),
        buchung("KB1", "2026-09-02T09:00:00", .buy, 1, zu: 150, kennung: "KENNUNG-Y"),
        buchung("SB", "2026-09-05T10:00:00", .sell, 1, zu: 160, kennung: "KENNUNG-Y")]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-09-04T00:00:00", zusatz: -1)]).trades
    let faktoren: [String: Decimal?] = Dictionary(uniqueKeysWithValues: trades.map { ($0.id, $0.splitfaktor) })
    #expect(faktoren["SA1"] == dezimal("0.5"))
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
}

/// Derselbe Wert in zwei Währungen, je drei Stück, aus 6 werden 2: Jeder Bestand hält danach ein Stück. Der
/// Verkauf von einem Stück je Währung geht auf und lässt nichts übrig.
@Test func r6G4ZusammenlegungJeWaehrungGehtAuf() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 1), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 1),
        buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 1),
        buchung("K4", "2026-10-12T09:30:00", .buy, 3, zu: 1, waehrung: "USD"),
        buchung("S1", "2026-10-14T10:00:00", .sell, 1, zu: 4),
        buchung("S2", "2026-10-14T11:00:00", .sell, 1, zu: 4, waehrung: "USD")]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -4)])
    let lots: [Decimal] = bildung.trades.map(\.lots), ohne: [String] = bildung.ohneBestand.map(\.id)
    let uebrig: [Decimal] = (bildung.offen + bildung.reste).map(\.menge)
    #expect(lots == [1, 1])
    #expect(ohne.isEmpty, "ohne Bestand \(ohne)")
    #expect(uebrig.isEmpty, "übrig \(uebrig)")
}

// MARK: Kein Kauf mit null Stück

/// Ein Kauf über ein Milliardstel Stück vor einem über ein ganzes, beide zu 1000, dann Zusammenlegung 100 zu 1
/// (aus 1,000000001 werden 0,01): Der kleine Kauf fällt auf null Stück. Er bleibt nicht im Bestand, der Verkauf
/// rechnet mit Zahlen, und sein Einstand (0,000001) fehlt nicht: 1100 − 1000,000001.
@Test func r6G4KeinKaufMitNullStueck() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, dezimal("0.000000001"), zu: 1000),
        buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 1000),
        buchung("S1", "2026-10-14T10:00:00", .sell, dezimal("0.01"), zu: 110_000)]
    let massnahme = split("2026-10-13T00:00:00", zusatz: dezimal("-0.990000001"))
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [massnahme])
    let lose: [Decimal] = bildung.trades.flatMap { $0.lose ?? [] }.map(\.menge)
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(lose == [dezimal("0.01")], "Lose \(lose)")
    #expect(netto == [dezimal("99.999999")], "Netto \(netto)")
    #expect(bildung.offen.isEmpty && bildung.reste.isEmpty && bildung.ohneBestand.isEmpty)
}

/// Sechs Käufe zu je einem Stück, Zusammenlegung 3 zu 1, Verkauf von einem Stück, dann Zusammenlegung 10 zu 1 auf
/// den Rest (aus 1 werden 0,1) und sein Verkauf: Beide Verkäufe gehen auf, Erlös 4 + 4 gegen den Einstand 6.
@Test func r6G4ZweiZusammenlegungenGehenAuf() {
    var buchungen = (1...6).map { buchung("K\($0)", "2026-10-12T09:0\($0):00", .buy, 1, zu: 1) }
    buchungen.append(buchung("S1", "2026-10-14T10:00:00", .sell, 1, zu: 4))
    buchungen.append(buchung("S2", "2026-10-16T10:00:00", .sell, dezimal("0.1"), zu: 40))
    let massnahmen = [split("2026-10-13T00:00:00", zusatz: -4, id: "SPLIT-TEST-1"),
                      split("2026-10-15T00:00:00", zusatz: dezimal("-0.9"), id: "SPLIT-TEST-2")]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: massnahmen)
    let lose: [Int] = bildung.trades.map { ($0.lose ?? []).count }
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(lose == [3, 3])
    #expect(netto == [1, 1], "Netto \(netto)")
    #expect(bildung.offen.isEmpty && bildung.reste.isEmpty && bildung.ohneBestand.isEmpty)
}

/// Der Kauf mit null Stück gibt seinen Einstand an den größten verbleibenden Kauf.
@Test func r6G4EinstandEinesKaufsMitNullStueckBleibt() {
    let kaeufe = [buchung("K1", "2026-10-12T09:00:00", .buy, 0, zu: 2), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 3),
                  buchung("K3", "2026-10-12T09:20:00", .buy, 2, zu: 3)]
    var null = kaeufe
    null[0].betrag = dezimal("-0.5")
    let bleibt = Positionsbildung.ohneNullstuecke(null)
    let ids: [String] = bleibt.map(\.id), einstand: [Decimal] = bleibt.map(\.betrag)
    #expect(ids == ["K2", "K3"])
    #expect(einstand == [-3, dezimal("-6.5")])
    #expect(Positionsbildung.ohneNullstuecke([null[0]]).isEmpty)
    #expect(Positionsbildung.ohneNullstuecke(Array(kaeufe.dropFirst())) == Array(kaeufe.dropFirst()))
}

/// Eine Buchung, die den ganzen Bestand nimmt (ein Stück, Zusatz −1): Der Bestand ist danach leer, ohne Kauf mit
/// null Stück. Ein neuer Kauf und sein Verkauf ergeben einen gewöhnlichen Trade.
@Test func r6G4BuchungNimmtDenGanzenBestand() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-14T09:00:00", .buy, 1, zu: 50),
        buchung("S1", "2026-10-14T10:00:00", .sell, 1, zu: 60)]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -1)])
    let netto: [Decimal] = bildung.trades.map(\.netProfit), lots: [Decimal] = bildung.trades.map(\.lots)
    #expect(lots == [1])
    #expect(netto == [10], "Netto \(netto)")
    #expect(bildung.offen.isEmpty && bildung.reste.isEmpty && bildung.ohneBestand.isEmpty)
}
