import Foundation
import Testing
@testable import TradingCore

/// Befunde der ChatGPT-Gegenprüfung vom 22.12.2026 am Rechenkern (06, 07, 08, 09, 10, 11, 04, 16), als Tests.
/// Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let berlin = TimeZone(identifier: "Europe/Berlin")!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

/// Kauf-Trade mit Ergebnis und, wenn angegeben, Risiko aus dem Stop (Wert je Punkt 1).
private func handel(_ id: String, _ symbol: String = "DE40", von: String, bis: String, ergebnis: Decimal,
                    risiko: Decimal? = nil, einstieg: Decimal = 100) -> Trade {
    var t = Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(von), closeTime: zeit(bis),
                  openPrice: einstieg, closePrice: einstieg + ergebnis, stopLoss: risiko.map { einstieg - $0 },
                  profit: ergebnis)
    t.wertJePunkt = 1
    return t
}

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, gebuehr: Decimal = 0) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "DE0007164600", name: "SAP", seite: .buy, menge: menge,
                preis: preis, betrag: -menge * preis, gebuehr: gebuehr, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, gebuehr: Decimal = 0) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "DE0007164600", name: "SAP", seite: .sell, menge: menge,
                preis: preis, betrag: menge * preis, gebuehr: gebuehr, waehrung: "EUR")
}

private func mitStop(_ trades: [Trade], _ stop: Decimal) -> [Trade] {
    trades.map { t in
        var kopie = t
        kopie.stopLoss = stop
        return kopie
    }
}

// MARK: 06 Verlustgrenze bleibt nach einem späteren Gewinn erreicht

@Test func monatsgrenzeBleibtNachSpaeteremGewinnErreicht() {
    let regeln = Handelsregeln(maxMonatsverlust: 100)
    let trades = [handel("A", von: "2026-10-05T08:00:00Z", bis: "2026-10-05T09:00:00Z", ergebnis: -120),
                  handel("B", von: "2026-10-06T08:00:00Z", bis: "2026-10-06T09:00:00Z", ergebnis: 50),
                  // Saldo des Monats jetzt −70: Die Grenze war am 05.10. erreicht und gilt bis Monatsende.
                  handel("C", von: "2026-10-07T08:00:00Z", bis: "2026-10-07T09:00:00Z", ergebnis: 10),
                  handel("D", von: "2026-11-02T08:00:00Z", bis: "2026-11-02T09:00:00Z", ergebnis: 10)]
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: berlin)) == ["B monatsverlust", "C monatsverlust"])
}

@Test func tagesgrenzeBleibtNachSpaeteremGewinnErreicht() {
    let regeln = Handelsregeln(maxTagesverlust: 100)
    let trades = [handel("A", von: "2026-10-15T08:00:00Z", bis: "2026-10-15T08:30:00Z", ergebnis: -120),
                  handel("B", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T09:30:00Z", ergebnis: 50),
                  handel("C", von: "2026-10-15T10:00:00Z", bis: "2026-10-15T10:30:00Z", ergebnis: 5),
                  handel("D", von: "2026-10-16T08:00:00Z", bis: "2026-10-16T08:30:00Z", ergebnis: 5)]
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: berlin)) == ["B tagesverlust", "C tagesverlust"])
}

@Test func monatsgrenzeOhneUhrzeitZaehltDenTagAlsEinenSchritt() {
    // Zwei Buchungen nur mit Datum am selben Tag: Ihre Reihenfolge ist unbekannt, also zählt der Tag als Summe.
    // −120 und +50 ergeben −70; die Grenze von 100 war nicht sicher erreicht.
    let regeln = Handelsregeln(maxMonatsverlust: 100)
    func buchung(_ id: String, _ tag: String, _ ergebnis: Decimal) -> Trade {
        Trade(id: id, symbol: id, side: .buy, lots: 1, openTime: zeit(tag), closeTime: zeit(tag), openPrice: 100,
              closePrice: 100 + ergebnis, profit: ergebnis, nurDatum: true)
    }
    let trades = [buchung("A", "2026-10-05T00:00:00Z", -120), buchung("B", "2026-10-05T00:00:00Z", 50),
                  buchung("C", "2026-10-07T00:00:00Z", 10)]
    #expect(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: berlin).isEmpty)
}

