import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E1 und E8, durch die App: Import einer Depot-Datei,
/// Regelprüfung des Modells, die Lampe „Offene Positionen“ und der Tagesstand hinter der Regel-Ampel.
/// Journal im Speicher, alle Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeVierAmpelAppTests {
    private typealias T = AppTestdaten

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private func modell(_ zeilen: [String]) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde4-ampel.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        return m
    }

    /// Die Lampe „Offene Positionen“, wie die Karte sie baut: mit Handelstag die des Tags, sonst die der offenen
    /// Positionen.
    private func positionslampe(_ m: AppModell) -> Ampellampe? {
        if let stand = m.letzterTagesstand {
            let amTag = m.verstoesse.filter { $0.tag == stand.tag }
            return Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: amTag, trades: [], waehrung: "EUR",
                                     bezug: m.ampelbezug(stand)).first { $0.id == "offenePositionen" }
        }
        return Ampellampe.positionslampen(regeln: m.regeln, waehrung: "EUR", bezug: m.offenerAmpelbezug)
            .first { $0.id == "offenePositionen" }
    }

    // MARK: E1 Bestand über der Grenze ist kein Verstoß

    /// Höchstens eine offene Position. Am 15.10.2026 bucht das Depot zwei Sparplan-Ausführungen verschiedener Fonds:
    /// zwei Positionen, kein Einstieg, kein Verstoß. Die Lampe zeigt „2 offen von 1“ in Gelb mit eigenem Status.
    /// Vorher war sie rot und nannte einen Verstoß, den die Prüfung nicht meldet.
    @Test func zweiSparplanFondsUeberDerGrenzeSindKeinVerstoss() throws {
        let m = try modell([
            "2026-10-15;08:00:00;Executed;APPT6101;Testfonds 1;Security;Savings plan;DE000TEST061;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;08:00:00;Executed;APPT6102;Testfonds 2;Security;Savings plan;DE000TEST062;1;50,00;-50,00;0,00;0,00;EUR"
        ])
        try m.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        #expect(m.verstoesse.isEmpty)
        #expect(m.letzterTagesstand == nil)
        #expect(OffenerTrade.positionen(m.offenerAmpelbezug.offene) == 2)
        let ueber = try #require(positionslampe(m))
        #expect(ueber.stufe == .gelb)

        // Grenze 2 ist erreicht (gelb, anderer Status), Grenze 3 ist frei.
        try m.speichereRegeln(Handelsregeln(maxOffenePositionen: 2))
        let erreicht = try #require(positionslampe(m))
        #expect(erreicht.stufe == .gelb)
        #expect(erreicht.status != ueber.status)
        try m.speichereRegeln(Handelsregeln(maxOffenePositionen: 3))
        #expect(positionslampe(m)?.stufe == .gruen)
        #expect(m.fehler == nil)
    }

    /// Eigener Kauf um 07:00, Sparplan-Ausführung um 08:00: Der eigene Einstieg ist die erste Position, der
    /// Sparplan-Kauf wird nicht geprüft. Zwei offen bei Grenze 1, kein Verstoß, Lampe gelb.
    /// Umgekehrt (Sparplan zuerst) ist der eigene Kauf die zweite Position: Verstoß, Lampe rot.
    @Test func lampeIstRotNurMitVerstossDerPruefung() throws {
        let erstEigen = try modell([
            "2026-10-15;07:00:00;Executed;APPT6201;Testwert 3;Security;Buy;DE000TEST063;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;08:00:00;Executed;APPT6202;Testfonds 1;Security;Savings plan;DE000TEST061;1;50,00;-50,00;0,00;0,00;EUR"
        ])
        try erstEigen.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        #expect(erstEigen.verstoesse.isEmpty)
        let gelb = try #require(positionslampe(erstEigen))
        #expect(gelb.stufe == .gelb)

        let erstSparplan = try modell([
            "2026-10-15;07:00:00;Executed;APPT6301;Testfonds 1;Security;Savings plan;DE000TEST061;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;08:00:00;Executed;APPT6302;Testwert 3;Security;Buy;DE000TEST063;1;50,00;-50,00;0,00;0,00;EUR"
        ])
        try erstSparplan.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        #expect(erstSparplan.verstoesse == [Regelverstoss(art: .offenePositionen, trade: "APPT6302",
                                                          tag: T.zeit(2026, 10, 15))])
        let rot = try #require(positionslampe(erstSparplan))
        #expect(rot.stufe == .rot)
        #expect(rot.status != gelb.status)
        #expect(rot.wert == gelb.wert)
    }

    // MARK: E8 Die Ampel bleibt beim letzten Handelstag

    /// Höchstes Risiko je Trade 100. 15.10.2026: eigener Trade mit +10. 16.10.: Sparplan-Kauf 10 × 100, verkauft am
    /// 02.11. zu 80 (−200): Verstoß am Trade aus dem Sparplan-Kauf, mit dem Tag des Kaufs. Im Oktober zeigt die Ampel
    /// den 15.10. (1 Trade, +10, kein Verstoß). Vorher zeigte sie den 16.10. mit 0 Trades und einem Verstoß.
    @Test func ampelBleibtBeimLetztenHandelstag() throws {
        let m = try modell([
            "2026-10-15;10:00:00;Executed;APPT6401;Testwert 3;Security;Buy;DE000TEST063;1;100,00;-100,00;0,00;0,00;EUR",
            "2026-10-15;15:00:00;Executed;APPT6402;Testwert 3;Security;Sell;DE000TEST063;1;110,00;110,00;0,00;0,00;EUR",
            "2026-10-16;08:00:00;Executed;APPT6403;Testfonds 1;Security;Savings plan;DE000TEST061;10;100,00;-1000,00;0,00;0,00;EUR",
            "2026-11-02;11:00:00;Executed;APPT6404;Testfonds 1;Security;Sell;DE000TEST061;10;80,00;800,00;0,00;0,00;EUR"
        ])
        try m.speichereRegeln(Handelsregeln(maxRisikoJeTrade: 100))
        // Der Verstoß bleibt, wo er war: am Trade, mit dem Tag des Sparplan-Kaufs.
        #expect(m.verstoesse == [Regelverstoss(art: .risikoJeTrade, trade: "APPT6404", tag: T.zeit(2026, 10, 16))])

        m.zeitraum = .monat(T.zeit(2026, 10, 1))
        let oktober = try #require(m.letzterTagesstand)
        #expect(oktober.tag == T.zeit(2026, 10, 15))
        #expect(oktober.trades == 1)
        #expect(oktober.netto == 10)
        #expect(oktober.verstoesse == 0)

        // Der Verkauf am 02.11. ist ein Schluss: Im November und über alles ist er der letzte Handelstag.
        m.zeitraum = .monat(T.zeit(2026, 11, 1))
        #expect(m.letzterTagesstand?.tag == T.zeit(2026, 11, 2))
        m.zeitraum = .alle
        #expect(m.letzterTagesstand?.tag == T.zeit(2026, 11, 2))
        #expect(m.fehler == nil)
    }
}
