import Foundation
import Testing
@testable import TradingCore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D4 bis D6 am Rechenkern: Verluste in Folge über
/// zwei Tage und das offene Risiko je Kauf. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X",
                  nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-" + name, name: name, seite: .buy,
                menge: menge, preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "KENNUNG-" + name, name: name, seite: .sell,
                menge: menge, preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func mitStop(_ trades: [Trade], _ stop: Decimal) -> [Trade] {
    trades.map { t in
        var kopie = t
        kopie.stopLoss = stop
        return kopie
    }
}

private func offene(_ bildung: Positionsbildung.Ergebnis, geplant: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in geplant })
}

// MARK: D4 Verluste in Folge: Teilverkäufe einer Position über zwei Tage

/// X: zwei Käufe am 14.10., ein Verkauf am 14.10. zu `erster`, einer am 15.10. um 09:00 zu `zweiter`. Danach geht
/// Y um 10:00 auf und bleibt offen.
private func zweiTage(erster: Decimal, zweiter: Decimal) -> Positionsbildung.Ergebnis {
    Positionsbildung.bilde([kauf("K1", "2026-10-14T09:00:00Z", menge: 1, preis: 100),
                            kauf("K2", "2026-10-14T10:00:00Z", menge: 1, preis: 110),
                            verkauf("S1", "2026-10-14T11:00:00Z", menge: 1, preis: erster),
                            verkauf("S2", "2026-10-15T09:00:00Z", menge: 1, preis: zweiter),
                            kauf("KY", "2026-10-15T10:00:00Z", menge: 1, preis: 50, name: "Y")])
}

@Test func d4VerlustserieZaehltDiePositionUeberZweiTage() {
    // Position X: +20 am 14.10., −10 am 15.10., zusammen +10. Kein Verlust vor dem Kauf von Y.
    let bildung = zweiTage(erster: 120, zweiter: 100)
    let regeln = Handelsregeln(stoppNachVerlusten: 1)
    let jetzt = zeit("2026-10-15T11:00:00Z")
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                          jetzt: jetzt)
    #expect(kurz(verstoesse) == [])
    // Der Tagesstand zählt genauso; das realisierte Ergebnis des 15.10. bleibt −10.
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                             jetzt: jetzt)
    #expect(staende.map(\.verlusteInFolge) == [0, 0])
    #expect(staende.map(\.netto) == [20, -10])
}

@Test func d4VerlustDerPositionZaehltAuchNachGewinnAmLetztenTag() {
    // Umgekehrt: −20 am 14.10., +10 am 15.10., zusammen −10. Die Position ist ein Verlust, Y verstößt.
    let bildung = zweiTage(erster: 80, zweiter: 120)
    let regeln = Handelsregeln(stoppNachVerlusten: 1)
    let jetzt = zeit("2026-10-15T11:00:00Z")
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                          jetzt: jetzt)
    #expect(kurz(verstoesse) == ["KY stoppNachVerlusten"])
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                             jetzt: jetzt)
    #expect(staende.map(\.verlusteInFolge) == [1, 1])
}

// MARK: D5 Risiko aus dem Stop je Kauf, auch wenn der Durchschnitt auf dem Stop liegt

@Test func d5StopRisikoDesErstenKaufsBleibtAuchBeiDurchschnittAufDemStop() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 1, preis: 120),
                                          kauf("K2", "2026-10-15T11:00:00Z", menge: 1, preis: 80),
                                          verkauf("S", "2026-10-15T12:00:00Z", menge: 2, preis: 125)])
    let trades = mitStop(bildung.trades, 100)
    // 09:00: ein Stück zu 120, Stop 100: 20 € Risiko, Grenze 15.
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 15), zeitzone: utc)
    #expect(kurz(verstoesse) == ["S offenesRisiko"])
    // Mit der Grenze 25 bleibt es ohne Verstoß: Der Kauf unter dem Stop erhöht das Risiko nicht.
    #expect(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 25), zeitzone: utc).isEmpty)
}

@Test func d5StopRisikoRechnetJedenKaufMitSeinemKurs() {
    // 2 Stück zu 110 und 1 Stück zu 130, Stop 100: 2 × 10 = 20 ab 09:00, mit dem Nachkauf 20 + 30 = 50.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 2, preis: 110),
                                          kauf("K2", "2026-10-15T11:00:00Z", menge: 1, preis: 130),
                                          verkauf("S", "2026-10-15T12:00:00Z", menge: 3, preis: 140)])
    let trades = mitStop(bildung.trades, 100)
    #expect(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 50), zeitzone: utc).isEmpty)
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 49), zeitzone: utc)
    #expect(kurz(verstoesse) == ["S offenesRisiko"])
    #expect(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 19), zeitzone: utc).count == 1)
}

