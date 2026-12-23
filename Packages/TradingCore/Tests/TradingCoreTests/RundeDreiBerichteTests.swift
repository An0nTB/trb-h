import Foundation
import Testing
@testable import TradingCore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D17 und D19 am Rechenkern: Was Berichte brauchen,
/// um richtig zu trennen und zu zählen. Erfundene Ausführungen, Sollwerte von Hand.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!

private func ausfuehrung(_ id: String, _ iso: String, _ seite: Side, menge: Decimal, preis: Decimal,
                         name: String = "X", nurDatum: Bool = false,
                         produktart: Produktart = .unbekannt) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-" + name, name: name, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", produktart: produktart)
}

// MARK: D17 Das Los trägt das Datumsmerkmal des eigenen Verkaufs

@Test func d17LosTraegtDasDatumsmerkmalDesEigenenVerkaufs() {
    // Zwei Coins, beide am 30.03.2026 zu 100 gekauft und am 01.04.2026 um 00:00 UTC zu 110 verkauft: TESTA nur
    // mit Datum, TESTB mit Uhrzeit. Derselbe Zeitpunkt, zwei Bedeutungen: Buchungstag und Mitternacht.
    func paar(_ coin: String, nurDatum: Bool) -> [Ausfuehrung] {
        [ausfuehrung(coin + "-K", "2026-03-30T09:00:00Z", .buy, menge: 1, preis: 100, name: coin, produktart: .krypto),
         ausfuehrung(coin + "-S", "2026-04-01T00:00:00Z", .sell, menge: 1, preis: 110, name: coin,
                     nurDatum: nurDatum, produktart: .krypto)]
    }
    let jahr = KryptoHaltefrist.jahr(2026, ausfuehrungen: paar("TESTA", nurDatum: true) + paar("TESTB", nurDatum: false))
    #expect(jahr.lose.count == 2)
    #expect(jahr.lose.allSatisfy { $0.verkaufzeit == zeit("2026-04-01T00:00:00Z") && $0.gewinn == 10 })
    let merkmal = Dictionary(uniqueKeysWithValues: jahr.lose.map { ($0.coin, $0.verkaufNurDatum) })
    #expect(merkmal == ["TESTA": true, "TESTB": false])

    // Westlich von UTC trennt das Merkmal die beiden am Monatsende: In UTC−05:00 endet der März um 05:00 UTC des
    // 01.04. Der Verkauf mit Uhrzeit liegt fünf Stunden davor, der Buchungstag 01.04. beginnt erst dann.
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = TimeZone(secondsFromGMT: -5 * 3600)!
    let ende = zeit("2026-04-01T05:00:00Z")
    let imMaerz = jahr.lose.filter {
        Trade.tagesbeginn($0.verkaufzeit, nurDatum: $0.verkaufNurDatum, kalender: kalender) < ende
    }
    #expect(imMaerz.map(\.coin) == ["TESTB"])
}

// MARK: D19 Zwei Tagesverstöße eines Trades sind ein Trade

@Test func d19ZweiTagesverstoesseEinesTradesZaehlenAlsEinTrade() throws {
    // Höchstens 1 Trade je Tag. Am 02. und am 03.03.2026 je um 09:00 und 10:00 ein Stück zu 100 gekauft, am
    // 03.03. um 11:00 alle vier zu 101 in einem Verkauf geschlossen: netto 4 × (101 − 100) = 4.
    let kaeufe = ["2026-03-02T09:00:00Z", "2026-03-02T10:00:00Z", "2026-03-03T09:00:00Z", "2026-03-03T10:00:00Z"]
        .enumerated().map { ausfuehrung("K\($0.offset)-TEST", $0.element, .buy, menge: 1, preis: 100) }
    let verkauf = ausfuehrung("S-TEST", "2026-03-03T11:00:00Z", .sell, menge: 4, preis: 101)
    let bildung = Positionsbildung.bilde(kaeufe + [verkauf])
    #expect(bildung.trades.map(\.id) == ["S-TEST"])
    let maerz = try #require(Zeitspanne.monat(jahr: 2026, monat: 3, zeitzone: utc))
    let bericht = Zeitraumbericht(trades: bildung.trades, zeitraum: maerz, zeitzone: utc, kontowaehrung: "EUR",
                                  regeln: Handelsregeln(maxTradesJeTag: 1))
    #expect(bericht.auswertung.kennzahlen.netto == 4)
    // An beiden Tagen ist der zweite Kauf einer zu viel: zwei Meldungen, beide am selben Trade.
    let meldungen = bericht.regelverstoesse.filter { $0.art == .tradesJeTag }
    #expect(meldungen.map(\.trade) == ["S-TEST", "S-TEST"])
    #expect(Set(meldungen.map(\.tag)) == [zeit("2026-03-02T00:00:00Z"), zeit("2026-03-03T00:00:00Z")])
    #expect(bericht.anzahl(.tradesJeTag) == 2)
    // Als Trade zählt er einmal, wie in der Kachel „Mit Verstoß“ und in der Regeltabelle der Erweiterung.
    #expect(bericht.tradesMitVerstoss(.tradesJeTag) == 1)
    #expect(bericht.disziplin.verletzt == 1)
    #expect(bericht.tradesMitVerstoss(.tagesverlust) == 0)
}
