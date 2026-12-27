import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 8 (G1, G10, G14, G17, G18), dazu Schluss, Eröffnung und Haltedauer
/// ohne Uhrzeit in Listen, Detailansicht und Bericht. Alle Werte erfunden. Geprüft werden Werte und Namen aus dem
/// Code, keine übersetzten Texte.
@Suite @MainActor struct RundeSechsAnzeigenAppTests {
    private typealias T = AppTestdaten

    private static let kurse = Referenzkurse(kurse: [T.tag(2026, 4, 3): ["USD": T.d("1.25")]])

    /// Ein Stück long von 100 am 15.10.2026, 20 Minuten gehalten.
    private func trade(_ id: String, netto: Decimal, symbol: String = "TESTWERT", minute: Int = 0,
                       lots: Decimal = 1) -> Trade {
        Trade(id: id, symbol: symbol, side: .buy, lots: lots, openTime: T.zeit(2026, 10, 15, 9, minute),
              closeTime: T.zeit(2026, 10, 15, 9, minute + 20), openPrice: 100, closePrice: 100 + netto, profit: netto)
    }

    // MARK: G1

    /// Ohne Verlierer gibt es keinen Ø Verlust, ohne Trades keine Erwartung. Die Kacheln zeigen dafür einen Strich,
    /// keinen Betrag von null.
    @Test func fehlenderDurchschnittIstEinStrich() {
        let nurGewinner = Kennzahlen(trades: [trade("TEST-A", netto: 10), trade("TEST-B", netto: 30, minute: 30)])
        #expect(nurGewinner.durchschnittVerlust == nil)
        #expect(Format.geldOderStrich(nurGewinner.durchschnittVerlust, "EUR") == "–")
        #expect(Format.geldOderStrich(nurGewinner.durchschnittGewinn, "EUR") == Format.geld(20, "EUR"))
        let leer = Kennzahlen(trades: [])
        #expect(leer.erwartungswert == nil)
        #expect(Format.geldOderStrich(leer.erwartungswert, "EUR") == "–")
        // Ein echter Wert von null bleibt ein Betrag.
        let null: Decimal? = 0
        #expect(Format.geldOderStrich(null, "EUR") == Format.geld(0, "EUR"))
    }

    // MARK: G10

    /// „Day“ und „day “ sind im Altbestand zwei Karten mit einem Schlüssel: Es gilt die erste, die zweite ist
    /// verdrängt. Die geltenden Karten des Kerns sind genau die nicht verdrängten.
    @Test func zweiteAltkarteGleicherSchreibweiseIstVerdraengt() {
        let erste = Setup(id: 1, name: "Day")
        let zweite = Setup(id: 2, name: "day ")
        let andere = Setup(id: 3, name: "Swing")
        let playbook = [erste, zweite, andere]
        #expect(PlaybookEinstellungen.verdraengtVon(zweite, in: playbook)?.id == 1)
        #expect(PlaybookEinstellungen.verdraengtVon(erste, in: playbook) == nil)
        #expect(PlaybookEinstellungen.verdraengtVon(andere, in: playbook) == nil)
        // Eine Karte, die das Playbook nicht führt, verdrängt niemand.
        #expect(PlaybookEinstellungen.verdraengtVon(Setup(id: 9, name: "Neu"), in: playbook) == nil)
        let geltend = Setup.geltend(playbook).map(\.id)
        let nichtVerdraengt = playbook.filter { PlaybookEinstellungen.verdraengtVon($0, in: playbook) == nil }.map(\.id)
        #expect(geltend == nichtVerdraengt)
        #expect(geltend == [1, 3])
    }

    // MARK: G14

