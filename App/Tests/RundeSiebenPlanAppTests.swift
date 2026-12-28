import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Siebte ChatGPT-Prüfung vom 28.12.2026, H12: Die Tagesseite gibt für „Plan vor dem ersten Trade“ die Trades ohne
/// EZB-Kurs als Umfeld mit (`TagModell.planwirkung(_:)` über den Währungsangleich), wie PDF und Erweiterung. Sie
/// stehen in keiner Summe, bestimmen aber mit, wann der erste Einstieg eines Tages war. Nur erfundene Daten.
@MainActor @Suite struct RundeSiebenPlanAppTests {
    private typealias T = AppTestdaten

    private let tag = AppTestdaten.tag(2026, 10, 15)

    private func trade(_ id: String, von: Int, bis: Int, minuten: Int = 0, gewinn: Decimal,
                       waehrung: String? = nil) -> Trade {
        Trade(id: id, symbol: "Testwert \(id)", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, von),
              closeTime: T.zeit(2026, 10, 15, bis, minuten), openPrice: 100, closePrice: 100 + gewinn, profit: gewinn,
              waehrung: waehrung)
    }

    /// S in USD von 08:00 bis 08:30 (+5 USD), A in EUR von 09:00 bis 10:00 (+10). Ohne Kurse bleibt S ohne Kurs.
    private var angleich: Waehrungsangleich {
        let s = trade("TEST-S", von: 8, bis: 8, minuten: 30, gewinn: 5, waehrung: "USD")
        let a = trade("TEST-A", von: 9, bis: 10, gewinn: 10)
        return Waehrungsangleich([s, a], kontowaehrung: "EUR", kurse: nil)
    }

    /// Tagesseite mit einem Plan für den 15.10.2026, gespeichert um `planUm`.
    private func tagesseite(planUm: Date) throws -> TagModell {
        let ablage = FluechtigeTagAblage()
        _ = try ablage.speichereTagesnotiz(Tagesnotiz(tag: tag, plan: "Nur Ausbruch", erstellt: planUm), jetzt: planUm)
        return TagModell(ablage: ablage, zeitzone: T.utc, tag: tag, jetzt: T.zeit(2026, 10, 15, 12))
    }

    /// Der Plan von 08:45 entstand nach dem ersten Trade des Tages, S um 08:00. S hat keinen Kurs und steht in
    /// keiner Summe: 1 Tag ohne Plan, 1 Trade, +10. Vorher gab die Tagesseite nur A weiter: 1 Tag mit Plan.
    @Test func tradeOhneKursBestimmtDenErstenEinstiegDerTagesseite() throws {
        let konto = angleich
        let gezeigt: [String] = konto.trades.map(\.id)
        #expect(gezeigt == ["TEST-A"])
        let ohneKurs: [String] = konto.ohneKurs.map(\.id)
        #expect(ohneKurs == ["TEST-S"])
        let seite = try tagesseite(planUm: T.zeit(2026, 10, 15, 8, 45))
        let w = try #require(seite.planwirkung(konto))
        #expect(w.tageMitPlan == 0)
        #expect(w.tageOhnePlan == 1)
        #expect(w.tradesOhnePlan == 1)
        #expect(w.nettoOhnePlan == 10)
        // Ohne das Umfeld gilt der erste der übergebenen Trades wie bisher.
        let ohneUmfeld = try #require(seite.planwirkung(konto.trades))
        #expect(ohneUmfeld.tageMitPlan == 1)
        #expect(ohneUmfeld.tageOhnePlan == 0)
        #expect(seite.fehler == nil)
    }

    /// Kontrolle: Der Plan von 07:45 stand vor S und vor A. 1 Tag mit Plan, 1 Trade, +10; S zählt in keiner Summe.
    @Test func planVorDemTradeOhneKursBleibtMitPlanKontrolle() throws {
        let seite = try tagesseite(planUm: T.zeit(2026, 10, 15, 7, 45))
        let w = try #require(seite.planwirkung(angleich))
        #expect(w.tageMitPlan == 1)
        #expect(w.tradesMitPlan == 1)
        #expect(w.nettoMitPlan == 10)
        #expect(w.tageOhnePlan == 0)
    }

    /// Kraken-Konto in Euro am 01.04.2026: ETH/USD von 08:00 bis 08:30, BTC/EUR von 09:00 bis 10:00.
    private static let kraken: String = {
        let spalten = ["txid", "ordertxid", "pair", "aclass", "subclass", "time", "type", "ordertype", "price", "cost",
                       "fee", "vol", "margin", "misc", "ledgers", "posttxid", "posstatuscode", "cprice", "ccost", "cfee",
                       "cvol", "cmargin", "net", "trades"]
        func csv(_ felder: [String]) -> String { felder.map { "\"\($0)\"" }.joined(separator: ",") }
        func zeile(_ nr: Int, _ paar: String, _ zeit: String, _ art: String, _ preis: String, _ kosten: String) -> String {
            let kennung = "TEST\(nr)-AAAAA-00000\(nr)"
            return csv(["T\(kennung)", "O\(kennung)", paar, "forex", "crypto", zeit, art, "limit", preis, kosten,
                        "1.00000", "0.50000000", "0.00000", "", "L\(kennung)"] + Array(repeating: "", count: 9))
        }
        return [csv(spalten),
                zeile(1, "XETHZUSD", "2026-04-01 08:00:00.0000", "buy", "3000.00", "1500.00000"),
                zeile(2, "XETHZUSD", "2026-04-01 08:30:00.0000", "sell", "3100.00", "1550.00000"),
                zeile(3, "XXBTZEUR", "2026-04-01 09:00:00.0000", "buy", "60000.00", "30000.00000"),
                zeile(4, "XXBTZEUR", "2026-04-01 10:00:00.0000", "sell", "61000.00", "30500.00000"),
                ""].joined(separator: "\n")
    }()

    /// Derselbe Fall über das Konto der App: Der Währungsangleich des gewählten Kontos trägt den Trade in USD ohne
    /// Kurs, die Tagesseite bekommt ihn als Umfeld. Plan von 08:45 nach dem Einstieg in ETH/USD um 08:00: Der Tag
    /// mit dem Trade in BTC/EUR steht unter „ohne Plan“.
    @Test func tagesseiteNimmtDieTradesOhneKursAusDemAngleichDesKontos() throws {
        let journal = try Journal.imSpeicher()
        let ersterApril = T.tag(2026, 4, 1)
        let planUm = T.zeit(2026, 4, 1, 8, 45)
        _ = try journal.speichereTagesnotiz(Tagesnotiz(tag: ersterApril, plan: "Nur Ausbruch", planErstellt: planUm,
                                                   erstellt: planUm), jetzt: planUm)
        let m = AppModell(journal: journal, nebenwirkungen: false, testZeitzone: T.utc)
        _ = try m.importiereCSV(daten: Data(Self.kraken.utf8), dateiname: "appt-runde7-plan.csv",
                                kontonummer: "TEST-KR-0000", kontoname: "Kraken", waehrung: "EUR", zeitzone: T.utc)
        let euro = try #require(m.angleich.trades.first)
        #expect(m.angleich.trades.count == 1)
        #expect(m.angleich.ohneKurs.count == 1)
        let seite = TagModell(ablage: JournalTagAblage(journal), zeitzone: T.utc, tag: ersterApril,
                              jetzt: T.zeit(2026, 4, 1, 12))
        let w = try #require(seite.planwirkung(m.angleich))
        #expect(w.tageMitPlan == 0)
        #expect(w.tageOhnePlan == 1)
        #expect(w.tradesOhnePlan == 1)
        #expect(w.nettoOhnePlan == euro.netProfit)
        #expect(m.fehler == nil)
    }
}
