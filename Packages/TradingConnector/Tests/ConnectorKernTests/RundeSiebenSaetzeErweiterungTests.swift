import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (Stand 9ca0096), Befunde H19 und H22 in den Texten der Erweiterung: Der
/// Abschnitt „Best-Exit“ steht mit den Gründen da, auch wenn kein Trade ausgewertet ist, und die Prop-Firm-Zeile
/// sagt „nicht geprüft“, wenn in der Antwort über das ganze Konto jedem Trade des Zeitraums der EZB-Kurs fehlt.
/// Jeder Test `r7H<Nr>…` war am Stand 9ca0096 rot; Kontrollen (Name endet auf „Kontrolle“) prüfen den Fall
/// daneben. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-20T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, symbol: String = "SAP",
                   waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, profit: nach - von, waehrung: waehrung)
}

private func zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

/// Die Datei, wie die Erweiterung sie liest: einmal durch JSON und mit der Tageslage des Nutzers.
private func gelesen(_ datei: JournalExport) throws -> JournalExport {
    let daten = try datei.json()
    return try JournalExport.lese(daten).mitTageslage()
}

// MARK: H19 Best-Exit ohne einen ausgewerteten Trade

/// Trade ohne Stop, eine Minute lang; mit `plan` trägt er ein geplantes Risiko von 10 EUR.
private func h19Trade(_ id: String, um iso: String, bis ende: String, von: Decimal, nach: Decimal,
                      plan: Bool = true) -> Trade {
    let roh = trade(id, iso, ende, von: von, nach: nach, symbol: "BEISPIEL-\(id)")
    return plan ? roh.mitGeplantemRisiko(10) : roh
}

/// Eine Minutenkerze ab Einstieg, je einen Punkt über und unter Einstieg und Ausstieg.
private func h19Kerze(_ t: Trade) -> Zeitkerze {
    Zeitkerze(beginn: t.openTime, dauer: 60, open: t.openPrice, high: max(t.openPrice, t.closePrice) + 1,
              low: min(t.openPrice, t.closePrice) - 1, close: t.closePrice)
}

/// Export eines EUR-Kontos. Für die Trades in `mitKerzen` hat die App eine Ausstiegsanalyse geschrieben, dazu
/// Best-Exit, wo der Kern einen rechnet; die übrigen stehen ohne Kerzen da.
private func h19Datei(_ trades: [Trade], mitKerzen: [Trade]) throws -> JournalExport {
    var analysen: [JournalExport.Ausstieg] = []
    for t in mitKerzen {
        let kerzen = [h19Kerze(t)]
        let analyse = try #require(Ausstiegsanalyse(trade: t, kerzen: kerzen))
        analysen.append(JournalExport.Ausstieg(analyse, bestExit: BestExit(trade: t, kerzen: kerzen)))
    }
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         ausstieg: analysen)
    return try gelesen(JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt))
}

/// Der Abschnitt „Best-Exit“ der Tiefenanalyse (`hole_tiefenanalyse`) für die Trades des Zeitraums, als ein Text.
private func h19Abschnitt(_ anfrage: Anfrage) -> String {
    let trades = anfrage.bericht().auswertung.trades
    return anfrage.bestExitAbschnitt(trades).joined(separator: "\n")
}

