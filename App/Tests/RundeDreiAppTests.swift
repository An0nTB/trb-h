import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Teil App. D2: Die Ampel zählt offene Positionen wie die
/// Prüfung im Kern, nicht offene Käufe.
/// Journal im Speicher, Hand-Trades erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeDreiAppTests {
    private typealias T = AppTestdaten

    private func modell() throws -> AppModell {
        AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
    }

    /// Offener Hand-Trade ohne Stop und ohne geplantes Risiko: 10 Stück long von 100.
    @discardableResult
    private func offenerHandtrade(_ m: AppModell, einstieg: Date) throws -> String {
        let trade = ManuellerTrade(symbol: "Testindex", einstieg: einstieg, ausstieg: nil, markterwartung: .buy,
                                   groesse: 10, einstiegskurs: 100, ausstiegskurs: nil, stopKurs: nil,
                                   produktart: .unbekannt)
        let angaben = TradeAngaben(setup: nil, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        let wahl: TradeEntwurf.Kontowahl = m.konto?.id.map { .bestehend($0) } ?? .neu
        return try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: wahl, neuerKontoname: "Testkonto",
                                             waehrung: "EUR")
    }

    /// - Parameter verstoss: Die Prüfung meldet am letzten Eintrag einen Verstoß „offene Positionen“.
    private func positionslampe(_ offene: [OffenerTrade], grenze: Int, verstoss: Bool = false) -> Ampellampe? {
        var bezug = Ampelbezug()
        bezug.offene = offene
        if verstoss, let letzter = offene.last {
            bezug.offeneVerstoesse = [Regelverstoss(art: .offenePositionen, trade: letzter.id,
                                                    tag: T.zeit(2026, 3, 2))]
        }
        return Ampellampe.erweiterteLampen(regeln: Handelsregeln(maxOffenePositionen: grenze), verstoesse: [],
                                           waehrung: "EUR", bezug: bezug)
            .first { $0.id == "offenePositionen" }
    }

    // MARK: D2 Offene Käufe eines Werts sind eine Position

    /// Zwei offene Käufe eines Werts tragen denselben Positionsschlüssel: eine Position. Die Grenze 1 ist damit
    /// erreicht (gelb) und nicht gerissen. Vorher zählte die Lampe die Einträge: „2 offen von 1“ und rot, obwohl
    /// die Prüfung keinen Verstoß meldet.
    @Test func ampelZaehltZweiOffeneKaeufeEinesWertsAlsEinePosition() {
        let x = "TEST-X|buy|0"
        let kaeufe = [OffenerTrade(id: "k1TEST", openTime: T.zeit(2026, 3, 2, 9), positionsschluessel: x),
                      OffenerTrade(id: "k2TEST", openTime: T.zeit(2026, 3, 2, 10), positionsschluessel: x)]
        #expect(positionslampe(kaeufe, grenze: 1)?.stufe == .gelb)
        #expect(positionslampe(kaeufe, grenze: 2)?.stufe == .gruen)
        // Eine zweite Position daneben reißt die Grenze 1 und erreicht die Grenze 2. Rot ist die Lampe seit der
        // vierten ChatGPT-Prüfung (24.12.2026, E1) nur mit dem Verstoß der Prüfung; ohne ihn ist sie gelb
        // (`RundeVierAmpelAppTests`).
        let y = OffenerTrade(id: "k3TEST", openTime: T.zeit(2026, 3, 2, 11), positionsschluessel: "TEST-Y|buy|0")
        #expect(positionslampe(kaeufe + [y], grenze: 1, verstoss: true)?.stufe == .rot)
        #expect(positionslampe(kaeufe + [y], grenze: 1)?.stufe == .gelb)
        #expect(positionslampe(kaeufe + [y], grenze: 2)?.stufe == .gelb)
    }

    /// Zwei offene Hand-Trades ohne Stop und Plan sind zwei Positionen ohne Risiko: Die Ampel bekommt die Zahl
    /// aus dem Kern, mit und ohne Handelstag.
    @Test func ampelbezugNimmtPositionenOhneRisikoAusDemKern() throws {
        let m = try modell()
        try offenerHandtrade(m, einstieg: T.zeit(2026, 3, 2, 9))
        try offenerHandtrade(m, einstieg: T.zeit(2026, 3, 2, 10))
        let stand = try #require(m.letzterTagesstand)
        #expect(m.ampelbezug(stand).offeneOhneRisiko == 2)
        #expect(m.offenerAmpelbezug.offeneOhneRisiko == 2)
        #expect(m.fehler == nil)
    }
}
