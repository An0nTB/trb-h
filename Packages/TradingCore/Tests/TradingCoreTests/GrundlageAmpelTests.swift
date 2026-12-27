import Foundation
import Testing
@testable import TradingCore

/// Was die App für die Befunde 12, 19 und 23 der ChatGPT-Gegenprüfung (22.12.2026) und für die Ampel nach #313
/// aus dem Rechenkern braucht: Tiefststand und Setup-Zählung im Tagesstand, offenes Risiko jetzt, ein Prüfstand je
/// Setup-Name, Krypto-Hand-Trades als Ausführungen. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let berlin = TimeZone(identifier: "Europe/Berlin")!

private func handel(_ id: String, von: String, bis: String, ergebnis: Decimal, einstieg: Decimal = 100) -> Trade {
    Trade(id: id, symbol: "DE40", side: .buy, lots: 1, openTime: zeit(von), closeTime: zeit(bis), openPrice: einstieg,
          closePrice: einstieg + ergebnis, profit: ergebnis)
}

private func ausfuehrung(_ id: String, _ iso: String, _ seite: Side, menge: Decimal, preis: Decimal) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "DE0007164600", name: "SAP", seite: seite, menge: menge,
                preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR")
}

// MARK: Ampel: Tiefststand statt Endstand

@Test func tagesstandNenntDenTiefststandDesTages() throws {
    // −120, dann +50: Der Tag endet bei −70, lag aber bei −120. Die Grenze von 100 war erreicht.
    let trades = [handel("A", von: "2026-10-15T08:00:00Z", bis: "2026-10-15T08:30:00Z", ergebnis: -120),
                  handel("B", von: "2026-10-15T09:00:00Z", bis: "2026-10-15T09:30:00Z", ergebnis: 50),
                  handel("C", von: "2026-10-16T09:00:00Z", bis: "2026-10-16T09:30:00Z", ergebnis: 30)]
    let staende = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(maxTagesverlust: 100), zeitzone: berlin)
    #expect(staende.map(\.netto) == [-70, 30])
    #expect(staende.map(\.tiefststand) == [-120, 0])
    // Ohne Kurs zählt der Betrag nicht, auch nicht im Tiefststand.
    let ohne = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(maxTagesverlust: 100), zeitzone: berlin,
                                          ohneBetrag: ["A"])
    #expect(ohne.map(\.tiefststand) == [0, 0])
}

@Test func tiefststandEinesZeitraumsOhneVorsortierung() {
    // Monat für die Ampel: die Trades in beliebiger Reihenfolge, gerechnet nach Schlusszeit.
    let trades = [handel("C", von: "2026-10-07T08:00:00Z", bis: "2026-10-07T09:00:00Z", ergebnis: 10),
                  handel("B", von: "2026-10-06T08:00:00Z", bis: "2026-10-06T09:00:00Z", ergebnis: 50),
                  handel("A", von: "2026-10-05T08:00:00Z", bis: "2026-10-05T09:00:00Z", ergebnis: -120)]
    #expect(Regelpruefung.tiefststand(trades, zeitzone: berlin) == -120)
    #expect(Regelpruefung.tiefststand([], zeitzone: berlin) == 0)
}

// MARK: Ampel: Trades je Setup wie in der Prüfung

@Test func tagesstandZaehltTradesJeSetupWieDiePruefung() throws {
    // Zwei Tickets zur selben Sekunde mit anderem Einstiegskurs sind zwei Positionen (Befund 10), die offene
    // Position zählt mit (Befund 07), das Journal schreibt das Setup mit Leerraum und klein.
    let trades = [handel("A", von: "2026-10-15T07:00:00Z", bis: "2026-10-15T08:00:00Z", ergebnis: 5, einstieg: 100),
                  handel("B", von: "2026-10-15T07:00:00Z", bis: "2026-10-15T09:00:00Z", ergebnis: 2, einstieg: 110),
                  handel("X", von: "2026-10-15T10:00:00Z", bis: "2026-10-15T11:00:00Z", ergebnis: 1)]
    let offen = [OffenerTrade(id: "O1", openTime: zeit("2026-10-15T12:00:00Z"))]
    let karte = Setup(name: "Day", maxTradesJeTag: 2)
    let staende = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(), zeitzone: berlin,
                                             setups: ["A": "Day", "B": " day", "O1": "Day", "X": "Swing"],
                                             playbook: [karte], offene: offen, jetzt: zeit("2026-10-15T13:00:00Z"))
    let stand = try #require(staende.first)
    #expect(stand.tradesJeSetup == [Setup.schluessel("Day"): 3, Setup.schluessel("Swing"): 1])
    // Dieselbe Zählung wie der Verstoß: Der dritte Einstieg mit „Day“ überschreitet die Grenze 2.
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(), zeitzone: berlin,
                                          setups: ["A": "Day", "B": " day", "O1": "Day", "X": "Swing"],
                                          playbook: [karte], offene: offen, jetzt: zeit("2026-10-15T13:00:00Z"))
    #expect(verstoesse.map { "\($0.trade) \($0.art.rawValue)" } == ["O1 tradesJeSetup"])
}

