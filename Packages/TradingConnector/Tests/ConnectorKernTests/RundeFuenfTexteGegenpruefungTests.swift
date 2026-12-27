import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Gegenprüfung des Pakets zu F13 bis F16 der fünften ChatGPT-Prüfung (24.12.2026): Fälle, in denen die neuen Sätze
/// selbst mehr behaupteten, als gilt, und Nachbarstellen derselben Art (Setup-Namen in der Trade-Liste und der
/// Regelzeile, angenommenes R ohne Kennzeichen, der Score der Teilantwort). Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }

/// Kauf zu 2.000 im Oktober 2026; mit `waehrung` in dieser Währung, sonst in Euro.
private func trade(_ id: String, tag: Int = 15, _ auf: String, _ zu: String, _ ergebnis: Decimal,
                   waehrung: String? = nil, stop: Decimal? = nil) -> Trade {
    let datum = "2026-10-" + String(format: "%02d", tag)
    return Trade(id: id, symbol: waehrung == nil ? "BTC/EUR" : "ETH/\(waehrung!)", side: .buy, lots: 1,
                 openTime: zeit("\(datum)T\(auf):00"), closeTime: zeit("\(datum)T\(zu):00"), openPrice: 2000,
                 closePrice: 2000 + ergebnis, stopLoss: stop, profit: ergebnis, produktart: .krypto, waehrung: waehrung)
}

/// EUR-Konto. Mit `kurs` trägt die Datei 1,25 USD je EUR am 15.10.2026 (gilt bis zum 19.10.), sonst keine Kurse.
private func datei(_ trades: [Trade], regeln: Handelsregeln? = nil, journal: [String: Journalangaben] = [:],
                   playbook: [JournalExport.Playbookkarte] = [], kurs: Bool = true) throws -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, journal: journal, regeln: regeln)
    let tag = try #require(Journaltag("2026-10-15"))
    let kurse = kurs ? [JournalExport.Tageskurse(tag: tag, kurse: ["USD": zahl("1.25")])] : []
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, referenzkurse: kurse, playbook: playbook)
}

private func oktober(_ export: JournalExport, waehrung: String? = nil) throws -> Anfrage {
    var argumente = ["monat": "2026-10"]
    argumente["waehrung"] = waehrung
    return try Anfrage.lies(argumente, export: export)
}

/// Text unter der Überschrift `kopf` bis zur nächsten Überschrift.
private func abschnitt(_ text: String, _ kopf: String) -> String {
    guard let start = text.range(of: kopf) else { return "" }
    let rest = text[start.upperBound...]
    return String(rest.range(of: "\n## ").map { rest[..<$0.lowerBound] } ?? rest)
}

private let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)
private let nummernsatz = "Die Nummer bei „A B (2)“ hat die Erweiterung angehängt: Ohne sie hieße das Setup in der "
    + "Tabelle wie ein anderes. Was beide unterscheidet (Leerraum, ein senkrechter Strich oder Text hinter dem 40. "
    + "Zeichen), zeigt die Tabelle nicht; in der App stehen sie getrennt."
private let angenommenSatz = "Angenommen heißt: ohne Risiko aus einem Stop, R aus dem in der App eingetragenen "
    + "geplanten Risiko."

// MARK: R in fremder Währung

/// ETH/USD ohne Stop, Antwort in USD. Ist kein Plan eingetragen, darf der Satz keinen behaupten. Und er verweist auf
/// keine andere Abfrage: In einer Datei ohne Kurse antwortet schon die Abfrage ohne `waehrung` in USD; „R daraus
/// rechnet die Abfrage ohne waehrung“ zeigte dort auf die Antwort selbst.
@Test func r5GPlanSatzBehauptetKeinenPlanUndKeineAndereAbfrage() throws {
    let eth = trade("TEST-ETH", "09:00", "10:00", 20, waehrung: "USD")
    let satz = "Kein Trade mit R: kein Risiko aus einem Stop. Ein geplantes Risiko lautet auf die Kontowährung EUR "
        + "und fehlt in dieser Antwort."
    let ohnePlan = abschnitt(Ausgabe.tiefenanalyse(try oktober(try datei([eth]), waehrung: "USD")), "## Ergebnis in R")
    #expect(ohnePlan.contains(satz))
    #expect(!ohnePlan.contains("Das geplante Risiko steht") && !ohnePlan.contains("ohne waehrung"))
    let ohneKurse = try oktober(try datei([eth.mitGeplantemRisiko(10)], kurs: false))
    #expect(ohneKurse.konto.waehrung == "USD")
    let ohneWahl = abschnitt(Ausgabe.tiefenanalyse(ohneKurse), "## Ergebnis in R")
    #expect(ohneWahl.contains(satz))
    #expect(!ohneWahl.contains("ohne waehrung"))
}

