import Foundation
import Testing
import TradingCore
import TradingQuotes
import TradingStore
@testable import Trading_Buddy

/// Merkt die Adressen der Abrufe, ohne dass einer hinausgeht.
private final class Abrufmerker: @unchecked Sendable {
    private let schloss = NSLock()
    private var adressen: [String] = []

    func merke(_ adresse: String) { schloss.withLock { adressen.append(adresse) } }
    var alle: [String] { schloss.withLock { adressen } }
}

/// Siebte ChatGPT-Prüfung vom 28.12.2026, H1: Minutenkerzen liefen je Symbol. Ein Trade „BTC“ gegen USDT bekam die
/// Kerzen des Euro-Paars; Best-Exit und Ausstiegsanalyse verglichen Kurse in zwei Währungen. Jetzt gilt ein
/// Schlüssel je Trade aus Symbol und Kurswährung für Abruf, Speicher und Lesen. Alle Werte erfunden.
@Suite @MainActor struct RundeSiebenMinutenkerzenAppTests {
    private typealias T = AppTestdaten

    private static let beginn = T.zeit(2026, 10, 15, 10, 0)
    /// Die Minute des Trades gegen USDT: Das Ziel bei 1 R (60.125) wird berührt, der Stop (59.875) nicht.
    private static let kerzeUSDT = Zeitkerze(beginn: beginn, dauer: 60, open: 60_000, high: 60_125, low: 59_950,
                                             close: 60_125)
    /// Dieselbe Minute des Euro-Paars: liegt ganz unter dem Stop in USDT.
    private static let kerzeEUR = Zeitkerze(beginn: beginn, dauer: 60, open: 48_000, high: 48_100, low: 47_960,
                                            close: 48_100)

    /// Kauf 1 BTC zu 60.000 mit Stop 59.875, eine Minute später zu 60.125 verkauft: +125, also 1 R.
    private func trade(_ id: String = "TEST-BTC-0001", waehrung: String?) -> Trade {
        Trade(id: id, symbol: "BTC", side: .buy, lots: 1, openTime: Self.beginn,
              closeTime: Self.beginn.addingTimeInterval(60), openPrice: 60_000, closePrice: 60_125,
              stopLoss: 59_875, profit: 125, produktart: .krypto, waehrung: waehrung)
    }

    /// Derselbe Handel gegen Euro: Kauf zu 48.000 mit Stop 47.900, verkauft zu 48.100.
    private func euroTrade() -> Trade {
        Trade(id: "TEST-BTC-0002", symbol: "BTC", side: .buy, lots: 1, openTime: Self.beginn,
              closeTime: Self.beginn.addingTimeInterval(60), openPrice: 48_000, closePrice: 48_100,
              stopLoss: 47_900, profit: 100, produktart: .krypto, waehrung: "EUR")
    }

