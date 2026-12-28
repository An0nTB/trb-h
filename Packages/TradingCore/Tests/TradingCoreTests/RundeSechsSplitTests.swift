import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 1: Splits und Zusammenlegungen im Kern.
/// G4: Nach einem Split bleibt die gebuchte Stückzahl erhalten. G5: „Verbilligen“ vergleicht Kurse für Stücke
/// derselben Größe. Kontrollen (Name endet auf „Kontrolle“) zeigen den Fall daneben. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     waehrung: String = "EUR") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "KENNUNG-X", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: waehrung, sparplan: false, produktart: .aktie)
}

private func split(_ iso: String, zusatz: Decimal) -> Kapitalmassnahme {
    Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit(iso), art: .split, vorgang: "SPLIT", kennung: "KENNUNG-X",
                     menge: zusatz)
}

private func verbilligt(_ trades: [Trade]) -> [Trade.ID]? {
    Fehlermuster.pruefe(trades, zeitzone: utc, kontowaehrung: "EUR").first { $0.muster == .verbilligen }?.trades
}

private func dezimal(_ text: String) -> Decimal { Decimal(string: text)! }

// MARK: G4 Die gebuchte Stückzahl bleibt erhalten

/// 103 Stück zu 1, 100 verkauft: Drei Käufe zu je einem Stück bleiben als Rest (3 EUR, unter 5 und unter 10 %).
/// Zusammenlegung 3 zu 1: ein Stück. Kauf von einem Stück zu 2,50: Bestand 2 Stück mal 2,50 = 5,00, nicht unter 5,
/// also beginnt eine neue Position.
@Test func r6G4ZusammenlegungHaeltDieGebuchteMenge() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 101, zu: 1), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 1),
        buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 1), buchung("S1", "2026-10-12T10:00:00", .sell, 100, zu: 1),
        buchung("K4", "2026-10-13T09:00:00", .buy, 1, zu: dezimal("2.5"))]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)])
    let bestand: Decimal = (bildung.reste + bildung.offen).map(\.menge).reduce(0, +)
    let offen: [String] = bildung.offen.map(\.id), reste: [String] = bildung.reste.map(\.id)
    #expect(bestand == 2, "Bestand \(bestand)")
    #expect(offen == ["K4"], "offene Käufe \(offen), Reste \(reste)")
}

/// Kontrolle ohne Zusammenlegung: ein Rest von einem Stück zu 1, Kauf von einem Stück zu 4: 2 mal 4 = 8, neue Position.
@Test func r6G4OhneZusammenlegungKontrolle() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 101, zu: 1), buchung("S1", "2026-10-12T10:00:00", .sell, 100, zu: 1),
        buchung("K4", "2026-10-13T09:00:00", .buy, 1, zu: 4)]
    let bildung = Positionsbildung.bilde(buchungen)
    let bestand: Decimal = (bildung.reste + bildung.offen).map(\.menge).reduce(0, +)
    let offen: [String] = bildung.offen.map(\.id)
    #expect(offen == ["K4"])
    #expect(bestand == 2)
}

/// Drei Käufe zu je einem Stück, Zusammenlegung 3 zu 1, Verkauf des einen Stücks zu 6. Der Verkauf findet den
/// ganzen Bestand: ein Trade über 1 Stück mit 6 − 3 = 3, nichts „ohne Bestand“.
@Test func r6G4VerkaufNachZusammenlegungFindetDenBestand() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 1), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 1),
        buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 1), buchung("S1", "2026-10-13T10:00:00", .sell, 1, zu: 6)]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)])
    let lots: [Decimal] = bildung.trades.map(\.lots), gewinn: [Decimal] = bildung.trades.map(\.netProfit)
    let ohne: [String] = bildung.ohneBestand.map(\.id), offen: [String] = bildung.offen.map(\.id)
    let reste: [String] = bildung.reste.map(\.id)
    #expect(lots == [1], "Lots \(lots)")
    #expect(gewinn == [3], "Netto \(gewinn)")
    #expect(ohne.isEmpty, "ohne Bestand \(ohne)")
    #expect(offen.isEmpty, "offen \(offen)")
    #expect(reste.isEmpty, "Reste \(reste)")
}

