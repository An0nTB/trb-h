import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// ChatGPT-Gegenprüfung vom 22.12.2026 (main bd63baa), Befunde 15, 17, 20, 21, 26 und 27: Die Erweiterung nennt
/// dieselben Zahlen wie App und PDF. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
/// UTC−4 ohne Sommerzeit: Mitternacht UTC ist dort der Vorabend.
private let atlantik = TimeZone(identifier: "America/Puerto_Rico")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, auf: String, zu: String, netto: Decimal, waehrung: String? = nil,
                   art: Produktart = .aktie, nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 100,
          closePrice: 100 + netto, profit: netto, produktart: art, nurDatum: nurDatum, waehrung: waehrung)
}

private func konto(_ waehrung: String, _ trades: [Trade], regeln: Handelsregeln? = nil,
                   journal: [String: Journalangaben] = [:]) -> JournalExport.Kontodaten {
    .init(broker: "Beispielbank", kontonummer: "0000", waehrung: waehrung, trades: trades, journal: journal,
          regeln: regeln)
}

// MARK: - Befund 17

@Test func nurUSDTImUSDKontoOhneKurseRechnetInKontowaehrung() throws {
    // USD-Konto, keine Kurse in der Datei, keine Währung gewählt. Zwei USDT-Trades mit je 10 USD geplantem Risiko.
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: -20, waehrung: "USDT")
        .mitGeplantemRisiko(10)
    let b = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: 10, waehrung: "USDT")
        .mitGeplantemRisiko(10)
    let datei = JournalExport(konten: [konto("USD", [a, b], regeln: Handelsregeln(maxTagesverlust: 20))],
                              zeitzone: utc, erstellt: erstellt)
    let anfrage = try Anfrage.lies([:], export: datei)
    // USDT zählt wie USD: Die Antwort rechnet in Kontowährung und behält Plan und Betragsgrenze wie die App.
    #expect(anfrage.konto.waehrung == "USD" && anfrage.konto.trades.map(\.id) == ["TEST-A", "TEST-B"])
    #expect(anfrage.konto.regeln?.maxTagesverlust == 20)
    #expect(anfrage.konto.trades.map(\.geplantesRisiko) == [10, 10])
    // −20 ≤ −20: B verstößt gegen die Tagesgrenze. R: (−2 + 1) / 2.
    #expect(anfrage.verstoesse(anfrage.konto.trades).map { "\($0.trade) \($0.art)" } == ["TEST-B tagesverlust"])
    #expect(anfrage.auswertung().kennzahlen.erwartungswertR == Decimal(string: "-0.5"))
    #expect(Ausgabe.auswertung(anfrage).contains("Wie USD gezählt (gleichgesetzt wie in der App, ohne Umrechnung): "
        + "USDT 2 Trades."))
}

@Test func ohneGleichgesetzteWaehrungBleibtDieHaeufigste() throws {
    // EUR-Konto nur mit USD-Trades und ohne Kurse: weiter die häufigste Währung, hier gibt es nichts gleichzusetzen.
    let datei = JournalExport(konten: [konto("EUR", [trade("TEST-A", auf: "2026-05-05T09:00:00",
                                                           zu: "2026-05-05T10:00:00", netto: 5, waehrung: "USD")])],
                              zeitzone: utc, erstellt: erstellt)
    #expect(try Anfrage.lies([:], export: datei).konto.waehrung == "USD")
}

// MARK: - Befund 20