// MARK: 07 Offene Positionen zählen bei Tages-, Setup- und Verlustgrenzen mit

@Test func offenePositionZaehltBeiTagesSetupUndVerlustgrenzen() {
    let regeln = Handelsregeln(maxTagesverlust: 50, maxTradesJeTag: 1, stoppNachVerlusten: 1, maxMonatsverlust: 50)
    let a = handel("A", von: "2026-10-15T08:00:00Z", bis: "2026-10-15T09:00:00Z", ergebnis: -60)
    let offen = [OffenerTrade(id: "O1", openTime: zeit("2026-10-15T10:00:00Z"))]
    let karten = [Setup(name: "Day", maxTradesJeTag: 1)]
    let setups = ["A": "Day", "O1": "day"]
    let jetzt = zeit("2026-10-15T12:00:00Z")
    let verstoesse = Regelpruefung.pruefe([a], regeln: regeln, zeitzone: berlin, setups: setups, playbook: karten,
                                          offene: offen, jetzt: jetzt)
    #expect(kurz(verstoesse) == ["O1 tradesJeTag", "O1 tagesverlust", "O1 stoppNachVerlusten", "O1 tradesJeSetup",
                                 "O1 monatsverlust"])
    let staende = Regelpruefung.tagesstaende([a], regeln: regeln, zeitzone: berlin, setups: setups, playbook: karten,
                                             offene: offen, jetzt: jetzt)
    #expect(staende.count == 1 && staende.first?.trades == 2)
}

@Test func offenePositionAlleinErgibtEinenTagesstand() {
    // Ohne geschlossenen Trade gab es keinen Tagesstand; die Ampel blieb leer, obwohl eine Position offen ist.
    let offen = [OffenerTrade(id: "O1", openTime: zeit("2026-10-15T10:00:00Z"))]
    let staende = Regelpruefung.tagesstaende([], regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: berlin,
                                             offene: offen, jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(staende.map(\.trades) == [1])
    #expect(staende.first?.netto == 0)
}

@Test func offenerRestEinesTeilverkaufsIstKeinZweiterTradeDesTages() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T08:00:00Z", menge: 10, preis: 100),
                                          verkauf("S1", "2026-10-15T09:00:00Z", menge: 4, preis: 105)])
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let jetzt = zeit("2026-10-15T12:00:00Z")
    #expect(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: berlin, offene: offen, jetzt: jetzt).isEmpty)
    #expect(Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: berlin, offene: offen, jetzt: jetzt)
        .map(\.trades) == [1])
}

// MARK: 08 Nach einem Teilverkauf zählt nur noch das Risiko der offenen Stücke

@Test func teilverkaufBautOffenesRisikoAb() {
    // A: 10 Stück zu 100, Stop 90, Risiko 100. Um 10 Uhr gehen 6 Stück, um 12 Uhr die letzten 4.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T07:00:00Z", menge: 10, preis: 100),
                                          verkauf("S1", "2026-10-15T08:00:00Z", menge: 6, preis: 101),
                                          verkauf("S2", "2026-10-15T10:00:00Z", menge: 4, preis: 102)])
    let a = mitStop(bildung.trades, 90)
    #expect(a.map(\.stopRisiko) == [60, 40])
    // B um 9 Uhr mit Risiko 20: offen sind noch 4 Stück von A, also 40 + 20 = 60 von 100.
    let b = handel("B", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T09:30:00Z", ergebnis: 1, risiko: 20)
    let regeln = Handelsregeln(maxOffenesRisiko: 100)
    #expect(Regelpruefung.pruefe(a + [b], regeln: regeln, zeitzone: berlin).isEmpty)
    // Mit Risiko 61 sind es 101: Verstoß an B, nicht an A.
    let gross = handel("B", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T09:30:00Z", ergebnis: 1, risiko: 61)
    #expect(kurz(Regelpruefung.pruefe(a + [gross], regeln: regeln, zeitzone: berlin)) == ["B offenesRisiko"])
}

@Test func geplantesRisikoGiltJePositionNichtJeTeilverkauf() {
    // 10 Stück, zwei Teilverkäufe zu je 3, Rest 4 offen. Standard-Risiko 10 je Ticket ist das Risiko der Position.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T08:00:00Z", menge: 10, preis: 100),
                                          verkauf("S1", "2026-10-16T08:00:00Z", menge: 3, preis: 105),
                                          verkauf("S2", "2026-10-19T08:00:00Z", menge: 3, preis: 106)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(10) }
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in 10 })
    let regeln = Handelsregeln(maxOffenesRisiko: 15)
    let jetzt = zeit("2026-10-20T08:00:00Z")
    #expect(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: berlin, offene: offen, jetzt: jetzt).isEmpty)
    // Am 16.10. mittags sind 7 von 10 Stück offen: 7 von A plus 8 von B sind genau 15, kein Verstoß.
    let b = handel("B", von: "2026-10-16T10:00:00Z", bis: "2026-10-16T11:00:00Z", ergebnis: 1, risiko: 8)
    #expect(Regelpruefung.pruefe(trades + [b], regeln: regeln, zeitzone: berlin, offene: offen, jetzt: jetzt).isEmpty)
    let gross = handel("B", von: "2026-10-16T10:00:00Z", bis: "2026-10-16T11:00:00Z", ergebnis: 1, risiko: 9)
    #expect(kurz(Regelpruefung.pruefe(trades + [gross], regeln: regeln, zeitzone: berlin, offene: offen, jetzt: jetzt))
        == ["B offenesRisiko"])
}

