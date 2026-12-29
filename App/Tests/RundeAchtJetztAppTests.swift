import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Achte ChatGPT-Prüfung vom 29.12.2026, Befunde I3, I4 und I16: „Zählt erst, wenn die Zeit da ist“ gilt auch der
/// Prop-Firm-Prüfung (Challenge-Karte, Tagesverlust-Balken), der Disziplin (Karte, Kachel „Ohne Regelbrüche“) und
/// der Vorschau der Prozentgrenze in den Regel-Einstellungen. Journal im Speicher, alle Zeilen erfunden. Geprüft
/// werden Werte, keine Texte.
@MainActor @Suite struct RundeAchtJetztAppTests {
    private typealias T = AppTestdaten

    private static let mittag = T.zeit(2026, 10, 15, 12)
    private static let nachmittag = T.zeit(2026, 10, 15, 15)
    private static let abend = T.zeit(2026, 10, 15, 20)

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private static func zeile(_ zeit: String, _ nr: Int, _ wert: Int, _ art: String, _ preis: String,
                              _ betrag: String) -> String {
        "2026-10-15;\(zeit):00;Executed;APPT96\(nr);Testwert \(wert);Security;\(art);DE000TEST06\(wert);1;\(preis);"
            + "\(betrag);0,00;0,00;EUR"
    }

    /// Am 15.10.2026 ein Wert um 09:00 zu 100 gekauft und um 14:30 zu 80 verkauft: 20 Verlust.
    private static let verlust = [zeile("09:00", 10, 1, "Buy", "100,00", "-100,00"),
                                  zeile("14:30", 11, 1, "Sell", "80,00", "80,00")]

