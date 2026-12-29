import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Achte ChatGPT-Prüfung vom 29.12.2026 (Stand ab68dc3), Befunde I2 und I10 im Abschnitt „Best-Exit“ der
/// Erweiterung (`hole_tiefenanalyse`) und die Nebenbeobachtung zu I11: Fehlt jedem Trade der EZB-Kurs am Schlusstag,
/// nennt die Erweiterung die Kurslücke, statt „keine Trades“ zu sagen. Jeder Test `r8I<Nr>…` ohne „Kontrolle“ im
/// Namen war vor der Korrektur rot; Kontrollen (Name endet auf „Kontrolle“) prüfen den Fall daneben, der schon
/// stimmte und wörtlich bleibt. Nur erfundene Daten. I11 selbst betrifft die App (`RundeAchtSaetzeAppTests`).

private let r8Utc = TimeZone(identifier: "UTC")!
private let r8Erstellt = ISO8601DateFormatter().date(from: "2026-12-20T20:00:00Z")!
private func r8Zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

/// Kauf von einem Stück, eine Minute gehalten, ohne Kosten.
private func r8Kauf(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, stop: Decimal? = nil,
                    symbol: String, waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: r8Zeit(auf), closeTime: r8Zeit(zu), openPrice: von,
          closePrice: nach, stopLoss: stop, profit: nach - von, waehrung: waehrung)
}

/// Eine Minutenkerze ab Einstieg mit den genannten vier Kursen.
private func r8Kerze(_ t: Trade, hoch: Decimal, tief: Decimal) -> Zeitkerze {
    Zeitkerze(beginn: t.openTime, dauer: 60, open: t.openPrice, high: hoch, low: tief, close: t.closePrice)
}

private func r8Zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

/// Die Datei, wie die Erweiterung sie liest: einmal durch JSON und mit der Tageslage des Nutzers.
private func r8Gelesen(_ datei: JournalExport) throws -> JournalExport {
    let daten = try datei.json()
    return try JournalExport.lese(daten).mitTageslage()
}

// MARK: I2 Best-Exit ohne den Trade in fremder Währung mit Stop und ohne EZB-Kurs

/// EUR-Konto am 15.10.2026 (UTC), je ein Stück, Kosten 0, beide mit Stop und mit Minutenkerze:
/// ETH in EUR 10:00 bis 10:01, 2.000 auf 2.010, Stop 1.990: +10 gegen 10 Risiko, +1 R. Kerze 2.000/2.010/2.000/2.010.
/// BTC in USD 11:00 bis 11:01, 60.000 auf 59.800, Stop 59.900: −200 gegen 100 Risiko, −2 R. Kerze
/// 60.000/60.000/59.800/59.800. In der Datei steht ein Kurs von 1,25 USD je Euro am Tag `kurstag`: Vom 15.10. gilt er
/// für BTC, vom 09.10. liegt er sechs Tage zurück und gilt nicht mehr (höchstens fünf).
/// Best-Exit je Trade rechnet wie die App (`ExportOrdner.bestExits`): aus der Fassung für R
/// (`Waehrungsangleich.fuerR`), in der ein Trade mit Risiko aus einem Stop roh bleibt, mit und ohne Kurs.
private func r8I2Datei(kurstag: String) throws -> JournalExport {
    try r8Datei(kurstag: kurstag, trades: [r8I2Eth, r8I2Btc])
}

private let r8I2Eth = r8Kauf("TEST-ETH", "2026-10-15T10:00:00", "2026-10-15T10:01:00", von: 2000, nach: 2010,
                             stop: 1990, symbol: "ETH", waehrung: "EUR")
private let r8I2Btc = r8Kauf("TEST-BTC", "2026-10-15T11:00:00", "2026-10-15T11:01:00", von: 60000, nach: 59800,
                             stop: 59900, symbol: "BTC", waehrung: "USD")