// MARK: 09 Ein Nachkauf zählt ab seinem Kauf, nicht ab dem ersten Einstieg

@Test func nachkaufZaehltErstAbSeinemKauf() {
    // A: 1 Stück um 7 Uhr, Nachkauf 1 Stück um 9 Uhr, ein Verkauf beider um 10 Uhr, Stop 90: je Stück 10 Risiko.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T07:00:00Z", menge: 1, preis: 100),
                                          kauf("K2", "2026-10-15T09:00:00Z", menge: 1, preis: 100),
                                          verkauf("S1", "2026-10-15T10:00:00Z", menge: 2, preis: 110)])
    let a = mitStop(bildung.trades, 90)
    #expect(a.count == 1 && a.first?.stopRisiko == 20)
    // B von 8 bis 8:30 Uhr mit Risiko 10: Von A ist um 8 Uhr erst ein Stück gekauft, 10 + 10 = 20.
    let b = handel("B", von: "2026-10-15T08:00:00Z", bis: "2026-10-15T08:30:00Z", ergebnis: 1, risiko: 10)
    #expect(Regelpruefung.pruefe(a + [b], regeln: Handelsregeln(maxOffenesRisiko: 25), zeitzone: berlin).isEmpty)
    // Grenze 15: B überschreitet um 8 Uhr (20), der Nachkauf um 9 Uhr ebenfalls (20, B ist schon zu).
    #expect(kurz(Regelpruefung.pruefe(a + [b], regeln: Handelsregeln(maxOffenesRisiko: 15), zeitzone: berlin))
        == ["B offenesRisiko", "S1 offenesRisiko"])
    // Grenze 10: Schon der erste Kauf allein ist erlaubt (10), der Nachkauf nicht.
    #expect(kurz(Regelpruefung.pruefe(a, regeln: Handelsregeln(maxOffenesRisiko: 10), zeitzone: berlin))
        == ["S1 offenesRisiko"])
}

// MARK: 10 Zwei Tickets mit gleicher Eröffnung, aber anderem Einstiegskurs sind zwei Positionen

@Test func gleicheEroeffnungMitAnderemEinstiegskursSindZweiPositionen() {
    let a = handel("A", "X", von: "2026-10-15T07:00:00Z", bis: "2026-10-15T08:00:00Z", ergebnis: 5, einstieg: 100)
    let b = handel("B", "X", von: "2026-10-15T07:00:00Z", bis: "2026-10-15T09:00:00Z", ergebnis: 2, einstieg: 110)
    let regeln = Handelsregeln(maxOffenePositionen: 1)
    #expect(kurz(Regelpruefung.pruefe([a, b], regeln: regeln, zeitzone: berlin)) == ["B offenePositionen"])
    // Gleicher Einstiegskurs: Teilschließung eines Tickets (MetaTrader, XTB), weiter eine Position.
    let teil = handel("B", "X", von: "2026-10-15T07:00:00Z", bis: "2026-10-15T09:00:00Z", ergebnis: 2, einstieg: 100)
    #expect(Regelpruefung.pruefe([a, teil], regeln: regeln, zeitzone: berlin).isEmpty)
    #expect(Regelpruefung.pruefe([a, teil], regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: berlin).isEmpty)
}

