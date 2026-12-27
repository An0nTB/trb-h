import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 7: Texte der Erweiterung (G11 bis G13). Die Zahlen
/// stimmten in allen drei Befunden; es fehlte ein Name oder ein Satz daneben. Jeder Test rechnet den Fall des
/// Berichts nach, Kontrollen zeigen den Fall daneben. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, symbol: String = "SAP",
                   waehrung: String? = nil, stop: Decimal? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit("2026-10-15T\(auf):00"),
          closeTime: zeit("2026-10-15T\(zu):00"), openPrice: von, closePrice: nach, stopLoss: stop, profit: nach - von,
          waehrung: waehrung)
}

/// EUR-Konto; mit `kurs` 1,25 USD je EUR am 15.10.2026, sonst ohne EZB-Kurse.
private func datei(_ trades: [Trade], kurs: Bool = true, regeln: Handelsregeln? = nil,
                   journal: [String: Journalangaben] = [:]) throws -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, journal: journal, regeln: regeln)
    let tag = try #require(Journaltag("2026-10-15"))
    let kurse = kurs ? [JournalExport.Tageskurse(tag: tag, kurse: ["USD": Decimal(string: "1.25")!])] : []
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, referenzkurse: kurse)
    return try JournalExport.lese(try datei.json())
}

private func oktober(_ export: JournalExport, waehrung: String? = nil) throws -> Anfrage {
    var argumente = ["monat": "2026-10"]
    argumente["waehrung"] = waehrung
    return try Anfrage.lies(argumente, export: export)
}

private func liste(_ anfrage: Anfrage) -> String {
    Ausgabe.trades(anfrage, auswahl: .chronologisch, muster: nil, anzahl: 50)
}

private func zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

private let planSatz = "Trades ohne Risiko aus einem Stop haben hier kein R: Ein geplantes Risiko lautet auf die "
    + "Kontowährung EUR und fehlt in dieser Antwort."

// MARK: G11 Zwei Bedeutungen für „–“

/// A trägt das Setup „–“, B hat einen Journaleintrag ohne Setup. Die Journal-Tabelle der Trade-Liste nennt das
/// fehlende Setup wie jede andere Tabelle „ohne Angabe“. Vorher stand in beiden Zeilen „–“.
@Test func r6G11JournalTabelleTrenntStrichUndFehlendesSetup() throws {
    let export = try datei([trade("TEST-A", "09:00", "10:00", von: 100, nach: 110),
                            trade("TEST-B", "11:00", "12:00", von: 100, nach: 95)],
                           journal: ["TEST-A": Journalangaben(setup: "–", zustand: 3),
                                     "TEST-B": Journalangaben(zustand: 3)])
    let text = liste(try oktober(export))
    #expect(text.contains("| TEST-A | – | – | 3/5 |"), "\(zeilen(text, mit: "3/5"))")
    #expect(text.contains("| TEST-B | ohne Angabe | – | 3/5 |"), "\(zeilen(text, mit: "3/5"))")
    // Dieselben Namen wie in der Aufschlüsselung nach Setup.
    let gruppen = Ausgabe.aufschluesselung(try oktober(export), nach: .journal(.setup))
    #expect(gruppen.contains("| – | 1 | 10,00 |"), "\(zeilen(gruppen, mit: "| 1 |"))")
    #expect(gruppen.contains("| ohne Angabe | 1 |"), "\(zeilen(gruppen, mit: "| 1 |"))")
}

/// Kontrolle: Ein Setup, das wörtlich „ohne Angabe“ heißt, steht in Anführungszeichen neben dem fehlenden.
@Test func r6G11SetupNamensOhneAngabeBleibtUnterscheidbar() throws {
    let export = try datei([trade("TEST-A", "09:00", "10:00", von: 100, nach: 110),
                            trade("TEST-B", "11:00", "12:00", von: 100, nach: 95)],
                           journal: ["TEST-A": Journalangaben(setup: "ohne Angabe", zustand: 3),
                                     "TEST-B": Journalangaben(zustand: 3)])
    let text = liste(try oktober(export))
    #expect(text.contains("| TEST-A | „ohne Angabe“ | – | 3/5 |"), "\(zeilen(text, mit: "3/5"))")
    #expect(text.contains("| TEST-B | ohne Angabe | – | 3/5 |"), "\(zeilen(text, mit: "3/5"))")
}

// MARK: G12 Kurslücken ohne Regelabschnitt

private func g12Trades() -> [Trade] {
    [trade("TEST-A", "09:00", "10:00", von: 100, nach: 110),
     trade("TEST-B", "14:00", "15:00", von: 100, nach: 120, symbol: "AAPL", waehrung: "USD")]
}

