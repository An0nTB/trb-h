import Foundation
import Testing
@testable import TradingCore

/// Befunde der ChatGPT-Nachprüfung vom 23.12.2026 am Rechenkern (N2, N5, N6, N7, N8, N12, N23) und die Entscheidung
/// „ein Nachkauf zählt als weiterer Trade des Tages“ (Doc 02 Nr. 80), als Tests. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "SAP") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .buy, menge: menge,
                preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "SAP") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .sell, menge: menge,
                preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func mitStop(_ trades: [Trade], _ stop: Decimal) -> [Trade] {
    trades.map { t in
        var kopie = t
        kopie.stopLoss = stop
        return kopie
    }
}

/// Offene Käufe einer Positionsbildung für die Regelprüfung, mit demselben geplanten Risiko je Ticket.
private func offene(_ bildung: Positionsbildung.Ergebnis, geplant: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in geplant })
}

/// Ticket eines Brokers mit Ergebnis, Wert je Punkt 1.
private func ticket(_ id: String, von: String, bis: String, ergebnis: Decimal, stop: Decimal? = nil) -> Trade {
    var t = Trade(id: id, symbol: "TICKET-" + id, side: .buy, lots: 1, openTime: zeit(von), closeTime: zeit(bis),
                  openPrice: 100, closePrice: 100 + ergebnis, stopLoss: stop, profit: ergebnis)
    t.wertJePunkt = 1
    return t
}

// MARK: N2 Eine Position ist die durchgehende Haltezeit: Nachkauf und Teilverkauf gehören dazu

@Test func n2NachkaufUndTeilverkaufBleibenEinePosition() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S", "2026-10-15T11:00:00Z", menge: 15, preis: 120)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    let offen = offene(bildung, geplant: 100)
    let regeln = Handelsregeln(maxOffenePositionen: 1, maxOffenesRisiko: 100)
    let jetzt = zeit("2026-10-15T12:00:00Z")
    // 09:00: 50 von 100 (10 von 20 Stück). 10:00: 100. Nach dem Verkauf bleiben 5 von 20 Stück: 25.
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt)) == [])
    #expect(Regelpruefung.offenesRisiko(trades, offene: offen, zeitzone: utc, jetzt: jetzt) == 25)
}

@Test func n2ZweiVerkaeufeNachNachkaufBleibenEinePosition() {
    // Kauf, Nachkauf, dann zwei Verkäufe, die je genau einen Kauf aufbrauchen: durchgehend gehalten, eine Position.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S1", "2026-10-15T11:00:00Z", menge: 10, preis: 120),
                                          verkauf("S2", "2026-10-15T12:00:00Z", menge: 10, preis: 120)])
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc)) == [])
    // Der Bestand war leer, danach beginnt eine neue Position: Mit der ersten zusammen sind es nie zwei.
    let danach = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                         verkauf("S1", "2026-10-15T10:00:00Z", menge: 10, preis: 120),
                                         kauf("K2", "2026-10-15T11:00:00Z", menge: 10, preis: 110),
                                         verkauf("S2", "2026-10-15T12:00:00Z", menge: 10, preis: 120)])
    #expect(Set(danach.trades.map(\.positionsschluessel)).count == 2)
}

@Test func n2VerlustEinerPositionMitNachkaufZaehltEinmal() {
    // Zwei Verkäufe einer Position im Verlust sind ein Verlust, nicht zwei in Folge.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S1", "2026-10-15T11:00:00Z", menge: 10, preis: 90),
                                          verkauf("S2", "2026-10-15T12:00:00Z", menge: 10, preis: 90)])
    let danach = ticket("B", von: "2026-10-15T13:00:00Z", bis: "2026-10-15T14:00:00Z", ergebnis: 1)
    let regeln = Handelsregeln(stoppNachVerlusten: 2)
    #expect(kurz(Regelpruefung.pruefe(bildung.trades + [danach], regeln: regeln, zeitzone: utc)) == [])
    #expect(kurz(Regelpruefung.pruefe(bildung.trades + [danach], regeln: Handelsregeln(stoppNachVerlusten: 1),
                                      zeitzone: utc)) == ["B stoppNachVerlusten"])
}

