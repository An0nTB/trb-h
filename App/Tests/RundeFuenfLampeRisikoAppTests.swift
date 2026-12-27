import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Lampe „Risiko je Trade“ zeigt, was die Prüfung misst (Tim 27.12.2026, Doc 02 Nr. 107; aus der Durchsicht der App
/// zur fünften ChatGPT-Prüfung): das größte Risiko aus dem Stop und einen Verlust über der Grenze, nicht mehr das
/// geplante Risiko. Grenze in allen Tests 100 EUR.
/// Trades von Hand gebaut oder aus einer erfundenen Depot-Datei im Journal im Speicher. Geprüft werden die Stufe
/// und die Beträge im Wert, keine Sätze.
@MainActor @Suite struct RundeFuenfLampeRisikoAppTests {
    private typealias T = AppTestdaten

    private static let regeln = Handelsregeln(maxRisikoJeTrade: 100)

    /// Ticket Long vom 15.10.2026, ein Lot zu 1000, Wert je Kurspunkt 1: Stop 940 heißt Risiko 60, Schluss 870
    /// heißt Verlust 130.
    private func ticket(_ id: String, stop: Decimal?, schluss: Decimal, plan: Decimal? = nil,
                        um stunde: Int = 9) -> Trade {
        var t = Trade(id: id, symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, stunde),
                      closeTime: T.zeit(2026, 10, 15, 13), openPrice: 1000, closePrice: schluss, stopLoss: stop,
                      profit: schluss - 1000)
        t.wertJePunkt = 1
        t.geplantesRisiko = plan
        return t
    }

    /// Die Lampe aus Trades von Hand, ohne Modell: Verstöße des letzten Handelstags und die Trades, an denen die
    /// Prüfung an diesem Tag misst, beides direkt aus dem Kern. Den Weg der Karte durch das Modell prüfen die
    /// beiden Tests am Ende.
    private func lampe(_ trades: [Trade]) throws -> Ampellampe {
        let verstoesse = Regelpruefung.pruefe(trades, regeln: Self.regeln, zeitzone: T.utc)
        let staende = Regelpruefung.tagesstaende(trades, regeln: Self.regeln, zeitzone: T.utc)
        let stand = try #require(Regelpruefung.letzterHandelstag(staende))
        let amTag = verstoesse.filter { $0.tag == stand.tag }
        let geprueft = Regelpruefung.jeTradeGeprueft(trades, am: stand.tag, zeitzone: T.utc)
        let lampen = Ampellampe.lampen(regeln: Self.regeln, stand: stand, verstoesse: amTag, trades: geprueft,
                                       waehrung: "EUR")
        let risiko = lampen.first { $0.id == "risiko" }
        return try #require(risiko)
    }

    private func betrag(_ wert: Decimal) -> String { Format.betrag(wert, "EUR") }

    /// Ohne Stop, Standard-Risiko 170, Gewinn 10. Die Prüfung meldet nichts, die Lampe ist grün und nennt die 170
    /// nicht. Vorher stand dort „größtes 170 von 100“ in Gelb mit „nah an der Grenze“.
    @Test func geplantesRisikoStehtNichtInDerLampe() throws {
        let t = ticket("TEST-1", stop: nil, schluss: 1010, plan: 170)
        #expect(t.risk == 170)
        #expect(Regelpruefung.pruefe([t], regeln: Self.regeln, zeitzone: T.utc).isEmpty)
        let l = try lampe([t])
        #expect(l.stufe == .gruen)
        #expect(!l.wert.contains(betrag(170)))
    }

    /// Stop 940 (Risiko 60), Schluss 870 (Verlust 130): Verstoß über den Verlust. Die Lampe ist rot und nennt beide
    /// Zahlen und die Grenze. Vorher stand neben „Verstoß“ nur „größtes 60 von 100“.
    @Test func verlustUeberDerGrenzeStehtNebenDemRisiko() throws {
        let l = try lampe([ticket("TEST-1", stop: 940, schluss: 870)])
        #expect(l.stufe == .rot)
        #expect(l.wert.contains(betrag(60)))
        #expect(l.wert.contains(betrag(100)))
        #expect(l.wert.contains(betrag(130)))
    }

    /// Ohne Stop mit Verlust 130 und Plan 60: rot, mit Verlust und Grenze, ohne den Plan.
    @Test func verlustOhneStopStehtAllein() throws {
        let l = try lampe([ticket("TEST-1", stop: nil, schluss: 870, plan: 60)])
        #expect(l.stufe == .rot)
        #expect(l.wert.contains(betrag(130)))
        #expect(l.wert.contains(betrag(100)))
        #expect(!l.wert.contains(betrag(60)))
    }

    /// Die Stufe folgt dem Risiko aus dem Stop: 60 grün, 80 gelb (ab 80 % der Grenze), 100 gelb (genau auf der Grenze
    /// ist kein Verstoß), 110 rot. Der Trade schließt jeweils im Gewinn.
    @Test func stufeFolgtDemRisikoAusDemStop() throws {
        func mitStop(_ stop: Decimal) throws -> Ampellampe {
            try lampe([ticket("TEST-1", stop: stop, schluss: 1010)])
        }
        let bei60 = try mitStop(940)
        let bei80 = try mitStop(920)
        let bei100 = try mitStop(900)
        let bei110 = try mitStop(890)
        #expect(bei60.stufe == .gruen)
        #expect(bei80.stufe == .gelb)
        #expect(bei100.stufe == .gelb)
        #expect(bei110.stufe == .rot)
        #expect(bei110.wert.contains(betrag(110)))
    }

    /// Ein Verlust unter der Grenze steht nicht im Wert: Stop 940, Schluss 930 (Verlust 70). Grün mit dem Risiko 60.
    @Test func verlustUnterDerGrenzeStehtNichtImWert() throws {
        let l = try lampe([ticket("TEST-1", stop: 940, schluss: 930)])
        #expect(l.stufe == .gruen)
        #expect(l.wert.contains(betrag(60)))
        #expect(!l.wert.contains(betrag(70)))
    }

    /// Zwei Trades am Tag: A mit Stop 940 im Gewinn, B ohne Stop mit Verlust 130. Rot über B; im Wert das größte
    /// Risiko aus dem Stop (A) und der größte Verlust (B).
    @Test func zweiTradesGroesstesRisikoUndGroessterVerlust() throws {
        let l = try lampe([ticket("TEST-A", stop: 940, schluss: 1010),
                           ticket("TEST-B", stop: nil, schluss: 870, um: 10)])
        #expect(l.stufe == .rot)
        #expect(l.wert.contains(betrag(60)))
        #expect(l.wert.contains(betrag(130)))
    }

    // MARK: Durch das Modell

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    /// Modell mit einer Depot-Datei (Zeiten in UTC) und der Grenze 100 je Trade; `zone` ist die des Nutzers.
    private func modell(_ zeilen: [String], zone: TimeZone) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: zone)
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde5-lampe.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        try m.speichereRegeln(Self.regeln)
        return m
    }

    /// Die Lampe, wie `RegelAmpelKarte` sie baut: Tagesstand, Verstöße, Trades des Tages und Bezug aus dem Modell.
    @Test func karteZeigtDenVerlustDesTagesDurchDasModell() throws {
        let m = try modell([
            "2026-10-15;10:00:00;Executed;APPT8001;Testwert 8;Security;Buy;DE000TEST080;1;1000,00;-1000,00;0,00;0,00;EUR",
            "2026-10-15;15:00:00;Executed;APPT8002;Testwert 8;Security;Sell;DE000TEST080;1;870,00;870,00;0,00;0,00;EUR"
        ], zone: T.utc)
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.tag == T.zeit(2026, 10, 15))
        let amTag = m.verstoesse.filter { $0.tag == stand.tag }
        #expect(amTag == [Regelverstoss(art: .risikoJeTrade, trade: "APPT8002", tag: stand.tag)])
        let geprueft = m.tradesJeTradeGeprueft(am: stand.tag)
        #expect(geprueft.map(\.id) == ["APPT8002"])
        let lampen = Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: amTag, trades: geprueft,
                                       waehrung: "EUR", bezug: m.ampelbezug(stand))
        let risiko = lampen.first { $0.id == "risiko" }
        let l = try #require(risiko)
        #expect(l.stufe == .rot)
        #expect(l.wert.contains(betrag(130)))
        #expect(l.wert.contains(betrag(100)))
        #expect(m.fehler == nil)
    }

    /// Nutzer in UTC−7. Kauf nur mit Datum am 15.10. (Uhrzeit 00:00:00), Kauf um 06:30 UTC (beim Nutzer am 14.10.
    /// um 23:30), Verkauf beider mit Verlust 130. Der Verstoß steht am 14.10., dem Tag des frühesten Kaufs, und
    /// dort nennt das Modell den Trade für die Lampe. Über die gespeicherte Eröffnung (15.10.) fand es ihn dort
    /// vorher nicht.
    @Test func modellNenntDenTradeAmTagSeinesVerstosses() throws {
        let west = try #require(TimeZone(secondsFromGMT: -7 * 3600))
        let m = try modell([
            "2026-10-15;00:00:00;Executed;APPT8101;Testwert 8;Security;Buy;DE000TEST081;1;100,00;-100,00;0,00;0,00;EUR",
            "2026-10-15;06:30:00;Executed;APPT8102;Testwert 8;Security;Buy;DE000TEST081;1;110,00;-110,00;0,00;0,00;EUR",
            "2026-10-15;12:00:00;Executed;APPT8103;Testwert 8;Security;Sell;DE000TEST081;2;40,00;80,00;0,00;0,00;EUR"
        ], zone: west)
        let vortag = T.zeit(2026, 10, 14, 7)
        let folgetag = T.zeit(2026, 10, 15, 7)
        #expect(m.verstoesse == [Regelverstoss(art: .risikoJeTrade, trade: "APPT8103", tag: vortag)])
        #expect(m.tradesJeTradeGeprueft(am: vortag).map(\.id) == ["APPT8103"])
        #expect(m.tradesJeTradeGeprueft(am: folgetag).isEmpty)
        #expect(Regelpruefung.Risikomass(m.tradesJeTradeGeprueft(am: vortag)).verlust == 130)
        #expect(m.fehler == nil)
    }
}