/// Zwei Trades in USD, beide mit Stop 1.990 (Risiko 10 USD): In der Antwort in USD haben alle Trades R. Der Satz
/// über Trades ohne R hätte nichts zu erklären und fehlt.
@Test func r5GAlleTradesMitRBrauchenKeinenSatzZurLuecke() throws {
    let export = try datei([trade("TEST-A", "09:00", "10:00", 20, waehrung: "USD", stop: 1990),
                            trade("TEST-B", "11:00", "12:00", -10, waehrung: "USD", stop: 1990)])
    let text = Ausgabe.tiefenanalyse(try oktober(export, waehrung: "USD"))
    #expect(text.contains("| Trades mit R | 2 von 2 |"))
    #expect(!text.contains("haben hier kein R"))
}

// MARK: Eigene Regeln neben denen der Prop-Firm

/// Eigene Grenze ein Trade je Tag, dazu Firmenregeln. Zwei Trades in USD am 26.10., für den die Datei keinen Kurs
/// hat. Die Antwort in USD zählt den zweiten als Verstoß gegen die eigene Grenze; die Firmenzeile lautet „nicht
/// geprüft“. Der Satz unter der Tabelle darf dort keinen Verstoß ankündigen.
@Test func r5GFirmenzeileNichtGeprueftWiderlegtDenTabellensatzNicht() throws {
    let export = try datei([trade("TEST-A", tag: 26, "09:00", "09:30", 5, waehrung: "USD"),
                            trade("TEST-B", tag: 26, "10:00", "10:30", 5, waehrung: "USD")],
                           regeln: Handelsregeln(maxTradesJeTag: 1, propFirm: firma))
    let text = Ausgabe.auswertung(try oktober(export, waehrung: "USD"))
    #expect(text.contains("| Trades am Tag | 1 |"))
    #expect(text.contains("Die Regeln der Prop-Firm zählen in dieser Tabelle und in „Ohne Verstoß“ nicht mit; zu "
        + "ihnen steht unten eine eigene Zeile."))
    #expect(text.contains("Prop-Firm-Regeln: nicht geprüft."))
    #expect(!text.contains("sie stehen in der Zeile zu den Prop-Firm-Regeln"))
}

/// Eigene Grenze ein Trade je Tag, Tagesgrenze der Firma 100 EUR. TEST-A in EUR (+10), danach TEST-B in USD mit
/// −200 USD (−160 EUR): der zweite Trade des Tages, und der Saldo des Tages fällt auf −150 EUR. Die Antwort in EUR
/// zeigt nur TEST-A. Der Satz über weitere Trades steht zweimal da, einmal je Regelwerk: Jeder nennt seine Regel,
/// und der erste sagt, dass er die eigenen zählt.
@Test func r5GWeitereVerstoesseNennenIhreRegelJeRegelwerk() throws {
    let trades = [trade("TEST-A", "09:00", "09:30", 10), trade("TEST-B", "10:00", "10:30", -200, waehrung: "USD")]
    let weitere = "Im Zeitraum tragen weitere Trades des Kontos einen Verstoß, die diese Antwort nicht zeigt: 1 "
    let mitFirma = try datei(trades, regeln: Handelsregeln(maxTradesJeTag: 1, propFirm: firma))
    let text = Ausgabe.auswertung(try oktober(mitFirma, waehrung: "EUR"))
    #expect(text.contains("Ohne die Regeln der Prop-Firm: kein Verstoß an den 1 Trades dieser Antwort."))
    #expect(text.contains(weitere + "(Trades am Tag). Gezählt sind die eigenen Regeln; die Zeile zu den "
        + "Prop-Firm-Regeln zählt getrennt."))
    #expect(text.contains(weitere + "(Tagesverlust)."))
    // Kontrolle ohne Firmenregeln: ein Satz, ohne den Zusatz.
    let ohneFirma = Ausgabe.auswertung(try oktober(try datei(trades, regeln: Handelsregeln(maxTradesJeTag: 1)),
                                                   waehrung: "EUR"))
    #expect(ohneFirma.contains(weitere + "(Trades am Tag)."))
    #expect(!ohneFirma.contains("Gezählt sind die eigenen Regeln") && !ohneFirma.contains("(Tagesverlust)"))
}

// MARK: Setup-Namen außerhalb der Gruppentabellen