@Test func n2OffenerNachkaufGehoertZurPosition() {
    // Beide Käufe noch offen: eine Position, ihr Plan gilt einmal.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-16T10:00:00Z", menge: 10, preis: 110)])
    let offen = offene(bildung, geplant: 100)
    let jetzt = zeit("2026-10-16T12:00:00Z")
    let regeln = Handelsregeln(maxOffenePositionen: 1, maxOffenesRisiko: 100)
    #expect(kurz(Regelpruefung.pruefe([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt)) == [])
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: jetzt) == 100)
    // Vor dem Nachkauf trug die Position nur die Hälfte ihrer heutigen Stücke.
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: zeit("2026-10-15T12:00:00Z")) == 50)
}

@Test func n2KaeufeOhneNamenUeberZweiPaareSindEinePosition() {
    // Ohne Namen heißt der Trade nach seiner Kennung: ETH über ETH/USD und ETH/USDT gekauft bleibt eine Position.
    func eth(_ id: String, _ iso: String, _ paar: String, _ seite: Side, preis: Decimal) -> Ausfuehrung {
        Ausfuehrung(id: id, zeit: zeit(iso), kennung: paar, name: "", seite: seite, menge: 1, preis: preis,
                    betrag: seite == .buy ? -preis : preis, waehrung: paar.hasSuffix("USDT") ? "USDT" : "USD",
                    produktart: .krypto)
    }
    let kaeufe = [eth("TEST-K1", "2026-10-15T09:00:00Z", "ETH/USD", .buy, preis: 2000),
                  eth("TEST-K2", "2026-10-15T10:00:00Z", "ETH/USDT", .buy, preis: 2100)]
    let bildung = Positionsbildung.bilde(kaeufe + [eth("TEST-S1", "2026-10-15T11:00:00Z", "ETH/USDT", .sell, preis: 2200),
                                                   eth("TEST-S2", "2026-10-15T12:00:00Z", "ETH/USD", .sell, preis: 2200)])
    #expect(bildung.trades.map(\.symbol) == ["ETH/USD", "ETH/USD"])
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc)) == [])
    // Ein Verkauf, der Rest offen: Der offene Nachkauf über das andere Paar gehört zur selben Position.
    let teils = Positionsbildung.bilde(kaeufe + [eth("TEST-S1", "2026-10-15T11:00:00Z", "ETH/USDT", .sell, preis: 2200)])
    #expect(kurz(Regelpruefung.pruefe(teils.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                      offene: offene(teils), jetzt: zeit("2026-10-15T12:00:00Z"))) == [])
}

@Test func n2NachkaufNachTeilverkaufStehtWiederBeimVollenPlan() {
    // 10 Stück mit Plan 100, 5 verkauft, 5 nachgekauft: wieder 10 Stück und wieder der volle Plan, nicht weniger.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          verkauf("S1", "2026-10-15T10:00:00Z", menge: 5, preis: 110),
                                          kauf("K2", "2026-10-15T11:00:00Z", menge: 5, preis: 105)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    let offen = offene(bildung, geplant: 100)
    func risiko(_ iso: String) -> Decimal { Regelpruefung.offenesRisiko(trades, offene: offen, zeitzone: utc, jetzt: zeit(iso)) }
    #expect(risiko("2026-10-15T09:30:00Z") == 100 && risiko("2026-10-15T10:30:00Z") == 50)
    #expect(risiko("2026-10-15T12:00:00Z") == 100)
    // Daneben ein Ticket mit 50 Risiko ab 10:30 Uhr. Grenze 140: Erst der Nachkauf reißt sie (100 + 50). Den Verstoß
    // trägt der Nachkauf, nicht der Teil, der vorher verkauft war, und nicht der Rest des ersten Kaufs.
    let b = ticket("B", von: "2026-10-15T10:30:00Z", bis: "2026-10-15T13:00:00Z", ergebnis: 1, stop: 50)
    #expect(kurz(Regelpruefung.pruefe(trades + [b], regeln: Handelsregeln(maxOffenesRisiko: 140), zeitzone: utc,
                                      offene: offen, jetzt: zeit("2026-10-15T14:00:00Z"))) == ["K2 offenesRisiko"])
}