/// Dieselbe Datei mit den genannten Trades; jeder bekommt eine Minutenkerze von seinem tieferen bis zu seinem höheren
/// Kurs. Ein Trade, für den der Kern keinen Best-Exit rechnet (kein R), steht mit Ausstiegsanalyse ohne Best-Exit da.
private func r8Datei(kurstag: String, trades: [Trade]) throws -> JournalExport {
    var kerzen: [String: Zeitkerze] = [:]
    for t in trades {
        kerzen[t.id] = r8Kerze(t, hoch: max(t.openPrice, t.closePrice), tief: min(t.openPrice, t.closePrice))
    }
    let tag = try #require(Journaltag(kurstag))
    let usd = Decimal(string: "1.25")!
    let kurse = Referenzkurse(kurse: [tag: ["USD": usd]])
    let fuerR = Waehrungsangleich(trades, kontowaehrung: "EUR", kurse: kurse).fuerR(trades)
    var analysen: [JournalExport.Ausstieg] = []
    for (roh, r) in zip(trades, fuerR) {
        let kerze = try #require(kerzen[roh.id])
        let analyse = try #require(Ausstiegsanalyse(trade: roh, kerzen: [kerze]))
        analysen.append(JournalExport.Ausstieg(analyse, bestExit: BestExit(trade: r, kerzen: [kerze])))
    }
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         ausstieg: analysen)
    let datei = JournalExport(konten: [konto], zeitzone: r8Utc, erstellt: r8Erstellt,
                              referenzkurse: [JournalExport.Tageskurse(tag: tag, kurse: ["USD": usd])])
    return try r8Gelesen(datei)
}

/// `hole_tiefenanalyse` für Oktober ohne `waehrung`, der USD-Kurs ist sechs Tage alt. Die App nimmt für Best-Exit
/// die Trades aus `Waehrungsangleich.fuerR` (`AppModell.tradesFuerR`): BTC behält sein R aus dem Stop, die Karte
/// zählt zwei Trades, tatsächlich +1 R − 2 R = −1 R. Soll des Berichts: dieselben zwei Trades in der Erweiterung.
/// Am Stand ab68dc3 nimmt der Abschnitt die Trades der Geldsummen (ohne BTC): „Summe 1,00 R … aus 1 Trades“.
@Test func r8I2BestExitZaehltStopTradeOhneEZBKurs() throws {
    let export = try r8I2Datei(kurstag: "2026-10-09")
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    // Voraussetzungen des Falls: Die Antwort rechnet in EUR, BTC hat keinen Kurs, und die App hat seinen Best-Exit
    // trotzdem in die Datei geschrieben (R aus dem Stop, −2 R).
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-BTC"])
    let gezeigt: [String] = anfrage.konto.trades.map { $0.id }
    #expect(gezeigt == ["TEST-ETH"])
    let inDerDatei: Decimal? = anfrage.konto.ausstiegJeTrade["TEST-BTC"]?.bestExit?.tatsaechlichR
    #expect(inDerDatei == -2)
    let antwort = Ausgabe.tiefenanalyse(anfrage)
    let zeile = r8Zeilen(antwort, mit: "Tatsächlich:")
    #expect(antwort.contains("## Best-Exit (feste Ziele in R gegen den tatsächlichen Ausstieg)"))
    #expect(zeile.contains("aus 2 Trades"), "Best-Exit: \(zeile)")
    #expect(zeile.contains("Tatsächlich: Summe -1,00 R"), "Best-Exit: \(zeile)")
    #expect(antwort.contains("Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen."), "\(r8Zeilen(antwort, mit: "Ausgelassen"))")
    // 1 R steht bei BTC in USD: keine Beträge, wie auf der Karte der App.
    #expect(!antwort.contains("Betrag in"), "\(r8Zeilen(antwort, mit: "Differenz R"))")
    // Der Abschnitt nennt einen Trade mehr als der Kopf und die übrigen Abschnitte; ein Satz sagt, warum.
    #expect(antwort.contains(r8I2Satz(1)), "\(r8Zeilen(antwort, mit: "EZB-Kurs"))")
    // Die übrigen Abschnitte bleiben bei den Trades mit Kurs.
    #expect(antwort.contains("| Trades mit R | 1 von 1 |"), "\(r8Zeilen(antwort, mit: "Trades mit R"))")
}

/// Satz am Abschnitt „Best-Exit“, wenn er Trades ohne EZB-Kurs mitzählt, für ein EUR-Konto.
private func r8I2Satz(_ anzahl: Int) -> String {
    "Hier zählen \(anzahl) Trades des Zeitraums ohne EZB-Kurs am Schlusstag mit, die in den Summen dieser Antwort "
        + "fehlen (siehe Kopf): R ist ein Verhältnis in der Währung des Trades und braucht keinen Kurs. Ohne Risiko aus "
        + "einem Stop stehen sie unter „ohne R“, weil das geplante Risiko in EUR steht. Die Karte „Best-Exit“ der App "
        + "rechnet ebenso."
}