/// Split 3 zu 4 (ein Stück dazu): dreimal 1,3333333333 wären 3,9999999999. Der Verkauf von 4 Stück zu 1 findet
/// alle vier: 4 − 3 = 1.
@Test func r6G4SplitMitUnendlichemFaktorHaeltDieGebuchteMenge() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 1), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 1),
        buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 1), buchung("S1", "2026-10-13T10:00:00", .sell, 4, zu: 1)]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: 1)])
    let lots: [Decimal] = bildung.trades.map(\.lots), gewinn: [Decimal] = bildung.trades.map(\.netProfit)
    let ohne: [String] = bildung.ohneBestand.map(\.id), offen: [String] = bildung.offen.map(\.id)
    #expect(lots == [4], "Lots \(lots)")
    #expect(gewinn == [1], "Netto \(gewinn)")
    #expect(ohne.isEmpty, "ohne Bestand \(ohne)")
    #expect(offen.isEmpty, "offen \(offen)")
}

/// Derselbe Wert in zwei Währungen: Der Split gilt für alle Käufe der Kennung, die Summe über beide ist die
/// gebuchte Stückzahl (3 − 2 = 1). Jeder Bestand hält seine alte Stückzahl mal Faktor: EUR zwei Drittel
/// (0,6666666667, die Grenze nach dem ersten Kauf bei 0,3333333333), USD ein Drittel.
@Test func r6G4ZusammenlegungUeberZweiWaehrungen() {
    let buchungen = [
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 1), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 1),
        buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 1, waehrung: "USD")]
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)])
    let mengen: [Decimal] = bildung.offen.map(\.menge)
    let summe: Decimal = mengen.reduce(0, +), waehrungen: [String] = bildung.offen.map(\.waehrung)
    #expect(summe == 1, "Mengen \(mengen)")
    #expect(waehrungen == ["EUR", "EUR", "USD"])
    #expect(mengen == [dezimal("0.3333333333"), dezimal("0.3333333334"), dezimal("0.3333333333")])
}

/// Gerundet wird die Grenze hinter jedem Kauf (Summe bis dahin mal Faktor); der Kauf hält den Abstand zur Grenze
/// davor. Die Summe des Bestands ist die gerundete neue Stückzahl.
@Test func r6G4JederKaufHaeltDenAbstandSeinerGrenzen() {
    let gleich = [buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 3), buchung("K2", "2026-10-12T09:10:00", .buy, 1, zu: 3),
                  buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 3)]
    let drittel: [Decimal] = Positionsbildung.teile([gleich], zusatz: -2)[0].map(\.menge)
    #expect(drittel == [dezimal("0.3333333333"), dezimal("0.3333333334"), dezimal("0.3333333333")])
    // 7 Stück werden 3: Grenzen bei 0,4285714286, 2,5714285714 und 3. Je Kauf gerundet wären es 0,4285714286 +
    // 2,1428571429 + 0,4285714286 = 3,0000000001.
    let verschieden = [buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 3), buchung("K2", "2026-10-12T09:10:00", .buy, 5, zu: 3),
                       buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 3)]
    let siebtel: [Decimal] = Positionsbildung.teile([verschieden], zusatz: -4)[0].map(\.menge)
    #expect(siebtel == [dezimal("0.4285714286"), dezimal("2.1428571428"), dezimal("0.4285714286")])
    let summe: Decimal = siebtel.reduce(0, +)
    #expect(summe == 3)
    // Der Einstand bleibt, der Kurs je Stück folgt dem Faktor.
    let geteilt = Positionsbildung.teile([gleich], zusatz: -2)[0]
    let einstand: [Decimal] = geteilt.map(\.betrag), kurse: [Decimal] = geteilt.map(\.preis)
    #expect(einstand == [-3, -3, -3])
    #expect(kurse == [9, 9, 9])
}