@Test func offenerRestImAuszugGehoertZurTeilgeschlossenenPosition() {
    // MetaTrader: Teilschließung als eigenes Ticket, der Rest steht mit gleicher Eröffnung im Auszug.
    let teil = handel("T1", "DE40", von: "2026-10-15T07:00:00Z", bis: "2026-10-15T08:00:00Z", ergebnis: 5)
    let rest = OpenPosition(ticket: "T2", rohzeile: [], side: .buy, lots: 1, symbol: "DE40",
                            openTime: zeit("2026-10-15T07:00:00Z"), openPrice: 100, currentPrice: 101, commission: 0,
                            swap: 0, profit: 1)
    let offen = OffenerTrade.sammle(auszug: [rest], kaeufe: [], hand: [], geschlossen: [], geplant: { _ in nil })
    let regeln = Handelsregeln(maxTradesJeTag: 1, maxOffenePositionen: 1)
    #expect(Regelpruefung.pruefe([teil], regeln: regeln, zeitzone: berlin, offene: offen,
                                 jetzt: zeit("2026-10-15T12:00:00Z")).isEmpty)
}

// MARK: 11 Ohne Wechselkurs zählt das geplante Risiko beim offenen Risiko

@Test func ohneWechselkursZaehltDasGeplanteRisiko() {
    // A in USD ohne Kurs, geplantes Risiko 40 in Kontowährung; B in Euro mit 20 aus dem Stop. Grenze 50.
    var a = Trade(id: "A", symbol: "ETH", side: .buy, lots: 1, openTime: zeit("2026-10-15T07:00:00Z"),
                  closeTime: zeit("2026-10-15T13:00:00Z"), openPrice: 2000, closePrice: 2100, profit: 100,
                  waehrung: "USD")
    let b = handel("B", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T10:00:00Z", ergebnis: 1, risiko: 20)
    let regeln = Handelsregeln(maxOffenesRisiko: 50)
    func pruefe(_ trade: Trade) -> Set<String> {
        let angleich = Waehrungsangleich([trade, b], kontowaehrung: "EUR", kurse: nil)
        #expect(angleich.ohneKursIDs == ["A"])
        return kurz(Regelpruefung.pruefe(angleich, regeln: regeln, zeitzone: berlin))
    }
    #expect(pruefe(a.mitGeplantemRisiko(40)) == ["B offenesRisiko"])
    // Ein Stop in fremder Währung lässt sich ohne Kurs nicht umrechnen: Dann gilt ersatzweise das geplante Risiko.
    a.stopLoss = 1990
    #expect(pruefe(a.mitGeplantemRisiko(40)) == ["B offenesRisiko"])
    // Ohne geplantes Risiko bleibt der Betrag unbekannt und zählt nicht.
    #expect(pruefe(a).isEmpty)
}

// MARK: 04 Ausstieg auf dem Einstandskurs behält das Risiko aus dem Stop

@Test func ausstiegAufEinstandBehaeltDasStopRisiko() throws {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T08:00:00Z", menge: 10, preis: 100, gebuehr: -1),
                                          verkauf("S1", "2026-10-15T09:00:00Z", menge: 10, preis: 100, gebuehr: -1)])
    let trade = try #require(mitStop(bildung.trades, 95).first)
    #expect(trade.netProfit == -2)
    #expect(trade.stopRisiko == 50)
    #expect(trade.risikoAngenommen == false)
    #expect(trade.mitGeplantemRisiko(10).rMultiple == Decimal(string: "-0.04"))
    let regeln = Handelsregeln(maxRisikoJeTrade: 20)
    #expect(kurz(Regelpruefung.pruefe([trade], regeln: regeln, zeitzone: berlin)) == ["S1 risikoJeTrade"])
}

// MARK: 16 USD gekauft, USDT verkauft ist ein Bestand

