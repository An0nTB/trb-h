import Foundation
import Testing
@testable import TradingCore

/// Achte ChatGPT-Prüfung vom 29.12.2026, Befund I8 (Angabe „ohne Stop und Risiko“ der Ampel an einem geschlossen
/// importierten Ticket mit Schluss nach „jetzt“, V9, V11) und eine Kontrolle zur „Vermutung zum Stop bei einem
/// Nachkauf“ des Berichts (V7, V9, V20). Ein Trade oder Ticket mit Stop steht nie unter „ohne Stop und Risiko“,
/// auch wenn aus dem Stop kein Betrag entsteht: Risiko 0 statt „kein Risiko“ (`Regelposition.Teil.ohneStop`).
/// Jeder Test `r8I8…` war vor der Korrektur rot; Kontrollen (Name endet auf „Kontrolle“) prüfen den Fall daneben,
/// der vorher schon stimmte, oder halten das Verhalten fest. Nur erfundene Daten.

private func r8Zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let r8Utc = TimeZone(secondsFromGMT: 0)!
private let r8Mittag = r8Zeit("2026-10-15T12:00:00")
private let r8Nachmittag = r8Zeit("2026-10-15T15:00:00")

/// Ticket aus dem Abschnitt der geschlossenen Positionen eines Auszugs, wie der Importer es liefert
/// (`MT4Zeilenleser`) und der Kern es zum Trade macht (`Trade.init(_:)`): 1 Lot Kauf
/// 09:00 zu 100, Schluss 14:30 zu 110, Ergebnis +10, also 1 je Kurspunkt. Kein geplantes Risiko.
private func r8Ticket(_ id: String, stop: Decimal?, schluss: String = "2026-10-15T14:30:00") -> Trade {
    Trade(ClosedPosition(ticket: id, rohzeile: [], side: .buy, lots: 1, symbol: "TESTINDEX",
                         openTime: r8Zeit("2026-10-15T09:00:00"), openPrice: 100, stopLoss: stop,
                         closeTime: r8Zeit(schluss), closePrice: 110, commission: 0, swap: 0, profit: 10,
                         produktart: .cfd))
}

/// Kauf oder Verkauf eines Stücks „Testwert N“ in Euro, für Trades aus Ausführungen.
private func r8Buchung(_ id: String, _ iso: String, _ seite: Side, menge: Decimal = 1, zu preis: Decimal) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: r8Zeit(iso), kennung: "DE000TEST0N1", name: "Testwert N", seite: seite,
                menge: menge, preis: preis, betrag: seite == .buy ? -(menge * preis) : menge * preis,
                waehrung: "EUR")
}

/// Die drei Zahlen, die die Lampe „Offenes Risiko“ und die Lampe „Offene Positionen“ aus dem Kern nehmen
/// (`AppModell.ampelbezug` und `AppModell.ampelbezugOffen`).
private struct R8Stand: Equatable {
    var positionen: Int
    var risiko: Decimal
    var ohneStopUndRisiko: Int
}

private func r8Stand(_ trades: [Trade], offene: [OffenerTrade] = [], jetzt: Date) -> R8Stand {
    R8Stand(positionen: Regelpruefung.offenJetzt(trades, offene: offene, zeitzone: r8Utc, jetzt: jetzt).positionen,
            risiko: Regelpruefung.offenesRisiko(trades, offene: offene, zeitzone: r8Utc, jetzt: jetzt),
            ohneStopUndRisiko: Regelpruefung.offeneOhneRisiko(trades, offene: offene, zeitzone: r8Utc, jetzt: jetzt))
}

// MARK: I8 Geschlossen importiertes Ticket mit Stop am Einstand, Schluss nach „jetzt“

/// Jetzt 12:00, der Schluss von 14:30 ist noch nicht gekommen: Das Ticket ist eine offene Position (V11, V20). Sein
/// Stop liegt auf dem Einstand, einen Plan gibt es nicht: Risiko 0, und nach V9 steht es nicht unter „ohne Stop und
/// Risiko“, denn einen Stop hat es („offen wie geschlossen“). Vorher zählte `offeneOhneRisiko` 1:
/// `Trade.stopRisiko` ist bei Abstand 0 `nil`, `Teil.ausStop` war es damit auch, und `ohneStop` fragte nur danach.
@Test func r8I8GeschlossenesTicketMitStopAmEinstandStehtNichtUnterOhneStop() {
    let ticket = r8Ticket("TEST-I8", stop: 100)
    // Voraussetzungen des Falls, schon vorher richtig: kein Risiko aus dem Stop, eine offene Position, Summe 0.
    #expect(ticket.stopLoss == 100)
    #expect(ticket.stopRisiko == nil)
    let stand = r8Stand([ticket], jetzt: r8Mittag)
    #expect(stand.positionen == 1)
    #expect(stand.risiko == 0)
    // Nach V9: 0. Vorher: 1.
    #expect(stand.ohneStopUndRisiko == 0, "ohne Stop und Risiko: \(stand.ohneStopUndRisiko)")
}

