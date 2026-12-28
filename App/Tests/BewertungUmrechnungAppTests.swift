import Foundation
import Testing
import TradingCore
import TradingQuotes
import TradingStore
@testable import Trading_Buddy

/// Paket „Bewertung und Zählung“ (Tim 28.12.2026, Doc 02 Nr. 112 und 113): Ein Kurs in anderer Währung bewertet
/// nach Umrechnung mit dem letzten EZB-Kurs als Näherung, und ein Hand-Trade sucht sein Krypto-Paar in der
/// Kontowährung. Ohne Netz: Kursstand und Referenzkurse kommen aus dem Test. Alle Werte erfunden. Geprüft werden
/// Werte, keine Texte.
@MainActor @Suite struct BewertungUmrechnungAppTests {
    private typealias T = AppTestdaten

    private static let mittag = T.zeit(2026, 10, 15, 12)
    /// 1,25 US-Dollar je Euro am 15.10.2026.
    private static let dollar = Referenzkurse(kurse: [T.tag(2026, 10, 15): ["USD": T.d("1.25")]])

    /// Kursdienst mit eigenen Einstellungen, Kurse aus.
    private func dienst(_ name: String) -> Kursdienst {
        Kursdienst(speicher: UserDefaults(suiteName: name)!,
                   schluesselbund: Schluesselbund(ablage: SpeicherSchluesselablage()),
                   abruf: { _ in Issue.record("Abruf ohne Erwartung"); return (500, Data()) },
                   verlaufsdatei: FileManager.default.temporaryDirectory
                       .appendingPathComponent("appt-verlaeufe-\(UUID().uuidString).json"))
    }

    /// Offener Kauf aus einem Import: `menge` Stück, Einstand in `waehrung`.
    private func kauf(_ name: String, _ waehrung: String, menge: Decimal, einstand: Decimal) -> OffenePosition {
        OffenePosition(herkunft: .kauf(Ausfuehrung(
            id: "TEST-\(name)-\(waehrung)", zeit: T.zeit(2026, 10, 15, 9), kennung: "\(name)/\(waehrung)", name: name,
            seite: .buy, menge: menge, preis: einstand / menge, betrag: -einstand, waehrung: waehrung)))
    }

    /// Offener Hand-Trade: ein Stück long von 60.000 in einem Konto mit `kontowaehrung`.
    private func hand(_ symbol: String, kontowaehrung: String?) -> OffenePosition {
        let trade = ManuellerTrade(symbol: symbol, einstieg: T.zeit(2026, 10, 15, 9), ausstieg: nil,
                                   markterwartung: .buy, groesse: 1, einstiegskurs: 60_000, ausstiegskurs: nil)
        return OffenePosition(herkunft: .hand(OffenerHandtrade(ticket: "TEST-HAND-1", trade: trade)),
                              kontowaehrung: kontowaehrung)
    }

    /// Kursstand mit einem Kurs unter `schluessel`, wie die Quelle ihn meldet.
    private func stand(_ schluessel: String, quelle: String, symbol: String, geld: Decimal) -> Kursstand {
        var stand = Kursstand()
        let kurs = Kurs(symbol: symbol, geld: geld, zeit: Self.mittag, quelle: quelle)
        stand.uebernimm(.kurs(journalSymbol: schluessel, kurs: kurs, naeherung: nil))
        return stand
    }

    // MARK: Nr. 112, Kurs in anderer Währung

