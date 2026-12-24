import Foundation
import Testing
@testable import TradingCore

/// Restschwelle (Tim 23.12.2026, Doc 02 Nr. 82): Ein Rest, der nach einem Verkauf weniger als 5 Einheiten der
/// Handelswährung wert ist und weniger als 10 % des größten Bestands ausmacht, hält die Position nicht mehr offen.
/// Erfundene Buchungen.
private func rZeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let rUTC = TimeZone(secondsFromGMT: 0)!
private func rDez(_ text: String) -> Decimal { Decimal(string: text)! }
private func rKurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func rKauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "ETH") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: rZeit(iso), kennung: name + "/EUR", name: name, seite: .buy, menge: menge,
                preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR", produktart: .krypto)
}

private func rVerkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "ETH") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: rZeit(iso), kennung: name + "/EUR", name: name, seite: .sell, menge: menge,
                preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR", produktart: .krypto)
}

private func rOffene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

/// 1 ETH gekauft, 0,999 verkauft: Rest 0,001 ETH zu 2.100 = 2,10 €, 0,1 % des Bestands.
private let rErsteRunde = [rKauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
                           rVerkauf("S1", "2026-09-02T09:00:00Z", menge: rDez("0.999"), preis: 2100)]

// MARK: Der Rest hält die Position nicht offen

@Test func restUnterDerSchwelleIstKeineOffenePosition() {
    let bildung = Positionsbildung.bilde(rErsteRunde)
    #expect(bildung.trades.count == 1)
    #expect(bildung.offeneKaeufe.isEmpty)
    #expect(bildung.ohneBestand.isEmpty)
}

@Test func restKaufNachRestBeginntEineNeuePosition() {
    let k2 = rZeit("2026-10-01T10:00:00Z")
    let danach = [rKauf("K2", "2026-10-01T10:00:00Z", menge: 1, preis: 2200),
                  rVerkauf("S2", "2026-10-02T10:00:00Z", menge: rDez("0.5"), preis: 2300)]
    // Nach dem neuen Kauf ist nur er offen: Der Rest bleibt Rest und steht nicht wieder als eigener Kauf in der Liste.
    let nurKauf = Positionsbildung.bilde(rErsteRunde + [danach[0]])
    #expect(nurKauf.offeneKaeufe.map(\.kauf.id) == ["K2"])
    #expect(nurKauf.reste.map(\.id) == ["K1"])
    #expect(rOffene(nurKauf).map(\.id) == ["K2"])
    let bildung = Positionsbildung.bilde(rErsteRunde + danach)
    #expect(bildung.trades.map(\.id) == ["S1", "S2"])
    let erste = bildung.trades[0], zweite = bildung.trades[1]
    // Der zweite Verkauf braucht nach FIFO erst den Rest von K1 auf, dann K2. Er gehört trotzdem zur neuen Position:
    // eröffnet mit K2, ein Einstieg.
    #expect(zweite.openTime == k2)
    #expect(zweite.positionsbeginn == nil)
    #expect(zweite.lose?.map(\.zeit) == [k2])
    #expect(zweite.lose?.map(\.menge) == [rDez("0.5")])
    #expect(erste.positionsschluessel != zweite.positionsschluessel)
    // Das Geld bleibt bei FIFO: 0,001 zu 2.000 und 0,499 zu 2.200 kosten 1.099,80; verkauft für 1.150.
    #expect(erste.profit == rDez("99.9"))
    #expect(zweite.profit == rDez("50.2"))
    // Offen bleibt der Rest von K2, in der neuen Position.
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["K2"])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [rDez("0.501")])
    #expect(bildung.offeneKaeufe.map(\.positionsbeginn) == [k2])
}

@Test func restVerletztDieGrenzeOffenerPositionenNicht() {
    let bildung = Positionsbildung.bilde(rErsteRunde + [rKauf("B1", "2026-10-01T10:00:00Z", menge: rDez("0.01"),
                                                              preis: 60000, name: "BTC")])
    let regeln = Handelsregeln(maxOffenePositionen: 1)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: rUTC, offene: rOffene(bildung),
                                          jetzt: rZeit("2026-10-01T12:00:00Z"))
    // Beim Kauf von BTC ist von ETH nur noch der Rest da: keine zweite offene Position.
    #expect(rKurz(verstoesse) == [])
}

