import Foundation
import Testing
import TradingCore
import TradingQuotes
import TradingStore
@testable import Trading_Buddy

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 5 (G7; Tim 27.12.2026, Doc 02 Nr. 109): Die Karte „Offene
/// Positionen“ bewertet nur mit einem Kurs in der Währung der Position. Ohne Netz: Der Kursstand kommt aus dem
/// Test. Alle Werte erfunden. Geprüft werden Werte, keine Texte.
@MainActor @Suite struct RundeSechsKurseAppTests {
    private typealias T = AppTestdaten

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

    /// Kursstand mit einem Kurs unter `schluessel`, wie die Quelle ihn meldet.
    private func stand(_ schluessel: String, quelle: String, symbol: String, geld: Decimal) -> Kursstand {
        var stand = Kursstand()
        let kurs = Kurs(symbol: symbol, geld: geld, zeit: T.zeit(2026, 10, 15, 12), quelle: quelle)
        stand.uebernimm(.kurs(journalSymbol: schluessel, kurs: kurs, naeherung: nil))
        return stand
    }

    /// Ein BTC gegen USDT, Einstand 60.000. Die Position sucht unter „BTC/USDT“ und bekommt den Vorschlag Kraken
    /// „BTC/USDT“. Der Euro-Kurs unter „BTC“ gehört nicht zu ihr. Vorher: 55.000 Euro gegen 60.000 USDT, −5.000
    /// mit dem Zeichen der Positionswährung.
    @Test func kryptoGegenUSDTNimmtDenKursInUSDT() throws {
        let name = "appt-runde6-kurse-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("BTC", "USDT", menge: 1, einstand: 60_000)
        #expect(p.kursschluessel == "BTC/USDT")
        #expect(d.zuordnung(fuer: p.kursschluessel).zuordnung?.quellSymbol == "BTC/USDT")

        let nurEuro = d.bewertung(p, stand: stand("BTC", quelle: "kraken", symbol: "BTC/EUR", geld: 55_000))
        #expect(nurEuro.eintrag == nil)
        #expect(nurEuro.ergebnis == nil)
        #expect(nurEuro.sperre == nil)

        let lage = d.bewertung(p, stand: stand("BTC/USDT", quelle: "kraken", symbol: "BTC/USDT", geld: 61_000))
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 1000)
        #expect(ergebnis.waehrung == "USDT")
        #expect(lage.sperre == nil)
    }

    /// Eigene Zuordnung auf das Euro-Paar: Der Kurs steht da, bewertet aber nicht, und der Grund steht schon vor
    /// dem ersten Kurs fest. Kommt unter dem Schlüssel ein Kurs in anderer Währung an, als die Zuordnung sagt,
    /// entscheidet der Kurs.
    @Test func kursInAndererWaehrungBewertetNicht() {
        let name = "appt-runde6-kurse-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("BTC", "USDT", menge: 1, einstand: 60_000)
        let euro = stand("BTC/USDT", quelle: "kraken", symbol: "BTC/EUR", geld: 55_000)
        let ohneZuordnung = d.bewertung(p, stand: euro)
        #expect(ohneZuordnung.eintrag != nil)
        #expect(ohneZuordnung.sperre == .andereWaehrung(kurs: "EUR", position: "USDT"))
        #expect(ohneZuordnung.ergebnis == nil)

        d.setzeZuordnung(Kurszuordnung(journalSymbol: "BTC/USDT", quelle: "kraken", quellSymbol: "BTC/EUR"))
        let vorDemKurs = d.bewertung(p, stand: Kursstand())
        #expect(vorDemKurs.eintrag == nil)
        #expect(vorDemKurs.sperre == .andereWaehrung(kurs: "EUR", position: "USDT"))
        let mitKurs = d.bewertung(p, stand: euro)
        #expect(mitKurs.sperre == .andereWaehrung(kurs: "EUR", position: "USDT"))
        #expect(mitKurs.ergebnis == nil)
    }

    /// In Euro bleibt alles wie bisher: Schlüssel „BTC“, Kraken „BTC/EUR“, Stück mal Kurs gegen den Einstand.
    @Test func kryptoInEuroWieBisher() throws {
        let name = "appt-runde6-kurse-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let p = kauf("BTC", "EUR", menge: 2, einstand: 100_000)
        #expect(p.kursschluessel == "BTC")
        #expect(d.zuordnung(fuer: p.kursschluessel).zuordnung?.quellSymbol == "BTC/EUR")
        let lage = d.bewertung(p, stand: stand("BTC", quelle: "kraken", symbol: "BTC/EUR", geld: 55_000))
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 10_000)
        #expect(ergebnis.waehrung == "EUR")
        #expect(lage.sperre == nil)
    }

    /// Aktie mit eigener Zuordnung auf Alpaca (Kurs in US-Dollar): Im Euro-Depot bewertet der Kurs nicht, im
    /// Dollar-Depot schon. 10 Stück, Einstand 1.000, Kurs 105: +50.
    @Test func aktieNurMitKursInIhrerWaehrung() throws {
        let name = "appt-runde6-kurse-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        d.setzeZuordnung(Kurszuordnung(journalSymbol: "Testwert AG", quelle: "alpaca", quellSymbol: "TEST"))
        let kurs = stand("Testwert AG", quelle: "alpaca", symbol: "TEST", geld: 105)
        let inEuro = d.bewertung(kauf("Testwert AG", "EUR", menge: 10, einstand: 1000), stand: kurs)
        #expect(inEuro.sperre == .andereWaehrung(kurs: "USD", position: "EUR"))
        #expect(inEuro.ergebnis == nil)
        #expect(inEuro.eintrag != nil)
        let inDollar = d.bewertung(kauf("Testwert AG", "USD", menge: 10, einstand: 1000), stand: kurs)
        #expect(inDollar.sperre == nil)
        let ergebnis = try #require(inDollar.ergebnis)
        #expect(ergebnis.brutto == 50)
    }

    /// Ein Ticket aus einem Auszug trägt keine eigene Währung: Der Kurs gehört zum Symbol, verglichen wird nichts.
    /// 1.000 Punkte im Auszug bei 900: 0,9 je Punkt; Kurs 62.000 gegen 60.000: 1.800.
    @Test func ticketOhneWaehrungWieBisher() throws {
        let name = "appt-runde6-kurse-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let d = dienst(name)
        let ticket = OpenPosition(ticket: "TEST-1", rohzeile: [], side: .buy, lots: 1, symbol: "btcusd",
                                  openTime: T.zeit(2026, 10, 15, 9), openPrice: 60_000, currentPrice: 61_000,
                                  commission: 0, swap: 0, profit: 900)
        let p = OffenePosition(herkunft: .mt4(ticket))
        #expect(p.kursschluessel == "btcusd")
        let lage = d.bewertung(p, stand: stand("btcusd", quelle: "kraken", symbol: "BTC/USD", geld: 62_000))
        #expect(lage.sperre == nil)
        let ergebnis = try #require(lage.ergebnis)
        #expect(ergebnis.brutto == 1800)
    }

    /// Über den Import: „BTC“ einmal in Euro, einmal in USDT offen. Beobachtet werden zwei Schlüssel, je Währung
    /// einer; vorher einer für beide.
    @Test func importBeobachtetJeWaehrungEinenSchluessel() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        let kopf = "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"
        let zeilen = [
            "2026-10-15;09:00:00;Executed;APPT9601;BTC;Security;Buy;DE000TEST061;1;50000,00;-50000,00;0,00;0,00;EUR",
            "2026-10-15;10:00:00;Executed;APPT9602;BTC;Security;Buy;DE000TEST062;1;60000,00;-60000,00;0,00;0,00;USDT"]
        let csv = ([kopf] + zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde6-kurse.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        let schluessel: [String] = m.offenePositionen.map(\.kursschluessel).sorted()
        #expect(schluessel == ["BTC", "BTC/USDT"])
        #expect(m.kurse.symbole == ["BTC", "BTC/USDT"])
    }
}
