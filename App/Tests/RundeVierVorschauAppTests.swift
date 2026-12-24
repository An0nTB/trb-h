import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Teil App, Paket Vorschau und Setup-Gruppen: Die Vorschau
/// beim Bearbeiten rechnet mit dem Plan des Trades, der gespeichert wird (E15); Trades ohne Setup sind eine eigene
/// Gruppe, auch neben einer Karte namens „ohneSetup“ (E16); verpasste Trades heißen je Setup wie das Konto (E18).
/// Journal im Speicher, Hand-Trades erfunden. Geprüft werden Werte, keine übersetzten Texte.
@MainActor @Suite struct RundeVierVorschauAppTests {
    private typealias T = AppTestdaten

    private func modell() throws -> AppModell {
        AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
    }

    /// Entwurf ohne Gebühren: long, 10 Stück von 100 auf 110, netto +100.
    private func entwurf() -> TradeEntwurf {
        var e = TradeEntwurf(jetzt: T.zeit(2026, 3, 2, 9))
        e.ausstieg = T.zeit(2026, 3, 2, 10)
        e.symbol = "Testwert AG"
        e.groesse = 10
        e.einstiegskurs = 100
        e.ausstiegskurs = 110
        e.neuerKontoname = "Testkonto"
        return e
    }

    /// Hand-Trade ohne Gebühren und ohne Stop: long, 1 Stück von 100, nach einer Stunde zu `ausstieg` geschlossen.
    @discardableResult
    private func handtrade(_ m: AppModell, stunde: Int, ausstieg: Decimal, setup: String?) throws -> String {
        let einstieg = T.zeit(2026, 3, 2, stunde)
        let trade = ManuellerTrade(symbol: "Testindex", einstieg: einstieg, ausstieg: einstieg.addingTimeInterval(3600),
                                   markterwartung: .buy, groesse: 1, einstiegskurs: 100, ausstiegskurs: ausstieg,
                                   stopKurs: nil, produktart: .unbekannt)
        let angaben = TradeAngaben(setup: setup, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        let wahl: TradeEntwurf.Kontowahl = m.konto?.id.map { .bestehend($0) } ?? .neu
        return try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: wahl, neuerKontoname: "Testkonto",
                                             waehrung: "EUR")
    }

    // MARK: E15 Vorschau mit dem Plan des Trades

    /// Gespeichert mit Stop 90, im Journal steht dazu ein Risiko von 20 (ergäbe Stop 98, also bleibt der Entwurf beim
    /// Kurs und merkt sich die 20). Mit Stop rechnet die Vorschau aus dem Stop: 100 / 100 = 1 R. Ohne Stop gilt der
    /// Plan, der gespeichert wird: 100 / 20 = 5 R, nicht 100 / 50 = 2 R nach dem Standard der Karte.
    @Test func vorschauOhneStopRechnetMitDemPlanDesTrades() throws {
        var e = entwurf()
        e.stopArt = .kurs
        e.stopKurs = 90
        let gespeichert = try #require(e.trade)
        let eintrag = Journaleintrag(kontoId: 1, ticket: "hand-test", stopEinstieg: 90, risikoEinstieg: 20)
        var bearbeitung = TradeEntwurf(bearbeite: gespeichert, eintrag: eintrag, kontoId: 1, ticket: "hand-test")
        #expect(bearbeitung.stopArt == .kurs)
        #expect(bearbeitung.eigenesRisiko == 100)
        #expect(bearbeitung.planRisiko == nil)
        #expect(bearbeitung.rWert(standardRisiko: 50) == 1)

        bearbeitung.stopKurs = nil
        #expect(bearbeitung.eigenesRisiko == nil)
        #expect(bearbeitung.angaben.risikoEinstieg == 20)
        #expect(bearbeitung.planRisiko == 20)
        #expect(bearbeitung.rWert(standardRisiko: 50) == 5)
        #expect(bearbeitung.rWert(standardRisiko: nil) == 5)
    }

    /// Kontrolle: Ohne Plan am Trade gilt weiter der Standard von Setup oder Konto, und ein Plan, der nicht
    /// gespeichert wird, zählt nicht: Im Modus „Risiko“ mit leerem Feld entfällt der bisherige Plan beim Speichern.
    @Test func vorschauOhnePlanBleibtBeimStandardRisiko() throws {
        var e = entwurf()
        e.stopArt = .kurs
        e.stopKurs = 90
        let gespeichert = try #require(e.trade)
        var ohnePlan = TradeEntwurf(bearbeite: gespeichert, eintrag: Journaleintrag(kontoId: 1, ticket: "hand-test"),
                                    kontoId: 1, ticket: "hand-test")
        ohnePlan.stopKurs = nil
        #expect(ohnePlan.planRisiko == nil)
        #expect(ohnePlan.rWert(standardRisiko: 50) == 2)
        #expect(ohnePlan.rWert(standardRisiko: nil) == nil)

        let eintrag = Journaleintrag(kontoId: 1, ticket: "hand-test", stopEinstieg: 90, risikoEinstieg: 20)
        var umgeschaltet = TradeEntwurf(bearbeite: gespeichert, eintrag: eintrag, kontoId: 1, ticket: "hand-test")
        umgeschaltet.stopKurs = nil
        umgeschaltet.stopArt = .risiko
        #expect(umgeschaltet.angaben.risikoEinstieg == nil)
        #expect(umgeschaltet.planRisiko == nil)
        #expect(umgeschaltet.rWert(standardRisiko: 50) == 2)
    }