/// Nur Y: 101 auf 101, Plan 10 EUR, Minutenkerze 101/102/100/101 vorhanden. 0 R ist definiert, ein Kursabstand für
/// 1 R nicht: 0 ausgewertet, 0 ohne R, 0 ohne Minutenkerzen, 1 ohne Kursbewegung. Der Abschnitt nennt den Grund und
/// trägt keine Tabelle. Am Stand 9ca0096 fehlte er, der Grund stand nirgends.
@Test func r7H19AusschlussgrundStehtAuchOhneAusgewertetenTrade() throws {
    let y = h19Trade("Y", um: "2026-12-09T10:00:00", bis: "2026-12-09T10:01:00", von: 101, nach: 101)
    let grund: BestExit.Ausschluss? = BestExit.ausschluss(y)
    #expect(grund == .ohneAbstand)
    let export = try h19Datei([y], mitKerzen: [y])
    let anfrage = try Anfrage.lies(["monat": "2026-12"], export: export)
    // Voraussetzung des Falls: Die App hat für Y Kerzen geschrieben, aber keinen Best-Exit.
    let analysen: [JournalExport.Ausstieg] = anfrage.konto.ausstieg ?? []
    #expect(analysen.count == 1)
    let mitBestExit: Int = analysen.filter { $0.bestExit != nil }.count
    #expect(mitBestExit == 0)
    let text = h19Abschnitt(anfrage)
    let gezeigt = text.isEmpty ? "leer" : text
    #expect(text.contains("## Best-Exit (feste Ziele in R gegen den tatsächlichen Ausstieg)"), "Abschnitt: \(gezeigt)")
    #expect(text.contains("Kein Trade des Zeitraums ausgewertet. Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen. "
        + "1 weitere ohne Kursbewegung: Aus dem geplanten Risiko lässt sich dort kein Kursabstand für 1 R bestimmen."),
            "Abschnitt: \(gezeigt)")
    #expect(!text.contains("| Ziel |"), "Abschnitt: \(gezeigt)")
    #expect(!text.contains("Tatsächlich:"), "Abschnitt: \(gezeigt)")
    // Derselbe Abschnitt steht in der ganzen Antwort des Werkzeugs.
    let antwort = Ausgabe.tiefenanalyse(anfrage)
    #expect(antwort.contains("Kein Trade des Zeitraums ausgewertet."), "\(zeilen(antwort, mit: "Ausgelassen"))")
}

/// Kontrolle: X (100 auf 101) neben Y. X wird ausgewertet, Y steht mit seinem Grund daneben: 1 + 0 + 1 + 0 = 2.
@Test func r7H19MitEinemAusgewertetenTradeKontrolle() throws {
    let x = h19Trade("X", um: "2026-12-09T09:00:00", bis: "2026-12-09T09:01:00", von: 100, nach: 101)
    let y = h19Trade("Y", um: "2026-12-09T10:00:00", bis: "2026-12-09T10:01:00", von: 101, nach: 101)
    let export = try h19Datei([x, y], mitKerzen: [x, y])
    let anfrage = try Anfrage.lies(["monat": "2026-12"], export: export)
    let text = h19Abschnitt(anfrage)
    #expect(text.contains("## Best-Exit"))
    #expect(text.contains("Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen. 1 weitere ohne Kursbewegung"),
            "\(zeilen(text, mit: "Ausgelassen"))")
    #expect(text.contains("aus 1 Trades"), "\(zeilen(text, mit: "Tatsächlich"))")
    #expect(!text.contains("Kein Trade des Zeitraums ausgewertet"))
}

/// Jeder Grund wird gezählt: W ohne Stop und ohne Plan hat Kerzen (ohne R), Z mit Plan und Kursbewegung hat keine
/// (ohne Minutenkerzen). Kein Trade ist ausgewertet, der Abschnitt nennt beide Zahlen.
@Test func r7H19OhneRUndOhneKerzenStehenMitIhrerZahl() throws {
    let w = h19Trade("W", um: "2026-12-09T12:00:00", bis: "2026-12-09T12:01:00", von: 100, nach: 103, plan: false)
    let z = h19Trade("Z", um: "2026-12-09T11:00:00", bis: "2026-12-09T11:01:00", von: 100, nach: 102)
    let export = try h19Datei([w, z], mitKerzen: [w])
    let anfrage = try Anfrage.lies(["monat": "2026-12"], export: export)
    let text = h19Abschnitt(anfrage)
    #expect(text.contains("Kein Trade des Zeitraums ausgewertet. Ausgelassen: 1 ohne R, 1 ohne Minutenkerzen."),
            "\(zeilen(text, mit: "Ausgelassen"))")
    #expect(!text.contains("ohne Kursbewegung"))
}