/// Ein Trade in USD ohne Stop mit geplantem Risiko und ohne EZB-Kurs: Sein Plan steht in EUR, ohne Kurs gibt es kein
/// R (`Waehrungsangleich.fuerR`). Die Karte der App zählt ihn als „ohne Risiko“, der Abschnitt der Erweiterung als
/// „ohne R“: ausgewertet ist nur ETH (+1 R). Vorher kam er im Abschnitt nicht vor: „Ausgelassen: 0 ohne R“.
@Test func r8I2PlanTradeOhneEZBKursZaehltAlsOhneR() throws {
    let plan = r8Kauf("TEST-SOL", "2026-10-15T12:00:00", "2026-10-15T12:01:00", von: 100, nach: 105, symbol: "SOL",
                      waehrung: "USD").mitGeplantemRisiko(10)
    let export = try r8Datei(kurstag: "2026-10-09", trades: [r8I2Eth, plan])
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-SOL"])
    // Voraussetzung des Falls: Die App hat Kerzen für den Trade, aber keinen Best-Exit geschrieben.
    let eintrag = try #require(anfrage.konto.ausstiegJeTrade["TEST-SOL"])
    let ohneBestExit: Bool = eintrag.bestExit == nil
    #expect(ohneBestExit)
    let antwort = Ausgabe.tiefenanalyse(anfrage)
    let zeile = r8Zeilen(antwort, mit: "Tatsächlich:")
    #expect(zeile.contains("Tatsächlich: Summe 1,00 R, Ø 1,00 R aus 1 Trades"), "Best-Exit: \(zeile)")
    #expect(antwort.contains("Ausgelassen: 1 ohne R, 0 ohne Minutenkerzen."), "\(r8Zeilen(antwort, mit: "Ausgelassen"))")
    #expect(antwort.contains(r8I2Satz(1)), "\(r8Zeilen(antwort, mit: "EZB-Kurs"))")
}

/// Kontrolle: Mit einem Kurs am Schlusstag steht BTC in den Trades der Antwort und im Best-Exit: zwei Trades,
/// tatsächlich −1 R. Beträge gibt es nicht, weil 1 R bei BTC in USD steht.
@Test func r8I2MitEZBKursZweiTradesKontrolle() throws {
    let export = try r8I2Datei(kurstag: "2026-10-15")
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(anfrage.ohneKurs.isEmpty)
    let antwort = Ausgabe.tiefenanalyse(anfrage)
    let zeile = r8Zeilen(antwort, mit: "Tatsächlich:")
    #expect(zeile.contains("aus 2 Trades"), "Best-Exit: \(zeile)")
    #expect(zeile.contains("Tatsächlich: Summe -1,00 R"), "Best-Exit: \(zeile)")
    #expect(!antwort.contains("Betrag in"), "\(r8Zeilen(antwort, mit: "Differenz R"))")
    // Ohne Kurslücke steht kein Satz dazu am Abschnitt.
    #expect(!antwort.contains("Hier zählen"), "\(r8Zeilen(antwort, mit: "Hier zählen"))")
}

/// Kontrolle: Derselbe Stand ohne gültigen Kurs, gefragt mit `waehrung=USD`. Die Teilantwort wertet BTC aus seinem
/// Stop aus (−2 R aus einem Trade): Der Eintrag steht in der Datei, und ein R aus dem Stop braucht keinen Kurs. Der
/// Kopf der Antwort ohne `waehrung` nennt den Trade als nicht in ihren Summen enthalten.
@Test func r8I2TeilantwortInUSDWertetDenTradeAusKontrolle() throws {
    let export = try r8I2Datei(kurstag: "2026-10-09")
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: export)
    let antwort = Ausgabe.tiefenanalyse(usd)
    let zeile = r8Zeilen(antwort, mit: "Tatsächlich:")
    #expect(zeile.contains("aus 1 Trades"), "Best-Exit: \(zeile)")
    #expect(zeile.contains("Tatsächlich: Summe -2,00 R"), "Best-Exit: \(zeile)")
    // Die Teilantwort zeigt den Trade selbst: kein Satz über Trades, die in ihren Summen fehlen.
    #expect(!antwort.contains("Hier zählen"), "\(r8Zeilen(antwort, mit: "Hier zählen"))")
    let ohneWahl = try Anfrage.lies(["monat": "2026-10"], export: export)
    let kopf = Ausgabe.tiefenanalyse(ohneWahl)
    #expect(kopf.contains("USD: 1 Trades, davon 1 im Zeitraum"), "\(r8Zeilen(kopf, mit: "Konto "))")
}