    /// Ließ sich kein Trade prüfen, gibt es kein Urteil: weder „Läuft“ (mit Gewinnziel) noch „Ohne Verstoß“ (ohne).
    @Test func challengeOhneGepruefteTradesIstNichtGeprueft() {
        let mitZiel = PropFirmRegeln(name: "Test-Challenge", startkapital: 10_000, gewinnziel: 1_000)
        let leer = PropFirmPruefung.pruefe([], regeln: mitZiel, zeitzone: T.utc)
        #expect(leer.verstoesse.isEmpty)
        #expect(ChallengeKarte.stand(leer, ungeprueft: false) == .laeuft)
        #expect(ChallengeKarte.stand(leer, ungeprueft: true) == .nichtGeprueft)
        let ohneZiel = PropFirmRegeln(name: "Test-Challenge", startkapital: 10_000)
        let leerOhneZiel = PropFirmPruefung.pruefe([], regeln: ohneZiel, zeitzone: T.utc)
        #expect(ChallengeKarte.stand(leerOhneZiel, ungeprueft: false) == .ohneVerstoss)
        #expect(ChallengeKarte.stand(leerOhneZiel, ungeprueft: true) == .nichtGeprueft)
    }

    /// Ein Verstoß bleibt ein Verstoß; das Gewinnziel über 5 mit einem Gewinn von 10 ist bestanden.
    @Test func challengeMitGeprueftenTradesBehaeltIhrUrteil() {
        let grenze = PropFirmRegeln(name: "Test-Challenge", startkapital: 10_000, maxLotsJeTrade: 1)
        let zuGross = PropFirmPruefung.pruefe([trade("TEST-A", netto: 10, lots: 2)], regeln: grenze, zeitzone: T.utc)
        #expect(!zuGross.verstoesse.isEmpty)
        #expect(ChallengeKarte.stand(zuGross, ungeprueft: false) == .verstoss)
        let ziel = PropFirmRegeln(name: "Test-Challenge", startkapital: 10_000, gewinnziel: 5)
        let erreicht = PropFirmPruefung.pruefe([trade("TEST-A", netto: 10)], regeln: ziel, zeitzone: T.utc)
        #expect(erreicht.bestanden == true)
        #expect(ChallengeKarte.stand(erreicht, ungeprueft: false) == .bestanden)
    }

    /// Euro-Konto mit Prop-Firm-Regeln und einem einzigen Trade in US-Dollar. Ohne EZB-Kurs am Schlusstag sieht die
    /// Prüfung keinen Trade: ungeprüft, ein Trade ohne Kurs. Mit Kurs ist er geprüft.
    @Test func modellMeldetDieChallengeOhneKursAlsUngeprueft() throws {
        let firma = Handelsregeln(propFirm: PropFirmRegeln(name: "Test-Challenge", startkapital: 10_000))
        let ohne = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        _ = try ohne.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-kraken.csv",
                                   kontonummer: "KR-00001111", kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        // Ohne Prop-Firm-Regeln gibt es nichts zu melden.
        #expect(ohne.propFirmOhneKurs == 0)
        #expect(!ohne.propFirmUngeprueft)
        try ohne.speichereRegeln(firma)
        #expect(ohne.angleich.trades.isEmpty)
        #expect(ohne.propFirmOhneKurs == 1)
        #expect(ohne.propFirmUngeprueft)
        let ergebnis = try #require(ohne.propFirmErgebnis)
        #expect(ChallengeKarte.stand(ergebnis, ungeprueft: ohne.propFirmUngeprueft) == .nichtGeprueft)

        let mit = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        mit.ezb.kurse = Self.kurse
        _ = try mit.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-kraken.csv",
                                  kontonummer: "KR-00001111", kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        try mit.speichereRegeln(firma)
        #expect(mit.angleich.trades.count == 1)
        #expect(mit.propFirmOhneKurs == 0)
        #expect(!mit.propFirmUngeprueft)
        let geprueft = try #require(mit.propFirmErgebnis)
        #expect(ChallengeKarte.stand(geprueft, ungeprueft: mit.propFirmUngeprueft) == .ohneVerstoss)
    }