@Test func restTrenntVerlusteInFolgeJePosition() {
    // Zwei Verlustrunden in ETH am selben Tag, dazwischen bleibt nur der Rest. Das sind zwei Positionen und damit
    // zwei Verluste in Folge; der Kauf danach verstößt gegen „Stopp nach 2 Verlusten“.
    let bildung = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
                                          rVerkauf("S1", "2026-09-01T10:00:00Z", menge: rDez("0.999"), preis: 1900),
                                          rKauf("K2", "2026-09-01T11:00:00Z", menge: 1, preis: 1900),
                                          rVerkauf("S2", "2026-09-01T12:00:00Z", menge: rDez("1.001"), preis: 1800),
                                          rKauf("B1", "2026-09-01T13:00:00Z", menge: rDez("0.01"), preis: 60000,
                                                name: "BTC")])
    #expect(bildung.trades.map(\.id) == ["S1", "S2"])
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["B1"])
    let regeln = Handelsregeln(stoppNachVerlusten: 2)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: rUTC, offene: rOffene(bildung),
                                          jetzt: rZeit("2026-09-01T14:00:00Z"))
    #expect(rKurz(verstoesse) == ["B1 stoppNachVerlusten"])
}

@Test func restKleineGutschriftOeffnetDiePositionNichtNeu() {
    // Nach dem Verkauf kommt eine Gutschrift über 0,0005 ETH (1,10 €): Bestand 0,0015 ETH zu 2.200 = 3,30 €, weiter
    // unter der Schwelle. Erst der Kauf K2 beginnt eine neue Position.
    let k2 = rZeit("2026-10-01T10:00:00Z")
    let gutschrift = rKauf("G1", "2026-09-10T08:00:00Z", menge: rDez("0.0005"), preis: 2200)
    let mitGutschrift = Positionsbildung.bilde(rErsteRunde + [gutschrift])
    #expect(mitGutschrift.offeneKaeufe.isEmpty)
    let danach = [gutschrift, rKauf("K2", "2026-10-01T10:00:00Z", menge: 1, preis: 2200),
                  rVerkauf("S2", "2026-10-02T10:00:00Z", menge: rDez("1.0015"), preis: 2300)]
    let bildung = Positionsbildung.bilde(rErsteRunde + danach)
    #expect(bildung.trades.map(\.id) == ["S1", "S2"])
    #expect(bildung.trades[1].openTime == k2)
    #expect(bildung.trades[1].lose?.map(\.zeit) == [k2])
    #expect(bildung.offeneKaeufe.isEmpty)
    #expect(bildung.ohneBestand.isEmpty)
}

// MARK: Was offen bleibt

@Test func restUeberDerSchwelleBleibtOffen() {
    // 10 Stück zu 100 gekauft, 9 verkauft: Rest 100 €.
    let bildung = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 10, preis: 100),
                                          rVerkauf("S1", "2026-09-02T09:00:00Z", menge: 9, preis: 100)])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [1])
}

@Test func restKleinePositionZurHaelfteVerkauftBleibtOffen() {
    // 2 Stück zu 2 € gekauft, 1 verkauft: Rest 2 €, aber die halbe Position.
    let bildung = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 2, preis: 2),
                                          rVerkauf("S1", "2026-09-02T09:00:00Z", menge: 1, preis: 2)])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [1])
}

@Test func restGenauAufDerGrenzeBleibtOffen() {
    // Rest genau 5 € (5 % des Bestands): eine Order über 5 ist noch möglich.
    let wert = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1),
                                       rVerkauf("S1", "2026-09-02T09:00:00Z", menge: 95, preis: 1)])
    #expect(wert.offeneKaeufe.map(\.kauf.menge) == [5])
    // Rest 0,40 €, aber genau 10 % des Bestands.
    let anteil = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 10, preis: rDez("0.4")),
                                         rVerkauf("S1", "2026-09-02T09:00:00Z", menge: 9, preis: rDez("0.4"))])
    #expect(anteil.offeneKaeufe.map(\.kauf.menge) == [1])
}

@Test func restWirdSpaeterAlleinVerkauft() {
    // Der Rest geht später für sich weg: Der Verkauf gehört zur alten Position und findet seinen Kauf.
    let bildung = Positionsbildung.bilde(rErsteRunde + [rVerkauf("S2", "2026-09-20T09:00:00Z", menge: rDez("0.001"),
                                                              preis: 2150)])
    #expect(bildung.trades.map(\.id) == ["S1", "S2"])
    #expect(bildung.trades[0].positionsschluessel == bildung.trades[1].positionsschluessel)
    #expect(bildung.trades[1].profit == rDez("0.15"))
    #expect(bildung.offeneKaeufe.isEmpty)
    #expect(bildung.ohneBestand.isEmpty)
}

