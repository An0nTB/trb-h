import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 3 (G6): Der PDF-Bericht lädt die Tagesnotizen zu den
/// Eröffnungstagen der Trades, die im Zeitraum schließen. Erfundene Depot-Datei im Journal im Speicher.
@MainActor @Suite struct RundeSechsPlanAppTests {
    private typealias T = AppTestdaten

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    /// Eine Zeile der Depot-Datei für Wert `n`: Kauf oder Verkauf von einem Stück.
    private static func zeile(_ tag: String, _ uhrzeit: String, ref: String, wert n: Int, kauf: Bool,
                              zu preis: Int) -> String {
        let art = kauf ? "Buy" : "Sell", betrag = kauf ? "-\(preis),00" : "\(preis),00"
        return "\(tag);\(uhrzeit);Executed;\(ref);Testwert \(n);Security;\(art);DE000TEST08\(n);1;\(preis),00;"
            + "\(betrag);0,00;0,00;EUR"
    }

    /// Wert 1 kauft am `ersterKauf` um 09:00 zu 100 und verkauft am 01.10. um 10:00 zu 110 (+10); Wert 2 kauft am
    /// 02.10. um 09:00 zu 100 und verkauft um 10:00 zu 120 (+20). Pläne mit Tag und Zeitpunkt des Speicherns.
    /// Mit `fruehhandel` handelt Wert 3 an diesem Tag von 08:00 bis 08:30 (+5).
    private func modell(ersterKauf: String, plaene: [(tag: Journaltag, um: Date)],
                        fruehhandel: String? = nil) throws -> AppModell {
        let journal = try Journal.imSpeicher()
        for plan in plaene {
            try journal.speichereTagesnotiz(Tagesnotiz(tag: plan.tag, plan: "Nur Ausbruch", planErstellt: plan.um,
                                                       erstellt: plan.um), jetzt: plan.um)
        }
        let m = AppModell(journal: journal, nebenwirkungen: false, testZeitzone: T.utc)
        let frueh = fruehhandel.map {
            [Self.zeile($0, "08:00:00", ref: "APPT9405", wert: 3, kauf: true, zu: 100),
             Self.zeile($0, "08:30:00", ref: "APPT9406", wert: 3, kauf: false, zu: 105)]
        } ?? []
        let zeilen = frueh + [
            Self.zeile(ersterKauf, "09:00:00", ref: "APPT9401", wert: 1, kauf: true, zu: 100),
            Self.zeile("2026-10-01", "10:00:00", ref: "APPT9402", wert: 1, kauf: false, zu: 110),
            Self.zeile("2026-10-02", "09:00:00", ref: "APPT9403", wert: 2, kauf: true, zu: 100),
            Self.zeile("2026-10-02", "10:00:00", ref: "APPT9404", wert: 2, kauf: false, zu: 120)]
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde6-plan.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        return m
    }

    /// Der erste Trade eröffnet am 30.09. mit Plan von 08:00 und schließt am 01.10. Im Bericht für Oktober stehen
    /// beide Trades unter „mit Plan“: 2 Tage, 2 Trades, 30, je Tag 15. Vorher: mit Plan 1 Tag, ohne Plan 1 Tag.
    @Test func planVomVormonatZaehltImMonatsbericht() throws {
        let m = try modell(ersterKauf: "2026-09-30", plaene: [(T.tag(2026, 9, 30), T.zeit(2026, 9, 30, 8)),
                                                              (T.tag(2026, 10, 2), T.zeit(2026, 10, 2, 8))])
        let bericht = m.monatsbericht(T.zeit(2026, 10, 15), jetzt: T.zeit(2026, 11, 1)).bericht
        #expect(bericht.auswertung.trades.count == 2)
        let w = bericht.planwirkung
        #expect(w.tageMitPlan == 2)
        #expect(w.tradesMitPlan == 2)
        #expect(w.nettoMitPlan == 30)
        #expect(w.nettoJeTagMitPlan == 15)
        #expect(w.tageOhnePlan == 0)
        let oktober = Zeitspanne.monat(mit: T.zeit(2026, 10, 15), zeitzone: T.utc)
        #expect(m.ersterNotiztag(oktober, trades: m.alleTradesMitRisiko) == T.tag(2026, 9, 30))
        #expect(m.fehler == nil)
    }