/// Kontrolle: Ein Verhältnis mit endlicher Dezimalzahl (8 Stück werden 3, Faktor 0,375) braucht keinen Ausgleich.
@Test func r6G4EndlicherFaktorKontrolle() {
    let kaeufe = [buchung("K1", "2026-10-12T09:00:00", .buy, 2, zu: 3), buchung("K2", "2026-10-12T09:10:00", .buy, 5, zu: 3),
                  buchung("K3", "2026-10-12T09:20:00", .buy, 1, zu: 3)]
    let mengen: [Decimal] = Positionsbildung.teile([kaeufe], zusatz: -5)[0].map(\.menge)
    #expect(mengen == [dezimal("0.75"), dezimal("1.875"), dezimal("0.375")])
    #expect(Positionsbildung.teile([[]], zusatz: 2) == [[]])
    #expect(Positionsbildung.teile([], zusatz: 2).isEmpty)
}

// MARK: G5 Verbilligen über einen Split

/// K1 zu 100, K2 zu 110 bei offenem K1, S1 verkauft K1. Dann Split 1 zu 2 auf das verbleibende Stück, S2 verkauft
/// die zwei neuen Stücke zu 60. K2 war teurer als K1 (110 gegen 100, in neuen Stücken 55 gegen 50): kein Verbilligen.
@Test func r6G5SplitZwischenZweiVerkaeufenIstKeinVerbilligen() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 110),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 120), buchung("S2", "2026-10-16T11:00:00", .sell, 2, zu: 60)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-16T00:00:00", zusatz: 1)]).trades
    let ids: [String] = trades.map(\.id), netto: [Decimal] = trades.map(\.netProfit)
    let faktoren: [Decimal?] = trades.map(\.splitfaktor)
    #expect(ids == ["S1", "S2"])
    #expect(netto == [20, 10])
    #expect(faktoren == [2, nil])
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
}

/// Dasselbe über die Exportdatei, wie die Erweiterung die Trades liest: Faktor und Käufe stehen in der Datei.
@Test func r6G5SplitZwischenZweiVerkaeufenAusDerDatei() throws {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 110),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 120), buchung("S2", "2026-10-16T11:00:00", .sell, 2, zu: 60)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-16T00:00:00", zusatz: 1)]).trades
    let gelesen = try JSONDecoder().decode([Trade].self, from: try JSONEncoder().encode(trades))
    let faktoren: [Decimal?] = gelesen.map(\.splitfaktor)
    #expect(faktoren == [2, nil])
    #expect(verbilligt(gelesen) == nil, "Verbilligen meldet \(verbilligt(gelesen) ?? [])")
}

/// Kontrolle ohne Split: dieselben Käufe, S2 verkauft das eine Stück aus K2. Kein Verbilligen.
@Test func r6G5OhneSplitKontrolle() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 110),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 120), buchung("S2", "2026-10-16T11:00:00", .sell, 1, zu: 120)]
    #expect(verbilligt(Positionsbildung.bilde(buchungen).trades) == nil)
}

/// Kontrolle mit Split und echtem Verbilligen: K2 zu 90 unter K1 zu 100. Nach dem Split bleibt es ein Treffer.
@Test func r6G5EchtesVerbilligenMitSplitKontrolle() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 120), buchung("S2", "2026-10-16T11:00:00", .sell, 2, zu: 60)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-16T00:00:00", zusatz: 1)]).trades
    #expect(verbilligt(trades) == ["S2"])
}

/// Zusammenlegung 2 zu 1 zwischen den Verkäufen: K2 zu 90 lag unter K1 zu 100. Nach der Zusammenlegung steht K2
/// mit 180 je neuem Stück da, K1 in gleichen Stücken mit 200: weiter ein Treffer. Roh verglichen (180 gegen 100)
/// fehlte er.
@Test func r6G5ZusammenlegungVerdecktKeinVerbilligen() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 2, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 2, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 2, zu: 120), buchung("S2", "2026-10-16T11:00:00", .sell, 1, zu: 200)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-16T00:00:00", zusatz: -1)]).trades
    let netto: [Decimal] = trades.map(\.netProfit)
    #expect(netto == [40, 20])
    #expect(verbilligt(trades) == ["S2"])
}