// MARK: Liste der Reste, Schalter und Split

@Test func restStehtInDerEigenenListe() {
    let bildung = Positionsbildung.bilde(rErsteRunde)
    #expect(bildung.reste.map(\.id) == ["K1"])
    #expect(bildung.reste.map(\.menge) == [rDez("0.001")])
    #expect(bildung.reste.map(\.betrag) == [-2])
}

@Test func restOhneSchwelleBleibtAllesWieBisher() {
    let danach = [rKauf("K2", "2026-10-01T10:00:00Z", menge: 1, preis: 2200),
                  rVerkauf("S2", "2026-10-02T10:00:00Z", menge: rDez("0.5"), preis: 2300)]
    // Wie bis Kern 0.37.0: Der Rest hält die Position offen, der zweite Verkauf gehört zu ihr.
    let ohne = Positionsbildung.bilde(rErsteRunde + danach, rest: .keine)
    #expect(ohne.reste.isEmpty)
    #expect(ohne.trades[0].positionsschluessel == ohne.trades[1].positionsschluessel)
    #expect(ohne.trades[1].openTime == rZeit("2026-09-01T09:00:00Z"))
    // Das Geld ist mit und ohne Schwelle dasselbe: Ergebnis je Verkauf und Einstand des offenen Rests.
    let mit = Positionsbildung.bilde(rErsteRunde + danach)
    #expect(mit.trades.map(\.profit) == ohne.trades.map(\.profit))
    #expect(mit.offeneKaeufe.map(\.kauf.betrag).reduce(0, +) == ohne.offeneKaeufe.map(\.kauf.betrag).reduce(0, +))
}

@Test func restNachUmgekehrtemSplitMisstAmNeuenBestand() {
    // 100 Stück zu 0,10 €, umgekehrter Split auf 10 Stück, 8,5 verkauft: Rest 1,5 Stück zu 1 € = 1,50 €, aber 15 %
    // des Bestands von 10 Stück. Gemessen an den alten 100 Stück wären es 1,5 %.
    let split = Kapitalmassnahme(id: "SPLIT-TEST", zeit: rZeit("2026-09-05T00:00:00Z"), art: .split, vorgang: "SPLIT",
                                 kennung: "ETH/EUR", menge: -90)
    let bildung = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: rDez("0.1")),
                                          rVerkauf("S1", "2026-09-10T09:00:00Z", menge: rDez("8.5"), preis: 1)],
                                         kapitalmassnahmen: [split])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [rDez("1.5")])
    #expect(bildung.reste.isEmpty)
}

@Test func restKaufOhneKursBeginntEineNeuePosition() {
    // Ein Zugang ohne Kurs und ohne Betrag lässt sich nicht bewerten. Er zählt als Kauf und öffnet neu.
    let zugang = Ausfuehrung(id: "Z1", zeit: rZeit("2026-09-10T08:00:00Z"), kennung: "ETH/EUR", name: "ETH",
                             seite: .buy, menge: rDez("0.5"), preis: 0, betrag: 0, gebuehr: 0, waehrung: "EUR",
                             produktart: .krypto)
    let bildung = Positionsbildung.bilde(rErsteRunde + [zugang])
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["Z1"])
    #expect(bildung.offeneKaeufe.map(\.positionsbeginn) == [rZeit("2026-09-10T08:00:00Z")])
    #expect(bildung.reste.map(\.id) == ["K1"])
}

@Test func restOhneVerkaufskursBleibtOffen() {
    // Ausbuchung zu 0 (wertloser Verfall eines Teils): Der Rest lässt sich nicht bewerten und bleibt offen.
    let bildung = Positionsbildung.bilde([rKauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1),
                                          rVerkauf("S1", "2026-09-02T09:00:00Z", menge: 95, preis: 0)])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [5])
    #expect(bildung.reste.isEmpty)
}