@Test func datumsbuchungWestlichVonUTCZaehltImMonatIhresBuchungstags() throws {
    // Buchung nur mit Datum am 01.10.2026 (00:00 UTC); in UTC−4 wäre dieser Zeitpunkt der 30.09. um 20 Uhr.
    let oktober = trade("TEST-D", auf: "2026-09-30T00:00:00", zu: "2026-10-01T00:00:00", netto: 10, nurDatum: true)
    // Buchung am 01.11.: gehört nicht mehr zu „bis Ende Oktober“.
    let november = trade("TEST-N", auf: "2026-11-01T00:00:00", zu: "2026-11-01T00:00:00", netto: 7, nurDatum: true)
    let kurs = JournalExport.Tageskurse(tag: try #require(Journaltag("2026-10-01")),
                                        kurse: ["USD": try #require(Decimal(string: "1.25"))])
    let roh = JournalExport(konten: [konto("EUR", [oktober, november])], zeitzone: atlantik, erstellt: erstellt,
                            referenzkurse: [kurs], anzeigewaehrung: "USD")
    // Der Ladeweg der Erweiterung (`Exportdatei`) setzt solche Buchungen westlich von UTC auf 12 Uhr
    // (`mitTageslage`); dort stimmte der Monat schon. Die Filter hängen jetzt nicht mehr davon ab: beide Wege
    // ergeben dieselben Zahlen.
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.auswertung().trades.map(\.id) == ["TEST-D"])
        // Kopf in der Anzeigewährung: derselbe eine Trade, 10 × 1,25.
        #expect(anfrage.anzeigesumme == Anzeigesumme(waehrung: "USD", netto: Decimal(string: "12.5")!, trades: 1,
                                                     ohneKurs: 0))
        // Steuer-Orientierung bis Ende Oktober: nur die Buchung vom 01.10.
        #expect(Ausgabe.auswertung(anfrage).contains("| Aktien | 1 | 10,00 | 0,00 | 10,00 |"))
        #expect(Ausgabe.kopf(anfrage).contains("2 Trades, geschlossen 01.10.2026 bis 01.11.2026"))

        // Ohne Zeitraum gilt der letzte Monat mit Trades: der November der Buchung.
        let ohne = try Anfrage.lies([:], export: datei)
        #expect(ohne.zeitraum == Zeitspanne.monat(jahr: 2026, monat: 11, zeitzone: atlantik))
        // Mit Ticket: der Monat der Buchung.
        let ticket = try Anfrage.lies(["ticket": "TEST-D"], export: datei)
        #expect(ticket.zeitraum == Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: atlantik))
    }
}

@Test func datumsbuchungOhneKursWestlichVonUTCZaehltBeiDenRegelnMit() throws {
    // A in USD ohne Kurs, nur mit Datum am 01.10. gebucht und im Journal „nicht regeltreu“. B am 02.10. von 9 bis
    // 10 Uhr Ortszeit in EUR. Grenze fünf Trades am Tag.
    let a = trade("TEST-A", auf: "2026-09-30T00:00:00", zu: "2026-10-01T00:00:00", netto: 10, waehrung: "USD",
                  nurDatum: true)
    let b = trade("TEST-B", auf: "2026-10-02T13:00:00", zu: "2026-10-02T14:00:00", netto: 1)
    let roh = JournalExport(konten: [konto("EUR", [a, b], regeln: Handelsregeln(maxTradesJeTag: 5),
                                           journal: ["TEST-A": Journalangaben(regeltreue: false)])],
                            zeitzone: atlantik, erstellt: erstellt)
    for datei in [roh, roh.mitTageslage()] {
        let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-10"], export: datei))
        #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 2"))
        #expect(text.contains("USD: 1 Trades, davon 1 im Zeitraum"))
    }
}

// MARK: - Befund 21

@Test func unbewerteterSteuertopfHatKeinenSaldoNull() throws {
    // CFD in EUR +10, Aktie in USD −10 ohne Kurs: Der Aktientopf hat einen Trade und keinen bewertbaren Betrag.
    let cfd = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10, art: .cfd)
    let aktie = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: -10, waehrung: "USD")
    let datei = JournalExport(konten: [konto("EUR", [cfd, aktie])], zeitzone: utc, erstellt: erstellt)
    let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-05"], export: datei))
    #expect(text.contains("| Aktien | 1 | – | – | – |"))
    #expect(text.contains("| Allgemein (Fonds, Anleihen, Derivate, CFDs) | 1 | 10,00 | 0,00 | 10,00 |"))
    #expect(text.contains("1 Trades ohne Euro-Kurs fehlen in den Summen."))
}

// MARK: - Befund 26

