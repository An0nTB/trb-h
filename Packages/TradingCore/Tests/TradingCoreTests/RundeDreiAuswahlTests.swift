import Foundation
import Testing
@testable import TradingCore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befund D12 am Rechenkern: Was vor oder neben einem
/// geprüften Trade geschah, steht in allen Trades des Kontos, nicht nur in der Auswahl (Kurs, Zeitraum, Filter).
/// Erfundene Trades, Sollwerte von Hand.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!

private func trade(_ id: String, _ symbol: String = "X", auf: String, zu: String, von: Decimal = 100,
                   nach: Decimal, lots: Decimal = 1, stop: Decimal? = nil, waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: lots, openTime: zeit(auf), closeTime: zeit(zu),
          openPrice: von, closePrice: nach, stopLoss: stop, profit: (nach - von) * lots, waehrung: waehrung)
}

private func befund(_ befunde: [Befund], _ muster: Fehlermuster) -> Befund? {
    befunde.first { $0.muster == muster }
}

private var grenzeEins: Fehlermuster.Schwellen {
    var s = Fehlermuster.Schwellen()
    s.maxTradesProTag = 1
    return s
}

private func monat(_ nummer: Int) throws -> Zeitspanne {
    try #require(Zeitspanne.monat(jahr: 2026, monat: nummer, zeitzone: utc))
}

// MARK: D12 Überhandeln nummeriert die Einstiege des Tages über alle Trades des Kontos

@Test func d12UeberhandelnZaehltDenEinstiegOhneKursMit() throws {
    // 15.10.2026, Konto EUR, höchstens 1 Trade je Tag. ETH 09:00 in USD ohne Kurs, BTC 10:00 in EUR: 90 − 100 = −10.
    let eth = trade("ETH-TEST", "ETH/USD", auf: "2026-10-15T09:00:00Z", zu: "2026-10-15T09:30:00Z", nach: 101,
                    waehrung: "USD")
    let btc = trade("BTC-TEST", "BTC/EUR", auf: "2026-10-15T10:00:00Z", zu: "2026-10-15T10:30:00Z", nach: 90)
    let bericht = Zeitraumbericht(trades: [eth, btc], zeitraum: try monat(10), zeitzone: utc, kontowaehrung: "EUR",
                                  regeln: Handelsregeln(maxTradesJeTag: 1))
    #expect(bericht.auswertung.trades.map(\.id) == ["BTC-TEST"])
    #expect(bericht.ohneKurs == 1)
    // Die Regel zählt ETH als ersten und BTC als zweiten Einstieg des Tages; das Muster zählt jetzt genauso.
    #expect(bericht.regelverstoesse.filter { $0.art == .tradesJeTag }.map(\.trade) == ["BTC-TEST"])
    let treffer = try #require(befund(bericht.auswertung.befunde, .ueberhandeln))
    #expect(treffer.trades == ["BTC-TEST"])
    #expect(treffer.netto == -10)
    #expect(treffer.summeR == nil)
    #expect(treffer.wert == 1)
    #expect(treffer.stichprobe == 1)
}

@Test func d12UeberhandelnZaehltDenEinstiegMitSchlussImVormonatMit() throws {
    // Beide am 30.04.2026 gekauft: A 09:00 bis 09:30, B 10:00 bis 01.05. 10:30 mit 90 − 100 = −10.
    let a = trade("A-TEST", auf: "2026-04-30T09:00:00Z", zu: "2026-04-30T09:30:00Z", nach: 101)
    let b = trade("B-TEST", auf: "2026-04-30T10:00:00Z", zu: "2026-05-01T10:30:00Z", nach: 90)
    let mai = Auswertung(trades: [a, b], zeitraum: try monat(5), zeitzone: utc, schwellen: grenzeEins)
    #expect(mai.trades.map(\.id) == ["B-TEST"])
    // B war am 30.04. der zweite Einstieg und gehört als geschlossener Trade in den Mai.
    let treffer = try #require(befund(mai.befunde, .ueberhandeln))
    #expect(treffer.trades == ["B-TEST"])
    #expect(treffer.netto == -10)
    #expect(treffer.stichprobe == 1)
    // Im April steht nur A, der erste Einstieg seines Tages.
    let april = Auswertung(trades: [a, b], zeitraum: try monat(4), zeitzone: utc, schwellen: grenzeEins)
    #expect(april.trades.map(\.id) == ["A-TEST"])
    #expect(befund(april.befunde, .ueberhandeln) == nil)
}