    /// Aktie im Euro-Depot, Kurs von Alpaca in US-Dollar: 10 Stück, Einstand 1.000 Euro, Kurs 150 Dollar bei 1,25
    /// sind 120 Euro, also +200 Euro. Vorher blieb die Position ohne Bewertung; ohne Umrechnung wären es +500.
    @Test func euroPositionMitDollarKursWirdUmgerechnet() throws {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        d.setzeZuordnung(Kurszuordnung(journalSymbol: "Testwert AG", quelle: "alpaca", quellSymbol: "TEST"))
        let p = kauf("Testwert AG", "EUR", menge: 10, einstand: 1000)
        let kurs = stand("Testwert AG", quelle: "alpaca", symbol: "TEST", geld: 150)
        let lage = d.bewertung(p, stand: kurs, referenz: Self.dollar, jetzt: Self.mittag)
        #expect(lage.sperre == nil)
        #expect(lage.umrechnung == Kursumrechnung(von: "USD", nach: "EUR", kurs: 120))
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.kurs == 120)
        #expect(ergebnis.brutto == 200)
        #expect(ergebnis.waehrung == "EUR")
        // Der Kurs der Quelle bleibt für die Zeile stehen.
        #expect(lage.eintrag?.kurs.geld == 150)
    }

    /// Ohne Referenzkurs bleibt es bei der Sperre: keine Kurse geladen, oder der letzte ist älter als fünf Tage
    /// (Doc 02 Nr. 116).
    @Test func ohneEZBKursBleibtDieSperre() {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        d.setzeZuordnung(Kurszuordnung(journalSymbol: "Testwert AG", quelle: "alpaca", quellSymbol: "TEST"))
        let p = kauf("Testwert AG", "EUR", menge: 10, einstand: 1000)
        let kurs = stand("Testwert AG", quelle: "alpaca", symbol: "TEST", geld: 150)
        let gesperrt = Kurssperre.andereWaehrung(kurs: "USD", position: "EUR")

        let ohneAngabe = d.bewertung(p, stand: kurs)
        #expect(ohneAngabe.sperre == gesperrt)
        #expect(ohneAngabe.umrechnung == nil)
        #expect(ohneAngabe.ergebnis == nil)

        let leer = d.bewertung(p, stand: kurs, referenz: Referenzkurse(kurse: [:]), jetzt: Self.mittag)
        #expect(leer.sperre == gesperrt)
        #expect(leer.ergebnis == nil)

        let zuAlt = Referenzkurse(kurse: [T.tag(2026, 10, 9): ["USD": T.d("1.25")]])
        let veraltet = d.bewertung(p, stand: kurs, referenz: zuAlt, jetzt: Self.mittag)
        #expect(veraltet.sperre == gesperrt)
        #expect(veraltet.umrechnung == nil)
        #expect(veraltet.ergebnis == nil)

        let fuenfTage = Referenzkurse(kurse: [T.tag(2026, 10, 10): ["USD": T.d("1.25")]])
        let nochGueltig = d.bewertung(p, stand: kurs, referenz: fuenfTage, jetzt: Self.mittag)
        #expect(nochGueltig.sperre == nil)
        #expect(nochGueltig.ergebnis?.brutto == 200)
    }

    /// Vor dem ersten Kurs steht schon fest, dass umgerechnet wird: keine Sperre, noch kein Ergebnis.
    @Test func vorDemErstenKursStehtDieUmrechnungFest() {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        d.setzeZuordnung(Kurszuordnung(journalSymbol: "Testwert AG", quelle: "alpaca", quellSymbol: "TEST"))
        let p = kauf("Testwert AG", "EUR", menge: 10, einstand: 1000)
        let lage = d.bewertung(p, stand: Kursstand(), referenz: Self.dollar, jetzt: Self.mittag)
        #expect(lage.eintrag == nil)
        #expect(lage.sperre == nil)
        #expect(lage.umrechnung == Kursumrechnung(von: "USD", nach: "EUR", kurs: nil))
        #expect(lage.ergebnis == nil)
    }

    /// Die Gegenrichtung: ein BTC gegen US-Dollar, Einstand 60.000, eigener Kurs vom Euro-Paar 50.000: 62.500
    /// Dollar, +2.500 in US-Dollar.
    @Test func dollarPositionMitEuroKursWirdUmgerechnet() throws {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("BTC", "USD", menge: 1, einstand: 60_000)
        #expect(p.kursschluessel == "BTC/USD")
        let euro = stand("BTC/USD", quelle: "kraken", symbol: "BTC/EUR", geld: 50_000)
        let lage = d.bewertung(p, stand: euro, referenz: Self.dollar, jetzt: Self.mittag)
        #expect(lage.umrechnung == Kursumrechnung(von: "EUR", nach: "USD", kurs: 62_500))
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 2500)
        #expect(ergebnis.waehrung == "USD")
    }

    /// Ein Kurs in der Währung der Position bleibt, wie er ist: keine Umrechnung, keine Näherung.
    @Test func kursInDerWaehrungDerPositionBleibtUnveraendert() throws {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("BTC", "USDT", menge: 1, einstand: 60_000)
        let kurs = stand("BTC/USDT", quelle: "kraken", symbol: "BTC/USDT", geld: 61_000)
        let lage = d.bewertung(p, stand: kurs, referenz: Self.dollar, jetzt: Self.mittag)
        #expect(lage.umrechnung == nil)
        #expect(lage.sperre == nil)
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 1000)
    }

    /// USDT gilt wie US-Dollar: Ein Kurs vom Dollar-Paar bewertet die Position in USDT eins zu eins, als Näherung
    /// und auch ohne geladene EZB-Kurse. 61.000 gegen 60.000: +1.000 in USDT.
    @Test func stablecoinMitDollarKursEinsZuEins() throws {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("BTC", "USDT", menge: 1, einstand: 60_000)
        let dollar = stand("BTC/USDT", quelle: "kraken", symbol: "BTC/USD", geld: 61_000)
        let lage = d.bewertung(p, stand: dollar, referenz: Referenzkurse(kurse: [:]), jetzt: Self.mittag)
        #expect(lage.sperre == nil)
        #expect(lage.umrechnung == Kursumrechnung(von: "USD", nach: "USDT", kurs: 61_000))
        #expect(lage.umrechnung?.gleichgesetzt == true)
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 1000)
        #expect(ergebnis.waehrung == "USDT")
    }

    /// Eine Währung, die die EZB nicht führt, bleibt gesperrt: ETH gegen USDT mit einem Kurs in Bitcoin.
    @Test func waehrungOhneEZBKursBleibtGesperrt() {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("ETH", "USDT", menge: 1, einstand: 3000)
        let inBitcoin = stand("ETH/USDT", quelle: "kraken", symbol: "ETH/BTC", geld: T.d("0.05"))
        let lage = d.bewertung(p, stand: inBitcoin, referenz: Self.dollar, jetzt: Self.mittag)
        #expect(lage.sperre == .andereWaehrung(kurs: "BTC", position: "USDT"))
        #expect(lage.umrechnung == nil)
        #expect(lage.ergebnis == nil)
    }

    /// Über das Modell: Ein Kauf „TESTW.US“ im Euro-Depot bekommt den Vorschlag Alpaca, Kurs in US-Dollar. Ohne
    /// EZB-Kurse steht die Sperre da, mit den Kursen des Modells die Umrechnung.
    @Test func modellRechnetMitSeinenEZBKursen() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let kopf = "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"
        let zeile = "2026-10-15;09:00:00;Executed;APPT9801;TESTW.US;Security;Buy;DE000TEST081;10;100,00;-1000,00;"
            + "0,00;0,00;EUR"
        let csv = [kopf, zeile, ""].joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-bewertung.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        let p = try #require(m.offenePositionen.first)
        #expect(p.kursschluessel == "TESTW.US")
        #expect(m.kurse.zuordnung(fuer: p.kursschluessel).zuordnung?.quelle == "alpaca")
        let ohne = m.kursbewertung(p, jetzt: Self.mittag)
        #expect(ohne.sperre == .andereWaehrung(kurs: "USD", position: "EUR"))
        #expect(ohne.umrechnung == nil)
        m.ezb.kurse = Self.dollar
        let mit = m.kursbewertung(p, jetzt: Self.mittag)
        #expect(mit.sperre == nil)
        #expect(mit.umrechnung == Kursumrechnung(von: "USD", nach: "EUR", kurs: nil))
        #expect(m.fehler == nil)
    }

    // MARK: Nr. 113, Hand-Trade

    /// „BTC“ von Hand sucht sein Paar in der Kontowährung: im Dollar-Konto unter „BTC/USD“, im Euro-Konto und ohne
    /// Angabe wie bisher unter „BTC“. Vorher suchte auch das Dollar-Konto unter „BTC“ und bekam den Euro-Kurs.
    @Test func handTradeSuchtSeinPaarInDerKontowaehrung() throws {
        let name = "appt-bewertung-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = hand("BTC", kontowaehrung: "USD")
        #expect(p.kursschluessel == "BTC/USD")
        #expect(d.zuordnung(fuer: p.kursschluessel).zuordnung?.quellSymbol == "BTC/USD")
        #expect(hand("BTC", kontowaehrung: "EUR").kursschluessel == "BTC")
        #expect(hand("BTC", kontowaehrung: nil).kursschluessel == "BTC")
        #expect(hand("Testindex", kontowaehrung: "USD").kursschluessel == "Testindex")

        // Der Euro-Kurs unter „BTC“ gehört nicht mehr zu ihm.
        let nurEuro = d.bewertung(p, stand: stand("BTC", quelle: "kraken", symbol: "BTC/EUR", geld: 55_000))
        #expect(nurEuro.eintrag == nil)
        #expect(nurEuro.ergebnis == nil)
        // Kurs 61.000 gegen 60.000, ein Stück: +1.000, ohne Vergleich und ohne Umrechnung.
        let dollar = stand("BTC/USD", quelle: "kraken", symbol: "BTC/USD", geld: 61_000)
        let lage = d.bewertung(p, stand: dollar, referenz: Self.dollar, jetzt: Self.mittag)
        #expect(lage.sperre == nil)
        #expect(lage.umrechnung == nil)
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 1000)
    }

    /// Ein Ticket aus einem Auszug und ein Kauf mit eigener Währung bleiben bei ihrem Schlüssel, auch wenn die
    /// Kontowährung mitkommt: Das Ticket rechnet in den Einheiten seines Symbols, der Kauf in seiner Währung.
    @Test func kontowaehrungAendertNurDenHandTrade() {
        let ticket = OpenPosition(ticket: "TEST-1", rohzeile: [], side: .buy, lots: 1, symbol: "BTC",
                                  openTime: T.zeit(2026, 10, 15, 9), openPrice: 60_000, currentPrice: 61_000,
                                  commission: 0, swap: 0, profit: 900)
        #expect(OffenePosition(herkunft: .mt4(ticket), kontowaehrung: "USD").kursschluessel == "BTC")
        var gekauft = kauf("BTC", "EUR", menge: 1, einstand: 50_000)
        gekauft.kontowaehrung = "USD"
        #expect(gekauft.kursschluessel == "BTC")
    }

    /// Über das Modell: Ein offener Hand-Trade „BTC“ in einem Dollar-Konto wird unter „BTC/USD“ beobachtet.
    @Test func modellBeobachtetHandTradeInKontowaehrung() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let trade = ManuellerTrade(symbol: "BTC", einstieg: T.zeit(2026, 10, 15, 9), ausstieg: nil,
                                   markterwartung: .buy, groesse: 1, einstiegskurs: 60_000, ausstiegskurs: nil)
        let angaben = TradeAngaben(setup: nil, zeiteinheit: nil, regeltreue: nil, notiz: nil, risikoEinstieg: nil)
        try m.speichereManuellenTrade(trade, angaben: angaben, kontowahl: .neu, neuerKontoname: "Testkonto",
                                      waehrung: "USD")
        #expect(m.waehrung == "USD")
        let schluessel: [String] = m.offenePositionen.map(\.kursschluessel)
        #expect(schluessel == ["BTC/USD"])
        #expect(m.kurse.symbole == ["BTC/USD"])
        #expect(m.fehler == nil)
    }
}