    /// Kontrolle: Beide Trades eröffnen im Oktober. Die Notizen beginnen am ersten Tag des Zeitraums.
    @Test func beidePlaeneImMonatKontrolle() throws {
        let m = try modell(ersterKauf: "2026-10-01", plaene: [(T.tag(2026, 10, 1), T.zeit(2026, 10, 1, 8)),
                                                              (T.tag(2026, 10, 2), T.zeit(2026, 10, 2, 8))])
        let w = m.monatsbericht(T.zeit(2026, 10, 15), jetzt: T.zeit(2026, 11, 1)).bericht.planwirkung
        #expect(w.tageMitPlan == 2)
        #expect(w.nettoMitPlan == 30)
        #expect(w.tageOhnePlan == 0)
        let oktober = Zeitspanne.monat(mit: T.zeit(2026, 10, 15), zeitzone: T.utc)
        #expect(m.ersterNotiztag(oktober, trades: m.alleTradesMitRisiko) == T.tag(2026, 10, 1))
        #expect(m.ersterNotiztag(oktober, trades: []) == T.tag(2026, 10, 1))
    }

    /// Der Plan vom 30.09. entstand erst um 10:00, nach dem Einstieg um 09:00: Der Trade zählt als ohne Plan.
    @Test func planNachDemEinstiegAmVortagZaehltNicht() throws {
        let m = try modell(ersterKauf: "2026-09-30", plaene: [(T.tag(2026, 9, 30), T.zeit(2026, 9, 30, 10)),
                                                              (T.tag(2026, 10, 2), T.zeit(2026, 10, 2, 8))])
        let w = m.monatsbericht(T.zeit(2026, 10, 15), jetzt: T.zeit(2026, 11, 1)).bericht.planwirkung
        #expect(w.tageMitPlan == 1)
        #expect(w.nettoMitPlan == 20)
        #expect(w.tageOhnePlan == 1)
        #expect(w.nettoOhnePlan == 10)
    }

    /// Am 30.09. handelte vor dem Trade, der im Oktober schließt, schon Wert 3 (08:00 bis 08:30). Der Plan für den
    /// 30.09. entstand um 08:45, nach dem ersten Trade des Tages: Im Oktober zählt der Trade von 09:00 als ohne
    /// Plan, obwohl der frühere im September schließt.
    @Test func planNachDemErstenTradeDesVortagsZaehltNicht() throws {
        let m = try modell(ersterKauf: "2026-09-30", plaene: [(T.tag(2026, 9, 30), T.zeit(2026, 9, 30, 8, 45)),
                                                              (T.tag(2026, 10, 2), T.zeit(2026, 10, 2, 8))],
                           fruehhandel: "2026-09-30")
        let bericht = m.monatsbericht(T.zeit(2026, 10, 15), jetzt: T.zeit(2026, 11, 1)).bericht
        #expect(bericht.auswertung.trades.count == 2)
        let w = bericht.planwirkung
        #expect(w.tageMitPlan == 1)
        #expect(w.nettoMitPlan == 20)
        #expect(w.tageOhnePlan == 1)
        #expect(w.nettoOhnePlan == 10)
        #expect(m.fehler == nil)
    }

    /// Letzter Tag der Notizen: das Ende des Zeitraums, oder der späteste Eröffnungstag eines Trades, der im Zeitraum
    /// schließt. Dahinter liegt er nur über zwei Kalender: Schluss nur mit Datum am 31.10., Einstieg mit Uhrzeit am
    /// 01.11. um 05:00.
    @Test func letzterNotiztagFolgtDemEroeffnungstag() throws {
        let m = try modell(ersterKauf: "2026-09-30", plaene: [])
        let oktober = Zeitspanne.monat(mit: T.zeit(2026, 10, 15), zeitzone: T.utc)
        #expect(m.letzterNotiztag(oktober, trades: m.alleTradesMitRisiko) == T.tag(2026, 10, 31))
        #expect(m.letzterNotiztag(oktober, trades: []) == T.tag(2026, 10, 31))
        let spaet = Trade(id: "TEST-SPAET", symbol: "Testwert 9", side: .buy, lots: 1, openTime: T.zeit(2026, 11, 1, 5),
                          closeTime: T.zeit(2026, 10, 31), openPrice: 100, closePrice: 101, profit: 1, nurDatum: true)
        #expect(m.letzterNotiztag(oktober, trades: [spaet]) == T.tag(2026, 11, 1))
    }
}
