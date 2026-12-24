import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Sparplan-Ausführungen und Gutschriften sind keine Einstiege (Doc 02 Nr. 88, 23.12.2026), hier durch die App:
/// Import einer Depot-Datei, Regelprüfung des Modells und der Tagesstand hinter der Regel-Ampel.
/// Journal im Speicher, alle Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeDreiSparplanAppTests {
    private typealias T = AppTestdaten

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private func modell(_ zeilen: [String]) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde3-sparplan.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        return m
    }

    /// Höchstens 2 Trades je Tag. Am 15.10.2026 bucht das Depot drei Sparplan-Ausführungen (08:00, bleiben im
    /// Bestand) und drei eigene Käufe (10:00, 11:00, 12:00; zwei am selben Tag wieder verkauft, der dritte bleibt
    /// offen). Einstiege sind nur die eigenen Käufe: Der dritte reißt die Grenze, kein Sparplan-Kauf. Vorher
    /// zählten die Sparplan-Käufe als Einstiege 1 bis 3, und alle drei eigenen Käufe galten als Verstoß.
    @Test func sparplanKaeufeZaehlenNichtAlsTradesDesTages() throws {
        let m = try modell([
            "2026-10-15;08:00:00;Executed;APPT5101;Testfonds 1;Security;Savings plan;DE000TEST051;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;08:00:00;Executed;APPT5102;Testfonds 2;Security;Savings plan;DE000TEST052;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;08:00:00;Executed;APPT5103;Testfonds 3;Security;Savings plan;DE000TEST053;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;10:00:00;Executed;APPT5104;Testwert 4;Security;Buy;DE000TEST054;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;11:00:00;Executed;APPT5105;Testwert 5;Security;Buy;DE000TEST055;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;12:00:00;Executed;APPT5106;Testwert 6;Security;Buy;DE000TEST056;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;15:00:00;Executed;APPT5107;Testwert 4;Security;Sell;DE000TEST054;1;51,00;51,00;0,00;0,00;EUR",
            "2026-10-15;16:00:00;Executed;APPT5108;Testwert 5;Security;Sell;DE000TEST055;1;51,00;51,00;0,00;0,00;EUR"
        ])
        try m.speichereRegeln(Handelsregeln(maxTradesJeTag: 2))
        #expect(m.alleTrades.map(\.id).sorted() == ["APPT5107", "APPT5108"])
        let offene = m.offeneRegelpositionen
        #expect(offene.filter { $0.automatisch == true }.map(\.id).sorted() == ["APPT5101", "APPT5102", "APPT5103"])
        #expect(offene.filter { $0.automatisch != true }.map(\.id) == ["APPT5106"])

        let tag = T.zeit(2026, 10, 15)
        #expect(m.verstoesse == [Regelverstoss(art: .tradesJeTag, trade: "APPT5106", tag: tag)])
        // Der Tagesstand hinter der Ampel: drei eigene Einstiege, daneben drei Käufe ohne Einstieg.
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.tag == tag)
        #expect(stand.trades == 3)
        #expect(stand.ohneEinstieg == 3)
        #expect(stand.verstoesse == 1)
        #expect(stand.netto == 2)
        let lampe = Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: m.verstoesse, trades: [],
                                      waehrung: "EUR").first { $0.id == "tradesJeTag" }
        #expect(lampe?.stufe == .rot)
        #expect(m.fehler == nil)
    }

    /// Höchstens 1 Trade je Tag. Eigener Trade am 15.10.2026, am 16.10. nur eine Sparplan-Ausführung: Der 16.10. ist
    /// kein Handelstag, die Ampel bleibt beim 15.10. Vorher zeigte sie den Sparplan-Tag mit einem Trade.
    @Test func tagNurMitSparplanIstKeinHandelstag() throws {
        let m = try modell([
            "2026-10-15;10:00:00;Executed;APPT5201;Testwert 4;Security;Buy;DE000TEST054;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;15:00:00;Executed;APPT5202;Testwert 4;Security;Sell;DE000TEST054;1;51,00;51,00;0,00;0,00;EUR",
            "2026-10-16;08:00:00;Executed;APPT5203;Testfonds 1;Security;Savings plan;DE000TEST051;1;50,00;-50,00;0,00;0,00;EUR"
        ])
        try m.speichereRegeln(Handelsregeln(maxTradesJeTag: 1))
        #expect(m.offeneRegelpositionen.map(\.id) == ["APPT5203"])
        #expect(m.verstoesse.isEmpty)
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.tag == T.zeit(2026, 10, 15))
        #expect(stand.trades == 1)
        #expect(stand.ohneEinstieg == 0)
    }
}
