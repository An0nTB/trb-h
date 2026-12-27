import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „App neben dem Kern“: Die Lampen „Offene
/// Positionen“ und „Offenes Risiko“ zeigen den Stand von jetzt (F2, Doc 02 Nr. 104), die Vorschau beim Eintragen
/// löst das Konto auf wie der Speicher (F11), und die Trade-Nummer am Tag kommt aus dem Kern (FÜ1). Dazu aus der
/// Durchsicht zu F8: die Zahl der Lampe „Offenes Risiko“ westlich von UTC.
/// Journal im Speicher, alle Zeilen erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeFuenfAppNebenKernTests {
    private typealias T = AppTestdaten

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    private func modell(_ zeilen: [String], zone: TimeZone = T.utc) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: zone)
        let csv = ([Self.kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde5-app.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        return m
    }

    /// Eine Lampe, wie die Karte sie baut: mit Handelstag die des Tags, sonst die der offenen Positionen.
    private func lampe(_ m: AppModell, _ id: String) -> Ampellampe? {
        if let stand = m.letzterTagesstand {
            let amTag = m.verstoesse.filter { $0.tag == stand.tag }
            return Ampellampe.lampen(regeln: m.regeln, stand: stand, verstoesse: amTag, trades: [], waehrung: "EUR",
                                     bezug: m.ampelbezug(stand)).first { $0.id == id }
        }
        return Ampellampe.positionslampen(regeln: m.regeln, waehrung: "EUR", bezug: m.offenerAmpelbezug)
            .first { $0.id == id }
    }

    // MARK: F2 Die Lampen der offenen Positionen zeigen den Stand von jetzt

    private static let kaufA =
        "2026-10-15;09:00:00;Executed;APPT7101;Testwert 1;Security;Buy;DE000TEST071;1;50,00;-50,00;0,00;0,00;EUR"
    private static let kaufB =
        "2026-10-15;10:00:00;Executed;APPT7102;Testwert 2;Security;Buy;DE000TEST072;1;50,00;-50,00;0,00;0,00;EUR"
    private static let verkaufA =
        "2026-10-15;12:00:00;Executed;APPT7103;Testwert 1;Security;Sell;DE000TEST071;1;51,00;51,00;0,00;0,00;EUR"
    private static let verkaufB =
        "2026-10-15;12:30:00;Executed;APPT7104;Testwert 2;Security;Sell;DE000TEST072;1;51,00;51,00;0,00;0,00;EUR"

    /// Höchstens eine offene Position. Um 09:00 und 10:00 je ein Kauf: Der zweite reißt die Grenze. Um 12:00 und
    /// 12:30 ist beides verkauft. Die Lampe zeigt den Stand von jetzt: nichts offen, grün. Der Verstoß steht weiter
    /// in der Liste des Tages und im Tagesstand. Vorher war die Lampe rot mit „Verstoß“ neben „0 offen von 1“.
    @Test func lampeOffenePositionenIstGruenWennNichtsMehrOffenIst() throws {
        let m = try modell([Self.kaufA, Self.kaufB, Self.verkaufA, Self.verkaufB])
        try m.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        #expect(m.verstoesse.map(\.art) == [.offenePositionen])
        let stand = try #require(m.letzterTagesstand)
        #expect(stand.tag == T.zeit(2026, 10, 15))
        #expect(stand.verstoesse == 1)
        #expect(m.verstoesse.filter { $0.tag == stand.tag }.count == 1)

        #expect(m.ampelbezug(stand).offene.isEmpty)
        #expect(m.ampelbezug(stand).offeneVerstoesse.isEmpty)
        let jetzt = try #require(lampe(m, "offenePositionen"))
        #expect(jetzt.stufe == .gruen)
        #expect(m.fehler == nil)
    }

    /// Dieselben Käufe, verkauft ist nur einer. Ist der zweite Kauf noch offen, meldet die Prüfung den Verstoß an
    /// einer offenen Position: rot. Ist nur der erste noch offen, ist die Grenze erreicht und nicht gerissen: gelb,
    /// mit anderem Status. Der Wert ist in beiden Fällen derselbe („1 offen von 1“).
    @Test func lampeOffenePositionenIstRotNurSolangeDerVerstossOffenIst() throws {
        let zweiterOffen = try modell([Self.kaufA, Self.kaufB, Self.verkaufA])
        try zweiterOffen.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        #expect(zweiterOffen.verstoesse.map(\.art) == [.offenePositionen])
        let rot = try #require(lampe(zweiterOffen, "offenePositionen"))
        #expect(rot.stufe == .rot)

        let ersterOffen = try modell([Self.kaufA, Self.kaufB, Self.verkaufB])
        try ersterOffen.speichereRegeln(Handelsregeln(maxOffenePositionen: 1))
        #expect(ersterOffen.verstoesse.map(\.art) == [.offenePositionen])
        let gelb = try #require(lampe(ersterOffen, "offenePositionen"))
        #expect(gelb.stufe == .gelb)
        #expect(gelb.status != rot.status)
        #expect(gelb.wert == rot.wert)
    }

    /// Die Verstöße des Handelstags färben die beiden Lampen nicht: Sie fragen nur die Verstöße der jetzt offenen
    /// Positionen. Mit denselben Verstößen an einer offenen Position sind beide rot (Kontrolle).
    @Test func offeneLampenFragenNurDieVerstoesseOffenerPositionen() throws {
        let amTag = [Regelverstoss(art: .offenePositionen, trade: "tTEST", tag: T.zeit(2026, 10, 15)),
                     Regelverstoss(art: .offenesRisiko, trade: "tTEST", tag: T.zeit(2026, 10, 15))]
        var regeln = Handelsregeln(maxOffenePositionen: 1)
        regeln.maxOffenesRisiko = 100
        func lampen(_ bezug: Ampelbezug) -> [Ampellampe] {
            Ampellampe.erweiterteLampen(regeln: regeln, verstoesse: amTag, waehrung: "EUR", bezug: bezug)
        }
        let nichtsOffen = lampen(Ampelbezug())
        let positionen = try #require(nichtsOffen.first { $0.id == "offenePositionen" })
        let risiko = try #require(nichtsOffen.first { $0.id == "offenesRisiko" })
        #expect(positionen.stufe == .gruen)
        #expect(risiko.stufe == .gruen)

        var bezug = Ampelbezug()
        bezug.offene = [OffenerTrade(id: "tTEST", openTime: T.zeit(2026, 10, 15, 10))]
        bezug.offenesRisiko = 150
        bezug.offeneVerstoesse = amTag
        let offen = lampen(bezug)
        #expect(offen.first { $0.id == "offenePositionen" }?.stufe == .rot)
        #expect(offen.first { $0.id == "offenesRisiko" }?.stufe == .rot)
        #expect(offen.first { $0.id == "offenePositionen" }?.status != positionen.status)
    }

    /// Die Lampe „Offenes Risiko“ rechnet nichts selbst: Summe und „ohne Stop und Risiko“ kommen aus dem Bezug, den
    /// der Kern füllt. Ein Eintrag in `offene` ohne Risiko ändert den Wert nicht. Vorher zählte die Lampe ohne
    /// die Angaben des Kerns die Einträge selbst zusammen: 80 aus dem Eintrag mit Risiko und einen „ohne Risiko“.
    @Test func lampeOffenesRisikoRechnetNichtSelbst() throws {
        let regeln = Handelsregeln(maxOffenesRisiko: 100)
        func lampe(_ bezug: Ampelbezug) -> Ampellampe? {
            Ampellampe.erweiterteLampen(regeln: regeln, verstoesse: [], waehrung: "EUR", bezug: bezug)
                .first { $0.id == "offenesRisiko" }
        }
        var mitEintraegen = Ampelbezug()
        mitEintraegen.offene = [OffenerTrade(id: "oTEST1", openTime: T.zeit(2026, 10, 15, 9), risiko: 80),
                                OffenerTrade(id: "oTEST2", openTime: T.zeit(2026, 10, 15, 9))]
        let leer = try #require(lampe(Ampelbezug()))
        #expect(lampe(mitEintraegen)?.wert == leer.wert)
        #expect(lampe(mitEintraegen)?.stufe == .gruen)
        // Was der Kern nennt, steht da: 80 sind nah an der Grenze von 100, und „ohne Risiko“ ändert den Wert.
        mitEintraegen.offenesRisiko = 80
        let mitSumme = try #require(lampe(mitEintraegen))
        #expect(mitSumme.wert != leer.wert)
        #expect(mitSumme.stufe == .gelb)
        mitEintraegen.offeneOhneRisiko = 1
        #expect(lampe(mitEintraegen)?.wert != mitSumme.wert)
    }

    // MARK: F8 in der App: die Zahl der Lampe westlich von UTC

    /// Standard-Risiko 100. Kauf am 14.10. um 12:00 UTC, Kauf nur mit Datum am 15.10., Verkauf am 15.10. um 06:00 UTC.
    /// In UTC−7 steht der Kauf nur mit Datum ab 07:00 UTC, nach dem Verkauf: Der größte Bestand der Position ist
    /// dann 1 statt 2, das offene Stück trägt den ganzen Plan, die Lampe nennt 100. In UTC steht er vor dem
    /// Verkauf: Bestand 1, 2, 1, das offene Stück trägt den halben Plan, die Lampe nennt 50. Die Rechnung kam mit
    /// #350 in den Kern; der Test hält fest, dass die App die Zeitzone des Nutzers an den Kern reicht.
    @Test func lampeOffenesRisikoRechnetImKalenderDesNutzers() throws {
        let zeilen = [
            "2026-10-14;12:00:00;Executed;APPT7201;Testwert 1;Security;Buy;DE000TEST071;1;100,00;-100,00;0,00;0,00;EUR",
            "2026-10-15;00:00:00;Executed;APPT7202;Testwert 1;Security;Buy;DE000TEST071;1;100,00;-100,00;0,00;0,00;EUR",
            "2026-10-15;06:00:00;Executed;APPT7203;Testwert 1;Security;Sell;DE000TEST071;1;100,00;100,00;0,00;0,00;EUR"
        ]
        let phoenix = try #require(TimeZone(identifier: "America/Phoenix"))
        let west = try modell(zeilen, zone: phoenix)
        try west.setzeStandardRisiko(100)
        #expect(west.offenerAmpelbezug.offenesRisiko == 100)
        let standWest = try #require(west.letzterTagesstand)
        #expect(west.ampelbezug(standWest).offenesRisiko == 100)

        let mitte = try modell(zeilen)
        try mitte.setzeStandardRisiko(100)
        #expect(mitte.offenerAmpelbezug.offenesRisiko == 50)
        let standMitte = try #require(mitte.letzterTagesstand)
        #expect(mitte.ampelbezug(standMitte).offenesRisiko == 50)
        #expect(west.fehler == nil && mitte.fehler == nil)
    }

    // MARK: F11 Vorschau beim Eintragen löst das Konto auf wie der Speicher

    /// Hand-Trade ohne Stop: 10 Stück long von 100, nach einer Stunde zu 110 geschlossen (+100).
    @discardableResult
    private func handtrade(_ m: AppModell, einstieg: Date, kontowahl: TradeEntwurf.Kontowahl,
                           kontoname: String) throws -> String {
        let trade = ManuellerTrade(symbol: "Testindex", einstieg: einstieg, ausstieg: einstieg.addingTimeInterval(3600),
                                   markterwartung: .buy, groesse: 10, einstiegskurs: 100, ausstiegskurs: 110,
                                   stopKurs: nil, produktart: .unbekannt)
        let angaben = TradeAngaben(setup: nil, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        return try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: kontowahl, neuerKontoname: kontoname,
                                             waehrung: "EUR")
    }

    /// Konto „Testkonto“ für Handeinträge mit Standard-Risiko 50. Die Wahl „Neues Konto“ mit diesem Namen legt
    /// kein zweites Konto an: Der Trade landet im vorhandenen und rechnet mit 50, also 100 / 50 = 2 R. Die
    /// Vorschau nennt dasselbe Risiko. Vorher galt „Neues Konto“ in der Vorschau als Konto ohne Vorgabe.
    @Test func vorschauNimmtDasKontoDasDerNameTrifft() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        try handtrade(m, einstieg: T.zeit(2026, 3, 2, 9), kontowahl: .neu, kontoname: "Testkonto")
        try m.setzeStandardRisiko(50)
        let konto = try #require(m.konto?.id)

        let vorschau = m.standardRisiko(setup: "", kontowahl: .neu, neuerKontoname: " Testkonto ", neueWaehrung: "EUR")
        #expect(vorschau?.betrag == 50)
        #expect(vorschau?.herkunft == .konto)
        #expect(m.zielkonto(.neu, neuerKontoname: "Testkonto", neueWaehrung: "EUR")?.id == konto)
        #expect(m.standardRisiko(setup: "", kontowahl: .bestehend(konto))?.betrag == 50)

        let ticket = try handtrade(m, einstieg: T.zeit(2026, 3, 3, 9), kontowahl: .neu, kontoname: "Testkonto")
        #expect(m.konten.count == 1)
        let trade = try #require(m.trades.first { $0.id == ticket })
        #expect(m.wirksamesRisiko(trade)?.betrag == 50)
        #expect(m.r(trade) == 2)

        // Kontrolle: Ein Name ohne Konto, eine andere Schreibweise und ein leerer Name haben keine Vorgabe.
        #expect(m.standardRisiko(setup: "", kontowahl: .neu, neuerKontoname: "Anderes-TEST", neueWaehrung: "EUR") == nil)
        #expect(m.zielkonto(.neu, neuerKontoname: "testkonto", neueWaehrung: "EUR") == nil)
        #expect(m.standardRisiko(setup: "", kontowahl: .neu) == nil)
        // Derselbe Name mit anderer Währung: Das Speichern bricht ab, der Trade landet in keinem Konto. Die Vorschau
        // nennt dann nicht 50 aus dem Euro-Konto als Betrag in US-Dollar.
        #expect(m.standardRisiko(setup: "", kontowahl: .neu, neuerKontoname: "Testkonto", neueWaehrung: "USD") == nil)
        #expect(m.zielkonto(.neu, neuerKontoname: "Testkonto", neueWaehrung: "USD") == nil)
        #expect(m.fehler == nil)
    }

    // MARK: FÜ1 Trade-Nummer am Tag aus dem Kern

    /// Zwei Stück um 09:00 gekauft, um 10:00 und 11:00 je eines verkauft (+10 und −5), dazu um 12:00 ein zweiter
    /// Wert (+1). Die Karte führt die beiden Teilverkäufe unter Nummer 1, den zweiten Wert unter Nummer 2, wie die
    /// Aufteilung des Kerns, die auch die Erweiterung nimmt. Vorher standen sie unter 1, 2 und 3.
    @Test func tradeNummerAmTagZaehltEroeffnungenWieDerKern() throws {
        let m = try modell([
            "2026-10-15;09:00:00;Executed;APPT7301;Testwert 1;Security;Buy;DE000TEST071;2;100,00;-200,00;0,00;0,00;EUR",
            "2026-10-15;10:00:00;Executed;APPT7302;Testwert 1;Security;Sell;DE000TEST071;1;110,00;110,00;0,00;0,00;EUR",
            "2026-10-15;11:00:00;Executed;APPT7303;Testwert 1;Security;Sell;DE000TEST071;1;95,00;95,00;0,00;0,00;EUR",
            "2026-10-15;12:00:00;Executed;APPT7304;Testwert 2;Security;Buy;DE000TEST072;1;50,00;-50,00;0,00;0,00;EUR",
            "2026-10-15;13:00:00;Executed;APPT7305;Testwert 2;Security;Sell;DE000TEST072;1;51,00;51,00;0,00;0,00;EUR"
        ])
        #expect(m.angeglicheneTrades.count == 3)
        let zeilen = Gruppenzeile.tradeNummern(m.angeglicheneTrades, zeitzone: m.zeitzone)
        #expect(zeilen.map(\.id) == ["1", "2"])
        #expect(zeilen.map(\.kennzahlen.anzahl) == [2, 1])
        #expect(zeilen.map(\.kennzahlen.netto) == [5, 1])
        let kern = Kennzahlen.aufschluesseln(m.angeglicheneTrades, nach: .tradeNummerAmTag, zeitzone: m.zeitzone)
        #expect(zeilen.map(\.id) == kern.map(\.schluessel))
        #expect(zeilen.map(\.kennzahlen) == kern.map(\.kennzahlen))
    }

    /// Zehn Trades an einem Tag, je eine Eröffnung zur vollen Stunde: sieben einzelne Zeilen und eine Sammelzeile
    /// mit dem achten bis zehnten. Die Sammelzeile heißt anders als eine einzelne Nummer.
    @Test func tradeNummerAmTagFasstAbDemAchtenZusammen() {
        let trades = (0..<10).map { nr in
            Trade(id: "TEST-N\(nr)", symbol: "X\(nr)", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 15, 8 + nr),
                  closeTime: T.zeit(2026, 10, 15, 8 + nr, 30), openPrice: 100, closePrice: 101, profit: 1)
        }
        let zeilen = Gruppenzeile.tradeNummern(trades, zeitzone: T.utc)
        #expect(zeilen.map(\.id) == ["1", "2", "3", "4", "5", "6", "7", "8"])
        #expect(zeilen.map(\.kennzahlen.anzahl) == [1, 1, 1, 1, 1, 1, 1, 3])
        #expect(zeilen.last?.name != Gruppenname.reihenfolge("8"))
        #expect(zeilen.first?.name == Gruppenname.reihenfolge("1"))
    }
}