    private func ordner() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("appt-zeitkerzen-\(UUID().uuidString)", isDirectory: true)
    }

    /// Der Schlüssel trägt die Währung, auf die die Kurse des Trades lauten; Euro und ein Ticket bleiben beim Symbol.
    @Test func schluesselTraegtDieWaehrungDesTrades() {
        #expect(trade(waehrung: "USDT").kerzenschluessel() == "BTC/USDT")
        #expect(trade(waehrung: "USD").kerzenschluessel() == "BTC/USD")
        #expect(trade(waehrung: "EUR").kerzenschluessel() == "BTC")

        // Nach dem Währungsangleich stehen die Beträge in Kontowährung, die Kurse weiter in USDT.
        var angeglichen = trade(waehrung: nil)
        angeglichen.kurswaehrung = "USDT"
        #expect(angeglichen.kerzenschluessel(kontowaehrung: "EUR") == "BTC/USDT")

        // Ein Ticket aus einem Auszug trägt keine Währung und bleibt bei seinem Symbol, auch im Dollar-Konto.
        let ticket = trade(waehrung: nil)
        #expect(!ticket.istHandTrade)
        #expect(ticket.kerzenschluessel(kontowaehrung: "USD") == "BTC")

        // Für einen Hand-Trade wählt die Kontowährung das Paar (Doc 02 Nr. 113 und 117).
        let hand = trade("hand-test-0001", waehrung: nil)
        #expect(hand.istHandTrade)
        #expect(hand.kerzenschluessel(kontowaehrung: "USD") == "BTC/USD")
        #expect(hand.kerzenschluessel(kontowaehrung: "EUR") == "BTC")
        #expect(hand.kerzenschluessel() == "BTC")
    }

    /// Kerzen passen nur in der Währung des Trades; USDT und USDC gelten wie US-Dollar.
    @Test func kerzenPassenNurInDerWaehrungDesTrades() {
        let usdt = Kurszuordnung(journalSymbol: "BTC/USDT", quelle: "binance", quellSymbol: "BTCUSDT")
        let euro = Kurszuordnung(journalSymbol: "BTC", quelle: "binance", quellSymbol: "BTCEUR")
        let aktie = Kurszuordnung(journalSymbol: "APPT", quelle: "alpaca", quellSymbol: "APPT")
        let unbekannt = Kurszuordnung(journalSymbol: "BTC", quelle: "appt-quelle", quellSymbol: "APPT")

        #expect(trade(waehrung: "USDT").kerzenPassen(usdt))
        #expect(!trade(waehrung: "USDT").kerzenPassen(euro))
        #expect(trade(waehrung: "USD").kerzenPassen(usdt))
        #expect(trade(waehrung: "USDC").kerzenPassen(usdt))
        #expect(euroTrade().kerzenPassen(euro))
        #expect(!euroTrade().kerzenPassen(usdt))
        // Eine in Euro gehandelte Aktie mit eigenem US-Kürzel: Kerzen in US-Dollar passen nicht.
        #expect(!euroTrade().kerzenPassen(aktie))
        // Ohne Währung am Trade (Ticket, Hand-Trade) gibt es nichts zu vergleichen.
        #expect(trade(waehrung: nil).kerzenPassen(euro))
        // Ergibt sich die Währung der Kerzen nicht, passen sie nicht.
        #expect(!euroTrade().kerzenPassen(unbekannt))
    }

    private func dienst(_ speicher: UserDefaults, abruf: @escaping Abruf) -> Kursdienst {
        Kursdienst(speicher: speicher, schluesselbund: Schluesselbund(ablage: SpeicherSchluesselablage()),
                   abruf: abruf,
                   verlaufsdatei: FileManager.default.temporaryDirectory
                       .appendingPathComponent("appt-verlaeufe-\(UUID().uuidString).json"))
    }

    /// Der Abruf fragt das Paar in der Währung des Trades an („BTCUSDT“), nicht das Euro-Paar. Die Antwort ist ein
    /// Fehler, damit nichts gespeichert wird; der Fehler steht unter dem Schlüssel des Trades.
    @Test func abrufFragtDasPaarInDerWaehrungDesTradesAn() async throws {
        let name = "appt-minuten-\(UUID().uuidString)"
        let speicher = try #require(UserDefaults(suiteName: name))
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let merker = Abrufmerker()
        let d = dienst(speicher) { anfrage in
            merker.merke(anfrage.url.absoluteString)
            return (500, Data())
        }
        d.setzeAktiv(true)
        let jetzt = Self.beginn.addingTimeInterval(86_400)

        let abruf = await d.ladeMinutenkerzen(fuer: [trade(waehrung: "USDT")], jetzt: jetzt)
        #expect(abruf.geladen == 0)
        #expect(abruf.ohneQuelle == 0)
        #expect(abruf.fehler.keys.sorted() == ["BTC/USDT"])
        let adressen = merker.alle
        #expect(adressen.count == 1)
        let erste = try #require(adressen.first)
        #expect(erste.contains("symbol=BTCUSDT"))
        #expect(!erste.contains("BTCEUR"))

        // Kontrolle: Der Handel gegen Euro fragt weiter das Euro-Paar an.
        let euro = await d.ladeMinutenkerzen(fuer: [euroTrade()], jetzt: jetzt)
        #expect(euro.fehler.keys.sorted() == ["BTC"])
        let zweite = try #require(merker.alle.last)
        #expect(merker.alle.count == 2)
        #expect(zweite.contains("symbol=BTCEUR"))
        d.setzeAktiv(false)
    }

    /// Eine eigene Zuordnung auf ein Paar in anderer Währung lädt keine Kerzen: Der Trade zählt als ohne Quelle,
    /// kein Abruf geht hinaus.
    @Test func zuordnungInAndererWaehrungLaedtNichts() async throws {
        let name = "appt-minuten-\(UUID().uuidString)"
        let speicher = try #require(UserDefaults(suiteName: name))
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(speicher) { _ in
            Issue.record("Abruf trotz anderer Währung")
            return (500, Data())
        }
        d.setzeAktiv(true)
        d.setzeZuordnung(Kurszuordnung(journalSymbol: "BTC/USDT", quelle: "kraken", quellSymbol: "BTC/EUR"))
        let abruf = await d.ladeMinutenkerzen(fuer: [trade(waehrung: "USDT")],
                                              jetzt: Self.beginn.addingTimeInterval(86_400))
        #expect(abruf.ohneQuelle == 1)
        #expect(abruf.fehler.isEmpty)
        #expect(abruf.geladen == 0)
        d.setzeAktiv(false)
    }

    /// Best-Exit im Export liest unter dem Schlüssel des Trades. Unter „BTC“ liegen Euro-Kerzen (so hat sie der
    /// alte Abruf gespeichert), unter „BTC/USDT“ die richtigen: Die Stufe 1 R endet am Ziel. Vorher las der Trade
    /// die Euro-Kerze, und jede Stufe endete mit „Stop zuerst“ bei −1 R.
    @Test func bestExitLiestDieKerzenInDerWaehrungDesTrades() throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let speicher = Zeitkerzenspeicher(ordner: ort)
        try speicher.speichere([Self.kerzeEUR], symbol: "BTC", quelle: "Test")
        let usdt = trade(waehrung: "USDT")

        // Nur die Euro-Kerzen sind da: Der Trade gegen USDT bekommt keinen Best-Exit statt eines falschen.
        let ohne = ExportOrdner.bestExits([usdt], kontowaehrung: "USDT", kurse: nil, speicher: speicher)
        #expect(ohne.isEmpty)

        try speicher.speichere([Self.kerzeUSDT], symbol: "BTC/USDT", quelle: "Test")
        let mit = ExportOrdner.bestExits([usdt, euroTrade()], kontowaehrung: "USDT", kurse: nil, speicher: speicher)
        let best = try #require(mit[usdt.id])
        #expect(best.tatsaechlichR == 1)
        let stufe = try #require(best.stufen.first)
        #expect(stufe.ziel == 1)
        #expect(stufe.ausgang == .ziel)
        #expect(stufe.r == 1)
        #expect(best == BestExit(trade: usdt, kerzen: [Self.kerzeUSDT]))

        // Zum Vergleich die alte Rechnung mit der Euro-Kerze: Stop zuerst.
        let alt = try #require(BestExit(trade: usdt, kerzen: [Self.kerzeEUR]))
        #expect(alt.stufen.first?.ausgang == .stop)
        #expect(alt.stufen.first?.r == -1)
    }

    /// Die Ausstiegsanalyse liest je Trade unter seinem Schlüssel: der Handel gegen USDT die Kerzen in USDT, der
    /// Handel gegen Euro die Euro-Kerzen unter „BTC“. Vorher lasen beide unter „BTC“, und der Handel gegen USDT
    /// zeigte den Abstand der beiden Währungen als Bewegung gegen den Trade (12.040 statt 50).
    @Test func ausstiegsanalyseLiestJeTradeUnterSeinemSchluessel() async throws {
        let ort = ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let d = Ausstiegsdienst(speicher: Zeitkerzenspeicher(ordner: ort))
        try await d.uebernimm([Self.kerzeEUR], symbol: "BTC", quelle: "Test")
        let usdt = trade(waehrung: "USDT")
        let euro = euroTrade()

        // Nur Euro-Kerzen: keine Analyse für den Handel gegen USDT.
        #expect(!d.hatKerzen(usdt.kerzenschluessel()))
        let ohne = await d.analysen([usdt, euro])
        #expect(ohne[usdt.id] == nil)
        #expect(ohne[euro.id] == Ausstiegsanalyse(trade: euro, kerzen: [Self.kerzeEUR], nachlauf: Ausstiegsdienst.nachlauf))
        let leer = await d.chartkerzen(usdt)
        #expect(leer.isEmpty)

        try await d.uebernimm([Self.kerzeUSDT], symbol: "BTC/USDT", quelle: "Test")
        let mit = await d.analysen([usdt, euro])
        let analyse = try #require(mit[usdt.id])
        #expect(analyse == Ausstiegsanalyse(trade: usdt, kerzen: [Self.kerzeUSDT], nachlauf: Ausstiegsdienst.nachlauf))
        #expect(analyse.mae == 50)
        #expect(mit[euro.id] == ohne[euro.id])
        let chart = await d.chartkerzen(usdt)
        #expect(chart == [Self.kerzeUSDT])
        let einzeln = await d.analyse(usdt)
        #expect(einzeln == analyse)
    }
}