/// Dieselbe Lage mit dem Stop im Gewinn (105, nachgezogen): Auch dieses Ticket hat einen Stop und kein Risiko aus
/// ihm (V9 nennt „am Einstand oder im Gewinn“). Zeigt, dass der Befund nicht an der genauen Gleichheit von Stop und
/// Einstieg hing. Vorher ebenfalls 1.
@Test func r8I8GeschlossenesTicketMitStopImGewinnStehtNichtUnterOhneStop() {
    let stand = r8Stand([r8Ticket("TEST-I8G", stop: 105)], jetzt: r8Mittag)
    #expect(stand.positionen == 1)
    #expect(stand.risiko == 0)
    #expect(stand.ohneStopUndRisiko == 0, "ohne Stop und Risiko: \(stand.ohneStopUndRisiko)")
}

/// Ein Stop im Verlust (95) an einem Ticket, das auf dem Einstand schließt (Ergebnis 0): Ohne Kursbewegung gibt es
/// keinen Wert je Kurspunkt und damit keinen Betrag aus dem Stop (`Trade.punktwert`). Einen Stop hat das Ticket
/// trotzdem: 0 statt „ohne Stop“, wie beim offenen Ticket ohne brauchbaren Wert je Kurspunkt (F12). Vorher 1.
@Test func r8I8GeschlossenesTicketMitStopOhneWertJePunktStehtNichtUnterOhneStop() {
    let ticket = Trade(ClosedPosition(ticket: "TEST-I8W", rohzeile: [], side: .buy, lots: 1, symbol: "TESTINDEX",
                                      openTime: r8Zeit("2026-10-15T09:00:00"), openPrice: 100, stopLoss: 95,
                                      closeTime: r8Zeit("2026-10-15T14:30:00"), closePrice: 100, commission: 0,
                                      swap: 0, profit: 0, produktart: .cfd))
    #expect(ticket.stopRisiko == nil)
    let stand = r8Stand([ticket], jetzt: r8Mittag)
    #expect(stand == R8Stand(positionen: 1, risiko: 0, ohneStopUndRisiko: 0), "\(stand)")
}

/// Der Nachbarfall aus dem Urteil: ein Trade aus Ausführungen (Kauf 09:00 zu 100, Verkauf 14:30 zu 110) mit einem
/// im Journal nachgetragenen Stop am Einstand. Er trägt ein Risiko je Kauf (`Teil.stoprisiken`), hier 0. Vorher
/// fragte `ohneStop` bei solchen Trades nach dem Betrag bis zur Stelle und zählte ihn als stopplos. Dieselbe Regel
/// für jeden Trade mit Stop: nicht unter „ohne Stop und Risiko“. Ohne Stop zählt er weiter.
@Test func r8I8TradeAusAusfuehrungenMitStopAmEinstandStehtNichtUnterOhneStop() throws {
    let bildung = Positionsbildung.bilde([r8Buchung("TEST-EK", "2026-10-15T09:00:00", .buy, zu: 100),
                                          r8Buchung("TEST-EV", "2026-10-15T14:30:00", .sell, zu: 110)])
    #expect(bildung.trades.count == 1)
    var trade = try #require(bildung.trades.first)
    #expect(r8Stand([trade], jetzt: r8Mittag) == R8Stand(positionen: 1, risiko: 0, ohneStopUndRisiko: 1))
    trade.stopLoss = 100
    #expect(trade.stopRisiko == nil)
    let amEinstand = r8Stand([trade], jetzt: r8Mittag)
    #expect(amEinstand == R8Stand(positionen: 1, risiko: 0, ohneStopUndRisiko: 0), "\(amEinstand)")
    trade.stopLoss = 105
    let imGewinn = r8Stand([trade], jetzt: r8Mittag)
    #expect(imGewinn == R8Stand(positionen: 1, risiko: 0, ohneStopUndRisiko: 0), "\(imGewinn)")
    // Mit Stop im Verlust (95) trägt er wie bisher sein Risiko aus dem Stop: (100 − 95) × 1.
    trade.stopLoss = 95
    #expect(r8Stand([trade], jetzt: r8Mittag) == R8Stand(positionen: 1, risiko: 5, ohneStopUndRisiko: 0))
}

