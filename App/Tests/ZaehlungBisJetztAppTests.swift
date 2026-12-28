import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Paket „Bewertung und Zählung“ (Tim 28.12.2026, Doc 02 Nr. 115): Tageskopf und Lampe „Trades am Tag“ zählen einen
/// Eintrag mit Uhrzeit in der Zukunft erst, wenn seine Zeit da ist. Journal im Speicher, alle Zeilen erfunden.
/// Geprüft werden Werte, keine Texte.
@MainActor @Suite struct ZaehlungBisJetztAppTests {
    private typealias T = AppTestdaten

    private static let mittag = T.zeit(2026, 10, 15, 12)

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private static func zeile(_ zeit: String, _ nr: Int, _ wert: Int, _ art: String, _ betrag: String) -> String {
        "2026-10-15;\(zeit):00;Executed;APPT98\(nr);Testwert \(wert);Security;\(art);DE000TEST08\(wert);1;100,00;"
            + "\(betrag);0,00;0,00;EUR"
    }

    /// Am 15.10.2026 ein Wert um 08:00 gekauft und um 08:30 verkauft, dazu zwei Käufe um 09:00 und um 14:00, die
    /// offen bleiben. Höchstens zwei Trades am Tag.
    private func modellMitDreiEinstiegen() throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let zeilen = [Self.zeile("08:00", 10, 3, "Buy", "-100,00"), Self.zeile("08:30", 11, 3, "Sell", "100,00"),
                      Self.zeile("09:00", 12, 1, "Buy", "-100,00"), Self.zeile("14:00", 13, 2, "Buy", "-100,00")]
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-zaehlung.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        try m.speichereRegeln(Handelsregeln(maxTradesJeTag: 2))
        return m
    }

    private func tageslampe(_ m: AppModell, jetzt: Date) throws -> Ampellampe? {
        let stand = try #require(m.tagesstand(jetzt: jetzt))
        let amTag = m.regelverstoesse(jetzt: jetzt).filter { $0.tag == stand.tag }
        return Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: amTag,
                                 trades: m.tradesJeTradeGeprueft(am: stand.tag, jetzt: jetzt), waehrung: "EUR",
                                 bezug: m.ampelbezug(stand, jetzt: jetzt))
            .first { $0.id == "tradesJeTag" }
    }

    /// Um 12:00 hat der Tag zwei Einstiege: Grenze erreicht, kein Verstoß. Vorher zählte der Kauf von 14:00 schon
    /// mit: drei Trades und ein Verstoß im Tageskopf, die Lampe rot.
    @Test func tageskopfUndLampeZaehlenNurBisJetzt() throws {
        let m = try modellMitDreiEinstiegen()
        let stand = try #require(m.tagesstand(jetzt: Self.mittag))
        #expect(stand.trades == 2)
        #expect(m.regelverstoesse(jetzt: Self.mittag).filter { $0.art == .tradesJeTag }.isEmpty)
        #expect(try tageslampe(m, jetzt: Self.mittag)?.stufe == .gelb)
        #expect(m.fehler == nil)
    }

    /// Um 15:00 ist der dritte Einstieg da: drei Trades, ein Verstoß, rot. Ohne Angabe gilt die Uhr; der Tag liegt
    /// zurück, also zählt alles.
    @Test func tageskopfZaehltAbDemEinstieg() throws {
        let m = try modellMitDreiEinstiegen()
        let spaeter = T.zeit(2026, 10, 15, 15)
        let stand = try #require(m.tagesstand(jetzt: spaeter))
        #expect(stand.trades == 3)
        #expect(m.regelverstoesse(jetzt: spaeter).filter { $0.art == .tradesJeTag }.count == 1)
        #expect(try tageslampe(m, jetzt: spaeter)?.stufe == .rot)
        #expect(m.letzterTagesstand?.trades == 3)
        #expect(m.verstoesse.filter { $0.art == .tradesJeTag }.count == 1)
    }

    /// Ein Schluss mit Uhrzeit in der Zukunft ist noch nicht realisiert: gekauft um 08:00, verkauft um 14:30 mit
    /// 20 Verlust. Um 12:00 zählt der Trade am Tag, sein Ergebnis steht weder im Tageskopf noch im Monat. Vorher
    /// stand der Verlust schon um 12:00 in beiden.
    @Test func schlussInDerZukunftStehtNochNichtImErgebnis() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let kauf = "2026-10-15;08:00:00;Executed;APPT9820;Testwert 4;Security;Buy;DE000TEST084;1;100,00;-100,00;"
        let verkauf = "2026-10-15;14:30:00;Executed;APPT9821;Testwert 4;Security;Sell;DE000TEST084;1;80,00;80,00;"
        let csv = [Self.kopf, kauf + "0,00;0,00;EUR", verkauf + "0,00;0,00;EUR", ""].joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-zaehlung-schluss.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        let stand = try #require(m.tagesstand(jetzt: Self.mittag))
        #expect(stand.trades == 1)
        #expect(stand.netto == 0)
        #expect(m.ampelbezug(stand, jetzt: Self.mittag).monatsnetto == 0)
        let spaeter = T.zeit(2026, 10, 15, 15)
        let danach = try #require(m.tagesstand(jetzt: spaeter))
        #expect(danach.trades == 1)
        #expect(danach.netto == -20)
        #expect(m.ampelbezug(danach, jetzt: spaeter).monatsnetto == -20)
        #expect(m.fehler == nil)
    }
}