// MARK: Ampel: offenes Risiko jetzt wie beim Einstieg gerechnet

@Test func offenesRisikoJetztZaehltNurDieOffenenStuecke() {
    // 10 Stück, 4 verkauft, 6 offen; geplantes Risiko 100 je Position. Offen sind 60, nicht 100.
    let bildung = Positionsbildung.bilde([ausfuehrung("K1", "2026-10-15T08:00:00Z", .buy, menge: 10, preis: 100),
                                          ausfuehrung("S1", "2026-10-16T08:00:00Z", .sell, menge: 4, preis: 105)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in 100 })
    let jetzt = zeit("2026-10-20T08:00:00Z")
    #expect(Regelpruefung.offenesRisiko(trades, offene: offen, zeitzone: berlin, jetzt: jetzt) == 60)
    // Eine zweite offene Position mit Risiko 25 aus dem Stop kommt dazu; eine geschlossene zählt nicht mehr.
    let zweite = OffenerTrade(id: "O2", openTime: zeit("2026-10-19T08:00:00Z"), risiko: 25, risikoAngenommen: false)
    let geschlossen = handel("G", von: "2026-10-17T08:00:00Z", bis: "2026-10-17T09:00:00Z", ergebnis: -5)
        .mitGeplantemRisiko(40)
    #expect(Regelpruefung.offenesRisiko(trades + [geschlossen], offene: offen + [zweite], zeitzone: berlin, jetzt: jetzt) == 85)
    #expect(Regelpruefung.offenesRisiko([], offene: [], zeitzone: berlin, jetzt: jetzt) == 0)
}

// MARK: 23 Zwei Karten, deren Namen sich nur in der Schreibweise unterscheiden

@Test func gleichnamigeKartenErgebenEinenPruefstand() {
    let karten = [Setup(name: "Day", pruefungNachTrades: 1), Setup(name: "day", pruefungNachTrades: 1)]
    var trade = handel("A", von: "2026-10-15T08:00:00Z", bis: "2026-10-15T09:00:00Z", ergebnis: -10)
    trade.stopLoss = 90
    trade.wertJePunkt = 1
    let staende = Setuppruefung.berechne(playbook: karten,
                                         konten: [(kontoart: Kontoart.echt, trades: [trade], setups: ["A": "Day"])])
    #expect(staende.map(\.setup) == ["Day"])
    #expect(staende.first?.faellig == true && staende.first?.nichtBestanden == true)
    // Im Export trägt nur die erste Karte den Stand; die zweite gilt in der Regelprüfung ohnehin nicht.
    #expect(JournalExport.Playbookkarte(karten[0], pruefung: staende).pruefung?.count == 1)
    #expect(JournalExport.Playbookkarte(karten[1], pruefung: staende).pruefung == nil)
}

// MARK: 19 Krypto-Trades von Hand in der Haltefrist

@Test func kryptoHandTradeGehtAlsKaufUndVerkaufInDieHaltefrist() throws {
    // Import: 1 SOL am 06.03.2026 gekauft und verkauft, +10 EUR. Von Hand: 1 ETH vom 02.01.2025 bis 06.03.2026,
    // 1.000 → 2.500 EUR, länger als ein Jahr gehalten.
    let sol = [Ausfuehrung(id: "KTEST1", zeit: zeit("2026-03-06T09:00:00Z"), kennung: "SOL/EUR", name: "SOL", seite: .buy,
                           menge: 1, preis: 90, betrag: -90, waehrung: "EUR", produktart: .krypto),
               Ausfuehrung(id: "KTEST2", zeit: zeit("2026-03-06T10:00:00Z"), kennung: "SOL/EUR", name: "SOL", seite: .sell,
                           menge: 1, preis: 100, betrag: 100, waehrung: "EUR", produktart: .krypto)]
    let eth = ManuellerTrade(symbol: " eth/eur ", einstieg: zeit("2025-01-02T10:00:00Z"), ausstieg: zeit("2026-03-06T12:00:00Z"),
                             markterwartung: .buy, groesse: 1, einstiegskurs: 1000, ausstiegskurs: 2500, gebuehren: 4,
                             produktart: .krypto)
    let hand = eth.kryptoAusfuehrungen(ticket: "HTEST1", waehrung: "EUR")
    #expect(hand.map(\.seite) == [.buy, .sell] && hand.map(\.name) == ["ETH", "ETH"])
    #expect(hand.map(\.betrag) == [-1000, 2500] && hand.map(\.gebuehr) == [0, -4])
    let jahr = KryptoHaltefrist.jahr(2026, ausfuehrungen: sol + hand)
    #expect(jahr.lose.count == 2)
    #expect(jahr.steuerpflichtig == 10 && jahr.steuerfrei == 1496)

    // Nicht in die Haltefrist: offen, Short, Schein, andere Produktart.
    var offen = eth
    offen.ausstiegskurs = nil
    var short = eth
    short.markterwartung = .sell
    var schein = eth
    schein.schein = true
    var aktie = eth
    aktie.produktart = .aktie
    for anderer in [offen, short, schein, aktie] {
        #expect(anderer.kryptoAusfuehrungen(ticket: "HTEST2", waehrung: "EUR").isEmpty)
    }
}