    private func modell(_ zeilen: [String], regeln: Handelsregeln, datei: String) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: datei, kontonummer: "TEST-DEPOT-0000",
                                kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        try m.speichereRegeln(regeln)
        return m
    }

    // MARK: I3 Challenge-Karte und Tagesverlust-Balken

    /// Firma mit Start 1.000 und höchstem Tagesverlust 10. Um 12:00 ist der Verkauf von 14:30 noch nicht gekommen:
    /// Saldo 1.000, kein Verstoß, kein Handelstag im Balken. Vorher standen 980 und der Tagesverlust schon da, mit
    /// dem Status „Verstoß“. Der Kauf von 09:00 ist gekommen: Die Disziplin zählt den Trade, noch ohne Verstoß.
    @Test func r8I3ChallengeUndBalkenZaehlenDenVerlustErstMitDemSchluss() throws {
        let firma = PropFirmRegeln(name: "Test-Challenge", startkapital: 1000, zeitzone: "UTC", maxTagesverlust: 10)
        let m = try modell(Self.verlust, regeln: Handelsregeln(propFirm: firma), datei: "appt-runde8-firma.csv")
        let mittags = try #require(m.propFirmStand(jetzt: Self.mittag))
        #expect(mittags.saldo == 1000)
        #expect(mittags.verstoesse.isEmpty)
        #expect(mittags.tage.isEmpty)
        #expect(ChallengeKarte.stand(mittags, ungeprueft: m.propFirmUngeprueft) == .ohneVerstoss)
        #expect(m.verletzteTradeIDs(jetzt: Self.mittag).isEmpty)
        let kurve = m.disziplinkurve(jetzt: Self.mittag)
        #expect(kurve.regeltreu == 1)
        #expect(kurve.verletzt == 0)
        #expect(m.fehler == nil)
    }

    /// Um 15:00 ist der Verlust realisiert: Saldo 980, Tagesverlust, ein Handelstag mit 20 von 10 im Balken, und
    /// die Disziplin zählt den Trade mit Verstoß. Ohne Angabe gilt die Uhr; der Tag liegt zurück, also zählt alles.
    @Test func r8I3ChallengeNachDemSchlussZeigtDenVerstoss() throws {
        let firma = PropFirmRegeln(name: "Test-Challenge", startkapital: 1000, zeitzone: "UTC", maxTagesverlust: 10)
        let m = try modell(Self.verlust, regeln: Handelsregeln(propFirm: firma), datei: "appt-runde8-firma.csv")
        let danach = try #require(m.propFirmStand(jetzt: Self.nachmittag))
        #expect(danach.saldo == 980)
        #expect(danach.verstoesse.map(\.art) == [.tagesverlust])
        #expect(danach.tage.count == 1)
        #expect(danach.tage.first?.verbraucht == 20)
        #expect(ChallengeKarte.stand(danach, ungeprueft: m.propFirmUngeprueft) == .verstoss)
        #expect(m.verletzteTradeIDs(jetzt: Self.nachmittag).count == 1)
        let kurve = m.disziplinkurve(jetzt: Self.nachmittag)
        #expect(kurve.regeltreu == 0)
        #expect(kurve.verletzt == 1)
        let ausDerUhr = try #require(m.propFirmErgebnis)
        #expect(ausDerUhr == danach)
        #expect(m.verletzteTrades.count == 1)
    }

    // MARK: I4 Disziplin-Karte und Kachel „Ohne Regelbrüche“

    /// Drei Werte am 15.10.2026: A 09:00 bis 09:30 und B 10:00 bis 10:30 je +1, C 14:00 bis 14:30 mit +50.
    /// Höchstens ein Trade am Tag.
    private func modellMitDreiTrades() throws -> AppModell {
        let zeilen = [Self.zeile("09:00", 20, 2, "Buy", "100,00", "-100,00"),
                      Self.zeile("09:30", 21, 2, "Sell", "101,00", "101,00"),
                      Self.zeile("10:00", 22, 3, "Buy", "100,00", "-100,00"),
                      Self.zeile("10:30", 23, 3, "Sell", "101,00", "101,00"),
                      Self.zeile("14:00", 24, 4, "Buy", "100,00", "-100,00"),
                      Self.zeile("14:30", 25, 4, "Sell", "150,00", "150,00")]
        return try modell(zeilen, regeln: Handelsregeln(maxTradesJeTag: 1), datei: "appt-runde8-disziplin.csv")
    }

    /// Um 12:00 sind A und B geprüft, B trägt „Trades am Tag“, C ist noch nicht gekommen: 1 regeltreu, 1 mit
    /// Verstoß, netto regeltreu 1. Die Kachel „Ohne Regelbrüche“ nimmt dieselben Trades. Vorher zählte C als
    /// regeltreu: 2 von 3 und netto 51. Die Kennzahlen kennen den Zeitpunkt nicht und führen alle drei.
    @Test func r8I4DisziplinUndKachelZaehlenEinenTradeErstMitDemEinstieg() throws {
        let m = try modellMitDreiTrades()
        #expect(m.trades.count == 3)
        let kurve = m.disziplinkurve(jetzt: Self.mittag)
        #expect(kurve.punkte.count == 2)
        #expect(kurve.regeltreu == 1)
        #expect(kurve.verletzt == 1)
        #expect(kurve.nettoRegeltreu == 1)
        let verletzt = m.verletzteTradeIDs(jetzt: Self.mittag)
        #expect(verletzt.count == 1)
        let ohne = m.tradesOhneRegelbruch(verletzt, jetzt: Self.mittag)
        #expect(ohne.count == 1)
        let netto: Decimal = ohne.reduce(Decimal(0)) { $0 + $1.netProfit }
        #expect(netto == 1)
        #expect(m.kennzahlen.anzahl == 3)
        #expect(m.fehler == nil)
    }

    /// Um 20:00 sind alle drei Einstiege gekommen: B und C tragen den Verstoß, regeltreu ist nur A. Ohne Angabe gilt
    /// die Uhr; der Tag liegt zurück, also zählt alles.
    @Test func r8I4DisziplinNachAllenEinstiegenZaehltAlleDrei() throws {
        let m = try modellMitDreiTrades()
        let kurve = m.disziplinkurve(jetzt: Self.abend)
        #expect(kurve.punkte.count == 3)
        #expect(kurve.regeltreu == 1)
        #expect(kurve.verletzt == 2)
        #expect(kurve.nettoRegeltreu == 1)
        #expect(kurve.nettoVerletzt == 51)
        let verletzt = m.verletzteTradeIDs(jetzt: Self.abend)
        #expect(m.tradesOhneRegelbruch(verletzt, jetzt: Self.abend).count == 1)
        #expect(m.disziplin == kurve)
    }

    // MARK: I16 Vorschau der Prozentgrenze

    /// Kontostand 1.000 „am“ 15.10. um 15:00, also nach dem Verkauf von 14:30 mit 20 Verlust. Um 12:00 ist der
    /// Schluss noch nicht gekommen: Die Vorschau rechnet mit 1.000 wie die Ampel. Vorher zog sie den künftigen
    /// Verlust schon ab und zeigte 1.020. Ab dem Schluss rechnen beide mit 1.020 zu Tagesbeginn.
    @Test func r8I16VorschauRechnetNurMitSchluessenDieGekommenSind() throws {
        let bezug = Kontostandbezug(betrag: 1000, seit: Self.nachmittag)
        let m = try modell(Self.verlust, regeln: Handelsregeln(maxTradesJeTag: 5, kontostand: bezug),
                           datei: "appt-runde8-vorschau.csv")
        let mittags = m.bezugsstaende(bezug, jetzt: Self.mittag)
        #expect(mittags == Bezugsstaende(jetzt: 1000, tagesbeginn: 1000, monatsbeginn: 1000))
        let stand = try #require(m.tagesstand(jetzt: Self.mittag))
        #expect(m.ampelbezug(stand, jetzt: Self.mittag).kontostand == 1000)

        let spaeter = T.zeit(2026, 10, 15, 16)
        let danach = m.bezugsstaende(bezug, jetzt: spaeter)
        #expect(danach == Bezugsstaende(jetzt: 1000, tagesbeginn: 1020, monatsbeginn: 1020))
        let standDanach = try #require(m.tagesstand(jetzt: spaeter))
        #expect(m.ampelbezug(standDanach, jetzt: spaeter).kontostand == 1020)
        #expect(m.fehler == nil)
    }
}
