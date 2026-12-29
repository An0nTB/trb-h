import Foundation
import Testing
import TradingCore
@testable import TradingQuotes

/// Achte ChatGPT-Prüfung vom 29.12.2026 (Stand ab68dc3), Befunde an Minutenkerzen und Kerzenschlüssel (I1 und I7).
/// Die Datei liegt im Paket TradingQuotes, nicht im Paket der Erweiterung: `ConnectorKern` hängt nicht von
/// TradingQuotes ab, und die Erweiterung gibt den Hinweis der Datei nur wörtlich weiter
/// (`AusstiegsabschnittTests.swift`). Der Fehler beider Befunde lag in der App (`ExportOrdner.kerzenhinweis`,
/// `Ausstiegsdienst`); hier stehen die Teile, die sich in den Paketen zeigen lassen. Die App-Tests dazu stehen in
/// `App/Tests/RundeAchtKerzenAppTests.swift`.
///
/// - `r8I7HinweisZumSchluesselNenntDasGeladenePaar`: war vor der Korrektur rot. Der Export nahm den Hinweis aus dem
///   Vorschlag zum Schlüssel (`Minutenlader.zuordnung(fuer:)`) und nannte USDT, obwohl aus BTCUSDC geladen wurde.
///   Jetzt bildet `Minutenlader.hinweis(fuer:geladen:)` den Satz aus der Währung der geladenen Kerzen.
/// - `r8I7HinweisNenntDieGeladeneWaehrung`: neu mit der Korrektur (die Funktion gab es vorher nicht).
/// - `r8I7HinweisOhneEigeneZuordnungKontrolle`: Kontrolle, vorher und nachher grün.
/// - `r8I1AktieTeiltDenSchluesselKontrolle`: Kontrolle (Voraussetzung des Befunds, so gewollt nach V21).
/// - `r8I1RechnungMitDerKerzeDesAnderenTradesKontrolle`: Kontrolle. Sie rechnet das Gegenbeispiel des Berichts nach
///   (MFE 21, jede Stufe „Ziel zuerst“) und daneben den Fall mit der Kerze in Euro. Der Kern rechnet richtig mit dem,
///   was er bekommt; dass der Euro-Trade die Dollar-Kerze nicht mehr bekommt, zeigt der App-Test.
/// Nur erfundene Daten.

private func r8Zahl(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }
private func r8Zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

// MARK: I7 Hinweis im Export nach einem Abruf aus BTCUSDC

/// Trade „BTC“ in US-Dollar, Kerzenschlüssel „BTC/USD“. Der Nutzer hat unter diesem Schlüssel Binance „BTCUSDC“
/// zugeordnet; der Abruf lädt dieses Paar (USDC gilt wie US-Dollar), und die App speichert zu den Kerzen die Währung
/// der Zuordnung. Der Hinweis im Export nennt kein Paar, aus dem nicht geladen wurde.
@Test func r8I7HinweisZumSchluesselNenntDasGeladenePaar() throws {
    let eigene = Kurszuordnung(journalSymbol: "BTC/USD", quelle: "binance", quellSymbol: "BTCUSDC")
    let geladen = try #require(Minutenlader.zuordnung(aus: eigene))
    #expect(geladen.quelle == "binance")
    #expect(geladen.quellSymbol == "BTCUSDC")
    #expect(geladen.waehrung == "USDC")
    #expect(geladen.naeherung == nil)

    // Wie `ExportOrdner.kerzenhinweis(symbol: "BTC/USD", quelle: "Binance", waehrungen: ["USDC"])`.
    let waehrung = try #require(geladen.waehrung)
    let hinweis = Minutenlader.hinweis(fuer: "BTC/USD", geladen: [waehrung]) ?? ""
    #expect(!hinweis.contains("USDT"), "Hinweis im Export: \(hinweis)")
    #expect(hinweis == "Kurs in USDC statt USD (Binance führt kein USD).")
}

/// Der Satz nennt, was geladen wurde. Ohne Angabe (Kerzen aus der Zeit, bevor die App die Währung mitspeicherte)
/// steht die allgemeine Fassung, die für jedes Paar von Binance stimmt.
@Test func r8I7HinweisNenntDieGeladeneWaehrung() {
    let usdt = "Kurs in USDT statt USD (Binance führt kein USD)."
    let allgemein = "Kurs aus einem Stablecoin-Paar statt USD (Binance führt kein USD)."
    #expect(Minutenlader.hinweis(fuer: "BTC/USD", geladen: ["USDT"]) == usdt)
    // Derselbe Wortlaut wie beim Abruf aus dem Vorschlag.
    #expect(Minutenlader.hinweis(fuer: "BTC/USD", geladen: ["USDT"]) == Minutenlader.zuordnung(fuer: "BTC/USD")?.naeherung)
    #expect(Minutenlader.hinweis(fuer: "BTC/USD", geladen: ["usdc", "USDC "])
            == "Kurs in USDC statt USD (Binance führt kein USD).")
    #expect(Minutenlader.hinweis(fuer: "BTC/USD", geladen: ["USDT", "USDC"])
            == "Kurs in USDT und USDC statt USD (Binance führt kein USD).")
    #expect(Minutenlader.hinweis(fuer: "BTC/USD", geladen: []) == allgemein)
    #expect(Minutenlader.hinweis(fuer: "BTC/USD", geladen: ["USD"]) == nil)

    // Der Hinweis zum Krypto-CFD eines MetaTrader-Symbols bleibt davor stehen.
    let cfd = "Krypto-CFD des Brokers, Kurs von Binance als Näherung."
    #expect(Minutenlader.hinweis(fuer: "btcusd", geladen: ["USDT"]) == cfd + " " + usdt)
    #expect(Minutenlader.hinweis(fuer: "btcusd", geladen: []) == cfd + " " + allgemein)
    #expect(Minutenlader.hinweis(fuer: "btceur", geladen: ["EUR"]) == cfd)

    // Ein Schlüssel, der nicht auf US-Dollar lautet, bekommt wie bisher keinen Satz; ohne Krypto-Paar gar nichts.
    #expect(Minutenlader.hinweis(fuer: "BTC", geladen: ["EUR"]) == nil)
    #expect(Minutenlader.hinweis(fuer: "BTC/USDT", geladen: ["USDT"]) == nil)
    #expect(Minutenlader.hinweis(fuer: "AAPL.US", geladen: ["USD"]) == nil)
    #expect(Minutenlader.hinweis(fuer: "de40", geladen: []) == nil)
}

