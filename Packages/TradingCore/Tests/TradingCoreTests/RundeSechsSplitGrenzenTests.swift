import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 1, Fälle aus der zweiten Durchsicht: Nach einem Split bleiben die
/// Grenzen zwischen den Käufen, wo sie waren. Ein Verkauf bis genau zu einer Kaufgrenze nimmt keinen Splitter des
/// nächsten Kaufs mit und lässt keinen zurück. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     gebuehr: Decimal = 0, steuer: Decimal = 0) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "KENNUNG-X", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: gebuehr,
                steuer: steuer, waehrung: "EUR", sparplan: false, produktart: .aktie)
}

private func split(_ iso: String, zusatz: Decimal, id: String = "SPLIT-TEST") -> Kapitalmassnahme {
    Kapitalmassnahme(id: id, zeit: zeit(iso), art: .split, vorgang: "SPLIT", kennung: "KENNUNG-X", menge: zusatz)
}

private func verbilligt(_ trades: [Trade]) -> [Trade.ID]? {
    Fehlermuster.pruefe(trades, zeitzone: utc, kontowaehrung: "EUR").first { $0.muster == .verbilligen }?.trades
}

private func dezimal(_ text: String) -> Decimal { Decimal(string: text)! }

/// Sechs Käufe zu je einem Stück an sechs Tagen, die ersten drei zu `frueh`, die letzten drei zu `spaet`. Dann
/// Zusammenlegung 3 zu 1 (aus 6 werden 2) und zwei Verkäufe zu je einem Stück.
private func sechsKaeufe(frueh: [Decimal], spaet: Decimal) -> Positionsbildung.Ergebnis {
    var buchungen = (0..<3).map { buchung("K\($0 + 1)", "2026-10-1\($0 + 2)T09:00:00", .buy, 1, zu: frueh[$0]) }
    buchungen += (3..<6).map { buchung("K\($0 + 1)", "2026-10-1\($0 + 2)T09:00:00", .buy, 1, zu: spaet) }
    buchungen.append(buchung("S1", "2026-10-21T10:00:00", .sell, 1, zu: 310))
    buchungen.append(buchung("S2", "2026-10-22T10:00:00", .sell, 1, zu: 310))
    return Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-20T00:00:00", zusatz: -4)])
}

/// K1 bis K3 zu 100, K4 bis K6 zu 90. S1 nimmt genau K1 bis K3, S2 beginnt mit K4 (270 je neuem Stück gegen 300):
/// Verbilligen. Vorher trug ein Kauf den Ausgleich der Rundung, S1 ließ ein Zehnmilliardstel von K3 zurück, und
/// S2 begann damit: eröffnet am Tag von K3, kein Treffer.
@Test func r6G4VerkaufBisZurKaufgrenzeNimmtKeinenSplitterMit() {
    let bildung = sechsKaeufe(frueh: [100, 100, 100], spaet: 90)
    let beginn: [Date] = bildung.trades.map(\.openTime)
    #expect(beginn == [zeit("2026-10-12T09:00:00"), zeit("2026-10-15T09:00:00")])
    let lose: [[Date]] = bildung.trades.map { ($0.lose ?? []).map(\.zeit) }
    #expect(lose.map(\.count) == [3, 3], "Lose \(lose)")
    let lots: [Decimal] = bildung.trades.map(\.lots), netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(lots == [1, 1])
    #expect(netto == [10, 40], "Netto \(netto)")
    #expect(bildung.offen.isEmpty && bildung.reste.isEmpty && bildung.ohneBestand.isEmpty)
    #expect(verbilligt(bildung.trades) == ["S2"], "Verbilligen meldet \(verbilligt(bildung.trades) ?? [])")
}

/// Gegenrichtung: K3 zu 95, K4 bis K6 zu 110. S2 beginnt mit K4 (330 gegen 300): kein Verbilligen. Vorher begann
/// S2 mit dem Splitter von K3 (285) und wurde gemeldet. Seit Kern 0.66.0 wird jeder Kauf beurteilt (Doc 02
/// Nr. 106): K3 zu 95 liegt unter den 100 von K1 und K2 und steht hinter S1; S1 ist ein Treffer, S2 weiter keiner.
/// Mit K3 zu 100 gibt es keinen.
@Test func r6G4SplitterMeldetKeinVerbilligen() {
    let bildung = sechsKaeufe(frueh: [100, 100, 95], spaet: 110)
    let beginn: [Date] = bildung.trades.map(\.openTime)
    #expect(beginn == [zeit("2026-10-12T09:00:00"), zeit("2026-10-15T09:00:00")])
    #expect(verbilligt(bildung.trades) == ["S1"], "Verbilligen meldet \(verbilligt(bildung.trades) ?? [])")
    let gleich = sechsKaeufe(frueh: [100, 100, 100], spaet: 110).trades
    #expect(verbilligt(gleich) == nil, "Verbilligen meldet \(verbilligt(gleich) ?? [])")
}