    /// Gemischter Fall: der Trade in US-Dollar ohne Kurs neben einem Hand-Trade in Euro. Die Challenge prüft den
    /// Euro-Trade und behält ihr Urteil; gemeldet wird der eine Trade ohne Kurs, nicht „ungeprüft“.
    @Test func challengeMitTeilsFehlendenKursenBehaeltIhrUrteil() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        _ = try m.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-kraken.csv",
                                kontonummer: "KR-00001111", kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        let konto = try #require(m.konto?.id)
        let einstieg = T.zeit(2026, 4, 2, 9)
        let hand = ManuellerTrade(symbol: "Testindex", einstieg: einstieg, ausstieg: einstieg.addingTimeInterval(3600),
                                  markterwartung: .buy, groesse: 1, einstiegskurs: 100, ausstiegskurs: 110,
                                  stopKurs: nil, produktart: .unbekannt)
        let angaben = TradeAngaben(setup: nil, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        let ticket = try m.speichereManuellenTrade(hand, angaben: angaben, kontowahl: .bestehend(konto),
                                                   neuerKontoname: "Testkonto", waehrung: "EUR")
        try m.speichereRegeln(Handelsregeln(propFirm: PropFirmRegeln(name: "Test-Challenge", startkapital: 10_000)))
        #expect(m.angleich.trades.map(\.id) == [ticket])
        #expect(m.propFirmOhneKurs == 1)
        #expect(!m.propFirmUngeprueft)
        let ergebnis = try #require(m.propFirmErgebnis)
        #expect(ChallengeKarte.stand(ergebnis, ungeprueft: m.propFirmUngeprueft) == .ohneVerstoss)
    }

    // MARK: G17

    /// Ein Wert, der wörtlich wie die Gruppe ohne Setup heißt, steht unter „Stärken und Schwächen“ neben ihr und
    /// trägt einen anderen Titel. Zwei Trades dieses Werts mit Setup gewinnen, zwei eines anderen ohne Setup verlieren.
    @Test func wertNamensOhneSetupHeisstAndersAlsDieGruppeOhneSetup() throws {
        let ohneName = Gruppenname.setup(Gruppenname.ohneSetup)
        let trades = [trade("TEST-A", netto: 10, symbol: ohneName), trade("TEST-B", netto: 10, symbol: ohneName, minute: 30),
                      trade("TEST-C", netto: -10, symbol: "X03"), trade("TEST-D", netto: -10, symbol: "X03", minute: 30)]
        let ergebnis = Tiefenanalyse.staerkenUndSchwaechen(trades, zeitzone: T.utc,
                                                           setups: ["TEST-A": "Day", "TEST-B": "Day"], mindestanzahl: 2)
        let wert = try #require(ergebnis.staerkste.first { $0.dimension == .symbol })
        let gruppe = try #require(ergebnis.schwaechste.first { $0.dimension == .setup })
        let anderer = try #require(ergebnis.schwaechste.first { $0.dimension == .symbol })
        #expect(wert.schluessel == ohneName)
        #expect(gruppe.schluessel == Gruppenname.ohneSetup)
        #expect(Auswertungsquelle.gruppenName(gruppe) == ohneName)
        #expect(Auswertungsquelle.gruppenName(wert) != ohneName)
        #expect(Auswertungsquelle.gruppenName(wert).contains(ohneName))
        // Ein gewöhnlicher Wert behält seinen Namen.
        #expect(Auswertungsquelle.gruppenName(anderer) == "X03")
    }

    // MARK: G18

    /// A trägt den Tag „Plan“, B keinen: B steht als Gruppe mit Anzahl und Netto hinter den Tags.
    @Test func merkmalkarteFuehrtTradesOhneEintragAlsGruppe() throws {
        let trades = [trade("TEST-A", netto: 10), trade("TEST-B", netto: -30, minute: 30)]
        let auswertung = Merkmalauswertung(trades: trades, merkmale: ["TEST-A": ["Plan"]])
        let gruppen = Auswertungsquelle.merkmalgruppen(auswertung, art: .tags)
        #expect(gruppen.map(\.merkmal) == ["Plan", Auswertungsquelle.ohneMerkmalName(.tags)])
        let ohne = try #require(gruppen.last)
        #expect(ohne.anzahl == 1)
        #expect(ohne.netto == -30)
        #expect(ohne.tradeIDs == ["TEST-B"])
        // Jede Art hat ihren eigenen Namen; bei Setup den der Aufteilung nach Setup.
        let namen = Merkmalart.allCases.map { Auswertungsquelle.ohneMerkmalName($0) }
        #expect(Set(namen).count == Merkmalart.allCases.count)
        #expect(Auswertungsquelle.ohneMerkmalName(.setup) == Gruppenname.setup(Gruppenname.ohneSetup))
    }

