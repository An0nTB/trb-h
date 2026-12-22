import Foundation
import Testing
import TradingCore
import TradingStore
import TradingRates
@testable import Trading_Buddy

/// ChatGPT-Review bd63baa, Befund 3: Das geplante Risiko steht in Kontowährung und kommt bei Fremdwährungs-Trades
/// erst nach dem Angleich dazu. Der PDF-Bericht muss dieselben R-Werte zeigen wie die App.
@Suite @MainActor struct BerichtRisikoFremdwaehrungTests {
    private typealias T = AppTestdaten

    @Test func usdTradeHatImBerichtDasselbeRWieInDerApp() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        m.ezb.kurse = Referenzkurse(kurse: [T.tag(2026, 4, 3): ["USD": T.d("1.25")]])
        _ = try m.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-kraken.csv", kontonummer: "KR-00001111",
                                kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        try m.setzeStandardRisiko(T.d("10"))

        // App: 43,90 USD / 1,25 = 35,12 EUR gegen 10 EUR angenommenes Risiko.
        #expect(m.kennzahlen.anzahlMitR == 1)
        #expect(m.kennzahlen.erwartungswertR == T.d("3.512"))

        let bericht = m.monatsbericht(T.zeit(2026, 4, 15), jetzt: T.zeit(2026, 5, 1)).bericht
        #expect(bericht.auswertung.kennzahlen.anzahlMitR == 1)
        #expect(bericht.auswertung.kennzahlen.erwartungswertR == T.d("3.512"))
        #expect(m.fehler == nil)
    }
}