/// Kontrolle: Hat die App für keinen Trade des Zeitraums Kerzen geschrieben, das Konto aber Analysen, steht der
/// Abschnitt mit dem Grund da. N liegt im November ohne Kerzen, X im Dezember mit Kerzen: Die Antwort über den
/// November nennt „1 ohne Minutenkerzen“ ohne Tabelle, die über den Dezember trägt die Tabelle.
/// Bis zur achten ChatGPT-Prüfung (29.12.2026, I10) hielt dieser Test fest, dass der Abschnitt im November wegbleibt
/// (`r7H19OhneKerzenImZeitraumBleibtDerAbschnittWegKontrolle`); die Karte der App nennt in der Lage die Gründe, und
/// die Erweiterung tut es jetzt auch. Ein Konto ganz ohne Analysen bekommt den Abschnitt weiter nicht
/// (`r8I10MitKerzenUndGanzOhneAnalysenKontrolle`).
@Test func r7H19OhneKerzenImZeitraumStehtDerGrundKontrolle() throws {
    let n = h19Trade("N", um: "2026-11-10T09:00:00", bis: "2026-11-10T09:01:00", von: 100, nach: 101)
    let x = h19Trade("X", um: "2026-12-09T09:00:00", bis: "2026-12-09T09:01:00", von: 100, nach: 101)
    let export = try h19Datei([n, x], mitKerzen: [x])
    let november = try Anfrage.lies(["monat": "2026-11"], export: export)
    let gezeigt: [String] = november.bericht().auswertung.trades.map { $0.id }
    #expect(gezeigt == ["N"])
    let ohne = h19Abschnitt(november)
    #expect(ohne.contains("Kein Trade des Zeitraums ausgewertet. Ausgelassen: 0 ohne R, 1 ohne Minutenkerzen."),
            "Abschnitt: \(ohne)")
    #expect(!ohne.contains("| Ziel |"), "Abschnitt: \(ohne)")
    let dezember = try Anfrage.lies(["monat": "2026-12"], export: export)
    #expect(h19Abschnitt(dezember).contains("aus 1 Trades"))
}

// MARK: H22 Prop-Firm-Zeile bei vollständiger Kurslücke

/// EUR-Konto mit Prop-Firm-Regeln (Start 1.000, Tagesgrenze 50). T in USD am 15.10.2026 von 13:00 bis 14:00 UTC,
/// 100 auf 90 (−10 USD); mit `zweiter` dazu U in USD am 01.10.2026, 100 auf 95. In der Datei steht ein Kurs von
/// 1,25 USD je Euro am Tag `kurstag`: Vom 15.10. gilt er für T, vom 09.10. liegt er sechs Tage zurück und gilt nicht
/// mehr (höchstens fünf). Für U am 01.10. gilt keiner von beiden.
private func h22Datei(kurstag: String, zweiter: Bool = false) throws -> JournalExport {
    let t = trade("TEST-T", "2026-10-15T13:00:00", "2026-10-15T14:00:00", von: 100, nach: 90, symbol: "AAPL",
                  waehrung: "USD")
    let u = trade("TEST-U", "2026-10-01T13:00:00", "2026-10-01T14:00:00", von: 100, nach: 95, symbol: "AAPL",
                  waehrung: "USD")
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 1000, zeitzone: "UTC", maxTagesverlust: 50)
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: zweiter ? [u, t] : [t], regeln: Handelsregeln(propFirm: firma))
    let tag = try #require(Journaltag(kurstag))
    let kurse = [JournalExport.Tageskurse(tag: tag, kurse: ["USD": Decimal(string: "1.25")!])]
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, referenzkurse: kurse)
    return try gelesen(datei)
}