/// Ohne eigene Zuordnung lädt der Abruf aus dem Vorschlag, also aus BTCUSDT; der Hinweis stimmt dann.
@Test func r8I7HinweisOhneEigeneZuordnungKontrolle() throws {
    guard case .zuordnung(let vorschlag) = Kurszuordner.vorschlag(fuer: "BTC/USD") else {
        Issue.record("Kein Vorschlag für BTC/USD")
        return
    }
    let geladen = try #require(Minutenlader.zuordnung(aus: vorschlag))
    #expect(geladen.quellSymbol == "BTCUSDT")
    #expect(geladen.naeherung == "Kurs in USDT statt USD (Binance führt kein USD).")
    let hinweis = Minutenlader.zuordnung(fuer: "BTC/USD")?.naeherung
    #expect(hinweis == geladen.naeherung)
}

// MARK: I1 Aktie in zwei Währungen unter einem Schlüssel

/// Eine Aktie behält in jeder Währung ihr Kürzel als Schlüssel, und Alpaca liefert US-Dollar. Krypto der Liste ist
/// getrennt.
@Test func r8I1AktieTeiltDenSchluesselKontrolle() {
    #expect(Kurszuordner.kursschluessel(symbol: "AAPL", waehrung: "EUR") == "AAPL")
    #expect(Kurszuordner.kursschluessel(symbol: "AAPL", waehrung: "USD") == "AAPL")
    #expect(Kurszuordnung(journalSymbol: "AAPL", quelle: "alpaca", quellSymbol: "AAPL").waehrung == "USD")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: "USD") == "BTC/USD")
    #expect(Kurszuordner.kursschluessel(symbol: "BTC", waehrung: "EUR") == "BTC")
}

/// Gegenbeispiel des Berichts: B kauft 1 Stück zu 80 EUR mit Stop 79,20 und verkauft eine Minute später zu 80,80
/// (+0,80 EUR, 1 R). Unter demselben Schlüssel liegt die Minute des Dollar-Trades: 100, 101, 99,50, 101.
@Test func r8I1RechnungMitDerKerzeDesAnderenTradesKontrolle() throws {
    let beginn = r8Zeit("2026-10-15T15:00:00Z")
    let b = Trade(id: "TEST-B", symbol: "AAPL", side: .buy, lots: 1, openTime: beginn,
                  closeTime: beginn.addingTimeInterval(60), openPrice: 80, closePrice: r8Zahl("80.80"),
                  stopLoss: r8Zahl("79.20"), profit: r8Zahl("0.80"), produktart: .aktie, waehrung: "EUR")
    #expect(b.rMultiple == 1)

    // Mit der Kerze in US-Dollar: MFE 101 − 80 = 21 statt 0,80; jede Stufe endet am Ziel.
    let dollar = Zeitkerze(beginn: beginn, dauer: 60, open: 100, high: 101, low: r8Zahl("99.50"), close: 101)
    let analyse = try #require(Ausstiegsanalyse(trade: b, kerzen: [dollar]))
    #expect(analyse.mfe == 21)
    #expect(analyse.mae == 0)
    #expect(analyse.mfeR == r8Zahl("26.25"))
    #expect(analyse.liegengelassen == r8Zahl("20.20"))
    let best = try #require(BestExit(trade: b, kerzen: [dollar]))
    let ausgaenge: [BestExit.Ausgang] = best.stufen.map(\.ausgang)
    let ergebnisse: [Decimal] = best.stufen.map(\.r)
    #expect(ausgaenge == [.ziel, .ziel, .ziel, .ziel])
    #expect(ergebnisse == [1, r8Zahl("1.5"), 2, 3])
    #expect(best.theoretischesMaximumR == r8Zahl("26.25"))

    // Daneben dieselbe Minute in Euro: MFE 0,80; nur das Ziel bei 1 R wird berührt, darüber gilt das Ergebnis.
    let euro = Zeitkerze(beginn: beginn, dauer: 60, open: 80, high: r8Zahl("80.80"), low: r8Zahl("79.60"),
                         close: r8Zahl("80.80"))
    let richtig = try #require(Ausstiegsanalyse(trade: b, kerzen: [euro]))
    #expect(richtig.mfe == r8Zahl("0.80"))
    #expect(richtig.liegengelassen == 0)
    let bestRichtig = try #require(BestExit(trade: b, kerzen: [euro]))
    let ausgaengeRichtig: [BestExit.Ausgang] = bestRichtig.stufen.map(\.ausgang)
    let ergebnisseRichtig: [Decimal] = bestRichtig.stufen.map(\.r)
    #expect(ausgaengeRichtig == [.ziel, .tatsaechlich, .tatsaechlich, .tatsaechlich])
    #expect(ergebnisseRichtig == [1, 1, 1, 1])
}