@Test func d12UeberhandelnMisstDieTageDerAuswahlMitAllenEinstiegen() throws {
    // Zehn Tage ab 02.03.2026 mit je einem Trade um 09:00 in der Auswahl. Am fünften Tag stehen davor drei Trades
    // ohne Kurs: Der Tag hat 4 Einstiege, die anderen neun 1. Median (1 + 1) / 2 = 1, Grenze 1 + 2 = 3.
    let auswahl = (0..<10).map { i in
        trade("T\(i)-TEST", auf: "2026-03-\(String(format: "%02d", 2 + i))T09:00:00Z",
              zu: "2026-03-\(String(format: "%02d", 2 + i))T09:30:00Z", nach: 99)
    }
    let ohneKurs = (0..<3).map { i in
        trade("U\(i)-TEST", "ETH/USD", auf: "2026-03-06T07:\(i)0:00Z", zu: "2026-03-06T07:\(i)5:00Z", nach: 101,
              waehrung: "USD")
    }
    let umfeld = auswahl + ohneKurs
    let tag = zeit("2026-03-06T00:00:00Z")
    #expect(Fehlermuster.tradesJeTag(auswahl, zeitzone: utc, umfeld: umfeld)[tag] == 4)
    #expect(Fehlermuster.tradesJeTag(auswahl, zeitzone: utc, umfeld: umfeld).count == 10)
    #expect(Fehlermuster.ueberhandelnGrenze(auswahl, zeitzone: utc, umfeld: umfeld) == 3)
    let treffer = try #require(befund(Fehlermuster.pruefe(auswahl, zeitzone: utc, umfeld: umfeld), .ueberhandeln))
    // Der Trade der Auswahl ist der vierte Einstieg seines Tages. Die drei davor stehen nicht im Befund: Ihre
    // Beträge sind in Kontowährung unbekannt.
    #expect(treffer.trades == ["T4-TEST"])
    #expect(treffer.netto == -1)
    #expect(treffer.wert == 3)
    #expect(treffer.stichprobe == 10)
    // Ohne Umfeld bleibt es bei der Zählung in der Auswahl; ein Trade, der im Umfeld fehlt, zählt trotzdem.
    #expect(befund(Fehlermuster.pruefe(auswahl, zeitzone: utc), .ueberhandeln) == nil)
    #expect(Fehlermuster.pruefe(auswahl, zeitzone: utc, umfeld: ohneKurs)
        == Fehlermuster.pruefe(auswahl, zeitzone: utc, umfeld: umfeld))
}

// MARK: D12 Dieselbe Lücke bei Revanche, Verbilligen und Größe nach Gewinnserie

@Test func d12RevancheFindetDenVerlustAusDemVormonat() throws {
    // V schließt am 30.04. um 23:50 mit 90 − 100 = −10. T wird fünf Minuten später mit 3 Lots eröffnet und schließt
    // am 01.05. Üblich ist im Mai 1 Lot (Median aus 3, 1 und 1).
    let verlust = trade("V-TEST", auf: "2026-04-30T23:00:00Z", zu: "2026-04-30T23:50:00Z", nach: 90)
    let revanche = trade("T-TEST", auf: "2026-04-30T23:55:00Z", zu: "2026-05-01T00:10:00Z", nach: 101, lots: 3)
    let k1 = trade("K1-TEST", auf: "2026-05-04T09:00:00Z", zu: "2026-05-04T10:00:00Z", nach: 101)
    let k2 = trade("K2-TEST", auf: "2026-05-05T09:00:00Z", zu: "2026-05-05T10:00:00Z", nach: 101)
    let mai = Auswertung(trades: [verlust, revanche, k1, k2], zeitraum: try monat(5), zeitzone: utc)
    let treffer = try #require(befund(mai.befunde, .revancheTrade))
    #expect(treffer.trades == ["T-TEST"])
    #expect(treffer.netto == 3)
    #expect(treffer.stichprobe == 3)
}

