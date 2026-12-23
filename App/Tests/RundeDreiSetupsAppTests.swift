import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Teil App, Paket Setups und Score: Die Regeltreue des
/// Scores fragt alle Trades der Disziplin-Kurve (D15), die Auswertung führt ein Setup über jede Schreibweise als
/// eine Gruppe (AÜ2), die Vorschau beim Eintragen nimmt das Risiko derselben Karte wie das Journal danach (AÜ1),
/// und die Journal-Sicherung legt neben einer vorhandenen Karte keine zweite an (AÜ3).
/// Zwei Altkarten gleicher Schreibweise lassen sich über die App nicht mehr anlegen; diese Fälle (D16 und AÜ1 mit
/// zwei Karten) prüfen die Tests in TradingCore, TradingStore und der Erweiterung.
/// Journal im Speicher, Hand-Trades und Broker-Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeDreiSetupsAppTests {
    private typealias T = AppTestdaten

    private func modell() throws -> AppModell {
        AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
    }

    /// Hand-Trade ohne Gebühren, ohne Stop und ohne Häkchen „Plan eingehalten“: long von 100, nach einer Stunde zu
    /// `ausstieg` geschlossen. Gibt das Ticket zurück.
    @discardableResult
    private func handtrade(_ m: AppModell, einstieg: Date, ausstieg: Decimal, setup: String?,
                           groesse: Decimal = 10) throws -> String {
        let trade = ManuellerTrade(symbol: "Testindex", einstieg: einstieg, ausstieg: einstieg.addingTimeInterval(3600),
                                   markterwartung: .buy, groesse: groesse, einstiegskurs: 100, ausstiegskurs: ausstieg,
                                   stopKurs: nil, produktart: .unbekannt)
        let angaben = TradeAngaben(setup: setup, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        let wahl: TradeEntwurf.Kontowahl = m.konto?.id.map { .bestehend($0) } ?? .neu
        return try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: wahl, neuerKontoname: "Testkonto",
                                             waehrung: "EUR")
    }

    // MARK: D15 Journalbewertung nur am Trade ohne Wechselkurs

    /// 30 Gewinner von Hand (je +1 EUR) und ein USD-Trade ohne EZB-Kurs auf demselben Euro-Konto; nur dieser ist
    /// im Journal als nicht regeltreu markiert, Regeln und Karten gibt es keine. Die Disziplin-Kurve zählt 31
    /// Trades und einen Verstoß: Regeltreue 30 von 31, und der Score rechnet mit ihr wie der Kern (99 statt 100).
    /// Vorher suchte die App die Journalbewertung nur unter den 30 Trades mit Kurs und ließ die Regeltreue weg.
    @Test func bewertungNurAmTradeOhneKursSchaltetDieRegeltreueEin() throws {
        let m = try modell()
        _ = try m.importiereCSV(daten: Data(T.kraken(kennung: "S").utf8), dateiname: "appt-runde3-kraken-S.csv",
                                kontonummer: "KR-00007777", kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        let ohneKurs = try #require(m.trades.first)
        for nr in 0..<30 {
            try handtrade(m, einstieg: T.zeit(2026, 5, 5, 9, 2 * nr), ausstieg: 101, setup: nil, groesse: 1)
        }
        var eintrag = try #require(m.journaleintrag(ohneKurs))
        eintrag.regeltreue = false
        m.speichereJournal(eintrag)

        #expect(m.regeln.leer)
        #expect(!m.regelnAktiv)
        #expect(m.kontoTrades.count == 30)
        #expect(m.disziplin.punkte.count == 31)
        #expect(m.disziplin.verletzt == 1)
        let quote = Decimal(30) / Decimal(31)
        #expect(Auswertungsquelle.regeltreue(m) == quote)
        let score = try #require(m.leistungsscore)
        #expect(score.komponenten.contains { $0.komponente == .regeltreue })
        #expect(score == Leistungsscore(trades: m.kontoTrades, zeitzone: m.zeitzone, regeltreue: quote,
                                        richtwerte: m.scoreRichtwerte))
        #expect(score.gesamt < 100)
        #expect(m.fehler == nil)
    }

    // MARK: AÜ2 Ein Setup, eine Gruppe

    /// Zwei Trades, im Journal steht das Setup einmal als „Ausbruch“ (+100) und einmal als „ausbruch“ (−50). Die
    /// Auswertung führt beide unter einem Namen: eine Gruppe mit zwei Trades und +50. Ohne Karte ist es die erste
    /// Schreibweise in der Sortierung, mit Karte der Name der Karte. Vorher standen zwei Gruppen mit je einem
    /// Trade da, und „Bisher“ nannte das Setup zweimal.
    @Test func auswertungFuehrtEinSetupUeberBeideSchreibweisenAlsEineGruppe() throws {
        let m = try modell()
        let erster = try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 110, setup: "Ausbruch")
        let zweiter = try handtrade(m, einstieg: T.zeit(2026, 3, 3, 9), ausstieg: 95, setup: "ausbruch")
        #expect(Set(m.journaleintraege.values.compactMap(\.setup)) == ["Ausbruch", "ausbruch"])

        let setups = Auswertungsquelle.setups(m)
        #expect(setups == [erster: "Ausbruch", zweiter: "Ausbruch"])
        #expect(m.bekannteSetups == ["Ausbruch"])
        let gruppen = Auswertungsquelle.gruppen(m.angeglicheneTrades,
                                                schluessel: { setups[$0.id] ?? Gruppenname.ohneSetup }, name: { $0 })
        #expect(gruppen.map(\.id) == ["Ausbruch"])
        #expect(gruppen.first?.netto == 50)
        #expect(Set(gruppen.first?.tradeIDs ?? []) == [erster, zweiter])

        try m.speichereSetup(Setup(name: "ausbruch"))
        #expect(Auswertungsquelle.setups(m) == [erster: "ausbruch", zweiter: "ausbruch"])
        #expect(m.bekannteSetups == ["ausbruch"])
        #expect(m.fehler == nil)
    }

    // MARK: AÜ1 Vorschau beim Eintragen

    /// Karte „Day-TEST“ mit Standard-Risiko 50, Konto mit 20. Der gespeicherte Trade trägt das Setup als
    /// „day-test“ und rechnet mit der Karte: 100 / 50 = 2 R. Die Vorschau für einen weiteren Trade mit dieser
    /// Schreibweise nimmt dieselbe Karte. Vorher suchte sie den Namen genau, fand keine Karte und zeigte das
    /// Risiko des Kontos, also 5 R.
    @Test func vorschauNimmtDasRisikoDerKarteWieDasJournalDanach() throws {
        let m = try modell()
        let ticket = try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 110, setup: "day-test")
        let karte = try m.speichereSetup(Setup(name: "Day-TEST"))
        try m.setzeStandardRisiko(20)
        try m.setzeStandardRisiko(50, setupId: try #require(karte.id))
        let trade = try #require(m.trades.first { $0.id == ticket })
        #expect(trade.risk == 50)
        #expect(m.wirksamesRisiko(trade)?.herkunft == .setup)

        let konto = try #require(m.konto?.id)
        let vorschau = m.standardRisiko(setup: " day-test", kontowahl: .bestehend(konto))
        #expect(vorschau?.betrag == 50)
        #expect(vorschau?.herkunft == .setup)
        // Ohne passende Karte gilt das Konto; ein Konto, das es noch nicht gibt, hat keine Vorgabe.
        let ohneKarte = m.standardRisiko(setup: "Swing-TEST", kontowahl: .bestehend(konto))
        #expect(ohneKarte?.betrag == 20)
        #expect(ohneKarte?.herkunft == .konto)
        #expect(m.standardRisiko(setup: "DAY-TEST", kontowahl: .neu)?.betrag == 50)
        #expect(m.standardRisiko(setup: "Swing-TEST", kontowahl: .neu) == nil)
        #expect(m.fehler == nil)
    }

    // MARK: AÜ3 Journal-Sicherung neben vorhandener Karte

    /// Karte „day-test“; die Sicherung nennt das Setup als „Day-TEST“, in der Liste und an einem Trade. Vorschau
    /// und Import sind sich einig: keine neue Karte. Vorher verglich der Import genau und legte „Day-TEST“ als
    /// zweite Karte an; sie steht im Playbook vor der alten und galt dann für deren Trades.
    @Test func sicherungMitAndererSchreibweiseLegtKeineZweiteKarteAn() throws {
        let m = try modell()
        try m.speichereSetup(Setup(name: "day-test"))
        let json = """
        {"trades": [{"id": "s1", "datum": "2026-03-03", "uhrzeit": "11:00", "asset": "Testwert AG",
                     "groesse": "1", "entry": "100", "exit": "110", "setup": "Day-TEST"}],
         "setups": ["Day-TEST", " DAY-test "]}
        """
        let daten = Data(json.utf8)
        let vorschau = try JournalSicherungVorschau.lies(daten)
        #expect(vorschau.neueSetups(playbook: m.playbook.map(\.name)).isEmpty)

        let ergebnis = try m.importiereJournalSicherung(daten: daten, dateiname: "journal-sicherung-setups.json",
                                                        kontoname: "Browser-Journal")
        #expect(ergebnis.geschlosseneNeu == 1)
        #expect(ergebnis.setupsNeu == 0)
        #expect(m.playbook.map(\.name) == ["day-test"])
        #expect(m.bekannteSetups == ["day-test"])
        #expect(m.fehler == nil)
    }
}
