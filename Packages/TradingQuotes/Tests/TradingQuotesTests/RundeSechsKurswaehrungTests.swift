import Foundation
import Testing
@testable import TradingQuotes

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 5 (G7; Tim 27.12.2026, Doc 02 Nr. 109): Eine offene
/// Position wird nur mit einem Kurs in ihrer Währung bewertet. Eine Krypto-Position, die nicht auf Euro lautet,
/// sucht ihren Kurs im passenden Paar. Nur erfundene Daten.

private func zuordnung(_ schluessel: String) -> Kurszuordnung? {
    if case .zuordnung(let z) = Kurszuordner.vorschlag(fuer: schluessel) { return z }
    return nil
}

/// Die Krypto-Importe nennen das Symbol nach dem Basiswert, die Währung steht daneben. Vorher bekam „BTC“ gegen
/// USDT den Vorschlag „BTC/EUR“.
@Test func r6G7KryptoSuchtImPaarSeinerWaehrung() {
    let schluessel: [String] = ["USDT", "USDC", "USD", "CHF", "usdt"].map {
        Kurszuordner.kursschluessel(symbol: "BTC", waehrung: $0)
    }
    #expect(schluessel == ["BTC/USDT", "BTC/USDC", "BTC/USD", "BTC/CHF", "BTC/USDT"])
    let quellSymbole: [String?] = schluessel.map { zuordnung($0)?.quellSymbol }
    #expect(quellSymbole == ["BTC/USDT", "BTC/USDC", "BTC/USD", "BTC/CHF", "BTC/USDT"])
    let z = zuordnung("BTC/USDT")
    #expect(z?.quelle == "kraken")
    #expect(z?.naeherung == nil)
    #expect(z?.waehrung == "USDT")
    #expect(z?.sperre(positionswaehrung: "USDT") == nil)
}

/// In Euro und ohne Angabe bleibt der Schlüssel das Symbol: Der Vorschlag ist wie bisher das Euro-Paar, und eine
/// eigene Zuordnung unter „BTC“ gilt weiter.
@Test func r6G7InEuroBleibtDerSchluesselDasSymbol() {
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: "EUR") == "BTC")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: " eur ") == "BTC")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: nil) == "BTC")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: "") == "BTC")
    #expect(zuordnung("BTC")?.quellSymbol == "BTC/EUR")
    #expect(zuordnung("BTC")?.sperre(positionswaehrung: "EUR") == nil)
}

/// Alles andere sucht unter seinem Symbol, unverändert geschrieben: Aktien, Paare, Tickets aus MetaTrader.
@Test func r6G7AndereSymboleBleibenWieSieSind() {
    #expect(Kurszuordner.kursschluessel(symbol: "Testwert AG", waehrung: "USD") == "Testwert AG")
    #expect(Kurszuordner.kursschluessel(symbol: "AAPL.US", waehrung: "USD") == "AAPL.US")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC/USDT", waehrung: "USDT") == "BTC/USDT")
    #expect(Kurszuordner.kursschluessel(symbol: "btcusd", waehrung: nil) == "btcusd")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: "BTC") == "BTC")
}

/// Ohne Paar in der Währung der Position gibt es keinen Vorschlag und damit keine Bewertung.
@Test func r6G7OhnePaarKeinVorschlag() {
    let schluessel = Kurszuordner.kursschluessel(symbol: "BTC", waehrung: "EURC")
    #expect(schluessel == "BTC/EURC")
    #expect(Kurszuordner.vorschlag(fuer: schluessel) == .ohneQuelle(grund: Kurszuordner.grundUnbekannt))
}

/// Währung des Kurses je Quelle, aus dem Quellsymbol.
@Test func r6G7KurswaehrungJeQuelle() {
    func w(_ quelle: String, _ symbol: String) -> String? { Kurszuordner.kurswaehrung(quelle: quelle, quellSymbol: symbol) }
    #expect(w("kraken", "BTC/EUR") == "EUR")
    #expect(w("kraken", "btc/usdt") == "USDT")
    #expect(w("kraken", "BTCEUR") == nil)
    #expect(w("kraken", "BTC/") == nil)
    #expect(w("kraken", "BTC/EUR/USD") == nil)
    #expect(w("coinbase", "BTC-USD") == "USD")
    #expect(w("coinbase", "BTCUSD") == nil)
    #expect(w("binance", "BTCUSDT") == "USDT")
    #expect(w("binance", "ethbtc") == "BTC")
    // „BTCFDUSD“ endet auf „USD“, lautet aber auf FDUSD, nicht auf US-Dollar.
    #expect(w("binance", "BTCFDUSD") == "FDUSD")
    #expect(w("binance", "BTC/USDT") == nil)
    #expect(w("alpaca", "AAPL") == "USD")
    #expect(w("unbekannt", "BTC/EUR") == nil)
}

