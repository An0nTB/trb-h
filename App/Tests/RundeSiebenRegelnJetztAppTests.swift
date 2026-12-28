import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Siebte ChatGPT-Prüfung vom 28.12.2026, Befunde H6 und H7: Ein Trade, dessen Verkauf schon importiert ist, aber
/// erst nach „jetzt“ liegt, ist bis dahin eine offene Position, und sein Verlust zählt erst mit dem Schluss.
/// Journal im Speicher, alle Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeSiebenRegelnJetztAppTests {
    private typealias T = AppTestdaten

    private static let mittag = T.zeit(2026, 10, 15, 12)
    private static let nachmittag = T.zeit(2026, 10, 15, 15)

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private static func zeile(_ zeit: String, _ nr: Int, _ wert: Int, _ art: String, _ preis: String,
                              _ betrag: String) -> String {
        "2026-10-15;\(zeit):00;Executed;APPT97\(nr);Testwert \(wert);Security;\(art);DE000TEST09\(wert);1;\(preis);"
            + "\(betrag);0,00;0,00;EUR"
    }

    /// Am 15.10.2026 Wert 1 um 08:00 gekauft, bleibt offen. Wert 2 um 09:00 zu 100 gekauft und um 14:30 zu 80
    /// verkauft: 20 Verlust. Höchstens eine offene Position, höchstens 10 Risiko je Trade.
    private func modell() throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let zeilen = [Self.zeile("08:00", 10, 1, "Buy", "100,00", "-100,00"),
                      Self.zeile("09:00", 11, 2, "Buy", "100,00", "-100,00"),
                      Self.zeile("14:30", 12, 2, "Sell", "80,00", "80,00")]
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde7-regeln.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        try m.speichereRegeln(Handelsregeln(maxRisikoJeTrade: 10, maxOffenePositionen: 1))
        return m
    }

    private func lampe(_ id: String, _ m: AppModell, jetzt: Date) throws -> Ampellampe? {
        let stand = try #require(m.tagesstand(jetzt: jetzt))
        let amTag = m.regelverstoesse(jetzt: jetzt).filter { $0.tag == stand.tag }
        return Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: amTag,
                                 trades: m.tradesJeTradeGeprueft(am: stand.tag, jetzt: jetzt), waehrung: "EUR",
                                 bezug: m.ampelbezug(stand, jetzt: jetzt))
            .first { $0.id == id }
    }

    /// Um 12:00 ist Wert 2 gekauft und noch nicht verkauft: zwei offene Positionen, und sein Einstieg hat die Grenze
    /// gerissen. Vorher kannte die Lampe nur die Liste der offenen Einträge: „1 offen“ ohne Verstoß.
    @Test func tradeMitSpaeteremSchlussIstUmZwoelfEineOffenePosition() throws {
        let m = try modell()
        let offen = m.ampelbezugOffen(jetzt: Self.mittag)
        #expect(offen.offene.count == 1)
        #expect(offen.offenePositionen == 2)
        #expect(offen.positionenOffen == 2)
        #expect(offen.offeneVerstoesse.map(\.art) == [.offenePositionen])
        let stand = try #require(m.tagesstand(jetzt: Self.mittag))
        let amTag = m.ampelbezug(stand, jetzt: Self.mittag)
        #expect(amTag.offenePositionen == 2)
        #expect(amTag.offeneVerstoesse.map(\.art) == [.offenePositionen])
        #expect(try lampe("offenePositionen", m, jetzt: Self.mittag)?.stufe == .rot)
        #expect(m.fehler == nil)
    }

    /// Um 15:00 ist Wert 2 verkauft: eine offene Position, an ihr kein Verstoß, die Lampe steht auf der Grenze.
    @Test func nachDemSchlussIstNurNochEinePositionOffen() throws {
        let m = try modell()
        let offen = m.ampelbezugOffen(jetzt: Self.nachmittag)
        #expect(offen.offenePositionen == 1)
        #expect(offen.offeneVerstoesse.isEmpty)
        #expect(try lampe("offenePositionen", m, jetzt: Self.nachmittag)?.stufe == .gelb)
    }

    /// Um 12:00 ist der Verlust von 14:30 noch nicht realisiert: kein Verstoß „Risiko je Trade“, die Lampe liest
    /// keinen Verlust. Vorher stand der Verstoß schon am Einstieg, neben realisiert 0 im Tageskopf.
    @Test func verlustZaehltErstMitDemSchluss() throws {
        let m = try modell()
        #expect(m.regelverstoesse(jetzt: Self.mittag).filter { $0.art == .risikoJeTrade }.isEmpty)
        let stand = try #require(m.tagesstand(jetzt: Self.mittag))
        #expect(stand.netto == 0)
        let mass = try #require(m.ampelbezug(stand, jetzt: Self.mittag).risikomass)
        #expect(mass.verlust == nil)
        #expect(try lampe("risiko", m, jetzt: Self.mittag)?.stufe == .gruen)
    }

    /// Um 15:00 ist der Verlust da: 20 über der Grenze 10, Verstoß und rote Lampe.
    @Test func verlustNachDemSchlussIstEinVerstoss() throws {
        let m = try modell()
        #expect(m.regelverstoesse(jetzt: Self.nachmittag).filter { $0.art == .risikoJeTrade }.count == 1)
        let stand = try #require(m.tagesstand(jetzt: Self.nachmittag))
        let mass = try #require(m.ampelbezug(stand, jetzt: Self.nachmittag).risikomass)
        #expect(mass.verlust == 20)
        #expect(try lampe("risiko", m, jetzt: Self.nachmittag)?.stufe == .rot)
    }
}