@Test func setupGrenzeOhneKontoregelIstEineEingetrageneRegel() throws {
    // Karte „Day“ mit höchstens einem Trade am Tag, keine Kontoregel, ein Trade mit diesem Setup: kein Verstoß.
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 1)
    let karte = JournalExport.Playbookkarte(name: "Day", maxTradesJeTag: 1)
    let halten = JournalExport.Playbookkarte(name: "Swing", haltedauer: Setup.Haltedauer.keinWochenende.rawValue)
    let datei = JournalExport(konten: [konto("EUR", [a], journal: ["TEST-A": Journalangaben(setup: "Day")])],
                              zeitzone: utc, erstellt: erstellt, playbook: [karte, halten])
    let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-05"], export: datei))
    #expect(text.contains("## Eigene Handelsregeln"))
    #expect(text.contains("Regeln: keine Grenzen je Konto eingetragen; je Setup: Day höchstens 1 Trades je Tag; "
        + "Swing nicht übers Wochenende halten."))
    #expect(text.contains("Kein Verstoß im Zeitraum (1 Trades geprüft)."))
    #expect(!text.contains("Handelsregeln: keine in der App eingetragen"))

    // Ohne Regeln und ohne Setup-Grenzen bleibt es beim Hinweis.
    let leer = JournalExport(konten: [konto("EUR", [a])], zeitzone: utc, erstellt: erstellt,
                             playbook: [JournalExport.Playbookkarte(name: "Day")])
    let ohne = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-05"], export: leer))
    #expect(ohne.contains("- Handelsregeln: keine in der App eingetragen.") && !ohne.contains("## Eigene Handelsregeln"))
}

// MARK: - Befund 27

@Test func drawdownMitDemVorzeichenDerApp() throws {
    // Die Kurve fällt von 0 auf −10: App und PDF zeigen −10.
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: -10)
    let datei = JournalExport(konten: [konto("EUR", [a])], zeitzone: utc, erstellt: erstellt)
    let text = Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-05"], export: datei))
    #expect(text.contains("Max. Drawdown \(Format.zahl(Decimal(-10))) (Rückgang vom Höchststand), längste Serien"))
    // Ohne Rückgang 0 ohne Vorzeichen.
    let plus = JournalExport(konten: [konto("EUR", [trade("TEST-B", auf: "2026-05-05T09:00:00",
                                                           zu: "2026-05-05T10:00:00", netto: 10)])],
                             zeitzone: utc, erstellt: erstellt)
    #expect(Ausgabe.auswertung(try Anfrage.lies(["monat": "2026-05"], export: plus)).contains("Max. Drawdown 0,00 ("))
}

// MARK: - Befund 15

@Test func gespeichertInsgesamtZaehltAuchTradesOhneKurs() throws {
    // A in EUR +10, B in USD −10 ohne Kurs: zwei gespeicherte Trades, einer in den Summen.
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10)
    let b = trade("TEST-B", auf: "2026-05-06T11:00:00", zu: "2026-05-06T12:00:00", netto: -10, waehrung: "USD")
    let datei = JournalExport(konten: [konto("EUR", [a, b])], zeitzone: utc, erstellt: erstellt)
    let anfrage = try Anfrage.lies(["monat": "2026-05"], export: datei)
    #expect(anfrage.auswertung().kennzahlen.netto == 10)
    #expect(Ausgabe.kopf(anfrage).contains("Gespeichert insgesamt (alle Zeiträume): 2 Trades, geschlossen 05.05.2026 "
        + "bis 06.05.2026, davon 1 in EUR auswertbar."))
    // Alles in einer Währung: der Satz wie bisher.
    let einfach = JournalExport(konten: [konto("EUR", [a])], zeitzone: utc, erstellt: erstellt)
    #expect(Ausgabe.kopf(try Anfrage.lies(["monat": "2026-05"], export: einfach))
        .hasSuffix("Gespeichert insgesamt (alle Zeiträume): 1 Trades, geschlossen 05.05.2026 bis 05.05.2026."))
}

// MARK: - Nachtrag aus der Durchsicht von #315: Konto selbst in USDT oder USDC