/// Konto ohne Regeln und ohne EZB-Kurse, Antwort in USD: B hat keinen Kurs am Schlusstag. Der Abschnitt der Regeln
/// entfällt; die Kurslücke steht trotzdem da (V3). Vorher stand sie nur im Abschnitt der Regeln.
@Test func r6G12TeilantwortOhneRegelnNenntDieKursluecke() throws {
    let text = Ausgabe.auswertung(try oktober(try datei(g12Trades(), kurs: false), waehrung: "USD"))
    #expect(text.contains("20,00"))
    #expect(!text.contains("## Eigene Handelsregeln"))
    #expect(text.contains("- Handelsregeln: keine in der App eingetragen."))
    #expect(text.contains("- Ohne EZB-Kurs am Schlusstag im Zeitraum: 1 Trades dieser Antwort, 0 weitere im Konto. "
        + "In den Summen des Kontos in EUR fehlen sie."), "\(zeilen(text, mit: "Kurs"))")
}

/// Dieselbe Datei, Antwort in EUR: Die Lücke liegt bei dem Trade, den die Antwort nicht zeigt.
@Test func r6G12TeilantwortInKontowaehrungNenntDieLueckeAusserhalb() throws {
    let text = Ausgabe.auswertung(try oktober(try datei(g12Trades(), kurs: false), waehrung: "EUR"))
    #expect(text.contains("- Ohne EZB-Kurs am Schlusstag im Zeitraum: 0 Trades dieser Antwort, 1 weitere im Konto. "
        + "In den Summen des Kontos in EUR fehlen sie."), "\(zeilen(text, mit: "Kurs"))")
}

/// Kontrolle: Mit einer Regel steht der Satz wie bisher einmal im Abschnitt der Regeln, mit seinem Zusatz zu den
/// Betragsgrenzen, und nicht noch einmal in der Datenlage.
@Test func r6G12MitRegelBleibtDerSatzImRegelabschnitt() throws {
    let export = try datei(g12Trades(), kurs: false, regeln: Handelsregeln(maxTradesJeTag: 5))
    let text = Ausgabe.auswertung(try oktober(export, waehrung: "USD"))
    #expect(text.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum: 1 Trades dieser Antwort, 0 weitere im Konto. "
        + "Sie zählen bei Anzahl und Verstößen mit; ihre Beträge fehlen an den Betragsgrenzen, etwa im Tagesverlust."),
            "\(zeilen(text, mit: "Kurs"))")
    #expect(text.components(separatedBy: "Ohne EZB-Kurs am Schlusstag im Zeitraum:").count == 2)
    #expect(!text.contains("In den Summen des Kontos in EUR fehlen sie."))
}

/// Kontrolle: Mit Kurs gibt es keine Lücke und keinen Satz; ebenso über das ganze Konto ohne `waehrung`.
@Test func r6G12OhneLueckeKeinSatz() throws {
    let mitKurs = Ausgabe.auswertung(try oktober(try datei(g12Trades()), waehrung: "USD"))
    #expect(!mitKurs.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum:"))
    let ganzesKonto = Ausgabe.auswertung(try oktober(try datei(g12Trades(), kurs: false)))
    #expect(!ganzesKonto.contains("Ohne EZB-Kurs am Schlusstag im Zeitraum:"))
}

/// Ohne `waehrung` und ohne Kurse steht die Antwort von selbst in fremder Währung, wenn das Konto keinen Trade in
/// seiner eigenen führt: EUR-Konto mit zwei Trades in USD. Auch auf diesem Weg nennt die Datenlage die Kurslücke
/// (Durchsicht zu Paket 7). Mit einem Trade in EUR bliebe die Antwort in EUR (`r6G12OhneLueckeKeinSatz`).
@Test func r6G12OhneAngabeInFremdwaehrungNenntDieKursluecke() throws {
    let trades = [trade("TEST-B", "14:00", "15:00", von: 100, nach: 120, symbol: "AAPL", waehrung: "USD"),
                  trade("TEST-C", "16:00", "17:00", von: 100, nach: 105, symbol: "AAPL", waehrung: "USD")]
    let anfrage = try oktober(try datei(trades, kurs: false))
    #expect(anfrage.konto.waehrung == "USD")
    #expect(!anfrage.waehrungGewaehlt)
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("- Ohne EZB-Kurs am Schlusstag im Zeitraum: 2 Trades dieser Antwort, 0 weitere im Konto. "
        + "In den Summen des Kontos in EUR fehlen sie."), "\(zeilen(text, mit: "Kurs"))")
}

// MARK: G13 Trade-Liste und Aufschlüsselung in fremder Währung