    /// Ein Merkmal, das wie die Gruppe ohne Eintrag heißt, steht in Anführungszeichen: zwei Zeilen, zwei Namen. Das
    /// gilt je Art, auch für ein Setup namens „ohne Setup“.
    @Test func merkmalNamensOhneTagStehtInAnfuehrungszeichen() {
        let trades = [trade("TEST-A", netto: 10), trade("TEST-B", netto: -30, minute: 30)]
        for art in Merkmalart.allCases {
            let ohne = Auswertungsquelle.ohneMerkmalName(art)
            let auswertung = Merkmalauswertung(trades: trades, merkmale: ["TEST-A": [ohne]])
            let namen = Auswertungsquelle.merkmalgruppen(auswertung, art: art).map(\.merkmal)
            #expect(namen == ["„\(ohne)“", ohne], "\(art.rawValue)")
        }
    }

    /// Dreizehn Merkmale und ein Trade ohne Eintrag: Die Karte zeigt die ersten zwölf, die Gruppe ohne Eintrag steht
    /// trotzdem dahinter.
    @Test func gruppeOhneEintragStehtAuchHinterZwoelfMerkmalen() throws {
        var trades: [Trade] = []
        var merkmale: [Trade.ID: [String]] = [:]
        for nr in 1...13 {
            let id = "TEST-\(nr)"
            trades.append(trade(id, netto: Decimal(nr), minute: nr * 2))
            merkmale[id] = ["Tag \(nr)"]
        }
        trades.append(trade("TEST-OHNE", netto: -5, minute: 30))
        let auswertung = Merkmalauswertung(trades: trades, merkmale: merkmale)
        #expect(auswertung.merkmale.count == 13)
        let gruppen = Auswertungsquelle.merkmalgruppen(auswertung, art: .tags)
        #expect(gruppen.count == 13)
        let ohne = try #require(gruppen.last)
        #expect(ohne.merkmal == Auswertungsquelle.ohneMerkmalName(.tags))
        #expect(ohne.tradeIDs == ["TEST-OHNE"])
    }

    /// Ohne ein einziges Merkmal bleibt die Liste leer (die Karte erklärt dann, wo es eingetragen wird); trägt jeder
    /// Trade eines, gibt es die Gruppe ohne Eintrag nicht.
    @Test func ohneMerkmaleLeerUndOhneLueckeKeineGruppe() {
        let trades = [trade("TEST-A", netto: 10)]
        let keine = Merkmalauswertung(trades: trades, merkmale: [:])
        #expect(Auswertungsquelle.merkmalgruppen(keine, art: .zustand).isEmpty)
        let alle = Merkmalauswertung(trades: trades, merkmale: ["TEST-A": ["Plan"]])
        #expect(Auswertungsquelle.merkmalgruppen(alle, art: .zustand).map(\.merkmal) == ["Plan"])
    }

    // MARK: Schluss ohne Uhrzeit