/// Binance nennt Paare ohne Trennzeichen. Die Währung des Kurses ergibt sich aus dem Ende des Symbols, auch hinter
/// einem Basiswert, den die Liste der Vorschläge nicht führt (Durchsicht zu Paket 5: „SHIBUSDT“ blieb ohne Währung,
/// eine richtige eigene Zuordnung damit ohne Bewertung).
@Test func r6G7BinanceGegenwertAuchOhneBekanntenBasiswert() {
    func w(_ symbol: String) -> String? { Kurszuordner.kurswaehrung(quelle: "binance", quellSymbol: symbol) }
    #expect(w("BNBUSDT") == "USDT")
    #expect(w("SHIBUSDT") == "USDT")
    #expect(w("shibeur") == "EUR")
    #expect(w("SOLBNB") == "BNB")
    #expect(w("ETHTUSD") == "TUSD")
    // Ein bekannter Basiswert geht vor: ADA gegen Euro, nicht „AD“ gegen einen Gegenwert, der auf EUR endet.
    #expect(w("ADAEUR") == "EUR")
    // Binance führt kein USD: Ein Symbol, das nur auf „USD“ endet, bekommt hinter fremdem Basiswert keine Währung.
    #expect(w("PEPEUSD") == nil)
    #expect(w("USDT") == nil)
    #expect(w("XYZ") == nil)
    let eigene = Kurszuordnung(journalSymbol: "SHIB", quelle: "binance", quellSymbol: "SHIBUSDT")
    #expect(eigene.sperre(positionswaehrung: "USDT") == nil)
    #expect(eigene.sperre(positionswaehrung: "EUR") == .andereWaehrung(kurs: "USDT", position: "EUR"))
    let fd = Kurszuordnung(journalSymbol: "BTC/FDUSD", quelle: "binance", quellSymbol: "BTCFDUSD")
    #expect(fd.sperre(positionswaehrung: "FDUSD") == nil)
    #expect(fd.sperre(positionswaehrung: "USD") == .andereWaehrung(kurs: "FDUSD", position: "USD"))
}

/// „BTCAEUR“ lautet auf den Stablecoin AEUR, nicht auf Euro: Hinter einem Basiswert, den die Listen führen, ist das
/// eindeutig. Hinter einem unbekannten bleibt es beim Euro, weil „IOTAEUR“ IOTA gegen Euro ist. Vorher galt der
/// AEUR-Kurs als Euro-Kurs und bewertete eine Position in Euro (Durchsicht zu Paket 6).
@Test func r6G7BinanceEuroStablecoinIstNichtEuro() {
    func w(_ symbol: String) -> String? { Kurszuordner.kurswaehrung(quelle: "binance", quellSymbol: symbol) }
    #expect(w("BTCAEUR") == "AEUR")
    #expect(w("ETHAEUR") == "AEUR")
    #expect(w("BNBAEUR") == "AEUR")
    #expect(w("ADAAEUR") == "AEUR")
    #expect(w("ADAEUR") == "EUR")
    #expect(w("IOTAEUR") == "EUR")
    #expect(w("BTCEUR") == "EUR")
    let aeur = Kurszuordnung(journalSymbol: "BTC", quelle: "binance", quellSymbol: "BTCAEUR")
    #expect(aeur.sperre(positionswaehrung: "EUR") == .andereWaehrung(kurs: "AEUR", position: "EUR"))
    #expect(aeur.sperre(positionswaehrung: "AEUR") == nil)
}

/// Der Euro-Kurs darf eine Position in USDT nicht bewerten, und umgekehrt. Vorher fehlte der Vergleich.
@Test func r6G7KursInAndererWaehrungIstGesperrt() {
    let euro = Kurszuordnung(journalSymbol: "BTC", quelle: "kraken", quellSymbol: "BTC/EUR")
    #expect(euro.sperre(positionswaehrung: "USDT") == .andereWaehrung(kurs: "EUR", position: "USDT"))
    #expect(euro.sperre(positionswaehrung: "usd") == .andereWaehrung(kurs: "EUR", position: "USD"))
    #expect(euro.sperre(positionswaehrung: "EUR") == nil)
    // US-Aktie über Alpaca in einem Euro-Depot: Kurs in US-Dollar, Einstand in Euro.
    let aktie = Kurszuordnung(journalSymbol: "Testwert AG", quelle: "alpaca", quellSymbol: "TEST")
    #expect(aktie.sperre(positionswaehrung: "EUR") == .andereWaehrung(kurs: "USD", position: "EUR"))
    #expect(aktie.sperre(positionswaehrung: "USD") == nil)
    // USDT und USD sind zwei Währungen.
    let tether = Kurszuordnung(journalSymbol: "BTC/USDT", quelle: "binance", quellSymbol: "BTCUSDT")
    #expect(tether.sperre(positionswaehrung: "USD") == .andereWaehrung(kurs: "USDT", position: "USD"))
    #expect(tether.sperre(positionswaehrung: "USDT") == nil)
}

/// Ohne Währung der Position gibt es nichts zu vergleichen (Ticket aus MetaTrader, Hand-Trade). Ohne Währung des
/// Kurses wird eine Position mit Währung nicht bewertet.
@Test func r6G7OhneAngabeUndOhneKurswaehrung() {
    let euro = Kurszuordnung(journalSymbol: "btceur", quelle: "kraken", quellSymbol: "BTC/EUR")
    #expect(euro.sperre(positionswaehrung: nil) == nil)
    #expect(euro.sperre(positionswaehrung: " ") == nil)
    let ohne = Kurszuordnung(journalSymbol: "BTC", quelle: "kraken", quellSymbol: "XBTEUR")
    #expect(ohne.waehrung == nil)
    #expect(ohne.sperre(positionswaehrung: "EUR") == .waehrungUnbekannt(position: "EUR"))
    #expect(ohne.sperre(positionswaehrung: nil) == nil)
    #expect(Kurszuordner.sperre(quelle: "kraken", quellSymbol: "BTC/EUR", positionswaehrung: "EUR") == nil)
}
