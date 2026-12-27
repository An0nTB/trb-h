import Foundation
import Testing
import TradingCore
@testable import Trading_Buddy

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Fehlermuster und Gruppen“, Teil App: Die Trades ohne
/// Setup stehen unter „Stärken und Schwächen“ als eigene Gruppe und heißen dort wie in der Aufteilung nach Setup
/// (FÜ2); „ohne Uhrzeit“ ist nur bei Stunde, Trade-Nummer und Haltedauer ein Platzhalter. Erfundene Trades. Geprüft
/// werden Werte, keine übersetzten Texte.
@MainActor @Suite struct RundeFuenfGruppenAppTests {
    private typealias T = AppTestdaten

    /// Ein Stück long von 100, 09:00 bis 09:30 am 15.10.2026.
    private func trade(_ id: String, _ symbol: String, netto: Decimal) -> Trade {
        Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, 9),
              closeTime: T.zeit(2026, 10, 15, 9, 30), openPrice: 100, closePrice: 100 + netto, profit: netto)
    }

    /// Zwei Trades mit „Day“ gewinnen je 10, zwei ohne Setup verlieren je 10. Die Gruppe ohne Setup trägt den
    /// leeren Schlüssel und den Namen aus `Gruppenname.setup`, nicht „Setup“ mit leerem Namen.
    @Test func tradesOhneSetupHeissenUnterStaerkenUndSchwaechenWieInDerAufteilung() throws {
        let trades = [trade("TEST-A", "X01", netto: 10), trade("TEST-B", "X02", netto: 10),
                      trade("TEST-C", "X03", netto: -10), trade("TEST-D", "X04", netto: -10)]
        let ergebnis = Tiefenanalyse.staerkenUndSchwaechen(trades, zeitzone: T.utc,
                                                           setups: ["TEST-A": "Day", "TEST-B": "Day"], mindestanzahl: 2)
        let ohne = try #require(ergebnis.schwaechste.first { $0.dimension == .setup })
        let day = try #require(ergebnis.staerkste.first { $0.dimension == .setup })
        #expect(ohne.schluessel == Gruppenname.ohneSetup)
        #expect(ohne.tradeIDs.sorted() == ["TEST-C", "TEST-D"])
        #expect(ohne.netto == -20)
        #expect(Auswertungsquelle.gruppenName(ohne) == Gruppenname.setup(Gruppenname.ohneSetup))
        #expect(Auswertungsquelle.gruppenName(day) != Auswertungsquelle.gruppenName(ohne))
        #expect(Auswertungsquelle.gruppenName(day).contains("Day"))
    }

    /// Im PDF behält ein Symbol, das wie der Platzhalter heißt, seinen Namen; bei Stunde, Trade-Nummer und
    /// Haltedauer steht der Platzhalter im Klartext.
    @Test func ohneUhrzeitIstNurBeiDenZeitgruppenEinPlatzhalter() {
        let klartext = Aufteilung.stunde.berichtSchluessel(Gruppe.ohneUhrzeit)
        #expect(klartext != Gruppe.ohneUhrzeit)
        #expect(Aufteilung.haltedauer.berichtSchluessel(Gruppe.ohneUhrzeit) == klartext)
        #expect(Aufteilung.tradeNummerAmTag.berichtSchluessel(Gruppe.ohneUhrzeit) == klartext)
        #expect(Aufteilung.symbol.berichtSchluessel(Gruppe.ohneUhrzeit) == Gruppe.ohneUhrzeit)
    }
}