@Test func d12RevancheFindetDenVerlustOhneKurs() throws {
    // Wie oben am 05.05.2026, der Verlust steht in USD ohne Kurs: Er ist ein Verlust, nur sein Betrag fehlt.
    let verlust = trade("V-TEST", "ETH/USD", auf: "2026-05-05T09:00:00Z", zu: "2026-05-05T09:50:00Z", nach: 90,
                        waehrung: "USD")
    let revanche = trade("T-TEST", auf: "2026-05-05T09:55:00Z", zu: "2026-05-05T10:10:00Z", nach: 101, lots: 3)
    let k1 = trade("K1-TEST", auf: "2026-05-06T09:00:00Z", zu: "2026-05-06T10:00:00Z", nach: 101)
    let k2 = trade("K2-TEST", auf: "2026-05-07T09:00:00Z", zu: "2026-05-07T10:00:00Z", nach: 101)
    let bericht = Zeitraumbericht(trades: [verlust, revanche, k1, k2], zeitraum: try monat(5), zeitzone: utc,
                                  kontowaehrung: "EUR")
    #expect(bericht.ohneKurs == 1)
    #expect(befund(bericht.auswertung.befunde, .revancheTrade)?.trades == ["T-TEST"])
}

@Test func d12VerbilligenFindetDieErstePositionMitSpaeteremSchluss() throws {
    // E wird am 04.05. zu 100 gekauft und erst am 02.06. verkauft. T kauft am 05.05. zu 95 nach und schließt am
    // 06.05. zu 97: 97 − 95 = 2. Im Mai steht nur T.
    let erste = trade("E-TEST", auf: "2026-05-04T09:00:00Z", zu: "2026-06-02T10:00:00Z", nach: 110)
    let nachkauf = trade("T-TEST", auf: "2026-05-05T09:00:00Z", zu: "2026-05-06T10:00:00Z", von: 95, nach: 97)
    let mai = Auswertung(trades: [erste, nachkauf], zeitraum: try monat(5), zeitzone: utc)
    #expect(mai.trades.map(\.id) == ["T-TEST"])
    let treffer = try #require(befund(mai.befunde, .verbilligen))
    #expect(treffer.trades == ["T-TEST"])
    #expect(treffer.netto == 2)
    #expect(treffer.stichprobe == 1)
}

@Test func d12GroesseNachGewinnserieSiehtDieGewinneDesVormonats() throws {
    // Zwei Gewinner Ende April. Der erste Trade im Mai riskiert 200 (Stop 80, 10 Lots), die drei danach je 50
    // (Stop 95). Median der Stop-Risiken im Mai (50 + 50) / 2 = 50, Grenze 75.
    let g1 = trade("G1-TEST", auf: "2026-04-28T09:00:00Z", zu: "2026-04-28T10:00:00Z", nach: 110, lots: 10, stop: 95)
    let g2 = trade("G2-TEST", auf: "2026-04-29T09:00:00Z", zu: "2026-04-29T10:00:00Z", nach: 110, lots: 10, stop: 95)
    let gross = trade("T-TEST", auf: "2026-05-04T09:00:00Z", zu: "2026-05-04T10:00:00Z", nach: 110, lots: 10,
                      stop: 80)
    let rest = (0..<3).map { i in
        trade("S\(i)-TEST", auf: "2026-05-0\(5 + i)T09:00:00Z", zu: "2026-05-0\(5 + i)T10:00:00Z", nach: 90,
              lots: 10, stop: 95)
    }
    let mai = Auswertung(trades: [g1, g2, gross] + rest, zeitraum: try monat(5), zeitzone: utc)
    let treffer = try #require(befund(mai.befunde, .groesseNachGewinnserie))
    #expect(treffer.trades == ["T-TEST"])
    #expect(treffer.netto == 100)
    #expect(treffer.stichprobe == 4)
}