/// B in USD ohne Stop, Plan des Kontos 10 EUR, 1,25 USD je EUR.
private func g13Datei(mitStop: Bool = false) throws -> JournalExport {
    let b = trade("TEST-B", "14:00", "15:00", von: 100, nach: 120, symbol: "AAPL", waehrung: "USD",
                  stop: mitStop ? 90 : nil).mitGeplantemRisiko(10)
    return try datei([b])
}

/// Über das ganze Konto trägt der Trade 20 / 1,25 / 10 = 1,60 R aus dem Plan. In der Antwort in USD fehlt R; die
/// Trade-Liste sagt, dass das geplante Risiko auf die Kontowährung lautet und in dieser Antwort fehlt (V1). Vorher
/// stand dort nur „–“.
@Test func r6G13TradeListeInFremdwaehrungNenntDenFehlendenPlan() throws {
    let konto = liste(try oktober(try g13Datei()))
    #expect(konto.contains("1,60 R (angenommen)"), "\(zeilen(konto, mit: "TEST-B"))")
    #expect(!konto.contains("fehlt in dieser Antwort"))
    let usd = liste(try oktober(try g13Datei(), waehrung: "USD"))
    #expect(usd.contains("| 20,00 | – |"), "\(zeilen(usd, mit: "TEST-B"))")
    #expect(usd.contains(planSatz), "\(zeilen(usd, mit: "Risiko"))")
}

/// Dasselbe in der Aufschlüsselung: Die Spalte „Erw. R“ bleibt in USD leer, der Satz erklärt es. Nach Stunde
/// (Rechenkern), nach Setup (Journal) und nach Produktart.
@Test func r6G13AufschluesselungInFremdwaehrungNenntDenFehlendenPlan() throws {
    let usd = try oktober(try g13Datei(), waehrung: "USD")
    for merkmal in [Aufschluesselung.kern(.stunde), .journal(.setup), .produktart] {
        let text = Ausgabe.aufschluesselung(usd, nach: merkmal)
        #expect(text.contains(planSatz), "\(merkmal): \(zeilen(text, mit: "Risiko"))")
        #expect(text.components(separatedBy: planSatz).count == 2, "\(merkmal)")
    }
    let konto = try oktober(try g13Datei())
    for merkmal in [Aufschluesselung.kern(.stunde), .journal(.setup), .produktart] {
        #expect(!Ausgabe.aufschluesselung(konto, nach: merkmal).contains("fehlt in dieser Antwort"), "\(merkmal)")
    }
}

/// Kontrolle: Mit einem Stop hat der Trade auch in USD sein R (20 / 10 = 2 R); dann gibt es nichts zu erklären.
@Test func r6G13MitStopKeinSatz() throws {
    let usd = try oktober(try g13Datei(mitStop: true), waehrung: "USD")
    let text = liste(usd)
    #expect(text.contains("2,00 R"), "\(zeilen(text, mit: "TEST-B"))")
    #expect(!text.contains("fehlt in dieser Antwort"))
    #expect(!Ausgabe.aufschluesselung(usd, nach: .kern(.stunde)).contains("fehlt in dieser Antwort"))
}

/// Der Satz erklärt die Spalte R der gezeigten Trades. Kürzt `anzahl` die Liste auf den Trade mit Stop, gibt es
/// nichts zu erklären; mit dem zweiten Trade (ohne Stop, in USD ohne R) steht er da (Durchsicht zu Paket 7).
@Test func r6G13SatzGiltDenGezeigtenTrades() throws {
    let ohneStop = trade("TEST-B", "14:00", "15:00", von: 100, nach: 120, symbol: "AAPL", waehrung: "USD")
        .mitGeplantemRisiko(10)
    let mitStop = trade("TEST-C", "16:00", "17:00", von: 100, nach: 130, symbol: "AAPL", waehrung: "USD", stop: 90)
    let usd = try oktober(try datei([ohneStop, mitStop]), waehrung: "USD")
    let einer = Ausgabe.trades(usd, auswahl: .beste, muster: nil, anzahl: 1)
    #expect(einer.contains("| TEST-C |"), "\(zeilen(einer, mit: "TEST"))")
    #expect(!einer.contains("| TEST-B |"), "\(zeilen(einer, mit: "TEST"))")
    #expect(!einer.contains("fehlt in dieser Antwort"))
    let beide = Ausgabe.trades(usd, auswahl: .beste, muster: nil, anzahl: 2)
    #expect(beide.contains("| TEST-B |"), "\(zeilen(beide, mit: "TEST"))")
    #expect(beide.contains(planSatz), "\(zeilen(beide, mit: "Risiko"))")
}