    /// Schluss nur mit Datum am 15.10.2026, gespeichert als 00:00 UTC. In Phoenix (UTC−7) ist dieser Zeitpunkt der
    /// 14.10., 17:00 Uhr; gezeigt wird der Buchungstag 15.10. ohne Uhrzeit. Verglichen wird mit demselben Format, weil
    /// Sprache und Region des Rechners die Schreibweise bestimmen.
    @Test func schlussNurMitDatumZeigtDenBuchungstagOhneUhrzeit() {
        let phoenix = TimeZone(identifier: "America/Phoenix")!
        let tag = Date.FormatStyle(timeZone: phoenix).day(.twoDigits).month(.twoDigits)
        // Mittag UTC ist in Phoenix 05:00 Uhr am selben Tag.
        let buchungstag = T.zeit(2026, 10, 15, 12).formatted(tag)
        let vortag = T.zeit(2026, 10, 14, 12).formatted(tag)
        #expect(buchungstag != vortag)

        let nurDatum = Trade(id: "TEST-N", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14),
                             closeTime: T.zeit(2026, 10, 15), openPrice: 100, closePrice: 110, profit: 10, nurDatum: true)
        #expect(Format.schluss(nurDatum, zeitzone: phoenix) == buchungstag)

        // Von Hand ohne Ausstiegszeit: Der Schluss steht auf der Einstiegszeit (20:30 UTC, in Phoenix 13:30 Uhr am
        // 15.10.); gezeigt wird nur ihr Tag.
        let hand = Trade(id: "TEST-H", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, 20, 30),
                         closeTime: T.zeit(2026, 10, 15, 20, 30), openPrice: 100, closePrice: 110, profit: 10,
                         nurDatum: true)
        #expect(Format.schluss(hand, zeitzone: phoenix) == buchungstag)

        // Mit Uhrzeit bleibt es bei Tag und Uhrzeit: 01:30 UTC am 15.10. ist in Phoenix der 14.10., 18:30 Uhr.
        let mitUhrzeit = Trade(id: "TEST-U", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14, 20),
                               closeTime: T.zeit(2026, 10, 15, 1, 30), openPrice: 100, closePrice: 110, profit: 10)
        let erwartet = T.zeit(2026, 10, 15, 1, 30).formatted(tag.hour().minute())
        #expect(Format.schluss(mitUhrzeit, zeitzone: phoenix) == erwartet)
        #expect(erwartet != buchungstag)
        // In der Zeitzone des Rechners ist das die bisherige Anzeige der Listen.
        #expect(Format.schluss(mitUhrzeit) == Format.zeit(mitUhrzeit.closeTime))

        // Kauf nur mit Datum, Verkauf mit Uhrzeit: Der Trade trägt `nurDatum`, sein Schluss nicht. Es bleibt bei Tag
        // und Uhrzeit; maßgeblich ist `schlussOhneUhrzeit`, nicht das Merkmal des Trades.
        var gemischt = Trade(id: "TEST-G", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14),
                             closeTime: T.zeit(2026, 10, 15, 1, 30), openPrice: 100, closePrice: 110, profit: 10,
                             nurDatum: true)
        gemischt.schlussNurDatum = false
        #expect(Format.schluss(gemischt, zeitzone: phoenix) == erwartet)
    }

    /// Dieselben Fälle mit Jahr, für die Kopfzeile eines Trades und die Trade-Zeilen im Bericht: Die Buchung nur mit
    /// Datum am 15.10.2026 steht in Phoenix am 15.10., der Schluss um 01:30 UTC am 14.10.
    @Test func schlussdatumNurMitDatumIstDerBuchungstag() {
        let phoenix = TimeZone(identifier: "America/Phoenix")!
        let stil = Date.FormatStyle(timeZone: phoenix).day(.twoDigits).month(.twoDigits).year()
        let buchungstag = T.zeit(2026, 10, 15, 12).formatted(stil)
        let vortag = T.zeit(2026, 10, 14, 12).formatted(stil)
        #expect(buchungstag != vortag)
        let nurDatum = Trade(id: "TEST-N", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14),
                             closeTime: T.zeit(2026, 10, 15), openPrice: 100, closePrice: 110, profit: 10, nurDatum: true)
        #expect(Format.schlussdatum(nurDatum, zeitzone: phoenix) == buchungstag)
        let mitUhrzeit = Trade(id: "TEST-U", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14, 20),
                               closeTime: T.zeit(2026, 10, 15, 1, 30), openPrice: 100, closePrice: 110, profit: 10)
        #expect(Format.schlussdatum(mitUhrzeit, zeitzone: phoenix) == vortag)
        #expect(Format.schlussdatum(mitUhrzeit) == Format.datum(mitUhrzeit.closeTime))
    }

    // MARK: Eröffnung und Haltedauer ohne Uhrzeit

    /// Kauf nur mit Datum am 14.10.2026 (00:00 UTC): Die Liste zeigt den Tag ohne Uhrzeit, in Phoenix nicht den
    /// 13.10., 17:00 Uhr. Von Hand ohne Ausstiegszeit kennt der Trade seine Einstiegszeit und zeigt sie.
    @Test func eroeffnungNurMitDatumZeigtDenTagOhneUhrzeit() {
        let phoenix = TimeZone(identifier: "America/Phoenix")!
        let tag = Date.FormatStyle(timeZone: phoenix).day(.twoDigits).month(.twoDigits)
        let kauftag = T.zeit(2026, 10, 14, 12).formatted(tag)
        let nurDatum = Trade(id: "TEST-N", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14),
                             closeTime: T.zeit(2026, 10, 15), openPrice: 100, closePrice: 110, profit: 10, nurDatum: true)
        #expect(Format.eroeffnung(nurDatum, zeitzone: phoenix) == kauftag)
        let hand = Trade(id: "TEST-H", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, 20, 30),
                         closeTime: T.zeit(2026, 10, 15, 20, 30), openPrice: 100, closePrice: 110, profit: 10,
                         nurDatum: true)
        let mitUhrzeit = T.zeit(2026, 10, 15, 20, 30).formatted(tag.hour().minute())
        #expect(Format.eroeffnung(hand, zeitzone: phoenix) == mitUhrzeit)
        #expect(mitUhrzeit != T.zeit(2026, 10, 15, 20, 30).formatted(tag))
        // In der Zeitzone des Rechners ist das die bisherige Anzeige der Spalte „Eröffnet“.
        #expect(Format.eroeffnung(hand) == Format.zeit(hand.openTime))
    }

    /// Detailansicht: Eine Seite nur mit Datum zeigt den Kurs allein, sonst Uhrzeit und Kurs.
    @Test func seiteOhneUhrzeitZeigtNurDenKurs() {
        let zeit = T.zeit(2026, 10, 15, 20, 30)
        #expect(Format.uhrzeitUndKurs(zeit, 110, ohneUhrzeit: true) == Format.kurs(110))
        let mit = Format.uhrzeitUndKurs(zeit, 110, ohneUhrzeit: false)
        #expect(mit.hasPrefix(Format.uhrzeit(zeit)))
        #expect(mit.hasSuffix(Format.kurs(110)))
        #expect(mit != Format.kurs(110))
    }

    /// Von Hand ohne Ausstiegszeit steht der Schluss auf der Einstiegszeit: Die Haltedauer fehlt, gezeigt wird ein
    /// Strich und keine Dauer von null. Mit beiden Uhrzeiten und über mehrere Tage bleibt die Dauer.
    @Test func haltedauerOhneAusstiegszeitIstEinStrich() {
        let hand = Trade(id: "TEST-H", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, 20, 30),
                         closeTime: T.zeit(2026, 10, 15, 20, 30), openPrice: 100, closePrice: 110, profit: 10,
                         nurDatum: true)
        #expect(hand.holdingTime == 0)
        #expect(Format.haltedauer(hand) == "–")
        #expect(Format.dauer(hand.holdingTime) != "–")
        let mitZeiten = trade("TEST-A", netto: 10)
        #expect(Format.haltedauer(mitZeiten) == Format.dauer(1_200))
        #expect(Format.haltedauer(mitZeiten) != "–")
        let tage = Trade(id: "TEST-N", symbol: "TESTWERT", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 14),
                         closeTime: T.zeit(2026, 10, 15), openPrice: 100, closePrice: 110, profit: 10, nurDatum: true)
        #expect(Format.haltedauer(tage) == Format.dauer(86_400))
    }
}