/// Gleicher Kurs und Zusammenlegung 3 zu 1: K2 steht danach mit 300,0000000000 je Stück da, K1 in gleichen Stücken
/// mit 100 durch ein Drittel. Das Drittel ist keine endliche Dezimalzahl; ohne Rundung gälte K2 als billiger.
@Test func r6G5GleicherKursBleibtGleichNachZusammenlegung() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 3, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 3, zu: 100),
        buchung("S1", "2026-10-15T11:00:00", .sell, 3, zu: 120), buchung("S2", "2026-10-16T11:00:00", .sell, 1, zu: 330)]
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-16T00:00:00", zusatz: -2)]).trades
    let netto: [Decimal] = trades.map(\.netProfit)
    #expect(netto == [60, 30])
    #expect(verbilligt(trades) == nil, "Verbilligen meldet \(verbilligt(trades) ?? [])")
}

/// Der Vergleich selbst: bei gleichem Faktor in den Stücken, in denen die Kurse stehen, sonst in heutigen Stücken;
/// beim Verkauf zählt der höhere Kurs.
@Test func r6G5VergleichInGleichenStuecken() {
    // Seit Kern 0.66.0 nimmt `schlechter` Posten (Stücke mit Einstand); hier je ein Stück zum genannten Kurs.
    func pruefe(_ nachkauf: Decimal, _ fn: Decimal?, _ erster: Decimal, _ fe: Decimal?, _ seite: Side) -> Bool {
        typealias Posten = Fehlermuster.Einstiege.Posten
        return Fehlermuster.Einstiege.schlechter([Posten(kurs: nachkauf, faktor: fn)],
                                                 als: [Posten(kurs: erster, faktor: fe)], seite: seite)
    }
    // Ohne Split und bei gleichem Faktor: unverändert.
    #expect(pruefe(99, nil, 100, nil, .buy))
    #expect(!pruefe(100, nil, 100, nil, .buy))
    #expect(pruefe(99, 2, 100, 2, .buy))
    // Split 1 zu 2 nach dem ersten Verkauf: 55 je neuem Stück gegen 100 je altem, also gegen 50.
    #expect(!pruefe(55, nil, 100, 2, .buy))
    #expect(pruefe(49, nil, 100, 2, .buy))
    // Leerverkauf: Schlechter ist der höhere Kurs.
    #expect(pruefe(55, nil, 100, 2, .sell))
    #expect(!pruefe(49, nil, 100, 2, .sell))
    // Ein Drittel als Faktor: 300 gegen 100 durch ein Drittel ist gleich, nicht billiger.
    let drittel = Decimal(1) / 3
    #expect(!pruefe(300, nil, 100, drittel, .buy))
    #expect(!pruefe(300, nil, 100, drittel, .sell))
    #expect(pruefe(dezimal("299.99"), nil, 100, drittel, .buy))
    // Zwei verschiedene Faktoren (zwei Splits, einer davon zwischen den Verkäufen): 50 durch 3 gleich 100 durch 6.
    #expect(!pruefe(50, 3, 100, 6, .buy))
    #expect(pruefe(49, 3, 100, 6, .buy))
    // Ein Faktor ohne Aussage (null) lässt den Vergleich roh.
    #expect(pruefe(99, 0, 100, 2, .buy))
    // Gleich ist, was weniger als ein Hundertmillionstel auseinanderliegt; ein Tick ist mehr.
    #expect(!pruefe(dezimal("299.999999985"), nil, 300, nil, .buy))
    #expect(pruefe(dezimal("99999.99"), nil, 100_000, nil, .buy))
    #expect(pruefe(dezimal("0.000000011"), nil, dezimal("0.000000028"), 2, .buy))
}
