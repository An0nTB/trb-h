import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// ChatGPT-Nachprüfung vom 23.12.2026 (main ab29cd3), Teil App: Score und Regeltreue rechnen wie die Erweiterung
/// (N3, N17, N18), die Ampel misst wie die Prüfung (N9, N12), Monats- und Jahresbericht nehmen die Krypto-Zeile aus
/// den Losen wie die Steuerseite (N4), dazu N15, N16, N19 und N20.
/// Journal im Speicher, Hand-Trades und Broker-Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct NachpruefungZweiAppTests {
    private typealias T = AppTestdaten

    private func modell() throws -> AppModell {
        AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
    }

    /// Angaben eines Hand-Trades in diesen Tests: 10 Stück long von 100, ohne Stop und ohne Produktart.
    private struct Hand {
        var groesse: Decimal = 10
        var setup: String?
        var symbol = "Testindex"
        var markterwartung: Side = .buy
        var produktart: Produktart = .unbekannt
        var stop: Decimal?
    }

    /// Hand-Trade ohne Gebühren und ohne Häkchen „Plan eingehalten“ (das Formular setzt es immer): Einstieg zu
    /// 100, nach einer Stunde zu `ausstieg` geschlossen; ohne `ausstieg` bleibt er offen. Gibt das Ticket zurück.
    @discardableResult
    private func handtrade(_ m: AppModell, einstieg: Date, ausstieg: Decimal?, _ hand: Hand = Hand()) throws -> String {
        let schluss: Date? = ausstieg == nil ? nil : einstieg.addingTimeInterval(3600)
        let trade = ManuellerTrade(symbol: hand.symbol, einstieg: einstieg, ausstieg: schluss,
                                   markterwartung: hand.markterwartung, groesse: hand.groesse, einstiegskurs: 100,
                                   ausstiegskurs: ausstieg, stopKurs: hand.stop, produktart: hand.produktart)
        let angaben = TradeAngaben(setup: hand.setup, zeiteinheit: nil, regeltreue: nil, notiz: nil,
                                   risikoEinstieg: nil)
        let wahl: TradeEntwurf.Kontowahl = m.konto?.id.map { .bestehend($0) } ?? .neu
        return try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: wahl, neuerKontoname: "Testkonto",
                                             waehrung: "EUR")
    }

    /// ETH/USD (netto +43,90 USD, Kauf 01.04., Verkauf 03.04.2026) auf einem Euro-Konto.
    private func kraken(kennung: String, kurse: [Journaltag: [String: Decimal]]) throws -> AppModell {
        let m = try modell()
        if !kurse.isEmpty { m.ezb.kurse = Referenzkurse(kurse: kurse) }
        _ = try m.importiereCSV(daten: Data(T.kraken(kennung: kennung).utf8),
                                dateiname: "appt-nachpruefung-kraken-\(kennung).csv", kontonummer: "KR-00007777",
                                kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        return m
    }

    // MARK: N3 Grenzen nur an Playbook-Karten zählen als Regeln

    /// Keine Kontoregeln, Karte „Day-TEST“ mit höchstens einem Trade je Tag, zwei Trades mit diesem Setup am
    /// selben Tag, kein Häkchen im Journal: Der zweite verstößt gegen die Setup-Grenze. Die Regeltreue des Scores
    /// ist 1 von 2 wie in der Erweiterung; vorher fehlte sie, weil nur Kontoregeln als Regeln galten.
    @Test func setupGrenzeAlleinZaehltAlsRegelImScore() throws {
        let m = try modell()
        try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 101, Hand(setup: "Day-TEST"))
        let zweiter = try handtrade(m, einstieg: T.zeit(2026, 3, 2, 11), ausstieg: 101, Hand(setup: "Day-TEST"))
        #expect(m.journaleintraege.values.allSatisfy { $0.regeltreue == nil })
        #expect(Auswertungsquelle.regeltreue(m) == nil)

        try m.speichereSetup(Setup(name: "Day-TEST", maxTradesJeTag: 1))
        #expect(m.regeln.leer)
        #expect(m.verstoesse == [Regelverstoss(art: .tradesJeSetup, trade: zweiter, tag: T.zeit(2026, 3, 2))])
        #expect(Auswertungsquelle.regeltreue(m) == Decimal(1) / Decimal(2))
        #expect(m.fehler == nil)
    }

    // MARK: N17 Regeltreue zählt Trades ohne Wechselkurs mit

    /// USD-Trade auf dem Euro-Konto ohne EZB-Kurs, im Journal als nicht regeltreu markiert: Die Disziplin-Kurve
    /// zählt ihn als verletzt, die Erweiterung auch. Der Score der App nahm nur Trades mit Kurs und kam hier auf
    /// keine Regeltreue statt auf 0.
    @Test func regeltreueZaehltTradesOhneWechselkursMit() throws {
        let m = try kraken(kennung: "Q", kurse: [:])
        try m.speichereRegeln(Handelsregeln(maxTradesJeTag: 5))
        let trade = try #require(m.trades.first)
        var eintrag = try #require(m.journaleintrag(trade))
        eintrag.regeltreue = false
        m.speichereJournal(eintrag)
        #expect(m.kontoTrades.isEmpty)
        #expect(m.disziplin.verletzt == 1)
        #expect(m.disziplin.regeltreu == 0)
        #expect(Auswertungsquelle.regeltreue(m) == 0)
        #expect(m.fehler == nil)
    }

    // MARK: N18 Score in Kontowährung

    /// 15 Gewinner zu +1 EUR am 05.10., 15 Verlierer zu −1 EUR am 06.10.2026; der Dollar steht am ersten Tag bei
    /// 1,20 und am zweiten bei 1,00 je Euro. In Kontowährung ist das Gewinn-Verlust-Verhältnis 1, in der
    /// Anzeigewährung Dollar 1,2. Der Score bleibt bei der Kontowährung wie in der Erweiterung, und die Karte sagt
    /// das, solange eine andere Anzeigewährung gewählt ist.
    @Test func scoreRechnetInKontowaehrungAuchBeiAndererAnzeigewaehrung() throws {
        let m = try modell()
        m.ezb.kurse = Referenzkurse(kurse: [T.tag(2026, 10, 5): ["USD": T.d("1.2")], T.tag(2026, 10, 6): ["USD": 1]])
        for nr in 0..<15 {
            try handtrade(m, einstieg: T.zeit(2026, 10, 5, 10, nr), ausstieg: 101, Hand(groesse: 1))
            try handtrade(m, einstieg: T.zeit(2026, 10, 6, 10, nr), ausstieg: 99, Hand(groesse: 1))
        }
        let inEuro = try #require(m.leistungsscore)
        #expect(inEuro.anzahl == 30)
        #expect(inEuro.komponenten.first { $0.komponente == .payoff }?.rohwert == 1)
        #expect(m.scoreWaehrungshinweis == nil)

        m.anzeigewaehrung = "USD"
        #expect(m.summenwaehrung == "USD")
        let inDollar = try #require(Leistungsscore(trades: m.angeglicheneTrades, zeitzone: m.zeitzone))
        #expect(inDollar.komponenten.first { $0.komponente == .payoff }?.rohwert == T.d("1.2"))
        #expect(m.leistungsscore == inEuro)
        #expect(m.scoreWaehrungshinweis != nil)

        m.anzeigewaehrung = nil
        #expect(m.scoreWaehrungshinweis == nil)
        #expect(m.fehler == nil)
    }

    // MARK: N9 Verstöße offener Positionen gehören zu ihrem Handelstag

    /// Monatsgrenze 100. Am 30.10. schließt ein Trade mit −100, danach geht eine Position auf und bleibt offen:
    /// Ihr Einstieg verstößt gegen den Monatsverlust vom Oktober. Am 02.11. läuft ein neuer Monat ohne Verlust.
    /// Die Lampe „Monatsverlust“ des 02.11. ist grün; vorher färbte der Verstoß der offenen Position sie rot,
    /// solange die Position offen war. Am 30.10. bleibt sie rot.
    @Test func monatsverstossEinerOffenenPositionFaerbtDenNaechstenMonatNicht() throws {
        let m = try modell()
        try handtrade(m, einstieg: T.zeit(2026, 10, 30, 9), ausstieg: 90)
        let offen = try handtrade(m, einstieg: T.zeit(2026, 10, 30, 11), ausstieg: nil)
        try handtrade(m, einstieg: T.zeit(2026, 11, 2, 9), ausstieg: T.d("100.1"))
        try m.speichereRegeln(Handelsregeln(maxMonatsverlust: 100))
        let oktobertag = T.zeit(2026, 10, 30)
        #expect(m.verstoesse == [Regelverstoss(art: .monatsverlust, trade: offen, tag: oktobertag)])

        func monatslampe(_ stand: Regelpruefung.Tagesstand) -> Ampelstufe? {
            let amTag = m.verstoesse.filter { $0.tag == stand.tag }
            let lampen = Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: amTag, trades: [],
                                           waehrung: "EUR", bezug: m.ampelbezug(stand))
            return lampen.first { $0.id == "monatsverlust" }?.stufe
        }
        let november = try #require(m.letzterTagesstand)
        #expect(november.tag == T.zeit(2026, 11, 2))
        #expect(m.ampelbezug(november).offene.map(\.id) == [offen])
        #expect(m.ampelbezug(november).offeneVerstoesse.isEmpty)
        #expect(m.offenerAmpelbezug.offeneVerstoesse.isEmpty)
        #expect(monatslampe(november) == .gruen)

        m.zeitraum = .monat(T.zeit(2026, 10, 1))
        let oktober = try #require(m.letzterTagesstand)
        #expect(oktober.tag == oktobertag)
        #expect(monatslampe(oktober) == .rot)
        #expect(m.fehler == nil)
    }

    // MARK: N12 Zwei Altkarten gleicher Schreibweise: überall gilt die erste

    /// Karten „Day“ ohne Grenze und „day“ mit höchstens einem Trade je Tag (Altbestand; neu lehnt die
    /// Speicherung solche Paare ab), zwei Trades mit diesem Setup am selben Tag. Die Prüfung nimmt die erste
    /// Karte und meldet nichts; die Ampel zeigt deshalb keine Setup-Lampe. Vorher maß sie an der Grenze der
    /// zweiten Karte und stand ohne Verstoß auf Rot. In umgekehrter Reihenfolge gilt die Grenze in Prüfung und
    /// Ampel.
    @Test func setupLampeNimmtDieErsteKarteWieDiePruefung() throws {
        func trade(_ id: String, _ stunde: Int) -> Trade {
            Trade(id: id, symbol: "Testindex", side: .buy, lots: 1, openTime: T.zeit(2026, 3, 2, stunde),
                  closeTime: T.zeit(2026, 3, 2, stunde, 30), openPrice: 100, closePrice: 101, profit: 1)
        }
        let trades = [trade("NTEST-1", 9), trade("NTEST-2", 11)]
        let setups = ["NTEST-1": "Day", "NTEST-2": "day"]
        let ohneGrenze = Setup(name: "Day")
        let mitGrenze = Setup(name: "day", maxTradesJeTag: 1)
        func pruefung(_ playbook: [Setup]) -> [Regelverstoss.Art] {
            let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(), zeitzone: T.utc, setups: setups,
                                                  playbook: playbook)
            return verstoesse.map(\.art)
        }
        let staende = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(), zeitzone: T.utc, setups: setups)
        let stand = try #require(staende.first)
        #expect(stand.tradesJeSetup[Setup.schluessel("Day")] == 2)

        #expect(pruefung([ohneGrenze, mitGrenze]).isEmpty)
        #expect(Ampelbezug.setupzaehlung(playbook: [ohneGrenze, mitGrenze], stand: stand).isEmpty)

        #expect(pruefung([mitGrenze, ohneGrenze]) == [.tradesJeSetup])
        let zaehlung = Ampelbezug.setupzaehlung(playbook: [mitGrenze, ohneGrenze], stand: stand)
        #expect(zaehlung.map(\.setup) == ["day"])
        #expect(zaehlung.map(\.anzahl) == [2])
        #expect(zaehlung.map(\.grenze) == [1])
    }

    /// Karte „Ausbruch“; im Journal steht das Setup einmal genau so und einmal als „ausbruch“. Karte und
    /// Zählung vergleichen über die Schreibweise hinweg wie Regelprüfung und Standard-Risiko.
    @Test func setupKarteUndZaehlungVergleichenUeberDieSchreibweise() throws {
        let m = try modell()
        try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 101, Hand(setup: "Ausbruch"))
        try handtrade(m, einstieg: T.zeit(2026, 3, 3, 9), ausstieg: 101, Hand(setup: "ausbruch"))
        try m.speichereSetup(Setup(name: "Ausbruch", maxTradesJeTag: 3))
        #expect(Set(m.journaleintraege.values.compactMap(\.setup)) == ["Ausbruch", "ausbruch"])
        #expect(m.setupKarte("ausbruch ")?.name == "Ausbruch")
        #expect(m.setupKarte("AUSBRUCH")?.maxTradesJeTag == 3)
        #expect(m.setupKarte("Rücklauf") == nil)
        #expect(m.anzahlTrades(setup: "Ausbruch") == 2)
        #expect(m.fehler == nil)
    }

    // MARK: N4 Krypto-Zeile der Berichte aus den Losen

    /// Kauf bei 1,25 USD je Euro, Verkauf bei 1,00: Das Los ergibt 344,50 EUR (Steuerseite, Steuer-PDF). Monats-
    /// und Jahresbericht wiesen für denselben Verkauf 43,90 EUR aus, je Trade zum Kurs am Schlusstag. Jetzt steht
    /// überall dieselbe Zeile; der Bericht des Vormonats kennt den Verkauf noch nicht.
    @Test func berichtNimmtDieKryptoZeileAusDenLosen() throws {
        let m = try kraken(kennung: "N", kurse: [T.tag(2026, 4, 1): ["USD": T.d("1.25")],
                                                 T.tag(2026, 4, 3): ["USD": 1]])
        let steuerseite = m.topfsummen(jahr: 2026)
        #expect(steuerseite.map(\.topf) == [.krypto])
        #expect(steuerseite.first?.saldo == T.d("344.5"))

        let april = m.monatsbericht(T.zeit(2026, 4, 15))
        #expect(april.bericht.steuerjahr == 2026)
        #expect(april.bericht.steuerBisEnde == steuerseite)
        #expect(april.kontext.kryptoLose == 1)

        let maerz = m.monatsbericht(T.zeit(2026, 3, 15))
        #expect(maerz.bericht.steuerBisEnde.isEmpty)
        #expect(maerz.kontext.kryptoLose == 0)

        let jahr = try #require(m.jahresbericht(2026))
        #expect(jahr.bericht.steuerBisEnde == steuerseite)
        #expect(jahr.kontext.kryptoLose == 1)
        #expect(m.fehler == nil)
    }

    /// Ohne Krypto-Ausführungen bleibt die Steuer-Orientierung des Berichts bei den Töpfen des Kerns.
    @Test func berichtOhneKryptoBleibtBeiDenToepfenDesKerns() throws {
        let m = try modell()
        try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 101, Hand(produktart: .aktie))
        let maerz = m.monatsbericht(T.zeit(2026, 3, 15))
        #expect(maerz.kontext.kryptoLose == nil)
        #expect(maerz.bericht.steuerBisEnde.map(\.topf) == [.aktien])
        #expect(maerz.bericht.steuerBisEnde.first?.saldo == 10)
    }

    // MARK: N15 Topf ohne Euro-Wert

    /// Hat kein Trade des Topfs einen Euro-Wert, sind Gewinne und Verluste unbekannt: Die Zeile im PDF nennt keinen
    /// Betrag von 0. Ein bewerteter Topf nennt seine Summen.
    @Test func zusatzEinesUnbewertetenTopfsNenntKeineNull() {
        let unbewertet = Topfsumme(topf: .aktien, jahr: 2026, anzahl: 1, ohneEuro: 1)
        #expect(unbewertet.unbewertet)
        #expect(!unbewertet.berichtZusatz().contains(Format.geld(0, "EUR")))
        let bewertet = Topfsumme(topf: .aktien, jahr: 2026, gewinne: 120, verluste: -20, anzahl: 2)
        #expect(bewertet.berichtZusatz().contains(Format.geld(120, "EUR")))
        #expect(bewertet.berichtZusatz().contains(Format.geld(-20, "EUR")))
    }

    // MARK: N16 Kurslücke eines Krypto-Loses nur einmal

    /// Nur der Verkaufstag hat einen EZB-Kurs: Dem Los fehlt der Euro-Wert des Kaufs. Die Lücke steht einmal unter
    /// den Krypto-Losen; vorher zählte die Kachel sie zusätzlich als Trade ohne Euro. Lücken anderer Töpfe bleiben.
    @Test func kurslueckeEinesKryptoLosesZaehltEinmal() throws {
        let m = try kraken(kennung: "U", kurse: [T.tag(2026, 4, 3): ["USD": 1]])
        let krypto = m.kryptoJahr(2026)
        #expect(krypto.ohneEuro == 1)
        let toepfe = m.topfsummen(jahr: 2026, krypto: krypto)
        #expect(toepfe.first { $0.topf == .krypto }?.ohneEuro == 1)
        let luecken = Steuerluecken(toepfe: toepfe, krypto: krypto)
        #expect(luecken.kryptoOhneEuro == 1)
        #expect(luecken.tradesOhneEuro == 0)
        #expect(luecken.anzahl == 1)

        let mitAktien = toepfe + [Topfsumme(topf: .aktien, jahr: 2026, anzahl: 2, ohneEuro: 2)]
        #expect(Steuerluecken(toepfe: mitAktien, krypto: krypto).tradesOhneEuro == 2)
    }

    // MARK: N19 Geplantes Risiko eines Trades in fremder Währung im Inspektor

    /// USD-Trade ohne Stop bei 10 EUR Standard-Risiko des Kontos: Roh trägt er kein Risiko, sein R kommt aus dem
    /// Währungsangleich (35,12 / 10). Der Inspektor nennt jetzt den Betrag dazu, in Kontowährung und als
    /// angenommen; vorher stand neben dem R ein Strich.
    @Test func inspektorNenntDasGeplanteRisikoInKontowaehrung() throws {
        let m = try kraken(kennung: "I", kurse: [T.tag(2026, 4, 3): ["USD": T.d("1.25")]])
        try m.setzeStandardRisiko(10)
        let trade = try #require(m.trades.first)
        #expect(trade.risk == nil)
        #expect(m.r(trade) == T.d("3.512"))
        let erwartet = Risikoangabe(betrag: 10, waehrung: "EUR", angenommen: true, herkunft: .konto)
        #expect(m.risikoangabe(trade) == erwartet)
        try m.setzeStandardRisiko(nil)
        #expect(m.risikoangabe(trade) == nil)
        #expect(m.fehler == nil)
    }

    /// In Kontowährung bleibt es beim Risiko des Trades: aus dem Stop ohne Zusatz, sonst angenommen mit Herkunft.
    @Test func inspektorNenntDasRisikoInKontowaehrungWieBisher() throws {
        let m = try modell()
        let mitStop = try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 101, Hand(stop: 95))
        let ohneStop = try handtrade(m, einstieg: T.zeit(2026, 3, 3, 9), ausstieg: 101)
        func angabe(_ ticket: String) throws -> Risikoangabe? {
            m.risikoangabe(try #require(m.trades.first { $0.id == ticket }))
        }
        let ausStop = Risikoangabe(betrag: 50, waehrung: "EUR", angenommen: false, herkunft: nil)
        let vorherMitStop = try angabe(mitStop)
        let vorherOhneStop = try angabe(ohneStop)
        #expect(vorherMitStop == ausStop)
        #expect(vorherOhneStop == nil)

        try m.setzeStandardRisiko(20)
        let geplant = Risikoangabe(betrag: 20, waehrung: "EUR", angenommen: true, herkunft: .konto)
        let nachherMitStop = try angabe(mitStop)
        let nachherOhneStop = try angabe(ohneStop)
        #expect(nachherMitStop == ausStop)
        #expect(nachherOhneStop == geplant)
        #expect(m.fehler == nil)
    }

    // MARK: N20 Krypto-Trades ohne Los heißen nicht „Los“

    /// Ein Krypto-Kauf von Hand (ein Los, +300) und ein Short von Hand (kein Kauf mit Anschaffungsdatum, also kein
    /// Los, +50): Die Krypto-Zeile zählt beide, die Haltefrist nur das Los. Steuer-PDF und Monatsbericht nennen ein
    /// Los und einen Trade ohne Los; vorher hießen beide „Lose“.
    @Test func kryptoZeileTrenntLoseUndTradesOhneLos() throws {
        let m = try modell()
        try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), ausstieg: 130,
                      Hand(symbol: "TESTCOIN/EUR", produktart: .krypto))
        try handtrade(m, einstieg: T.zeit(2026, 3, 2, 11), ausstieg: 95,
                      Hand(symbol: "TESTCOIN/EUR", markterwartung: .sell, produktart: .krypto))
        #expect(m.kryptoJahr(2026).lose.count == 1)
        let anlage = try #require(m.steuerAnlage(2026))
        let herkunft = try #require(anlage.kryptoherkunft)
        #expect(herkunft.lose == 1)
        #expect(herkunft.ohneLos == 1)
        #expect(herkunft.ohneLosText != nil)

        let maerz = m.monatsbericht(T.zeit(2026, 3, 15))
        let zeile = try #require(maerz.bericht.steuerBisEnde.first { $0.topf == .krypto })
        #expect(zeile.anzahl == 2)
        #expect(zeile.saldo == 350)
        #expect(maerz.kontext.kryptoLose == 1)
        #expect(Kryptoherkunft(toepfe: maerz.bericht.steuerBisEnde, lose: maerz.kontext.kryptoLose) == herkunft)
        #expect(zeile.berichtZusatz(krypto: herkunft).hasPrefix(herkunft.anzahlText))

        // Nur Lose: kein Zusatz. Ohne Haltefrist oder ohne Krypto-Zeile gibt es keine Herkunft.
        let nurKrypto = [Topfsumme(topf: .krypto, jahr: 2026, anzahl: 3)]
        let nurLose = try #require(Kryptoherkunft(toepfe: nurKrypto, lose: 3))
        #expect(nurLose.ohneLos == 0)
        #expect(nurLose.ohneLosText == nil)
        #expect(nurLose.anzahlText != herkunft.anzahlText)
        #expect(Kryptoherkunft(toepfe: nurKrypto, lose: nil) == nil)
        #expect(Kryptoherkunft(toepfe: [Topfsumme(topf: .aktien, jahr: 2026, anzahl: 3)], lose: 3) == nil)
        #expect(m.fehler == nil)
    }
}
