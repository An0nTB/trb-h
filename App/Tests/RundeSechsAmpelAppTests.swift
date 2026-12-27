import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 4 (G3; Tim 27.12.2026, Doc 02 Nr. 108): Die Lampen „Offene
/// Positionen“ und „Offenes Risiko“ zählen zum jetzigen Zeitpunkt, und das Formular „Trade eintragen“ nimmt keine
/// Zeit in der Zukunft. Journal im Speicher, alle Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeSechsAmpelAppTests {
    private typealias T = AppTestdaten

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private static func zeile(_ zeit: String, _ nr: Int, _ wert: Int, _ art: String, _ betrag: String) -> String {
        "2026-10-15;\(zeit):00;Executed;APPT95\(nr);Testwert \(wert);Security;\(art);DE000TEST07\(wert);1;100,00;"
            + "\(betrag);0,00;0,00;EUR"
    }

    /// Am 15.10.2026 zwei eigene Käufe verschiedener Werte, um 09:00 und um 14:00, beide bleiben offen. Davor ein
    /// dritter Wert, um 08:00 gekauft und um 08:30 verkauft: Der Tag ist so sicher ein Handelstag. Höchstens eine
    /// offene Position.
    private func modell() throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let zeilen = [Self.zeile("08:00", 10, 3, "Buy", "-100,00"), Self.zeile("08:30", 11, 3, "Sell", "100,00"),
                      Self.zeile("09:00", 12, 1, "Buy", "-100,00"), Self.zeile("14:00", 13, 2, "Buy", "-100,00")]
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde6-ampel.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        try m.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        return m
    }

    private func positionslampe(_ m: AppModell, jetzt: Date) -> Ampellampe? {
        Ampellampe.positionslampen(regeln: m.regeln, waehrung: "EUR", bezug: m.ampelbezugOffen(jetzt: jetzt))
            .first { $0.id == "offenePositionen" }
    }

    /// Um 12:00 ist nur der Kauf von 09:00 offen: eine Position bei Grenze 1, gelb, kein Verstoß. Vorher zählte
    /// der Kauf von 14:00 schon mit, und sein Verstoß färbte die Lampe rot.
    @Test func lampeZaehltNurWasJetztOffenIst() throws {
        let m = try modell()
        // Die Prüfung meldet den zweiten Einstieg; er gehört zu 14:00.
        #expect(m.verstoesse.filter { $0.art == .offenePositionen }.count == 1)
        let mittag = T.zeit(2026, 10, 15, 12)
        let bezug = m.ampelbezugOffen(jetzt: mittag)
        #expect(bezug.offene.count == 1)
        #expect(OffenerTrade.positionen(bezug.offene) == 1)
        #expect(bezug.offeneVerstoesse.isEmpty)
        #expect(positionslampe(m, jetzt: mittag)?.stufe == .gelb)
        // Mit Handelstag rechnet die Karte über `ampelbezug`: derselbe Stand.
        let stand = try #require(m.letzterTagesstand)
        let amTag = m.ampelbezug(stand, jetzt: mittag)
        #expect(amTag.offene.count == 1)
        #expect(amTag.offeneVerstoesse.isEmpty)
        #expect(m.fehler == nil)
    }

    /// Um 15:00 sind beide offen: zwei Positionen, der Verstoß zählt, rot. Ohne Angabe gilt die Uhr.
    @Test func lampeZaehltAbDemEinstieg() throws {
        let m = try modell()
        let spaeter = T.zeit(2026, 10, 15, 15)
        let bezug = m.ampelbezugOffen(jetzt: spaeter)
        #expect(OffenerTrade.positionen(bezug.offene) == 2)
        #expect(bezug.offeneVerstoesse.count == 1)
        #expect(positionslampe(m, jetzt: spaeter)?.stufe == .rot)
        #expect(OffenerTrade.positionen(m.offenerAmpelbezug.offene) == 2)
        let stand = try #require(m.letzterTagesstand)
        #expect(m.ampelbezug(stand).offene.count == 2)
    }

    // MARK: Formular

    /// Offener Hand-Trade, Einstieg um 14:00. Um 12:00 liegt er in der Zukunft: nicht speicherbar, ein Grund.
    /// Um 14:00 und danach ist er speicherbar.
    @Test func formularNimmtKeinenEinstiegInDerZukunft() {
        var e = TradeEntwurf(jetzt: T.zeit(2026, 10, 15, 14))
        e.symbol = "Testwert AG"
        e.groesse = 1
        e.einstiegskurs = 100
        e.offen = true
        e.neuerKontoname = "Test"
        let mittag = T.zeit(2026, 10, 15, 12)
        #expect(e.zeitprobleme(jetzt: mittag) == [.einstiegInDerZukunft])
        #expect(!e.istSpeicherbar(jetzt: mittag))
        #expect(e.gruende(jetzt: mittag).count == 1)
        #expect(e.zeitprobleme(jetzt: T.zeit(2026, 10, 15, 14)).isEmpty)
        #expect(e.istSpeicherbar(jetzt: T.zeit(2026, 10, 15, 14)))
        #expect(e.gruende(jetzt: T.zeit(2026, 10, 15, 14)).isEmpty)
        // Eine Minute Spielraum: Das Formular stellt Minuten ein, „jetzt“ trägt Sekunden.
        #expect(e.istSpeicherbar(jetzt: T.zeit(2026, 10, 15, 13, 59)))
        #expect(!e.istSpeicherbar(jetzt: T.zeit(2026, 10, 15, 13, 58)))
        // Ohne Angabe gilt die Uhr: Der 15.10.2026 ist vorbei.
        #expect(e.speicherbar)
        #expect(e.hinderungsgruende.isEmpty)
    }

    /// Geschlossener Trade, Einstieg um 09:00, Ausstieg um 14:00. Um 12:00 liegt der Ausstieg in der Zukunft. Ist
    /// der Trade noch offen oder die Ausstiegszeit unbekannt, zählt sie nicht.
    @Test func formularNimmtKeinenAusstiegInDerZukunft() {
        var e = TradeEntwurf(jetzt: T.zeit(2026, 10, 15, 9))
        e.ausstieg = T.zeit(2026, 10, 15, 14)
        e.symbol = "Testwert AG"
        e.groesse = 1
        e.einstiegskurs = 100
        e.ausstiegskurs = 110
        e.neuerKontoname = "Test"
        let mittag = T.zeit(2026, 10, 15, 12)
        #expect(e.zeitprobleme(jetzt: mittag) == [.ausstiegInDerZukunft])
        #expect(!e.istSpeicherbar(jetzt: mittag))
        #expect(e.istSpeicherbar(jetzt: T.zeit(2026, 10, 15, 15)))
        e.offen = true
        #expect(e.zeitprobleme(jetzt: mittag).isEmpty)
        e.offen = false
        e.ausstiegBekannt = false
        #expect(e.zeitprobleme(jetzt: mittag).isEmpty)
        // Liegt schon der Einstieg in der Zukunft, steht nur er da.
        #expect(e.zeitprobleme(jetzt: T.zeit(2026, 10, 15, 8)) == [.einstiegInDerZukunft])
    }
}