// MARK: D6 Der Plan gilt je Position, auch wenn er an einem Teil mit Stop steht

@Test func d6PlanAmTeilMitStopGiltFuerDenRest() {
    let bildung = Positionsbildung.bilde([kauf("K", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          verkauf("S", "2026-10-15T10:00:00Z", menge: 6, preis: 110)])
    let trades = mitStop(bildung.trades, 95).map { $0.mitGeplantemRisiko(100) }
    let offen = offene(bildung)
    let jetzt = zeit("2026-10-15T11:00:00Z")
    // 09:00: 6 Stück mit Stop 6 × 5 = 30 €, 4 Stück mit Plan 4/10 × 100 = 40 €, zusammen 70 € über der Grenze 60.
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 60), zeitzone: utc,
                                          offene: offen, jetzt: jetzt)
    #expect(kurz(verstoesse) == ["S offenesRisiko", "K offenesRisiko"])
    // Nach dem Verkauf bleiben die 40 € des Rests, und er zählt nicht als „ohne Risiko“.
    #expect(Regelpruefung.offenesRisiko(trades, offene: offen, zeitzone: utc, jetzt: jetzt) == 40)
    #expect(Regelpruefung.offeneOhneRisiko(trades, offene: offen, zeitzone: utc, jetzt: jetzt) == 0)
}

@Test func d6PlanAmOffenenTicketMitStopGiltFuerDenVerkauftenTeil() throws {
    // Ticket mit Teilschließung: 6 Lots geschlossen ohne Stop und Plan, 4 Lots offen mit Stop 95 und Plan 100.
    let a = Trade(id: "A", symbol: "X", side: .buy, lots: 6, openTime: zeit("2026-10-15T09:00:00Z"),
                  closeTime: zeit("2026-10-15T10:00:00Z"), openPrice: 100, closePrice: 110, profit: 60)
    let b = OpenPosition(ticket: "B", rohzeile: [], side: .buy, lots: 4, symbol: "X",
                         openTime: zeit("2026-10-15T09:00:00Z"), openPrice: 100, stopLoss: 95, currentPrice: 105,
                         commission: 0, swap: 0, profit: 20)
    let offen = OffenerTrade.sammle(auszug: [b], kaeufe: [], hand: [], geschlossen: [], geplant: { _ in 100 })
    #expect(offen.map(\.risiko) == [20])
    #expect(offen.map(\.plan) == [100])
    let jetzt = zeit("2026-10-15T11:00:00Z")
    // 09:00: 4 Lots mit Stop 20 €, 6 Lots mit Plan 6/10 × 100 = 60 €, zusammen 80 € über der Grenze 70.
    let verstoesse = Regelpruefung.pruefe([a], regeln: Handelsregeln(maxOffenesRisiko: 70), zeitzone: utc,
                                          offene: offen, jetzt: jetzt)
    #expect(kurz(verstoesse) == ["A offenesRisiko", "B offenesRisiko"])
    #expect(Regelpruefung.offenesRisiko([a], offene: offen, zeitzone: utc, jetzt: jetzt) == 20)
    // Der Plan steht in der Exportdatei; eine Datei vor 0.40.0 hat das Feld nicht.
    let gelesen = try JSONDecoder().decode([OffenerTrade].self, from: try JSONEncoder().encode(offen))
    #expect(gelesen == offen)
    let alt = try JSONDecoder().decode(OffenerTrade.self, from: Data(#"{"id":"B","openTime":0,"nurDatum":false}"#.utf8))
    #expect(alt.plan == nil)
}

// MARK: Nachkauf und Eröffnung einer anderen Position zur selben Zeit

@Test func nachkaufZaehltEineZurSelbenZeitEroeffnetePositionNichtAlsSchonOffen() {
    // X seit dem 14.10., am 15.10. nur mit Datum ein Nachkauf in X und die Eröffnung von Y. Je Kauf 80 € geplant,
    // Grenze 100. Beim Nachkauf zählt Y nicht als schon offen (X trägt 80), bei der Eröffnung von Y zählt X ganz
    // (80 + 80): Der Verstoß steht einmal, an Y.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-14T09:00:00Z", menge: 1, preis: 100),
                                          kauf("K2", "2026-10-15T00:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                          kauf("KY", "2026-10-15T00:00:00Z", menge: 1, preis: 50, name: "Y",
                                               nurDatum: true)])
    let verstoesse = Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenesRisiko: 100), zeitzone: utc,
                                          offene: offene(bildung, geplant: 80), jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(verstoesse) == ["KY offenesRisiko"])
}