/// Gleichgesetzt gilt in beide Richtungen: USD-Trades im USDT-Konto zählen wie USDT-Trades im USD-Konto, USDT und
/// USDC untereinander ebenso. Vorher erkannte die Erweiterung nur die Richtung Trade → Konto in USD.
@Test(arguments: [["USDT", "USD"], ["USDT", "USDC"], ["USDC", "USDT"], ["USDC", "USD"], ["USD", "USDC"]])
func gleichgesetzteWaehrungGiltAuchWennDasKontoInUSDTOderUSDCSteht(paar: [String]) throws {
    let (kontowaehrung, tradewaehrung) = (paar[0], paar[1])
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: -20, waehrung: tradewaehrung)
        .mitGeplantemRisiko(10)
    let b = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: 10, waehrung: tradewaehrung)
        .mitGeplantemRisiko(10)
    var datei = JournalExport(konten: [konto(kontowaehrung, [a, b], regeln: Handelsregeln(maxTagesverlust: 20))],
                              zeitzone: utc, erstellt: erstellt)
    // Ohne Kurse in der Datei und mit Kursen: beide Male Kontowährung, Plan und Betragsgrenze bleiben.
    for mitKursen in [false, true] {
        if mitKursen {
            datei.referenzkurse = [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-05-05")),
                                                            kurse: ["USD": try #require(Decimal(string: "1.25"))])]
        }
        let anfrage = try Anfrage.lies([:], export: datei)
        #expect(anfrage.konto.waehrung == kontowaehrung && anfrage.konto.trades.map(\.id) == ["TEST-A", "TEST-B"])
        #expect(anfrage.konto.regeln?.maxTagesverlust == 20)
        #expect(anfrage.konto.trades.map(\.geplantesRisiko) == [10, 10])
        #expect(anfrage.konto.trades.map(\.netProfit) == [-20, 10])
        #expect(anfrage.verstoesse(anfrage.konto.trades).map { "\($0.trade) \($0.art)" } == ["TEST-B tagesverlust"])
        #expect(anfrage.auswertung().kennzahlen.erwartungswertR == Decimal(string: "-0.5"))
        // Der Hinweis nennt keine Umrechnung mit EZB-Kurs: Es wurde eins zu eins gezählt.
        let hinweis = Ausgabe.waehrungshinweis(anfrage)
        #expect(hinweis.contains("Wie \(kontowaehrung) gezählt (gleichgesetzt wie in der App, ohne Umrechnung): "
            + "\(tradewaehrung) 2 Trades."))
        #expect(!hinweis.contains("EZB"))
    }
}

/// Ein Konto in USDT mit einem Euro-Trade: Der wird weiter mit dem EZB-Kurs umgerechnet und so benannt.
@Test func usdtKontoRechnetEuroTradesWeiterMitEZBKurs() throws {
    let usd = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10, waehrung: "USD")
    let eur = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: 8, waehrung: "EUR")
    var datei = JournalExport(konten: [konto("USDT", [usd, eur])], zeitzone: utc, erstellt: erstellt)
    datei.referenzkurse = [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-05-05")),
                                                    kurse: ["USD": try #require(Decimal(string: "1.25"))])]
    let anfrage = try Anfrage.lies([:], export: datei)
    // 8 EUR × 1,25 = 10 USDT, dazu 10 aus dem USD-Trade.
    #expect(anfrage.konto.waehrung == "USDT" && anfrage.auswertung().kennzahlen.netto == 20)
    let hinweis = Ausgabe.waehrungshinweis(anfrage)
    #expect(hinweis.contains("Umgerechnet in USDT mit dem EZB-Referenzkurs am Schlusstag (Näherung, wie in der "
        + "App): EUR 1 Trades"))
    #expect(hinweis.contains("Wie USDT gezählt (gleichgesetzt wie in der App, ohne Umrechnung): USD 1 Trades."))
}

// MARK: - Nachtrag: Vorzeichen des Rückgangs in der Tiefenanalyse, Wortlaut zu Befund 15, Datenstand

@Test func rueckgangDerTiefenanalyseMitDemVorzeichenDerApp() throws {
    // +10, dann −30: Rückgang 30 vom Hoch. Die App zeigt −30 („Rückgang und Serien“), die Erweiterung jetzt auch.
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10)
    let b = trade("TEST-B", auf: "2026-05-06T09:00:00", zu: "2026-05-06T10:00:00", netto: -30)
    let zeilen = Ausgabe.drawdownAbschnitt([a, b], utc).joined(separator: "\n")
    #expect(zeilen.contains("Größter Rückgang \(Format.zahl(Decimal(-30))) vom Hoch am 05.05.2026"))
}