@Test func n2ZweiKaeufeEinerPositionBleibenZweiTradesInDenAuswertungen() {
    // Kauf und Nachkauf, je für sich verkauft: eine Position, aber wie bisher zwei Trades des Tages für Überhandeln,
    // die Trade-Nummer am Tag und „Trades je Tag gegen Ergebnis“.
    let trades = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                         kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                         verkauf("S1", "2026-10-15T11:00:00Z", menge: 10, preis: 120),
                                         verkauf("S2", "2026-10-15T12:00:00Z", menge: 10, preis: 120)]).trades
    #expect(Set(trades.map(\.positionsschluessel)).count == 1)
    #expect(Fehlermuster.tradesJeTag(trades, zeitzone: utc).values.sorted() == [2])
    #expect(Kennzahlen.aufschluesseln(trades, nach: .tradeNummerAmTag, zeitzone: utc).map(\.schluessel) == ["1", "2"])
    #expect(Tiefenanalyse.tradesJeTag(trades, zeitzone: utc).punkte.map(\.trades) == [2])
    var s = Fehlermuster.Schwellen()
    s.maxTradesProTag = 1
    let ueberhandelt = Fehlermuster.pruefe(trades, zeitzone: utc, schwellen: s).first { $0.muster == .ueberhandeln }
    #expect(ueberhandelt?.trades == ["S2"])
}

// MARK: Doc 02 Nr. 80 Ein Nachkauf ist ein weiterer Trade des Tages

@Test func nachkaufZaehltAlsWeitererTradeDesTages() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S", "2026-10-15T11:00:00Z", menge: 20, preis: 120)])
    let eins = Handelsregeln(maxTradesJeTag: 1)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: eins, zeitzone: utc)
    #expect(verstoesse.map { "\($0.trade) \($0.art.rawValue)" } == ["S tradesJeTag"])
    #expect(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxTradesJeTag: 2), zeitzone: utc).isEmpty)
    let stand = Regelpruefung.tagesstaende(bildung.trades, regeln: eins, zeitzone: utc)
    #expect(stand.map(\.trades) == [2] && stand.map(\.verstoesse) == [1])
}

@Test func nachkaufZaehltAuchOffenUndJeSetup() {
    // Der Nachkauf ist noch offen: Er zählt am Tag seines Kaufs, für das Konto und für die Karte seines Setups.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-15T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S", "2026-10-15T11:00:00Z", menge: 15, preis: 120)])
    let offen = offene(bildung)
    let jetzt = zeit("2026-10-15T12:00:00Z")
    // Der Kauf um 10 Uhr steckt im Verkauf und im offenen Rest: ein Einstieg, beide tragen den Verstoß.
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: utc,
                                      offene: offen, jetzt: jetzt)) == ["S tradesJeTag", "K2 tradesJeTag"])
    let karte = Setup(name: "Ausbruch", maxTradesJeTag: 1)
    let setups = ["S": "Ausbruch", "K2": "ausbruch "]
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(), zeitzone: utc, setups: setups,
                                      playbook: [karte], offene: offen, jetzt: jetzt))
        == ["S tradesJeSetup", "K2 tradesJeSetup"])
    let stand = Regelpruefung.tagesstaende(bildung.trades, regeln: Handelsregeln(), zeitzone: utc, setups: setups,
                                           playbook: [karte], offene: offen, jetzt: jetzt)
    #expect(stand.map(\.trades) == [2] && stand.first?.tradesJeSetup == ["ausbruch": 2])
}

// MARK: N5 Der Kurs des Nachkaufs ändert das Risiko vor dem Nachkauf nicht

@Test func n5NachkaufpreisWirktNichtZurueck() {
    let sap = mitStop(Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 1, preis: 100),
                                              kauf("K2", "2026-10-15T11:00:00Z", menge: 1, preis: 120),
                                              verkauf("S", "2026-10-15T12:00:00Z", menge: 2, preis: 130)]).trades, 90)
    let b = ticket("B", von: "2026-10-15T10:00:00Z", bis: "2026-10-15T10:30:00Z", ergebnis: 1, stop: 75)
    // 09:00: 10. 10:00: 10 + 25 = 35. 11:00: B ist zu, SAP trägt 10 + 30 = 40. Grenze 40: kein Verstoß.
    #expect(kurz(Regelpruefung.pruefe(sap + [b], regeln: Handelsregeln(maxOffenesRisiko: 40), zeitzone: utc)) == [])
    // Grenze 34: Um 10 Uhr sind 35 offen, der Verstoß gehört B; der Nachkauf mit 40 reißt die Grenze selbst.
    #expect(kurz(Regelpruefung.pruefe(sap + [b], regeln: Handelsregeln(maxOffenesRisiko: 34), zeitzone: utc))
        == ["B offenesRisiko", "S offenesRisiko"])
}