/// Kontrollen zu I8, alle schon vorher richtig:
/// dasselbe Ticket als offene Position des Auszugs (Stop am Einstand, Risiko 0, nicht „ohne Stop“);
/// geschlossen mit Stop im Verlust (95): Risiko 5 aus dem Stop;
/// geschlossen ganz ohne Stop: zählt zu Recht unter „ohne Stop und Risiko“;
/// geschlossen mit Stop am Einstand und Plan 40: Es gilt der Plan;
/// um 15:00, nach dem Schluss, ist nichts mehr offen;
/// und ein Trade ohne Wechselkurs (`ohneBetrag`) mit Stop zählt weiter: Sein Betrag in fremder Währung ist
/// unbekannt, nicht 0, und fehlt in der Summe (Festlegung zu I8, nicht Teil des Befunds).
@Test func r8I8OffenesTicketUndFaelleDanebenKontrolle() {
    let offenesTicket = OpenPosition(ticket: "TEST-I8O", rohzeile: [], side: .buy, lots: 1, symbol: "TESTINDEX",
                                     openTime: r8Zeit("2026-10-15T09:00:00"), openPrice: 100, stopLoss: 100,
                                     currentPrice: 110, commission: 0, swap: 0, profit: 10)
    let offen = OffenerTrade.sammle(auszug: [offenesTicket], kaeufe: [], hand: [], geschlossen: [],
                                    geplant: { _ in nil })
    #expect(r8Stand([], offene: offen, jetzt: r8Mittag) == R8Stand(positionen: 1, risiko: 0, ohneStopUndRisiko: 0))

    let mitStopImVerlust = r8Stand([r8Ticket("TEST-I8V", stop: 95)], jetzt: r8Mittag)
    #expect(mitStopImVerlust == R8Stand(positionen: 1, risiko: 5, ohneStopUndRisiko: 0))

    let ohneStop = r8Stand([r8Ticket("TEST-I8N", stop: nil)], jetzt: r8Mittag)
    #expect(ohneStop == R8Stand(positionen: 1, risiko: 0, ohneStopUndRisiko: 1))

    let mitPlan = r8Stand([r8Ticket("TEST-I8P", stop: 100).mitGeplantemRisiko(40)], jetzt: r8Mittag)
    #expect(mitPlan == R8Stand(positionen: 1, risiko: 40, ohneStopUndRisiko: 0))

    let nachSchluss = r8Stand([r8Ticket("TEST-I8", stop: 100)], jetzt: r8Nachmittag)
    #expect(nachSchluss == R8Stand(positionen: 0, risiko: 0, ohneStopUndRisiko: 0))

    let ohneKurs = Regelpruefung.offeneOhneRisiko([r8Ticket("TEST-I8K", stop: 95)], offene: [], ohneBetrag: ["TEST-I8K"],
                                                  zeitzone: r8Utc, jetzt: r8Mittag)
    #expect(ohneKurs == 1)
}

// MARK: Vermutung des Berichts: Stop bei einem Nachkauf und „Risiko je Trade“

/// Hält das Verhalten fest, kein Soll und von der Korrektur nicht berührt: Kauf 1 Stück 09:00 zu 100, Nachkauf
/// 1 Stück 14:00 zu 120, Verkauf beider 14:30 zu 130, Stop 95 (im Journal nachgetragen), Grenze „Risiko je Trade“ 10.
/// Der Trade trägt (110 − 95) × 2 = 30 Risiko aus dem Stop (`Trade.stopRisiko`). Um 12:00 sind erst die 5 des
/// ersten Kaufs offen (`Regelposition.Teil.stopRisiko(bis:)`), die Prüfung meldet „Risiko je Trade“ aber schon mit
/// den 30 des ganzen Trades (`Regelpruefung.Risikomass`): V20 sagt „verstößt
/// sofort“, V7 „je Trade einmal“. Ab 14:00 liegen die 30 wirklich im Risiko, nach dem Schluss bleibt der Verstoß.
/// Der Fall braucht Kauf und Verkauf mit Zeit nach „jetzt“; ohne sie gibt es den Zeitpunkt 12:00 für diesen Trade
/// nicht.
@Test func r8VermutungStopBeimNachkaufHeutigesVerhaltenKontrolle() throws {
    let bildung = Positionsbildung.bilde([r8Buchung("TEST-NK1", "2026-10-15T09:00:00", .buy, zu: 100),
                                          r8Buchung("TEST-NK2", "2026-10-15T14:00:00", .buy, zu: 120),
                                          r8Buchung("TEST-NV", "2026-10-15T14:30:00", .sell, menge: 2, zu: 130)])
    #expect(bildung.trades.count == 1)
    var trade = try #require(bildung.trades.first)
    trade.stopLoss = 95
    #expect(trade.stopRisiko == 30)
    let regeln = Handelsregeln(maxRisikoJeTrade: 10)
    // 12:00: offen sind 5, gemeldet wird mit 30.
    #expect(Regelpruefung.offenesRisiko([trade], offene: [], zeitzone: r8Utc, jetzt: r8Mittag) == 5)
    let mittags = Set(Regelpruefung.pruefe([trade], regeln: regeln, zeitzone: r8Utc, jetzt: r8Mittag).map(\.art))
    #expect(mittags == [.risikoJeTrade])
    // 14:15: Beide Käufe sind da, 5 + 25 = 30 liegen wirklich im Risiko.
    let nachNachkauf = r8Zeit("2026-10-15T14:15:00")
    #expect(Regelpruefung.offenesRisiko([trade], offene: [], zeitzone: r8Utc, jetzt: nachNachkauf) == 30)
    // 15:00: geschlossen, der Verstoß je Trade bleibt.
    let nachher = Set(Regelpruefung.pruefe([trade], regeln: regeln, zeitzone: r8Utc, jetzt: r8Nachmittag).map(\.art))
    #expect(nachher == [.risikoJeTrade])
}
