import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 6 (G9, G19): Best-Exit und die Trade-Zeilen eines Befunds rechnen
/// einen Trade in fremder Währung ohne Stop wie Trade-Liste und Kennzahlen: mit dem geplanten Risiko nach dem
/// Währungsangleich. Alle Werte erfunden. Geprüft werden Werte, keine Texte.
@Suite @MainActor struct RundeSechsBestExitAppTests {
    private typealias T = AppTestdaten

    private static let kurse = Referenzkurse(kurse: [T.tag(2026, 4, 3): ["USD": T.d("1.25")]])

    /// Kraken-Konto in Euro mit einem Trade ETH gegen US-Dollar ohne Stop: Kursergebnis +50, netto +43,90 USD,
    /// Schluss am 03.04.2026. Standard-Risiko 10 EUR. Mit Kurs 1,25: netto 35,12 EUR, also 3,512 R.
    private func modell(mitKurs: Bool = true) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        if mitKurs { m.ezb.kurse = Self.kurse }
        _ = try m.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-kraken.csv", kontonummer: "KR-00001111",
                                kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        try m.setzeStandardRisiko(T.d("10"))
        return m
    }

    /// G9: Die Karte „Best-Exit“ bekam die Trades vor dem Angleich. Der Trade stand dort ohne Risiko, obwohl die
    /// Trade-Liste sein R zeigt. `tradesFuerR` trägt ihn in der Fassung nach dem Angleich.
    @Test func bestExitBekommtDenTradeMitDemRDerTradeListe() throws {
        let m = try modell()
        #expect(m.trades.count == 1)
        let roh = try #require(m.trades.first)
        #expect(roh.risk == nil)
        #expect(BestExit.ausschluss(roh) == .ohneRisiko)

        #expect(m.tradesFuerR.count == 1)
        let fuerR = try #require(m.tradesFuerR.first)
        #expect(fuerR.id == roh.id)
        #expect(fuerR.risikoAngenommen)
        #expect(fuerR.risk == 10)
        #expect(fuerR.rMultiple == T.d("3.512"))
        #expect(m.r(roh) == T.d("3.512"))
        #expect(BestExit.ausschluss(fuerR) == nil)
        #expect(m.fehler == nil)
    }

    /// Ohne EZB-Kurs am Schlusstag gibt es kein R aus zwei Währungen: Der Trade bleibt ohne Risiko.
    @Test func ohneKursBleibtDerTradeOhneRisiko() throws {
        let m = try modell(mitKurs: false)
        #expect(m.tradesFuerR.count == 1)
        let trade = try #require(m.tradesFuerR.first)
        #expect(trade.risk == nil)
        #expect(m.r(trade) == nil)
        #expect(BestExit.ausschluss(trade) == .ohneRisiko)
    }

    /// G19: Der Kopf eines Befunds summiert das R nach dem Angleich, die Zeile darunter zeigte nur das R des Trades
    /// vor dem Angleich und blieb leer. Die Zeile fragt jetzt `r(_:)` wie die Trade-Liste.
    @Test func zeileImBefundTraegtDasRDesKopfes() throws {
        let m = try modell()
        let befund = try #require(m.befunde.first { $0.muster == .ohneStop })
        #expect(befund.summeR == T.d("3.512"))
        let zeilen = m.trades(zu: befund)
        #expect(zeilen.count == 1)
        let trade = try #require(zeilen.first)
        #expect(trade.rMultiple == nil)
        #expect(m.r(trade) == T.d("3.512"))
    }

    /// G9 im Export: Die Datei für die Erweiterung trägt den Best-Exit des Trades, wenn der Kurs am Schlusstag da
    /// ist. Vorher fehlte er immer, und die Erweiterung nannte ihn „ohne Minutenkerzen“, obwohl Kerzen da waren.
    @Test func exportRechnetDenBestExitNachDemAngleich() throws {
        let m = try modell()
        let trades = m.alleTradesMitRisiko
        #expect(trades.count == 1)
        let trade = try #require(trades.first)
        let ordner = FileManager.default.temporaryDirectory
            .appendingPathComponent("appt-zeitkerzen-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: ordner) }
        let speicher = Zeitkerzenspeicher(ordner: ordner)
        let kerze = Zeitkerze(beginn: trade.openTime, dauer: 60, open: 3000, high: 3020, low: 2995, close: 3010)
        // Die Kerzen liegen unter dem Schlüssel des Trades („ETH/USD“), nicht unter dem bloßen Symbol (H1).
        #expect(trade.kerzenschluessel(kontowaehrung: "EUR") == "ETH/USD")
        try speicher.speichere([kerze], symbol: trade.kerzenschluessel(kontowaehrung: "EUR"), quelle: "Test")

        let mitKurs = ExportOrdner.bestExits(trades, kontowaehrung: "EUR", kurse: Self.kurse, speicher: speicher)
        let best = try #require(mitKurs[trade.id])
        #expect(best.risikoAngenommen)
        #expect(best.risiko == 10)
        #expect(best.tatsaechlichR == T.d("3.512"))

        // Ohne Kurs am Schlusstag fehlt der Trade weiter. In der Erweiterung steht er dann bei den Trades ohne Kurs
        // und im Abschnitt Best-Exit gar nicht; nur in einer Antwort in fremder Währung zählt er als „ohne R“.
        let ohneKurs = ExportOrdner.bestExits(trades, kontowaehrung: "EUR", kurse: nil, speicher: speicher)
        #expect(ohneKurs.isEmpty)
    }
}