// MARK: N6 Verteilung des Plans einer Position

@Test func n6aPlanNurAmVerkaufGiltFuerDieGanzePosition() {
    let bildung = Positionsbildung.bilde([kauf("K", "2026-10-15T09:00:00Z", menge: 10, preis: 100),
                                          verkauf("S", "2026-10-15T10:00:00Z", menge: 6, preis: 110)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    let offen = offene(bildung)
    let jetzt = zeit("2026-10-15T12:00:00Z")
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 80), zeitzone: utc,
                                      offene: offen, jetzt: jetzt)) == ["S offenesRisiko", "K offenesRisiko"])
    #expect(Regelpruefung.offenesRisiko(trades, offene: offen, zeitzone: utc, jetzt: jetzt) == 40)
}

@Test func n6bSplitNachTeilverkaufMischtKeineStueckzahlen() {
    // 10 Stück, 5 verkauft, danach Split 1:2: Der Rest sind 10 neue Stück, die verkauften 5 alten entsprechen 10 neuen.
    let split = Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit("2026-10-14T00:00:00Z"), art: .split, vorgang: "SPLIT",
                                 kennung: "KENNUNG-SAP", menge: 5)
    let bildung = Positionsbildung.bilde([kauf("K", "2026-10-12T09:00:00Z", menge: 10, preis: 100),
                                          verkauf("S", "2026-10-13T10:00:00Z", menge: 5, preis: 110)],
                                         kapitalmassnahmen: [split])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(90) }
    let offen = offene(bildung, geplant: 90)
    #expect(bildung.offen.map(\.menge) == [10])
    #expect(Regelpruefung.offenesRisiko(trades, offene: offen, zeitzone: utc, jetzt: zeit("2026-10-15T12:00:00Z")) == 45)
}

// MARK: N7 Nachkauf nach erreichter Verlustgrenze

@Test func n7NachkaufNachErreichterVerlustgrenzeIstEinEinstieg() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T09:00:00Z", menge: 1, preis: 100),
                                          kauf("KB", "2026-10-15T09:30:00Z", menge: 10, preis: 100, name: "B"),
                                          verkauf("SB", "2026-10-15T10:00:00Z", menge: 10, preis: 90, name: "B"),
                                          kauf("K2", "2026-10-15T11:00:00Z", menge: 1, preis: 100),
                                          verkauf("S", "2026-10-15T12:00:00Z", menge: 2, preis: 105)])
    let regeln = Handelsregeln(maxTagesverlust: 100, stoppNachVerlusten: 1, maxMonatsverlust: 100)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc)
    #expect(kurz(verstoesse) == ["S tagesverlust", "S stoppNachVerlusten", "S monatsverlust"])
    // Jeder Verstoß einmal, auch wenn der Trade zwei Einstiege hat.
    #expect(verstoesse.count == 3)
}

// MARK: N8 Schluss und Einstieg zur selben Sekunde

@Test func n8SchlussZurSelbenSekundeIstNichtSicherVorher() {
    let a = Trade(id: "A", symbol: "A", side: .buy, lots: 10, openTime: zeit("2026-10-15T09:00:00Z"),
                  closeTime: zeit("2026-10-15T10:00:00Z"), openPrice: 100, closePrice: 90, profit: -100)
    let regeln = Handelsregeln(maxTagesverlust: 100, maxMonatsverlust: 100)
    let jetzt = zeit("2026-10-15T12:00:00Z")
    let gleichzeitig = OffenerTrade(id: "B", openTime: zeit("2026-10-15T10:00:00Z"))
    #expect(kurz(Regelpruefung.pruefe([a], regeln: regeln, zeitzone: utc, offene: [gleichzeitig], jetzt: jetzt)) == [])
    // Eine Sekunde später steht der Verlust fest.
    let danach = OffenerTrade(id: "B", openTime: zeit("2026-10-15T10:00:01Z"))
    #expect(kurz(Regelpruefung.pruefe([a], regeln: regeln, zeitzone: utc, offene: [danach], jetzt: jetzt))
        == ["B tagesverlust", "B monatsverlust"])
}

// MARK: N12 Zwei Altkarten gleicher Schreibweise: Die Trades gehören der ersten

