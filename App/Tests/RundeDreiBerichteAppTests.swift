import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Teil App, Paket „Auswahl, Berichte, Texte“: Fehlermuster
/// zählen im Umfeld aller Trades des Kontos (D12), der Monatsbericht trennt Krypto-Lose am eigenen Datumsmerkmal
/// (D17), der Inspektor nennt den Plan auch ohne Wechselkurs (D20), das Steuer-PDF nennt die richtige Ursache einer
/// Kurslücke (D22).
/// Journal im Speicher, Hand-Trades und Broker-Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeDreiBerichteAppTests {
    private typealias T = AppTestdaten

    private func modell(_ zone: TimeZone = AppTestdaten.utc) throws -> AppModell {
        AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: zone)
    }

    /// Hand-Trade ohne Gebühren und ohne Stop: long von 100, nach einer Stunde zu `ausstieg` geschlossen, im
    /// gewählten Konto. Gibt das Ticket zurück.
    @discardableResult
    private func handtrade(_ m: AppModell, einstieg: Date, ausstieg: Decimal, groesse: Decimal = 10,
                           symbol: String = "Testindex", produktart: Produktart = .unbekannt) throws -> String {
        let trade = ManuellerTrade(symbol: symbol, einstieg: einstieg, ausstieg: einstieg.addingTimeInterval(3600),
                                   markterwartung: .buy, groesse: groesse, einstiegskurs: 100,
                                   ausstiegskurs: ausstieg, stopKurs: nil, produktart: produktart)
        let angaben = TradeAngaben(setup: nil, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        let wahl: TradeEntwurf.Kontowahl = m.konto?.id.map { .bestehend($0) } ?? .neu
        return try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: wahl, neuerKontoname: "Testkonto",
                                             waehrung: "EUR")
    }

    /// ETH/USD (Kauf 01.04., Verkauf 03.04.2026, netto +43,90 USD) auf einem Euro-Konto.
    private func kraken(kennung: String, kurse: [Journaltag: [String: Decimal]]) throws -> AppModell {
        let m = try modell()
        if !kurse.isEmpty { m.ezb.kurse = Referenzkurse(kurse: kurse) }
        _ = try m.importiereCSV(daten: Data(T.kraken(kennung: kennung).utf8),
                                dateiname: "appt-runde3-berichte-kraken-\(kennung).csv", kontonummer: "KR-00006666",
                                kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        return m
    }

    // MARK: D12 Fehlermuster zählen im Umfeld aller Trades des Kontos

    /// Höchstens 1 Trade je Tag. ETH/USD ohne Kurs am 01.04.2026 gekauft, danach am selben Tag ein Hand-Trade in
    /// Kontowährung mit 10 × (99 − 100) = −10. Die Regel zählt ETH als ersten Einstieg des Tages und meldet den
    /// Hand-Trade. „Überhandeln“ sah nur die Trades mit Kurs, fand einen Einstieg und meldete nichts.
    @Test func ueberhandelnZaehltDenEinstiegOhneKursMit() throws {
        let m = try kraken(kennung: "U", kurse: [:])
        try m.speichereRegeln(Handelsregeln(maxTradesJeTag: 1))
        let zweiter = try handtrade(m, einstieg: T.zeit(2026, 4, 1, 15), ausstieg: 99)
        #expect(m.alleTrades.count == 2)
        #expect(m.angeglicheneTrades.map(\.id) == [zweiter])
        #expect(m.musterUmfeld.count == 2)
        #expect(m.verstoesse.filter { $0.art == .tradesJeTag }.map(\.trade) == [zweiter])
        let treffer = try #require(m.befunde.first { $0.muster == .ueberhandeln })
        #expect(treffer.trades == [zweiter])
        #expect(treffer.netto == -10)
        #expect(m.kalenderTradesMitMuster.contains(zweiter))
        #expect(m.fehler == nil)
    }

    // MARK: D17 Krypto-Los mit Uhrzeit neben einer Buchung ohne Uhrzeit

    /// Feste Zone UTC−05:00: Der März 2026 endet dort am 01.04. um 05:00 UTC. Aktie aus dem Import, am 01.04. nur
    /// mit Datum verkauft (gespeichert als 00:00 UTC). Zwei Krypto-Trades von Hand, je 1 Stück von 100: TESTCOINA
    /// am 30.03. auf 110, TESTCOINB am 31.03. von 18:00 bis 19:00 Ortszeit auf 130, Schluss also genau um 00:00 UTC
    /// des 01.04. Beide Lose gehören in den März: 10 + 30 = 40. Vorher galt das zweite Los als Buchung ohne
    /// Uhrzeit, weil der Aktienverkauf denselben Zeitpunkt trägt, und rückte in den April: 1 Los, 10.
    @Test func kryptoLosMitUhrzeitBleibtImMonatNebenEinerBuchungOhneUhrzeit() throws {
        let zone = try #require(TimeZone(secondsFromGMT: -5 * 3600))
        let m = try modell(zone)
        let csv = T.scalable.replacingOccurrences(of: "2026-04-01", with: "2026-03-30")
            .replacingOccurrences(of: "2026-04-02", with: "2026-04-01")
            .replacingOccurrences(of: "15:00:00", with: "00:00:00")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde3-berichte-datum.csv",
                                kontonummer: "DE0012345678", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        try handtrade(m, einstieg: T.zeit(2026, 3, 30, 14), ausstieg: 110, groesse: 1, symbol: "TESTCOINA/EUR",
                      produktart: .krypto)
        try handtrade(m, einstieg: T.zeit(2026, 3, 31, 23), ausstieg: 130, groesse: 1, symbol: "TESTCOINB/EUR",
                      produktart: .krypto)
        #expect(m.konten.count == 1)
        // Die Aktie trägt nur ein Datum, die Lose tragen eine Uhrzeit; das zweite liegt auf demselben Zeitpunkt.
        let mitternacht = T.zeit(2026, 4, 1)
        #expect(m.haltefristAusfuehrungen.contains { $0.nurDatum && $0.seite == .sell && $0.zeit == mitternacht })
        let lose = m.kryptoJahr(2026).lose
        #expect(lose.map(\.verkaufzeit) == [T.zeit(2026, 3, 30, 15), mitternacht])
        #expect(lose.map(\.verkaufNurDatum) == [false, false])

        let maerz = m.monatsbericht(T.zeit(2026, 3, 15))
        #expect(maerz.kontext.kryptoLose == 2)
        let zeile = try #require(maerz.bericht.steuerBisEnde.first { $0.topf == .krypto })
        #expect(zeile.anzahl == 2)
        #expect(zeile.saldo == 40)
        // Die Aktie selbst steht mit ihrem Buchungstag im April, nicht im März (netto 50 − 2 × 1 = 48).
        #expect(maerz.bericht.steuerBisEnde.filter { $0.topf != .krypto }.isEmpty)
        let april = m.monatsbericht(T.zeit(2026, 4, 15))
        #expect(april.kontext.kryptoLose == 2)
        #expect(april.bericht.steuerBisEnde.filter { $0.topf != .krypto }.map(\.saldo) == [48])
        #expect(m.fehler == nil)
    }

    // MARK: D20 Der Plan steht im Inspektor auch ohne Wechselkurs

    /// USD-Trade ohne Stop, Standard-Risiko des Kontos 10 EUR, kein EZB-Kurs: Das R bleibt unbekannt, der Plan
    /// nicht. Der Inspektor nennt 10 EUR als angenommen; vorher hing die Angabe am R und zeigte einen Strich.
    @Test func inspektorNenntDenPlanAuchOhneWechselkurs() throws {
        let m = try kraken(kennung: "P", kurse: [:])
        try m.setzeStandardRisiko(10)
        let trade = try #require(m.trades.first)
        #expect(m.angeglicheneTrades.isEmpty)
        #expect(trade.risk == nil)
        #expect(m.r(trade) == nil)
        let erwartet = Risikoangabe(betrag: 10, waehrung: "EUR", angenommen: true, herkunft: .konto)
        #expect(m.risikoangabe(trade) == erwartet)
        try m.setzeStandardRisiko(nil)
        #expect(m.risikoangabe(trade) == nil)
        #expect(m.fehler == nil)
    }

    // MARK: D22 Das Steuer-PDF nennt die richtige Ursache der Kurslücke

    /// ETH/USD, Kurs nur am Verkaufstag 03.04.2026: Der Verkauf ist bewertet, (1.550 − 3,10) / 1,25 = 1.237,52 EUR,
    /// dem Kauf am 01.04. fehlt der Kurs. Das Los bleibt ohne Euro-Wert. Der Hinweis nannte den Schlusstag als
    /// Ursache; jetzt nennt er bei Losen Kauftag oder Verkaufstag und trennt Lose von den übrigen Trades.
    @Test func steuerHinweisNenntBeiLosenKaufUndVerkaufstag() throws {
        let m = try kraken(kennung: "K", kurse: [T.tag(2026, 4, 3): ["USD": T.d("1.25")]])
        let anlage = try #require(m.steuerAnlage(2026))
        let los = try #require(anlage.krypto?.lose.first)
        #expect(los.einstand == nil)
        #expect(los.erloes == T.d("1237.52"))
        #expect(anlage.ohneKurs == 1)
        #expect(anlage.kursluecke == SteuerAnlage.Kursluecke.lose)

        // Zwei Aktien-Trades ohne Kurs am Schlusstag: allein und neben dem Los.
        let aktien = Topfsumme(topf: .aktien, jahr: 2026, anzahl: 2, ohneEuro: 2)
        let nurTrades = SteuerAnlage(jahr: 2026, toepfe: [aktien], krypto: nil, kontext: anlage.kontext)
        #expect(nurTrades.kursluecke == SteuerAnlage.Kursluecke.trades)
        let beides = SteuerAnlage(jahr: 2026, toepfe: anlage.toepfe + [aktien], krypto: anlage.krypto,
                                  kontext: anlage.kontext)
        #expect(beides.ohneKurs == 3)
        #expect(beides.kursluecke == SteuerAnlage.Kursluecke.beides(lose: 1, trades: 2))
        let vollstaendig = SteuerAnlage(jahr: 2026, toepfe: [Topfsumme(topf: .aktien, jahr: 2026, anzahl: 1)],
                                        krypto: nil, kontext: anlage.kontext)
        #expect(vollstaendig.kursluecke == nil)
        #expect(vollstaendig.kurslueckeText == nil)
        // Drei Fälle, drei verschiedene Hinweise.
        let texte = [nurTrades.kurslueckeText, anlage.kurslueckeText, beides.kurslueckeText].compactMap { $0 }
        #expect(Set(texte).count == 3)
        #expect(m.fehler == nil)
    }
}