// MARK: I10 Abschnitt Best-Exit, wenn der einzige Trade des Zeitraums keine Minutenkerzen hat

/// Trade ohne Stop mit geplantem Risiko 10 EUR, eine Minute lang: 100 auf 101, also 0,1 R und 10 Punkte für 1 R.
private func r8I10Trade(_ id: String, um iso: String, bis ende: String) -> Trade {
    r8Kauf(id, iso, ende, von: 100, nach: 101, symbol: "BEISPIEL-\(id)").mitGeplantemRisiko(10)
}

/// Export eines EUR-Kontos mit N am 10.11.2026 und X am 09.12.2026. Für die Trades in `mitKerzen` hat die App eine
/// Ausstiegsanalyse und Best-Exit geschrieben (Kerze 100/102/99/101); die übrigen stehen ohne Kerzen da.
private func r8I10Datei(mitKerzen ids: [String]) throws -> JournalExport {
    let n = r8I10Trade("N", um: "2026-11-10T09:00:00", bis: "2026-11-10T09:01:00")
    let x = r8I10Trade("X", um: "2026-12-09T09:00:00", bis: "2026-12-09T09:01:00")
    var analysen: [JournalExport.Ausstieg] = []
    for t in [n, x] where ids.contains(t.id) {
        let kerzen = [r8Kerze(t, hoch: 102, tief: 99)]
        let analyse = try #require(Ausstiegsanalyse(trade: t, kerzen: kerzen))
        analysen.append(JournalExport.Ausstieg(analyse, bestExit: BestExit(trade: t, kerzen: kerzen)))
    }
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [n, x],
                                         ausstieg: analysen)
    return try r8Gelesen(JournalExport(konten: [konto], zeitzone: r8Utc, erstellt: r8Erstellt))
}

/// Der Abschnitt „Best-Exit“ der Tiefenanalyse für die Trades des Zeitraums, als ein Text.
private func r8I10Abschnitt(_ anfrage: Anfrage) -> String {
    let trades = anfrage.bericht().auswertung.trades
    return anfrage.bestExitAbschnitt(trades).joined(separator: "\n")
}

/// Die App hat Kerzen für X im Dezember, für N im November keine. Antwort über den November: N hat ein R und einen
/// Kursabstand, es fehlen nur die Minutenkerzen: 0 ausgewertet, 0 ohne R, 1 ohne Minutenkerzen. V14: „Ist kein Trade
/// ausgewertet, stehen die Gründe trotzdem da, in App und Erweiterung“; die Karte der App nennt in diesem Fall
/// „0 Trades ausgewertet, 0 ohne Risiko, 1 ohne Kurse.“ Am Stand ab68dc3 war der Abschnitt der Erweiterung leer,
/// und der Test der siebten Prüfung verlangte das (jetzt `r7H19OhneKerzenImZeitraumStehtDerGrundKontrolle`).
@Test func r8I10OhneKerzenImZeitraumStehtDerGrund() throws {
    let export = try r8I10Datei(mitKerzen: ["X"])
    let november = try Anfrage.lies(["monat": "2026-11"], export: export)
    // Voraussetzungen des Falls: Die Antwort zeigt nur N, N fällt aus keinem anderen Grund aus, und die Datei trägt
    // Analysen (für X), aber keine für N.
    let imZeitraum: [Trade] = november.bericht().auswertung.trades
    let gezeigt: [String] = imZeitraum.map { $0.id }
    #expect(gezeigt == ["N"])
    let ohneGrund: Int = imZeitraum.filter { BestExit.ausschluss($0) == nil }.count
    #expect(ohneGrund == 1)
    let eintraege: [String] = (november.konto.ausstieg ?? []).map { $0.tradeID }
    #expect(eintraege == ["X"])
    let text = r8I10Abschnitt(november)
    let lage = text.isEmpty ? "leer" : text
    #expect(text.contains("## Best-Exit (feste Ziele in R gegen den tatsächlichen Ausstieg)"), "Abschnitt: \(lage)")
    #expect(text.contains("Kein Trade des Zeitraums ausgewertet. Ausgelassen: 0 ohne R, 1 ohne Minutenkerzen."),
            "Abschnitt: \(lage)")
    #expect(!text.contains("| Ziel |"), "Abschnitt: \(lage)")
    // Derselbe Satz steht in der ganzen Antwort des Werkzeugs.
    let antwort = Ausgabe.tiefenanalyse(november)
    #expect(antwort.contains("Kein Trade des Zeitraums ausgewertet."), "\(r8Zeilen(antwort, mit: "Ausgelassen"))")
}