@Test func n12ZweiteKarteGleicherSchreibweiseBekommtKeineTrades() {
    let k = Kriterium(id: "k1", text: "Trend intakt")
    let playbook = [Setup(name: "Day", kriterien: [k]), Setup(name: "day", kriterien: [k])]
    let trades = [ticket("A", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T10:00:00Z", ergebnis: 10),
                  ticket("B", von: "2026-10-15T11:00:00Z", bis: "2026-10-15T12:00:00Z", ergebnis: -4)]
    let checklisten = ["A": Checkliste(setup: "Day", erfuellt: ["k1"]), "B": Checkliste(setup: "day")]
    let a = PlaybookAuswertung(trades: trades, playbook: playbook, checklisten: checklisten)
    #expect(a.setups.map(\.setup) == ["Day", "day"])
    #expect(a.setups.map(\.kennzahlen.anzahl) == [2, 0])
    #expect(a.setups.map(\.kennzahlen.netto) == [6, 0])
    #expect(a.kriterien.map { "\($0.setup) \($0.erfuellt.anzahl) \($0.nichtErfuellt.anzahl)" } == ["Day 1 1", "day 0 0"])
    #expect(a.unbekannteSetups.isEmpty && a.ohneSetup.anzahl == 0)
}

// MARK: N23 Der Skalierhelfer mit ungültigem Gesamtsatz

@Test func n23HelferNimmtBeiUngueltigemSatzDieVorgabe() {
    var eigene = Leistungsscore.Richtwerte.standard
    eigene.trefferquote = [Leistungsscore.Anker(Decimal(string: "0.1")!, 0), Leistungsscore.Anker(Decimal(string: "0.9")!, 100)]
    let halb = Decimal(string: "0.5")!
    // Gültiger eigener Satz: Der Helfer rechnet mit der eigenen Kurve.
    #expect(eigene.gueltig)
    #expect(Leistungsscore.skaliert(halb, .trefferquote, richtwerte: eigene) == 50)
    // Eine andere Kurve ist ungültig: Der Score rechnet dann ganz mit der Vorgabe, der Helfer auch.
    eigene.payoff = eigene.payoff.reversed()
    #expect(!eigene.gueltig)
    #expect(Leistungsscore.skaliert(halb, .trefferquote) == 75)
    #expect(Leistungsscore.skaliert(halb, .trefferquote, richtwerte: eigene) == 75)
}

// MARK: Vermutung 1 Nur Gewinner: Punkte des Kurvenendes, nicht fest 100

@Test func nurGewinnerBekommenDiePunkteDesLetztenAnkers() throws {
    let gewinner = (1...3).map { n in
        ticket("G\(n)", von: "2026-10-1\(n)T09:00:00Z", bis: "2026-10-1\(n)T10:00:00Z", ergebnis: 10)
    }
    var eigene = Leistungsscore.Richtwerte.standard
    eigene.payoff = [Leistungsscore.Anker(1, 20), Leistungsscore.Anker(2, 80)]
    eigene.profitfaktor = [Leistungsscore.Anker(1, 0), Leistungsscore.Anker(2, 70)]
    #expect(eigene.gueltig)
    let score = try #require(Leistungsscore(trades: gewinner, zeitzone: utc, mindestanzahl: 1, richtwerte: eigene))
    #expect(score.wert(.payoff) == 80 && score.wert(.profitfaktor) == 70)
    // Mit der Vorgabe bleibt es bei 100; ohne Gewinner und ohne Verlierer bei 0.
    let vorgabe = try #require(Leistungsscore(trades: gewinner, zeitzone: utc, mindestanzahl: 1))
    #expect(vorgabe.wert(.payoff) == 100 && vorgabe.wert(.profitfaktor) == 100)
    let nullen = [ticket("N", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T10:00:00Z", ergebnis: 0)]
    let ohne = try #require(Leistungsscore(trades: nullen, zeitzone: utc, mindestanzahl: 1, richtwerte: eigene))
    #expect(ohne.wert(.payoff) == 0 && ohne.wert(.profitfaktor) == 0)
}

// MARK: Export: neue Felder gehen mit, ältere Dateien bleiben lesbar

@Test func positionsbeginnSplitUndEinstandUeberstehenJSON() throws {
    // Kauf, Nachkauf, Verkauf des ersten Kaufs, Split 1:2, Verkauf von 15 der 20 neuen Stück: 5 bleiben offen.
    let split = Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit("2026-10-14T00:00:00Z"), art: .split, vorgang: "SPLIT",
                                 kennung: "KENNUNG-SAP", menge: 10)
    let beginn = zeit("2026-10-12T09:00:00Z")
    let nachkauf = zeit("2026-10-12T10:00:00Z")
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-12T09:00:00Z", menge: 10, preis: 100),
                                          kauf("K2", "2026-10-12T10:00:00Z", menge: 10, preis: 110),
                                          verkauf("S1", "2026-10-13T10:00:00Z", menge: 10, preis: 120),
                                          verkauf("S2", "2026-10-15T10:00:00Z", menge: 15, preis: 70)],
                                         kapitalmassnahmen: [split])
    // Der Beginn steht nur dort, wo er nicht die eigene Eröffnung ist; der Faktor nur am Verkauf vor dem Split.
    #expect(bildung.trades.map(\.positionsbeginn) == [nil, beginn])
    #expect(bildung.trades.map(\.splitfaktor) == [2, nil])
    // Hinter S2 stehen 15 der 20 neuen Stücke des Nachkaufs: drei Viertel seines gebuchten Betrags
    // (`Einstiegslos.buchungen`, Kern 0.66.0).
    let dreiViertel = Decimal(string: "0.75")!
    #expect(bildung.trades.map(\.lose) == [[Einstiegslos(zeit: beginn, menge: 10, preis: 100)],
                                           [Einstiegslos(zeit: nachkauf, menge: 15, preis: 55, buchungen: dreiViertel)]])
    #expect(Set(bildung.trades.map(\.positionsschluessel)).count == 1)
    #expect(bildung.offen.map(\.menge) == [5])
    #expect(bildung.offeneKaeufe.map(\.positionsbeginn) == [beginn] && bildung.offeneKaeufe.map(\.symbol) == ["SAP"])
    #expect(offene(bildung).map(\.positionsschluessel) == [bildung.trades[0].positionsschluessel])
    let gelesen = try JSONDecoder().decode([Trade].self, from: try JSONEncoder().encode(bildung.trades))
    #expect(gelesen == bildung.trades)

    // Datei einer App vor 0.36.0: ohne die neuen Felder; die Position beginnt dann mit der eigenen Eröffnung.
    let daten = try JSONEncoder().encode(bildung.trades[1])
    var objekt = try #require(try JSONSerialization.jsonObject(with: daten) as? [String: Any])
    objekt["positionsbeginn"] = nil
    objekt["lose"] = (objekt["lose"] as? [[String: Any]])?.map { $0.filter { !["preis", "buchungen"].contains($0.key) } }
    let alt = try JSONDecoder().decode(Trade.self, from: try JSONSerialization.data(withJSONObject: objekt))
    #expect(alt.positionsbeginn == nil && alt.splitfaktor == nil)
    #expect(alt.lose == [Einstiegslos(zeit: nachkauf, menge: 15)])
    #expect(alt.positionsschluessel != bildung.trades[1].positionsschluessel)
}

@Test func alteDateiOhneEinstandVerteiltDasStopRisikoNachStueckzahl() {
    // Wie N5, aber die Käufe tragen keinen Einstand (Datei vor 0.36.0): Das Risiko aus dem Stop verteilt sich wie
    // bisher nach Stückzahl, 20 je Stück, und reißt mit B um 10 Uhr die Grenze 40.
    var sap = Trade(id: "S", symbol: "SAP", side: .buy, lots: 2, openTime: zeit("2026-10-15T09:00:00Z"),
                    closeTime: zeit("2026-10-15T12:00:00Z"), openPrice: 110, closePrice: 130, stopLoss: 90, profit: 40)
    sap.wertJePunkt = 2
    sap.lose = [Einstiegslos(zeit: zeit("2026-10-15T09:00:00Z"), menge: 1),
                Einstiegslos(zeit: zeit("2026-10-15T11:00:00Z"), menge: 1)]
    let b = ticket("B", von: "2026-10-15T10:00:00Z", bis: "2026-10-15T10:30:00Z", ergebnis: 1, stop: 75)
    #expect(kurz(Regelpruefung.pruefe([sap, b], regeln: Handelsregeln(maxOffenesRisiko: 40), zeitzone: utc))
        == ["B offenesRisiko"])
}