    /// Der Weg des Befunds über das Modell: Karte „Day-TEST“ mit Standard 50, am Trade Stop 90 und im Journal das
    /// Risiko 20. Beim Bearbeiten wird der Stop-Kurs geleert. Die Vorschau zeigt, was das Journal danach rechnet:
    /// 100 / 20 = 5 R, angenommen, mit dem Risiko des Trades. Vorher zeigte sie 2 R nach der Karte.
    @Test func vorschauNachGeleertemStopGleichtDemJournalDanach() throws {
        let m = try modell()
        var e = entwurf()
        e.stopArt = .kurs
        e.stopKurs = 90
        e.setup = "Day-TEST"
        let ticket = try m.speichereManuellenTrade(try #require(e.trade), angaben: e.angaben, kontowahl: .neu,
                                                   neuerKontoname: e.neuerKontoname, waehrung: "EUR")
        let karte = try m.speichereSetup(Setup(name: "Day-TEST"))
        try m.setzeStandardRisiko(50, setupId: try #require(karte.id))
        var eintrag = try #require(m.journaleintraege[ticket])
        eintrag.risikoEinstieg = 20
        m.speichereJournal(eintrag)

        var bearbeitung = try #require(m.handEntwurf(ticket: ticket))
        #expect(bearbeitung.stopArt == .kurs)
        #expect(bearbeitung.stopKurs == 90)
        bearbeitung.stopKurs = nil
        let standard = m.standardRisiko(setup: bearbeitung.setup, kontowahl: bearbeitung.kontowahl)
        #expect(standard?.betrag == 50)
        #expect(standard?.herkunft == .setup)
        let vorschau = bearbeitung.rWert(standardRisiko: standard?.betrag)
        #expect(vorschau == 5)

        try m.speichereManuellenTrade(try #require(bearbeitung.trade), angaben: bearbeitung.angaben,
                                      kontowahl: bearbeitung.kontowahl, neuerKontoname: "", waehrung: "EUR",
                                      ticket: ticket)
        let trade = try #require(m.trades.first { $0.id == ticket })
        #expect(trade.stopLoss == nil)
        #expect(trade.risk == 20)
        #expect(trade.risikoAngenommen)
        #expect(trade.rMultiple == vorschau)
        #expect(m.wirksamesRisiko(trade)?.herkunft == .trade)
        #expect(m.fehler == nil)
    }

    // MARK: E16 Trades ohne Setup neben der Karte „ohneSetup“

    /// Karte „ohneSetup“. X trägt im Journal „OHNESETUP“ (+10), Y kein Setup (−5), Z „Day“ (+1). Tabelle und Balken
    /// führen drei Gruppen mit je einem Trade: die Karte mit +10, „Day“ mit +1, ohne Angabe mit −5. Vorher teilten
    /// sich X und Y den Schlüssel „ohneSetup“: zwei Trades, +5, Trefferquote 50 %.
    @Test func tradesOhneSetupBleibenNebenDerKarteOhneSetupEineEigeneGruppe() throws {
        let m = try modell()
        let x = try handtrade(m, stunde: 9, ausstieg: 110, setup: "OHNESETUP")
        let y = try handtrade(m, stunde: 11, ausstieg: 95, setup: nil)
        let z = try handtrade(m, stunde: 13, ausstieg: 101, setup: "Day")
        try m.speichereSetup(Setup(name: "ohneSetup"))
        let setups = Auswertungsquelle.setups(m)
        #expect(setups == [x: "ohneSetup", z: "Day"])

        let zeilen = Gruppenzeile.nachSetup(m.angeglicheneTrades, setups: setups)
        #expect(zeilen.map(\.id) == ["Day", "ohneSetup", Gruppenname.ohneSetup])
        #expect(zeilen.map(\.kennzahlen.anzahl) == [1, 1, 1])
        #expect(zeilen.map(\.kennzahlen.netto) == [1, 10, -5])
        #expect(zeilen.map(\.kennzahlen.gewinner) == [1, 1, 0])
        #expect(zeilen.map(\.name) == ["Day", "ohneSetup", Gruppenname.setup(Gruppenname.ohneSetup)])
        #expect(Set(zeilen.map(\.name)).count == 3)

        let balken = Auswertungsquelle.gruppen(m.angeglicheneTrades,
                                               schluessel: { setups[$0.id] ?? Gruppenname.ohneSetup },
                                               name: { Gruppenname.text($0, .setup) })
        #expect(balken.map(\.id) == ["ohneSetup", "Day", Gruppenname.ohneSetup])
        #expect(balken.map(\.netto) == [10, 1, -5])
        #expect(balken.map(\.tradeIDs) == [[x], [z], [y]])
        #expect(balken.map(\.name) == ["ohneSetup", "Day", Gruppenname.setup(Gruppenname.ohneSetup)])
        #expect(m.fehler == nil)
    }

    /// Die Gruppe ohne Angabe heißt „ohne Setup“ (übersetzt). Ein Setup, das so heißt (auch groß geschrieben oder
    /// schon in Anführungszeichen), steht in Anführungszeichen: Zwei Gruppen gleichen Namens fielen im
    /// Balkendiagramm auf eine Zeile. Der Schlüssel der Gruppe ohne Angabe ist leer, und „ohne Uhrzeit“ gibt es nur
    /// bei Stunde und Haltedauer.
    @Test func gruppennamenBleibenEindeutig() {
        let ohne = Gruppenname.setup(Gruppenname.ohneSetup)
        #expect(Gruppenname.ohneSetup.isEmpty)
        #expect(!ohne.isEmpty)
        #expect(Gruppenname.setup(ohne) == "„\(ohne)“")
        #expect(Gruppenname.setup(ohne.uppercased()) == "„\(ohne.uppercased())“")
        #expect(Gruppenname.setup("„\(ohne)“") == "„„\(ohne)““")
        #expect(Gruppenname.setup("Day") == "Day")
        #expect(Gruppenname.setup("„Day“") == "„Day“")
        #expect(Gruppenname.setup("Day \(ohne)") == "Day \(ohne)")
        #expect(Gruppenname.setup("ohneSetup") == "ohneSetup")
        #expect(Gruppenname.text(ohne, .setup) != Gruppenname.text(Gruppenname.ohneSetup, .setup))
        // Fünf Schlüssel, fünf Namen: keine zwei Gruppen auf einer Zeile.
        let schluessel = [Gruppenname.ohneSetup, ohne, ohne.uppercased(), "„\(ohne)“", "„„\(ohne)““"]
        #expect(Set(schluessel.map(Gruppenname.setup)).count == schluessel.count)

        let ohneUhrzeit = Gruppenname.text(Gruppe.ohneUhrzeit, .stunde)
        #expect(ohneUhrzeit != Gruppe.ohneUhrzeit)
        #expect(Gruppenname.text(Gruppe.ohneUhrzeit, .haltedauer) == ohneUhrzeit)
        #expect(Gruppenname.text(Gruppe.ohneUhrzeit, .setup) == Gruppe.ohneUhrzeit)
        #expect(Gruppenname.text(Gruppe.ohneUhrzeit, .instrument) == Gruppe.ohneUhrzeit)
    }

    /// Kontrolle: Ohne Setups gibt es nur die Gruppe ohne Angabe; mit Setups an allen Trades fehlt sie.
    @Test func gruppeOhneSetupNurWennEsSieGibt() throws {
        let m = try modell()
        let y = try handtrade(m, stunde: 11, ausstieg: 95, setup: nil)
        let nur = Gruppenzeile.nachSetup(m.angeglicheneTrades, setups: Auswertungsquelle.setups(m))
        #expect(nur.map(\.id) == [Gruppenname.ohneSetup])
        #expect(nur.first?.kennzahlen.netto == -5)
        let alle = Gruppenzeile.nachSetup(m.angeglicheneTrades, setups: [y: "Day"])
        #expect(alle.map(\.id) == ["Day"])
        #expect(alle.first?.kennzahlen.anzahl == 1)
    }

    // MARK: E18 Verpasste Trades heißen wie die Setups des Kontos

    /// Karte „Day“. Ein verpasster Trade im März trägt „day“, einer im April „DAY“. Die Karte der Tagesseite zählt
    /// in beiden Monaten unter „Day“, mit den Namen des gewählten Kontos. Vorher „day“ und „DAY“.
    @Test func verpassteTradesHeissenAufDerTagesseiteWieDieKarte() throws {
        let m = try modell()
        try handtrade(m, stunde: 9, ausstieg: 110, setup: nil)
        try m.speichereSetup(Setup(name: "Day"))
        #expect(m.setupnamen.name(" day ") == "Day")

        let seite = TagModell(ablage: FluechtigeTagAblage(), zeitzone: T.utc, tag: T.tag(2026, 3, 2),
                              jetzt: T.zeit(2026, 3, 2, 6))
        try seite.speichere(VerpassterTrade(id: "V1", zeit: T.zeit(2026, 3, 2, 9), symbol: "Testindex", seite: .buy,
                                            setup: "day", grund: .zoegern))
        try seite.speichere(VerpassterTrade(id: "V2", zeit: T.zeit(2026, 4, 2, 9), symbol: "Testindex", seite: .buy,
                                            setup: "DAY", grund: .zoegern))
        #expect(seite.verpassteAuswertung(namen: m.setupnamen).jeSetup == ["Day": 1])
        #expect(seite.verpassteAuswertung(namen: Setupnamen(journal: [String]())).jeSetup == ["day": 1])
        seite.wechsle(zu: T.tag(2026, 4, 2))
        #expect(seite.verpassteAuswertung(namen: m.setupnamen).jeSetup == ["Day": 1])
        #expect(seite.verpassteAuswertung(namen: m.setupnamen).anzahl == 1)
        #expect(seite.fehler == nil)
    }
}