@Test func kaufInUSDUndVerkaufInUSDTSchliessenEinePosition() throws {
    let kaufUSD = Ausfuehrung(id: "KTEST1", zeit: zeit("2026-03-06T09:00:00Z"), kennung: "ETH/USD", name: "ETH",
                              seite: .buy, menge: 1, preis: 2500, betrag: -2500, waehrung: "USD", produktart: .krypto)
    let verkaufUSDT = Ausfuehrung(id: "KTEST2", zeit: zeit("2026-03-06T10:00:00Z"), kennung: "ETH/USDT", name: "ETH",
                                  seite: .sell, menge: 1, preis: 2625, betrag: 2625, waehrung: "USDT",
                                  produktart: .krypto)
    let bildung = Positionsbildung.bilde([kaufUSD, verkaufUSDT])
    #expect(bildung.offen.isEmpty && bildung.ohneBestand.isEmpty)
    let trade = try #require(bildung.trades.first)
    #expect(bildung.trades.count == 1 && trade.profit == 125)
    let kurse = Referenzkurse(kurse: [Journaltag(jahr: 2026, monat: 3, tag: 6)!: ["USD": Decimal(string: "1.25")!]])
    #expect(Waehrungsangleich([trade], kontowaehrung: "EUR", kurse: kurse).trades.first?.netProfit == 100)
    // Euro und US-Dollar bleiben getrennte Bestände.
    let kaufEUR = Ausfuehrung(id: "KTEST3", zeit: zeit("2026-03-06T09:00:00Z"), kennung: "ETH/EUR", name: "ETH",
                              seite: .buy, menge: 1, preis: 2000, betrag: -2000, waehrung: "EUR", produktart: .krypto)
    let getrennt = Positionsbildung.bilde([kaufEUR, verkaufUSDT])
    #expect(getrennt.trades.isEmpty && getrennt.offen.count == 1 && getrennt.ohneBestand.count == 1)
}

// MARK: Export: neue Felder gehen mit, ältere Dateien bleiben lesbar

@Test func kaeufeHinterDemTradeUndOffeneMengeUeberstehenJSON() throws {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T07:00:00Z", menge: 1, preis: 100),
                                          kauf("K2", "2026-10-15T09:00:00Z", menge: 2, preis: 100),
                                          verkauf("S1", "2026-10-15T10:00:00Z", menge: 2, preis: 110)])
    let trade = try #require(bildung.trades.first)
    // Seit 0.36.0 mit dem Einstand je Stück des Kaufs (ChatGPT-Nachprüfung 23.12.2026, N5).
    // Seit 0.66.0 mit dem Anteil am gebuchten Betrag, wo nur ein Teil des Kaufs hinter dem Trade steht: eines von
    // zwei Stück aus K2.
    #expect(trade.lose == [Einstiegslos(zeit: zeit("2026-10-15T07:00:00Z"), menge: 1, preis: 100),
                           Einstiegslos(zeit: zeit("2026-10-15T09:00:00Z"), menge: 1, preis: 100,
                                        buchungen: Decimal(string: "0.5")!)])
    #expect(trade.wertJePunkt == 2)
    let gelesen = try JSONDecoder().decode(Trade.self, from: try JSONEncoder().encode(trade))
    #expect(gelesen == trade)

    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in 10 })
    #expect(offen.map(\.menge) == [1] && offen.map(\.risikoAngenommen) == [true])
    #expect(try JSONDecoder().decode([OffenerTrade].self, from: try JSONEncoder().encode(offen)) == offen)
    // Export vor 0.31.0: ohne Stückzahl und ohne Kennzeichen; ein Ticket ohne `lose` ist kein Trade aus Ausführungen.
    let alt = Data(#"[{"id":"O1","openTime":0,"nurDatum":false,"risiko":25}]"#.utf8)
    let alteOffene = try JSONDecoder().decode([OffenerTrade].self, from: alt)
    #expect(alteOffene.first?.menge == nil && alteOffene.first?.risikoAngenommen == nil)
    #expect(Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenesRisiko: 20), zeitzone: berlin, offene: alteOffene,
                                 jetzt: zeit("2026-10-15T12:00:00Z")).map(\.art) == [.offenesRisiko])
}