@Test func gespeichertNenntAuswertbareTradesOhneDenZeitraumZuMeinen() throws {
    // Drei Trades in zwei Monaten, einer in USD ohne Kurs. Die Antwort gilt dem Mai mit einem Trade; „davon 2“
    // zählt den ganzen Bestand und darf deshalb nicht „in den Summen dieser Antwort“ heißen.
    let a = trade("TEST-A", auf: "2026-04-07T09:00:00", zu: "2026-04-07T10:00:00", netto: 10)
    let b = trade("TEST-B", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10)
    let c = trade("TEST-C", auf: "2026-05-06T11:00:00", zu: "2026-05-06T12:00:00", netto: -10, waehrung: "USD")
    let datei = JournalExport(konten: [konto("EUR", [a, b, c])], zeitzone: utc, erstellt: erstellt)
    let anfrage = try Anfrage.lies(["monat": "2026-05"], export: datei)
    #expect(anfrage.auswertung().trades.map(\.id) == ["TEST-B"])
    let kopf = Ausgabe.kopf(anfrage)
    #expect(kopf.contains("Gespeichert insgesamt (alle Zeiträume): 3 Trades, geschlossen 07.04.2026 bis 06.05.2026, "
        + "davon 2 in EUR auswertbar."))
    #expect(!kopf.contains("in den Summen dieser Antwort"))
}

@Test func datenstandNenntDenBuchungstagAuchWestlichVonUTC() throws {
    // Buchung nur mit Datum am 01.10.2026 (00:00 UTC); in UTC−4 wäre dieser Zeitpunkt der 30.09. um 20 Uhr.
    let a = trade("TEST-A", auf: "2026-10-01T00:00:00", zu: "2026-10-01T00:00:00", netto: 10, nurDatum: true)
    let datei = JournalExport(konten: [konto("EUR", [a])], zeitzone: atlantik, erstellt: erstellt)
    #expect(Ausgabe.datenstand(datei).contains("1 Trades, geschlossen 01.10.2026 bis 01.10.2026"))
}

// MARK: - Nachtrag zu Befund 18: Krypto-Zeile der Steuer-Orientierung

@Test func steuerabschnittNenntDieNaeherungDerKryptoZeile() throws {
    // Die App rechnet die Krypto-Zeile aus den Losen der Haltefrist (Befund 18). Die Datei trägt keine Ausführungen,
    // die Erweiterung zählt Krypto deshalb weiter je Trade. Das sagt sie dazu, statt Gleichheit zu behaupten.
    let aktie = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10)
    let krypto = trade("TEST-B", auf: "2026-05-06T09:00:00", zu: "2026-05-06T10:00:00", netto: 20, art: .krypto)
    let mit = try Anfrage.lies(["monat": "2026-05"], export: JournalExport(konten: [konto("EUR", [aktie, krypto])],
                                                                         zeitzone: utc, erstellt: erstellt))
    let zeilen = mit.steuerabschnitt(mit.bericht())
    #expect(zeilen.joined(separator: "\n").contains("| Krypto (Haltefrist ein Jahr) | 1 | 20,00 | 0,00 | 20,00 |"))
    #expect(zeilen.suffix(2) == [
        "Krypto zählt hier je Trade (fremde Währung zum Kurs am Schlusstag). Die App rechnet diese Zeile aus den "
            + "Losen der Haltefrist, Kauf und Verkauf je zum eigenen Tageskurs: Die Zahlen können abweichen, genauer "
            + "ist die Steuerseite der App.",
        "Übrige Summen wie auf der Steuerseite der App; maßgeblich sind Steuerbescheinigung und Steuerberatung.",
    ])

    // Ohne Krypto-Zeile bleibt der Schlusssatz wie bisher, ohne den Hinweis.
    let ohne = try Anfrage.lies(["monat": "2026-05"], export: JournalExport(konten: [konto("EUR", [aktie])],
                                                                          zeitzone: utc, erstellt: erstellt))
    let ohneZeilen = ohne.steuerabschnitt(ohne.bericht())
    #expect(ohneZeilen.last
        == "Summen wie auf der Steuerseite der App; maßgeblich sind Steuerbescheinigung und Steuerberatung.")
    #expect(!ohneZeilen.joined(separator: "\n").contains("Krypto zählt hier"))
    #expect(Rezept.text.contains("Steht dort ein Hinweis zur Krypto-Zeile, ihn mitnennen."))
}