/// Die Stückzahl je Kauf folgt den Grenzen: Nach jedem Kauf steht die Summe bis dahin mal Faktor, auf zehn Stellen
/// gerundet. Drei Drittel sind zusammen genau eins, sechs genau zwei.
@Test func r6G4StueckzahlFolgtDenGrenzen() {
    let kaeufe = (1...6).map { buchung("K\($0)", "2026-10-12T09:0\($0):00", .buy, 1, zu: 3) }
    let mengen: [Decimal] = Positionsbildung.teile([kaeufe], zusatz: -4)[0].map(\.menge)
    let grenzen: [Decimal] = mengen.indices.map { mengen[...$0].reduce(0, +) }
    #expect(grenzen == ["0.3333333333", "0.6666666667", "1", "1.3333333333", "1.6666666667", "2"].map(dezimal))
    // Je zwei Stück werden zwei Drittel: Die Grenzen liegen bei 0,6666666667, 1,3333333333 und 2.
    let zwei = (1...3).map { buchung("K\($0)", "2026-10-12T09:0\($0):00", .buy, 2, zu: 3) }
    let zweier: [Decimal] = Positionsbildung.teile([zwei], zusatz: -4)[0].map(\.menge)
    #expect(zweier == ["0.6666666667", "0.6666666666", "0.6666666667"].map(dezimal))
}

/// Elf kleine Käufe zum selben Kurs nach einem größeren, der vor der Zusammenlegung verkauft wird: K0 ein Stück,
/// K1 bis K11 je 0,1 Stück, alle zu 100. Aus 1,1 werden 0,3666666667. Kein Verbilligen. Vorher sammelte ein Kauf
/// den Ausgleich aller elf Rundungen und stand um mehr als ein Hundertmillionstel billiger da.
@Test func r6G5VieleKleineKaeufeZumSelbenKurs() {
    var buchungen = [buchung("K0", "2026-10-12T09:00:00", .buy, 1, zu: 100)]
    buchungen += (1...11).map { buchung("K\($0)", "2026-10-12T10:\($0 + 10):00", .buy, dezimal("0.1"), zu: 100) }
    buchungen.append(buchung("S1", "2026-10-12T12:00:00", .sell, 1, zu: 105))
    buchungen.append(buchung("S2", "2026-10-14T10:00:00", .sell, dezimal("0.3666666667"), zu: 310))
    let massnahme = split("2026-10-13T00:00:00", zusatz: dezimal("-0.7333333333"))
    let bildung = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [massnahme])
    let lots: [Decimal] = bildung.trades.map(\.lots)
    #expect(lots == [1, dezimal("0.3666666667")])
    #expect(bildung.offen.isEmpty && bildung.reste.isEmpty && bildung.ohneBestand.isEmpty)
    #expect(verbilligt(bildung.trades) == nil, "Verbilligen meldet \(verbilligt(bildung.trades) ?? [])")
}

/// Zwei Splits nacheinander über `bilde`: K1 zu 100, K2 zu 110, K1 verkauft, Split 1 zu 2, Split 1 zu 3, dann der
/// Verkauf der sechs neuen Stücke. K2 kostet je heutigem Stück 18,33, K1 16,67: kein Verbilligen. Mit K2 zu 90
/// (15 gegen 16,67): Verbilligen.
@Test func r6G5ZweiSplitsNacheinander() {
    func trades(k2: Decimal) -> [Trade] {
        let buchungen = [
            buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-12T10:00:00", .buy, 1, zu: k2),
            buchung("S1", "2026-10-12T11:00:00", .sell, 1, zu: 105), buchung("S2", "2026-10-16T10:00:00", .sell, 6, zu: 20)]
        let massnahmen = [split("2026-10-13T00:00:00", zusatz: 1, id: "SPLIT-TEST-1"),
                          split("2026-10-14T00:00:00", zusatz: 4, id: "SPLIT-TEST-2")]
        return Positionsbildung.bilde(buchungen, kapitalmassnahmen: massnahmen).trades
    }
    let teurer = trades(k2: 110)
    let faktoren: [Decimal?] = teurer.map(\.splitfaktor)
    #expect(faktoren == [6, nil])
    #expect(verbilligt(teurer) == nil, "Verbilligen meldet \(verbilligt(teurer) ?? [])")
    #expect(verbilligt(trades(k2: 90)) == ["S2"])
}

/// Gebühr und Steuer der Käufe bleiben über den Split erhalten: drei Käufe mit je 1 Gebühr und 0,5 Steuer,
/// Zusammenlegung 3 zu 1, ein Verkauf des einen Stücks.
@Test func r6G4GebuehrUndSteuerBleiben() {
    var buchungen = (1...3).map {
        buchung("K\($0)", "2026-10-12T09:0\($0):00", .buy, 1, zu: 100, gebuehr: -1, steuer: dezimal("-0.5"))
    }
    buchungen.append(buchung("S1", "2026-10-14T10:00:00", .sell, 1, zu: 330, gebuehr: -2))
    let trades = Positionsbildung.bilde(buchungen, kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: -2)]).trades
    let gebuehr: [Decimal] = trades.map(\.commission), steuer: [Decimal] = trades.map(\.taxes)
    let ergebnis: [Decimal] = trades.map(\.profit)
    #expect(gebuehr == [-5])
    #expect(steuer == [dezimal("-1.5")])
    #expect(ergebnis == [30])
}