/// Kontrolle: Der Dezember mit Kerzen für X trägt die Tabelle aus einem Trade. Und ein Konto, für das die App gar
/// keine Analyse geschrieben hat (wer keine Minutenkerzen nutzt), bekommt den Abschnitt in keinem Monat: Diese
/// Grenze (`konto.ausstieg == nil`) hat die Korrektur von I10 nicht verschoben.
@Test func r8I10MitKerzenUndGanzOhneAnalysenKontrolle() throws {
    let export = try r8I10Datei(mitKerzen: ["X"])
    let dezember = try Anfrage.lies(["monat": "2026-12"], export: export)
    let mitTabelle = r8I10Abschnitt(dezember)
    #expect(mitTabelle.contains("aus 1 Trades"), "\(r8Zeilen(mitTabelle, mit: "Tatsächlich"))")
    #expect(mitTabelle.contains("Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen."),
            "\(r8Zeilen(mitTabelle, mit: "Ausgelassen"))")

    let ohneAnalysen = try r8I10Datei(mitKerzen: [])
    let november = try Anfrage.lies(["monat": "2026-11"], export: ohneAnalysen)
    let keineEintraege: Bool = november.konto.ausstieg == nil
    #expect(keineEintraege)
    let leer = r8I10Abschnitt(november)
    #expect(leer.isEmpty, "Abschnitt: \(leer)")
    let antwort = Ausgabe.tiefenanalyse(november)
    #expect(!antwort.contains("## Best-Exit"))
}

// MARK: Nebenbeobachtung zu I11: Jedem Trade fehlt der EZB-Kurs

/// EUR-Konto mit dem einen Trade BTC in USD (Stop, Minutenkerze, −2 R) und einem Kurs vom 09.10.2026, der am
/// Schlusstag 15.10. sechs Tage alt ist und nicht mehr gilt.
private func r8LueckeDatei() throws -> JournalExport {
    try r8Datei(kurstag: "2026-10-09", trades: [r8I2Btc])
}

/// Fehler von `Anfrage.lies`, `nil` ohne Fehler.
private func r8Fehler(_ argumente: [String: String], _ export: JournalExport) -> AnfrageFehler? {
    do {
        _ = try Anfrage.lies(argumente, export: export)
        return nil
    } catch {
        return error as? AnfrageFehler
    }
}

/// `hole_tiefenanalyse` für Oktober ohne `waehrung`: Der einzige Trade des Zeitraums hat keinen gültigen Kurs, in
/// den Summen steht keiner. Der Satz nennt die Kurslücke mit ihrer Zahl und den Weg zum Trade; vorher stand dort
/// „Keine Trades im Zeitraum.“, während der Kopf derselben Antwort den Trade nannte. Best-Exit rechnet ihn in R wie
/// die Karte der App (I2): ein Trade, −2 R.
@Test func r8I11TiefenanalyseNenntDieKurslueckeStattKeineTrades() throws {
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: try r8LueckeDatei())
    #expect(anfrage.konto.trades.isEmpty)
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-BTC"])
    let antwort = Ausgabe.tiefenanalyse(anfrage)
    #expect(!antwort.contains("Keine Trades im Zeitraum."), "\(r8Zeilen(antwort, mit: "Keine Trades"))")
    #expect(antwort.contains("Kein Trade im Zeitraum hat einen EZB-Kurs am Schlusstag (1 Trades ohne Kurs): Sie lassen "
        + "sich nicht in EUR umrechnen und fehlen in den Summen, deshalb gibt es hier keine Kennzahlen. Abfragen mit "
        + "waehrung=USD."), "\(r8Zeilen(antwort, mit: "EZB-Kurs"))")
    // Kennzahlen in Geld gibt es keine, Best-Exit in R schon.
    #expect(!antwort.contains("## Ergebnis in R"))
    #expect(!antwort.contains("## Leistungsscore"))
    let zeile = r8Zeilen(antwort, mit: "Tatsächlich:")
    #expect(zeile.contains("Tatsächlich: Summe -2,00 R, Ø -2,00 R aus 1 Trades"), "Best-Exit: \(zeile)")
    #expect(antwort.contains(r8I2Satz(1)), "\(r8Zeilen(antwort, mit: "Hier zählen"))")
}