/// Zwei Karten „A B“ und „A  B“, beide mit Prüfung nach drei Trades. „A B“ hat einen Trade mit R aus dem Plan
/// (+20 bei Plan 10, 2 R), „A  B“ einen ohne R. Die Prüf-Tabelle nennt die Karten wie die anderen Tabellen, erklärt
/// die Nummer und sagt, was „angenommen“ heißt, auch wenn der Monat der Antwort kein angenommenes R hat.
@Test func r5GPruefTabelleErklaertNummerUndAngenommen() throws {
    let mitPlan = trade("TEST-P", tag: 1, "09:00", "10:00", 20).mitGeplantemRisiko(10)
    let ohneR = trade("TEST-Q", tag: 1, "11:00", "12:00", 5)
    func karte(_ name: String, _ trades: [Trade]) -> JournalExport.Playbookkarte {
        JournalExport.Playbookkarte(name: name, pruefungNachTrades: 3,
                                    pruefung: [Setuppruefung(setup: name, kontoart: .echt, trades: trades, schwelle: 3)])
    }
    let export = try datei([trade("TEST-A", "09:00", "10:00", 10)],
                           playbook: [karte("A B", [mitPlan]), karte("A  B", [ohneR])])
    let text = abschnitt(Ausgabe.auswertung(try oktober(export)), "## Prüfung der Setups")
    #expect(text.contains("| A B | 1 | 3 | 2,00 R (1, davon 1 angenommen) | noch 2 Trades bis zur Prüfung |"))
    #expect(text.contains("| A B (2) | 1 | 3 | – (0) | noch 2 Trades bis zur Prüfung |"))
    #expect(text.contains(nummernsatz))
    #expect(text.contains(angenommenSatz))
    // Kontrolle: eine Karte, kein angenommenes R. Beide Sätze fehlen.
    let schlicht = try datei([trade("TEST-A", "09:00", "10:00", 10)], playbook: [karte("A B", [ohneR])])
    let ohne = abschnitt(Ausgabe.auswertung(try oktober(schlicht)), "## Prüfung der Setups")
    #expect(ohne.contains("| A B | 1 | 3 | – (0) | noch 2 Trades bis zur Prüfung |"))
    #expect(!ohne.contains("hat die Erweiterung angehängt") && !ohne.contains("Angenommen heißt"))
}

/// Die App unterscheidet Setups ohne Blick auf Groß- und Kleinschreibung. „Day  Trade“ und „day trade“ sind dort
/// zwei Setups (zwei Leerzeichen), gekürzt läsen sie sich wie eines: Das veränderte trägt die Nummer. Von „ohne
/// Angabe“ und „ohne  Angabe“ behält das genau geschriebene den Namen.
@Test func r5GSetupnamenOhneBlickAufGrossUndKlein() throws {
    let anzeige = Setupanzeige(Setupnamen(journal: ["Day  Trade", "day trade", "ohne Angabe", "ohne  Angabe"]))
    #expect(anzeige.name("day trade") == "day trade")
    #expect(anzeige.name("Day  Trade") == "Day Trade (2)")
    #expect(anzeige.name("ohne Angabe") == "„ohne Angabe“")
    #expect(anzeige.name("ohne  Angabe") == "„ohne Angabe“ (2)")
    #expect(anzeige.nummeriert == ["Day Trade (2)", "„ohne Angabe“ (2)"])
    // Derselbe Name zu jeder Schreibweise des Journals; ohne Text keiner.
    #expect(anzeige.zuText(" day TRADE ") == "day trade")
    #expect(anzeige.zuText("  ") == nil)
}

/// `hole_trades` nennt das Setup je Trade wie die Gruppe in den Tabellen: TEST-A trägt „A  B“, TEST-B „A B“, TEST-C
/// „a b“ (dieselbe Gruppe wie TEST-B). Vorher stand bei allen dreien „A B“ oder „a b“, und die Gruppe „A B (2)“
/// ließ sich keinem Trade zuordnen.
@Test func r5GTradelisteNenntSetupsWieDieGruppen() throws {
    let export = try datei([trade("TEST-A", "09:00", "10:00", 10), trade("TEST-B", "11:00", "12:00", -5),
                            trade("TEST-C", "13:00", "14:00", 7)],
                           journal: ["TEST-A": Journalangaben(setup: "A  B"), "TEST-B": Journalangaben(setup: "A B"),
                                     "TEST-C": Journalangaben(setup: "a b")])
    let anfrage = try oktober(export)
    let text = Ausgabe.trades(anfrage, auswahl: .chronologisch, muster: nil, anzahl: 10)
    #expect(text.contains("| TEST-A | A B (2) |"))
    #expect(text.contains("| TEST-B | A B |"))
    #expect(text.contains("| TEST-C | A B |"))
    #expect(text.contains(nummernsatz))
    // Dieselben Namen in der Aufteilung nach Setup: „A B“ mit zwei Trades (netto 2), „A B (2)“ mit einem.
    let gruppen = Ausgabe.aufschluesselung(anfrage, nach: .journal(.setup))
    #expect(gruppen.contains("| A B | 2 | 2,00 |") && gruppen.contains("| A B (2) | 1 | 10,00 |"))
}

