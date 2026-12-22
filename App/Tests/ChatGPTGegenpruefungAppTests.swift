import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// ChatGPT-Gegenprüfung vom 22.12.2026 (main bd63baa), Teil App: Die Regel-Ampel misst wie die Regelprüfung
/// (Tiefststand, Setup-Zählung, offenes Risiko), dazu die Befunde 05, 12, 13, 18, 19, 22 und der Rest von 03.
/// Journal im Speicher, Hand-Trades und Broker-Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct ChatGPTGegenpruefungAppTests {
    private typealias T = AppTestdaten

    private func modell() throws -> AppModell {
        AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
    }

    /// Hand-Trade über 10 Stück zu 100 mit 50 Risiko und 1 Gebühr am `tag`. März 2026. Geschlossen zu `ausstieg`
    /// (95 ergibt −51, 106,1 ergibt +60) oder offen.
    private func entwurf(stunde: Int, tag: Int = 2, ausstieg: Decimal = 95, offen: Bool = false) -> TradeEntwurf {
        var e = TradeEntwurf(jetzt: T.zeit(2026, 3, tag, stunde))
        e.einstieg = T.zeit(2026, 3, tag, stunde)
        e.ausstieg = T.zeit(2026, 3, tag, stunde, 30)
        e.offen = offen
        e.symbol = "Testindex"
        e.groesse = 10
        e.einstiegskurs = 100
        e.ausstiegskurs = offen ? nil : ausstieg
        e.gebuehren = 1
        e.risiko = 50
        e.setup = "Day-DE"
        e.neuerKontoname = "Testkonto"
        return e
    }

    @discardableResult
    private func speichere(_ e: TradeEntwurf, in m: AppModell) throws -> String {
        let wahl: TradeEntwurf.Kontowahl = m.konto?.id.map { .bestehend($0) } ?? .neu
        return try m.speichereManuellenTrade(try #require(e.trade), angaben: e.angaben, kontowahl: wahl,
                                             neuerKontoname: e.neuerKontoname, waehrung: "EUR")
    }

    private func depot() throws -> AppModell {
        let m = try modell()
        _ = try m.importiereCSV(daten: Data(T.scalable.utf8), dateiname: "appt-gegenpruefung-scalable.csv",
                                kontonummer: "DE0012345678", kontoname: "Depot", waehrung: "EUR", zeitzone: T.berlin)
        return m
    }

    /// ETH/USD (netto +43,90 USD, Kauf 01.04., Verkauf 03.04.2026) auf einem Euro-Konto.
    private func kraken(kennung: String, kurse: [Journaltag: [String: Decimal]]) throws -> AppModell {
        let m = try modell()
        if !kurse.isEmpty { m.ezb.kurse = Referenzkurse(kurse: kurse) }
        _ = try m.importiereCSV(daten: Data(T.kraken(kennung: kennung).utf8),
                                dateiname: "appt-gegenpruefung-kraken-\(kennung).csv", kontonummer: "KR-00006666",
                                kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        return m
    }

    // MARK: Ampel misst wie die Prüfung (Befund 06 in der Oberfläche)

    /// Erst −51, dann +60 am selben Tag: Ergebnis +9, Tiefststand −51. Die Lampe misst am Tief, wie die Prüfung;
    /// gemessen am Ergebnis wäre sie bei jeder Grenze grün.
    @Test func ampelTagesverlustMisstAmTiefststand() throws {
        let m = try modell()
        try speichere(entwurf(stunde: 9), in: m)
        try speichere(entwurf(stunde: 10, ausstieg: T.d("106.1")), in: m)
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.netto == 9)
        #expect(stand.tiefststand == -51)
        func stufe(_ grenze: Decimal) -> Ampelstufe? {
            Ampellampe.lampen(regeln: Handelsregeln(maxTagesverlust: grenze), stand: stand, verstoesse: [], trades: [],
                              waehrung: "EUR", bezug: Ampelbezug()).first { $0.id == "tagesverlust" }?.stufe
        }
        #expect(stufe(50) == .rot)
        #expect(stufe(70) == .gelb)
        #expect(stufe(100) == .gruen)
        // Lag das Tief unter dem Ergebnis, nennt der Wert der Lampe es.
        let mitTief = Ampellampe.verlustwert(netto: 9, tief: -51, grenze: 50, waehrung: "EUR")
        let ohneTief = Ampellampe.verlustwert(netto: 9, tief: 9, grenze: 50, waehrung: "EUR")
        #expect(mitTief != ohneTief)
    }

    /// −51 am 02.03., +60 am 03.03.: Monatsergebnis +9, Monatstief −51. Bei Grenze 50 ist der Monat rot, der
    /// Tag des 03.03. für sich grün.
    @Test func ampelMonatsverlustMisstAmTiefststand() throws {
        let m = try modell()
        try speichere(entwurf(stunde: 9), in: m)
        try speichere(entwurf(stunde: 9, tag: 3, ausstieg: T.d("106.1")), in: m)
        try m.speichereRegeln(Handelsregeln(maxTagesverlust: 50, maxMonatsverlust: 50))
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.tag == T.zeit(2026, 3, 3))
        #expect(stand.tiefststand == 0)
        let bezug = m.ampelbezug(stand)
        #expect(bezug.monatsnetto == 9)
        #expect(bezug.monatstief == -51)
        let lampen = Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: [], trades: [], waehrung: "EUR",
                                       bezug: bezug)
        #expect(lampen.first { $0.id == "monatsverlust" }?.stufe == .rot)
        #expect(lampen.first { $0.id == "tagesverlust" }?.stufe == .gruen)
    }

    /// Zwei geschlossene und ein offener Day-DE-Trade am selben Tag: Die Prüfung zählt drei Einstiege, die Lampe
    /// jetzt auch. Vorher zählte sie nur die geschlossenen.
    @Test func setupLampeZaehltOffenePositionenMit() throws {
        let m = try modell()
        try speichere(entwurf(stunde: 9), in: m)
        try speichere(entwurf(stunde: 10), in: m)
        try speichere(entwurf(stunde: 11, offen: true), in: m)
        try m.speichereSetup(Setup(name: "Day-DE", maxTradesJeTag: 3))
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.tradesJeSetup[Setup.schluessel("Day-DE")] == 3)
        #expect(m.ampelbezug(stand).setupTrades.first { $0.setup == "Day-DE" }?.anzahl == 3)
        #expect(m.fehler == nil)
    }

    // MARK: Befund 12 Offenes Risiko

    /// Grenze 150. Rot ist die Lampe nur, wenn ein Einstieg die Grenze gerissen hat (Verstoß der Prüfung). Liegt
    /// die Summe ohne Verstoß über der Grenze von heute, bleibt sie gelb, mit eigenem Status (Tim 22.12.2026).
    @Test func offenesRisikoUeberDerGrenzeVonHeuteIstGelbOhneEinstiegsverstoss() {
        let regeln = Handelsregeln(maxOffenesRisiko: 150)
        func lampe(_ risiko: Decimal, verstoss: Bool = false) -> Ampellampe? {
            var bezug = Ampelbezug()
            bezug.offene = [OffenerTrade(id: "oTEST", openTime: T.zeit(2026, 3, 2, 9))]
            bezug.offenesRisiko = risiko
            if verstoss {
                bezug.offeneVerstoesse = [Regelverstoss(art: .offenesRisiko, trade: "oTEST", tag: T.zeit(2026, 3, 2))]
            }
            return Ampellampe.erweiterteLampen(regeln: regeln, verstoesse: [], waehrung: "EUR", bezug: bezug)
                .first { $0.id == "offenesRisiko" }
        }
        #expect(lampe(80)?.stufe == .gruen)
        #expect(lampe(130)?.stufe == .gelb)
        #expect(lampe(200)?.stufe == .gelb)
        #expect(lampe(200, verstoss: true)?.stufe == .rot)
        #expect(lampe(200)?.status != lampe(130)?.status)
        #expect(lampe(200)?.status != lampe(200, verstoss: true)?.status)
    }

    /// Zwei offene Hand-Trades mit je 50 Risiko: Die Ampel bekommt die Summe aus dem Kern, mit und ohne Handelstag.
    @Test func ampelbezugNimmtDasOffeneRisikoAusDemKern() throws {
        let m = try modell()
        try speichere(entwurf(stunde: 9, offen: true), in: m)
        try speichere(entwurf(stunde: 10, offen: true), in: m)
        let stand = try #require(m.letzterTagesstand)
        #expect(m.ampelbezug(stand).offenesRisiko == 100)
        #expect(m.offenerAmpelbezug.offenesRisiko == 100)
    }

    // MARK: Befund 13 Vorschau der Prozentgrenzen

    /// Kontostand 1.000 seit 01.03.; −51 am 02.03., zweimal −51 am 03.03. Am 03.03. mittags: jetzt 847, zu
    /// Tagesbeginn 949, zu Monatsbeginn 1.000. Die Prüfung rechnet mit den beiden letzten, die Vorschau jetzt auch.
    @Test func vorschauDerProzentgrenzenRechnetMitTagesUndMonatsbeginn() throws {
        let m = try modell()
        try speichere(entwurf(stunde: 9), in: m)
        try speichere(entwurf(stunde: 9, tag: 3), in: m)
        try speichere(entwurf(stunde: 10, tag: 3), in: m)
        let staende = m.bezugsstaende(Kontostandbezug(betrag: 1000, seit: T.zeit(2026, 3, 1)),
                                      jetzt: T.zeit(2026, 3, 3, 12))
        #expect(staende == Bezugsstaende(jetzt: 847, tagesbeginn: 949, monatsbeginn: 1000))
    }

    // MARK: Befund 22 Standard-Risiko nach dem Umbenennen einer Karte

    /// Der Trade trägt im Journal das Setup „Swing-TEST“ ohne Karte. Die Karte „Day-TEST“ mit 80 Standard-Risiko
    /// wird in „Swing-TEST“ umbenannt: Der Trade rechnet sofort mit 80, nicht erst nach dem nächsten Laden.
    @Test func umbenannteKarteGiltSofortFuerDasGeplanteRisiko() throws {
        let m = try depot()
        let trade = try #require(m.trades.first)
        let alteKarte = try m.speichereSetup(Setup(name: "Swing-TEST"))
        var eintrag = try #require(m.journaleintrag(trade))
        eintrag.setup = alteKarte.name
        m.speichereJournal(eintrag)
        try m.loescheSetup(alteKarte)

        var karte = try m.speichereSetup(Setup(name: "Day-TEST"))
        try m.setzeStandardRisiko(80, setupId: try #require(karte.id))
        #expect(m.trades.first?.risk == nil)

        karte.name = "Swing-TEST"
        try m.speichereSetup(karte)
        #expect(m.trades.first?.risk == 80)
        #expect(m.wirksamesRisiko(trade)?.herkunft == .setup)
        #expect(m.fehler == nil)
    }

    // MARK: Befund 05 Erwartungswert in R

    /// Stammt das R aus dem geplanten Risiko statt aus einem Stop, nennt die Kachel das.
    @Test func erwartungswertNenntAngenommeneR() throws {
        let m = try depot()
        try m.setzeStandardRisiko(50)
        let angenommen = m.kennzahlen
        #expect(angenommen.anzahlMitR == 1)
        #expect(angenommen.anzahlRAngenommen == 1)
        var mitStop = angenommen
        mitStop.anzahlRAngenommen = 0
        #expect(angenommen.rGrundlage != mitStop.rGrundlage)
    }

    // MARK: Befund 19 Krypto-Trades von Hand in der Haltefrist

    /// 10 TESTCOIN von Hand, 100 → 130 EUR, 1 Gebühr: Die Haltefrist bekommt Kauf und Verkauf und ein Los mit
    /// +299; vorher fehlte der Trade dort. Ein Short von Hand hat keinen Kauf mit Anschaffungsdatum: Er steht
    /// in keinem Los und zählt im Topf mit seinem Ergebnis (+49).
    @Test func kryptoHandtradeStehtInDerHaltefrist() throws {
        let m = try modell()
        var kauf = entwurf(stunde: 9, ausstieg: 130)
        kauf.symbol = "TESTCOIN/EUR"
        kauf.produktart = .krypto
        let ticket = try speichere(kauf, in: m)
        #expect(m.hatKrypto)
        #expect(m.steuerjahre == [2026])
        #expect(m.haltefristAusfuehrungen.map(\.id) == [ticket + "-kauf", ticket + "-verkauf"])
        let jahr = m.kryptoJahr(2026)
        #expect(jahr.lose.count == 1)
        #expect(jahr.steuerpflichtig == 299)
        let topf = try #require(m.topfsummen(jahr: 2026).first { $0.topf == .krypto })
        #expect(topf.anzahl == 1)
        #expect(topf.saldo == 299)

        var short = entwurf(stunde: 11)
        short.symbol = "TESTCOIN/EUR"
        short.produktart = .krypto
        short.markterwartung = .sell
        try speichere(short, in: m)
        #expect(m.kryptoJahr(2026).lose.count == 1)
        let beide = try #require(m.topfsummen(jahr: 2026).first { $0.topf == .krypto })
        #expect(beide.anzahl == 2)
        #expect(beide.saldo == 348)
        #expect(m.fehler == nil)
    }

    // MARK: Befund 18 Krypto-Zeile der Töpfe aus den Losen

    /// Kauf bei 1,25 USD je Euro, Verkauf bei 1,00: Das Los rechnet (1.550 − 3,10) / 1 − (1.500 + 3) / 1,25 =
    /// 344,50 EUR. Der Topf wies vorher 43,90 USD zum Kurs des Schlusstags aus (43,90 EUR); jetzt ist die
    /// Krypto-Zeile die Summe der Lose, auf der Steuerseite und im PDF.
    @Test func kryptoTopfIstDieSummeDerLose() throws {
        let m = try kraken(kennung: "L", kurse: [T.tag(2026, 4, 1): ["USD": T.d("1.25")],
                                                 T.tag(2026, 4, 3): ["USD": 1]])
        let jahr = m.kryptoJahr(2026)
        #expect(jahr.steuerpflichtig == T.d("344.5"))
        let topf = try #require(m.topfsummen(jahr: 2026).first { $0.topf == .krypto })
        #expect(topf.anzahl == 1)
        #expect(topf.saldo == T.d("344.5"))
        let anlage = try #require(m.steuerAnlage(2026))
        #expect(anlage.toepfe.first { $0.topf == .krypto }?.saldo == T.d("344.5"))
        #expect(anlage.krypto?.steuerpflichtig == T.d("344.5"))
        #expect(anlage.ohneKurs == 0)
    }

    // MARK: Rest von Befund 03 und Trades ohne Wechselkurs

    /// USD-Trade ohne Stop bei 10 EUR Standard-Risiko: Roh hat er kein R, nach dem Angleich 35,12 / 10 = 3,512.
    /// Trade-Liste und Inspektor zeigen diesen Wert statt „kein Stop“.
    @Test func tradeListeZeigtRNachDemAngleich() throws {
        let m = try kraken(kennung: "R", kurse: [T.tag(2026, 4, 3): ["USD": T.d("1.25")]])
        try m.setzeStandardRisiko(10)
        let trade = try #require(m.trades.first)
        #expect(trade.rMultiple == nil)
        #expect(m.r(trade) == T.d("3.512"))
        try m.setzeStandardRisiko(nil)
        #expect(m.r(trade) == nil)
    }

    /// Ohne EZB-Kurs fehlt der Betrag des Trades in Tages- und Monatsverlust. Die Ampel nennt das, sobald eine
    /// Betragsregel gesetzt ist; bei reinen Zählregeln fehlt nichts.
    @Test func ampelNenntTradesOhneWechselkurs() throws {
        let m = try kraken(kennung: "W", kurse: [:])
        let stand = try #require(m.letzterTagesstand)
        let bezug = m.ampelbezug(stand)
        #expect(bezug.ohneKurs == 1)
        func lampe(_ regeln: Handelsregeln) -> Ampellampe? {
            Ampellampe.erweiterteLampen(regeln: regeln, verstoesse: [], waehrung: "EUR", bezug: bezug)
                .first { $0.id == "ohneKurs" }
        }
        #expect(lampe(Handelsregeln(maxTagesverlust: 50))?.stufe == .gelb)
        #expect(lampe(Handelsregeln(maxTradesJeTag: 3)) == nil)
    }

    // MARK: Nachtrag zu Befund 20: Berichtsmenü westlich von UTC

    /// Verkauf nur mit Datum am Montag, 01.01.2024 (00:00 UTC). In New York ist dieser Zeitpunkt der Sonntagabend
    /// davor, noch im alten Jahr. Das Menü nennt trotzdem Jahr und Woche des Buchungstags; sonst böte es 2023 und
    /// die Woche ab 25.12.2023 an, und beide Berichte wären leer.
    @Test func berichtsmenueNenntJahrUndWocheDesBuchungstags() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: zone)
        let csv = T.scalable.replacingOccurrences(of: "2026-04-01", with: "2023-12-29")
            .replacingOccurrences(of: "2026-04-02", with: "2024-01-01")
            .replacingOccurrences(of: "15:00:00", with: "00:00:00")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-gegenpruefung-datum.csv",
                                kontonummer: "DE0012345678", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        let trade = try #require(m.alleTrades.first)
        #expect(trade.nurDatum)
        #expect(trade.closeTime == T.zeit(2024, 1, 1))
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        let montag = try #require(kalender.date(from: DateComponents(year: 2024, month: 1, day: 1)))
        #expect(m.berichtJahre == [2024])
        #expect(m.berichtWochen == [montag])
        // Menü und Bericht meinen denselben Zeitraum: Der Trade steht im Bericht dieser Woche und dieses Jahres.
        #expect(m.wochenbericht(montag).bericht.auswertung.trades.map(\.id) == [trade.id])
        #expect(m.jahresbericht(2024)?.bericht.auswertung.trades.map(\.id) == [trade.id])
    }
}