/// Kontrolle: Ein Zeitraum ganz ohne Trades behält seinen Satz wörtlich. Im November liegt kein Trade, auch keiner
/// ohne Kurs; einen Abschnitt „Best-Exit“ gibt es dort nicht.
@Test func r8I11ZeitraumOhneTradesBehaeltDenSatzKontrolle() throws {
    let november = try Anfrage.lies(["monat": "2026-11"], export: try r8LueckeDatei())
    let antwort = Ausgabe.tiefenanalyse(november)
    #expect(antwort.hasSuffix("\nKeine Trades im Zeitraum."), "\(r8Zeilen(antwort, mit: "Trade"))")
    #expect(!antwort.contains("EZB-Kurs am Schlusstag ("))
    #expect(!antwort.contains("## Best-Exit"))
}

/// Ohne Zeitraum sucht die Anfrage den letzten Monat mit Trades in den Summen. Gibt es keinen, weil jedem Trade des
/// Kontos der EZB-Kurs fehlt, nennt die Meldung die Kurslücke, die Zahl der Trades und den Weg. Vorher: „KEINE
/// TRADES: … noch keine abgeschlossenen Trades exportiert.“
@Test func r8I11OhneZeitraumNenntDieMeldungDieKursluecke() throws {
    let export = try r8LueckeDatei()
    let name = export.bezeichnung(export.konten[0])
    let fehler = try #require(r8Fehler([:], export))
    #expect(fehler == AnfrageFehler.keinTradeMitKurs(name, 1, "EUR", ["USD"]))
    let text = fehler.text
    #expect(text == "KEIN TRADE MIT EZB-KURS: Für \(name) sind 1 abgeschlossene Trades exportiert, aber keiner hat "
        + "einen EZB-Kurs am Schlusstag. Sie lassen sich nicht in EUR umrechnen und stehen in keiner Summe. Abfragen "
        + "mit waehrung=USD.", "\(text)")
    #expect(!text.contains("noch keine abgeschlossenen Trades"))
    // Der genannte Weg führt zum Trade: Mit `waehrung=USD` gibt es eine Antwort über den Oktober.
    let usd = try Anfrage.lies(["waehrung": "USD"], export: export)
    let gezeigt: [String] = usd.konto.trades.map { $0.id }
    #expect(gezeigt == ["TEST-BTC"])
}

/// Kontrolle: Ein Konto ganz ohne Trades behält seine Meldung wörtlich, und mit einem Kurs am Schlusstag gibt es
/// ohne Zeitraum keinen Fehler, sondern den letzten Monat mit Trades.
@Test func r8I11KontoOhneTradesBehaeltDieMeldungKontrolle() throws {
    let leer = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [])
    let export = JournalExport(konten: [leer], zeitzone: r8Utc, erstellt: r8Erstellt)
    let name = export.bezeichnung(export.konten[0])
    let fehler = try #require(r8Fehler([:], export))
    #expect(fehler == AnfrageFehler.keineTrades(name))
    #expect(fehler.text == "KEINE TRADES: Für \(name) sind noch keine abgeschlossenen Trades exportiert.")

    let mitKurs = try r8Datei(kurstag: "2026-10-15", trades: [r8I2Btc])
    let ohneFehler: Bool = r8Fehler([:], mitKurs) == nil
    #expect(ohneFehler)
    let anfrage = try Anfrage.lies([:], export: mitKurs)
    #expect(anfrage.vorgabe == "Kein Zeitraum angegeben, daher der letzte Monat mit Trades.")
    let antwort = Ausgabe.tiefenanalyse(anfrage)
    #expect(!antwort.contains("Kein Trade im Zeitraum hat einen EZB-Kurs"))
    #expect(!antwort.contains("Hier zählen"))
}