/// Die Zeile „Regeln“ nennt die Grenzen je Karte unter denselben Namen: Karte „A B“ mit zwei, Karte „A  B“ mit drei
/// Trades je Tag. Die Karten stehen in der Reihenfolge der Datei, „A  B“ zuerst.
@Test func r5GRegelzeileNenntSetupsWieDieTabellen() throws {
    let karten = [JournalExport.Playbookkarte(name: "A B", maxTradesJeTag: 2),
                  JournalExport.Playbookkarte(name: "A  B", maxTradesJeTag: 3)]
    let text = abschnitt(Ausgabe.auswertung(try oktober(try datei([trade("TEST-A", "09:00", "10:00", 10)],
                                                                 playbook: karten))), "## Eigene Handelsregeln")
    #expect(text.contains("Regeln: keine Grenzen je Konto eingetragen; je Setup: A B (2) höchstens 3 Trades je Tag; "
        + "A B höchstens 2 Trades je Tag."))
    #expect(text.contains(nummernsatz))
    // Kontrolle mit einer Karte: derselbe Name, kein Satz.
    let eine = abschnitt(Ausgabe.auswertung(try oktober(try datei([trade("TEST-A", "09:00", "10:00", 10)],
                                                                 playbook: [karten[0]]))), "## Eigene Handelsregeln")
    #expect(eine.contains("je Setup: A B höchstens 2 Trades je Tag."))
    #expect(!eine.contains("hat die Erweiterung angehängt"))
}

// MARK: Angenommenes R in der Trade-Liste

/// TEST-P ohne Stop mit Plan 10 und +20: 2 R aus dem Plan. TEST-S mit Stop 1.990 und +20: 2 R aus dem Stop. Die
/// Trade-Liste kennzeichnet das erste als angenommen und sagt, was das heißt (Doc 02 Nr. 64). Vorher standen beide
/// als „2,00 R“ da.
@Test func r5GTradelisteKennzeichnetAngenommenesR() throws {
    let plan = trade("TEST-P", "09:00", "10:00", 20).mitGeplantemRisiko(10)
    let stop = trade("TEST-S", "11:00", "12:00", 20, stop: 1990)
    let text = Ausgabe.trades(try oktober(try datei([plan, stop])), auswahl: .chronologisch, muster: nil, anzahl: 10)
    #expect(text.contains("| TEST-P |") && text.contains("| 20,00 | 2,00 R (angenommen) |"))
    #expect(text.contains("| 20,00 | 2,00 R | "))
    #expect(text.contains(angenommenSatz))
    // Kontrolle: nur der Trade mit Stop. Kein Kennzeichen, kein Satz.
    let nurStop = Ausgabe.trades(try oktober(try datei([stop])), auswahl: .chronologisch, muster: nil, anzahl: 10)
    #expect(nurStop.contains("| 20,00 | 2,00 R | "))
    #expect(!nurStop.contains("(angenommen)") && !nurStop.contains("Angenommen heißt"))
}

// MARK: Score der Teilantwort

/// 30 Trades in EUR ohne Journalangabe, dazu ETH/USD, im Journal „nicht regeltreu“. Keine Grenzen am Konto. Die
/// Antwort in EUR rechnet den Score ohne Regeltreue und sagt, dass das für ihre Trades gilt: Im Konto gibt es die
/// Angabe, und der Abschnitt „Eigene Handelsregeln“ derselben Antwort nennt den Trade. Über das ganze Konto zählt
/// die Regeltreue mit.
@Test func r5GScoreDerTeilantwortSagtFuerWelcheTrades() throws {
    let start = zeit("2026-10-15T09:00:00")
    let dreissig = (0..<30).map { i -> Trade in
        let gewinn = i % 2 == 0
        return Trade(id: "TEST-\(String(format: "%02d", i))", symbol: "BTC/EUR", side: .buy, lots: 1,
                     openTime: start.addingTimeInterval(Double(i) * 120),
                     closeTime: start.addingTimeInterval(Double(i) * 120 + 60), openPrice: 2000,
                     closePrice: gewinn ? 2010 : 1995, profit: gewinn ? 10 : -5, produktart: .krypto)
    }
    let export = try datei(dreissig + [trade("TEST-ETH", "20:00", "21:00", 5, waehrung: "USD")],
                           journal: ["TEST-ETH": Journalangaben(regeltreue: false)])
    let teil = Ausgabe.tiefenanalyse(try oktober(export, waehrung: "EUR"))
    #expect(teil.contains("Gesamt ") && teil.contains(" aus 30 Trades."))
    #expect(teil.contains("Ohne Regeltreue: keine Handelsregeln und keine Journalangabe dazu an den Trades dieser "
        + "Antwort."))
    let ganz = Ausgabe.tiefenanalyse(try oktober(export))
    #expect(ganz.contains(" aus 31 Trades."))
    #expect(ganz.contains("| Regeltreue |") && !ganz.contains("Ohne Regeltreue"))
}