@Test func restWirdZumKursDesKaufsNeuBewertet() {
    // Der Rest von 0,001 ETH war beim Verkauf 2,10 € wert. Bei einem Kurs von 10.000 sind 0,0015 ETH 15 €:
    // Schon die kleine Gutschrift hebt den Bestand über die Schwelle und beginnt eine neue Position.
    let gutschrift = rKauf("G1", "2027-03-01T08:00:00Z", menge: rDez("0.0005"), preis: 10000)
    let bildung = Positionsbildung.bilde(rErsteRunde + [gutschrift])
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["G1"])
    #expect(bildung.offeneKaeufe.map(\.positionsbeginn) == [rZeit("2027-03-01T08:00:00Z")])
    #expect(bildung.reste.map(\.id) == ["K1"])
}

@Test func restTeilverkaufNachNeuemKaufGehoertZurNeuenPosition() {
    // Nach dem neuen Kauf geht ein halber Rest weg. Der Verkauf braucht nach FIFO nur den Rest auf, gehört aber zur
    // neuen Position: eröffnet mit K2.
    let k2 = rZeit("2026-10-01T10:00:00Z")
    let danach = [rKauf("K2", "2026-10-01T10:00:00Z", menge: 1, preis: 2200),
                  rVerkauf("S2", "2026-10-02T10:00:00Z", menge: rDez("0.0005"), preis: 2300)]
    let bildung = Positionsbildung.bilde(rErsteRunde + danach)
    let zweite = bildung.trades[1]
    #expect(zweite.openTime == k2)
    #expect(zweite.positionsbeginn == nil)
    #expect(zweite.lose?.map(\.zeit) == [k2])
    #expect(zweite.positionsschluessel != bildung.trades[0].positionsschluessel)
    // Einstand weiter aus dem alten Kauf: 0,0005 zu 2.000 = 1,00; verkauft für 1,15.
    #expect(zweite.profit == rDez("0.15"))
    #expect(bildung.reste.map(\.menge) == [rDez("0.0005")])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [1])
}

@Test func restNachZweiterRundeIstWiederRest() {
    // Zweite Runde: 1 ETH gekauft, 1 ETH verkauft. Der Verkauf braucht den alten Rest und 0,999 aus K2 auf; übrig
    // bleiben 0,001 ETH aus K2 zu 2.300 = 2,30 €: wieder nur ein Rest.
    let danach = [rKauf("K2", "2026-10-01T10:00:00Z", menge: 1, preis: 2200),
                  rVerkauf("S2", "2026-10-02T10:00:00Z", menge: 1, preis: 2300)]
    let bildung = Positionsbildung.bilde(rErsteRunde + danach)
    #expect(bildung.offeneKaeufe.isEmpty)
    #expect(bildung.reste.map(\.id) == ["K2"])
    #expect(bildung.reste.map(\.menge) == [rDez("0.001")])
}

@Test func restGutschriftAufDenRestIstKeinEinstieg() {
    // Gutschrift auf den Rest, später geht alles zusammen weg. Der Verkauf gehört zur alten Position und bringt
    // keinen neuen Einstieg am Tag der Gutschrift: Sie trägt die Kaufzeit des Rests.
    let k1 = rZeit("2026-09-01T09:00:00Z")
    let danach = [rKauf("G1", "2026-09-10T08:00:00Z", menge: rDez("0.0005"), preis: 2200),
                  rVerkauf("S2", "2026-09-20T09:00:00Z", menge: rDez("0.0015"), preis: 2150)]
    let bildung = Positionsbildung.bilde(rErsteRunde + danach)
    let zweite = bildung.trades[1]
    #expect(zweite.openTime == k1)
    #expect(zweite.lose?.map(\.zeit) == [k1])
    #expect(zweite.positionsschluessel == bildung.trades[0].positionsschluessel)
    let einstiege = Regelpruefung.Einstieg.alle(bildung.trades, offene: rOffene(bildung),
                                                kalender: Tiefenanalyse.kalender(TimeZone(secondsFromGMT: 0)!))
    #expect(Set(einstiege.map(\.openTime)) == [k1])
    // Einstand 0,001 zu 2.000 und 0,0005 zu 2.200 = 3,10; verkauft für 3,225.
    #expect(zweite.profit == rDez("0.125"))
    #expect(bildung.reste.isEmpty)
    #expect(bildung.offeneKaeufe.isEmpty)
}

@Test func restGibtEsNurNachEinemVerkauf() {
    // Ein Kleinstbestand nur aus einer Gutschrift, ohne Verkauf davor, bleibt eine offene Position.
    let bildung = Positionsbildung.bilde([rKauf("G1", "2026-09-10T08:00:00Z", menge: rDez("0.0005"), preis: 2200)])
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["G1"])
    #expect(bildung.reste.isEmpty)
}