/// `hole_auswertung` ohne `waehrung`, der einzige Trade des Zeitraums hat keinen gültigen Kurs. An den Grenzen der
/// Firma ist nichts geprüft (V3): Die Zeile sagt „nicht geprüft“ wie die Challenge-Karte der App (V11) und nennt die
/// Zahl der Trades ohne Kurs. Am Stand 9ca0096: „Prop-Firm-Regeln: kein Verstoß im Zeitraum (0 Trades geprüft).“
@Test func r7H22PropFirmZeileSagtNichtGeprueftBeiVollstaendigerKursluecke() throws {
    let export = try h22Datei(kurstag: "2026-10-09")
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    // Voraussetzung des Falls: Antwort über das ganze Konto in EUR, kein Trade mit Betrag, einer ohne Kurs.
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-T"])
    #expect(anfrage.konto.trades.isEmpty)
    let teil: Bool = anfrage.teilantwort
    #expect(!teil)
    let bericht = anfrage.bericht()
    let zeile = try #require(anfrage.propFirmzeile(bericht))
    #expect(zeile == "Prop-Firm-Regeln: nicht geprüft. Kein Trade im Zeitraum hat einen EZB-Kurs am Schlusstag "
        + "(1 Trades ohne Kurs); die Grenzen der Firma lauten auf EUR.", "\(zeile)")
    #expect(!zeile.contains("kein Verstoß"), "\(zeile)")
    // Die Zeile steht so in der Antwort des Werkzeugs.
    let antwort = Ausgabe.auswertung(anfrage)
    #expect(antwort.contains("Prop-Firm-Regeln: nicht geprüft."), "\(zeilen(antwort, mit: "Prop-Firm"))")
    #expect(!antwort.contains("(0 Trades geprüft)"), "\(zeilen(antwort, mit: "geprüft"))")
}

/// Kontrolle: Mit einem Kurs am Schlusstag ist der Trade geprüft (−10 USD = −8 EUR, Grenze 50): kein Verstoß an
/// einem geprüften Trade. Und in der Teilantwort mit `waehrung=USD` sagt die Zeile bei veraltetem Kurs wie bisher
/// „nicht geprüft“, mit ihrem eigenen Satz.
@Test func r7H22MitKursUndInDerTeilantwortKontrolle() throws {
    let exportMitKurs = try h22Datei(kurstag: "2026-10-15")
    let mitKurs = try Anfrage.lies(["monat": "2026-10"], export: exportMitKurs)
    let zeileMitKurs = try #require(mitKurs.propFirmzeile(mitKurs.bericht()))
    #expect(zeileMitKurs.contains("kein Verstoß im Zeitraum (1 Trades geprüft)."), "\(zeileMitKurs)")
    let exportAlt = try h22Datei(kurstag: "2026-10-09")
    let usd = try Anfrage.lies(["monat": "2026-10", "waehrung": "USD"], export: exportAlt)
    let zeileUSD = try #require(usd.propFirmzeile(usd.bericht()))
    #expect(zeileUSD.hasPrefix("Prop-Firm-Regeln: nicht geprüft. Kein Trade dieser Antwort hat einen EZB-Kurs"),
            "\(zeileUSD)")
}

/// Kontrolle: Ein Zeitraum ganz ohne Trades behält seinen Satz. Im November liegt kein Trade, auch keiner ohne Kurs:
/// Dort ist nichts ungeprüft geblieben.
@Test func r7H22ZeitraumOhneTradesBehaeltDenSatzKontrolle() throws {
    let export = try h22Datei(kurstag: "2026-10-09")
    let november = try Anfrage.lies(["monat": "2026-11"], export: export)
    let zeile = try #require(november.propFirmzeile(november.bericht()))
    #expect(zeile == "Prop-Firm-Regeln: kein Verstoß im Zeitraum (0 Trades geprüft).", "\(zeile)")
}

/// Kontrolle: Fehlt nur einem von zwei Trades der Kurs, bleibt das Urteil über den geprüften stehen. U am 01.10. hat
/// keinen Kurs, T am 15.10. hat einen: ein Trade geprüft, kein Verstoß.
@Test func r7H22TeilweiseKurslueckeBehaeltDasUrteilKontrolle() throws {
    let export = try h22Datei(kurstag: "2026-10-15", zweiter: true)
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-U"])
    let gezeigt: [String] = anfrage.konto.trades.map { $0.id }
    #expect(gezeigt == ["TEST-T"])
    let zeile = try #require(anfrage.propFirmzeile(anfrage.bericht()))
    #expect(zeile.hasPrefix("Prop-Firm-Regeln: kein Verstoß im Zeitraum (1 Trades geprüft)."), "\(zeile)")
}
