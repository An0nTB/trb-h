import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D12, D13, D14 und D21 an der Erweiterung: Zählung
/// über das ganze Konto, Währungswahl für die ganze Antwort, Währung des Scores, „angenommen“ in der Kursanalyse.
/// Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }

private func trade(_ id: String, _ symbol: String = "BEISPIEL", auf: String, zu: String, nach: Decimal,
                   waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 100,
          closePrice: nach, profit: nach - 100, produktart: .aktie, waehrung: waehrung)
}

private func kurs(_ tag: String, _ usdJeEuro: String) throws -> JournalExport.Tageskurse {
    JournalExport.Tageskurse(tag: try #require(Journaltag(tag)), kurse: ["USD": zahl(usdJeEuro)])
}

private func datei(_ trades: [Trade], regeln: Handelsregeln? = nil, ziele: [Reviewziel] = [],
                   kurse: [JournalExport.Tageskurse] = [], anzeige: String? = nil) -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, ziele: ziele, regeln: regeln)
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, referenzkurse: kurse,
                         anzeigewaehrung: anzeige)
}

// MARK: D12 Überhandeln zählt den Tag wie die Regel „Trades je Tag“

/// 15.10.2026: ETH 09:00 in USD ohne Kurs, BTC 10:00 in EUR mit 90 − 100 = −10.
private let ethOhneKurs = trade("TEST-ETH", "ETH/USD", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00",
                                nach: 101, waehrung: "USD")
private let btc = trade("TEST-BTC", "BTC/EUR", auf: "2026-10-15T10:00:00", zu: "2026-10-15T10:30:00", nach: 90)

@Test func d12UeberhandelnUndRegelNennenDenselbenTrade() throws {
    let export = datei([ethOhneKurs, btc], regeln: Handelsregeln(maxTradesJeTag: 1))
    // Ohne Wahl ist ETH ein Trade ohne Kurs, mit `waehrung` einer der anderen Währung: Er zählt beide Male als
    // erster Einstieg des Tages, sein Betrag steht in keiner Summe.
    for argumente in [["monat": "2026-10"], ["monat": "2026-10", "waehrung": "EUR"]] {
        let anfrage = try Anfrage.lies(argumente, export: export)
        let a = anfrage.auswertung()
        #expect(a.trades.map(\.id) == ["TEST-BTC"])
        #expect(anfrage.verstoesse(a.trades).filter { $0.art == .tradesJeTag }.map(\.trade) == ["TEST-BTC"])
        let treffer = try #require(a.befunde.first { $0.muster == .ueberhandeln })
        #expect(treffer.trades == ["TEST-BTC"])
        #expect(treffer.netto == -10)
        // Zeitraumbericht (hole_auswertung, Score) und Auswertung (hole_trades) urteilen gleich.
        let b = anfrage.bericht()
        #expect(b.auswertung.befunde == a.befunde)
        #expect(b.regelverstoesse.filter { $0.art == .tradesJeTag }.map(\.trade) == ["TEST-BTC"])
        #expect(b.disziplin.verletzt == 1)
        let text = Ausgabe.auswertung(anfrage)
        #expect(text.contains("- Überhandeln: 1 Trades, netto -10,00"))
        #expect(text.contains("| Trades am Tag | 1 |"))
        let ohneTreffer = text.split(separator: "\n").first { $0.hasPrefix("Ohne Treffer:") } ?? ""
        #expect(!ohneTreffer.contains("Überhandeln"))
        #expect(Ausgabe.trades(anfrage, auswahl: .chronologisch, muster: .ueberhandeln, anzahl: 10).contains("TEST-BTC"))
    }
    // Die Disziplin-Kurve führt nur die Trades der Antwort: ohne Wahl BTC und den Trade ohne Kurs, mit Wahl BTC.
    #expect(try Anfrage.lies(["monat": "2026-10"], export: export).bericht().disziplin.punkte.count == 2)
    #expect(try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: export).bericht().disziplin.punkte.count == 1)
}

@Test func d12UeberhandelnZaehltDenEinstiegMitSchlussImVormonat() throws {
    // Beide am 30.04.2026 gekauft, B schließt am 01.05. mit −10: im Mai der zweite Einstieg seines Tages.
    let a = trade("TEST-A", auf: "2026-04-30T09:00:00", zu: "2026-04-30T09:30:00", nach: 101)
    let b = trade("TEST-B", auf: "2026-04-30T10:00:00", zu: "2026-05-01T10:30:00", nach: 90)
    let anfrage = try Anfrage.lies(["monat": "2026-05"], export: datei([a, b], regeln: Handelsregeln(maxTradesJeTag: 1)))
    #expect(anfrage.auswertung().trades.map(\.id) == ["TEST-B"])
    #expect(anfrage.auswertung().befunde.first { $0.muster == .ueberhandeln }?.trades == ["TEST-B"])
    #expect(anfrage.bericht().regelverstoesse.filter { $0.art == .tradesJeTag }.map(\.trade) == ["TEST-B"])
    #expect(Ausgabe.auswertung(anfrage).contains("- Überhandeln: 1 Trades, netto -10,00"))
}

@Test func d12ZielUeberhandelnMisstAnDerEigenenGrenze() throws {
    // Das Ziel misst „Überhandeln“ im Oktober. Mit der Grenze 1 ist BTC zu viel; ohne sie gäbe es bei einem
    // Handelstag keine Prüfung und der Istwert wäre 0.
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    let ziel = Reviewziel(id: 1, text: "Kein Überhandeln", von: oktober.von, bis: oktober.bis,
                          messgroesse: "Überhandeln", zielwert: 0)
    let export = datei([ethOhneKurs, btc], regeln: Handelsregeln(maxTradesJeTag: 1), ziele: [ziel])
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    #expect(anfrage.istwert(ziel)?.wert == "1")
    #expect(anfrage.istwert(ziel)?.trades == 1)
}

// MARK: D13 `waehrung` gleich der Kontowährung gilt auch für Kopfsumme und Steuertöpfe

@Test func d13WaehrungswahlGiltFuerKopfsummeUndSteuertoepfe() throws {
    // 05.05.2026, Konto EUR, Anzeige USD, 1,25 USD je EUR. A 100 → 110 EUR, B 100 → 125 USD.
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", nach: 110)
    let b = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", nach: 125, waehrung: "USD")
    let export = datei([a, b], kurse: [try kurs("2026-05-05", "1.25")], anzeige: "USD")

    // Mit `waehrung=EUR` nur A: 10 × 1,25 = 12,50 USD im Kopf, 10 € aus einem Trade im Aktientopf.
    let gewaehlt = try Anfrage.lies(["monat": "2026-05", "waehrung": "EUR"], export: export)
    #expect(gewaehlt.auswertung().kennzahlen.netto == 10)
    #expect(gewaehlt.anzeigesumme == Anzeigesumme(waehrung: "USD", netto: zahl("12.5"), trades: 1, ohneKurs: 0))
    let text = Ausgabe.auswertung(gewaehlt)
    #expect(text.contains("Die App zeigt Summen in USD (Anzeigewährung). Die Trades dieser Antwort, nur die in EUR, "
        + "ergeben darin netto im Zeitraum 12,50 USD aus 1 Trades (EZB-Referenzkurs am Schlusstag, Näherung); die "
        + "Summe der App zählt dazu die Trades in anderen Währungen. Alle anderen Beträge hier in EUR."))
    #expect(text.contains("| Aktien | 1 | 10,00 | 0,00 | 10,00 |"))
    #expect(text.contains("Nur die Trades in EUR dieser Antwort; die Steuerseite der App zählt alle Währungen des Kontos."))
    #expect(!text.contains("wie auf der Steuerseite der App"))

    // Ohne Wahl der ganze Bestand wie die App: 12,50 + 25 = 37,50 USD und 10 + 25 / 1,25 = 30 €.
    let alle = try Anfrage.lies(["monat": "2026-05"], export: export)
    #expect(alle.anzeigesumme == Anzeigesumme(waehrung: "USD", netto: zahl("37.5"), trades: 2, ohneKurs: 0))
    let alleText = Ausgabe.auswertung(alle)
    #expect(alleText.contains("Die App zeigt Summen in USD (Anzeigewährung): netto im Zeitraum 37,50 USD aus 2 Trades "
        + "(EZB-Referenzkurs am Schlusstag, Näherung). Alle anderen Beträge hier in EUR."))
    #expect(alleText.contains("| Aktien | 2 | 30,00 | 0,00 | 30,00 |"))
    #expect(alleText.contains("Summen wie auf der Steuerseite der App"))

    // Gibt es im Konto nur die gewählte Währung, zeigt die Antwort den ganzen Bestand: die Sätze wie ohne Wahl.
    let nurEuro = try Anfrage.lies(["monat": "2026-05", "waehrung": "EUR"],
                                   export: datei([a], kurse: [try kurs("2026-05-05", "1.25")], anzeige: "USD"))
    let nurEuroText = Ausgabe.auswertung(nurEuro)
    #expect(nurEuroText.contains("Die App zeigt Summen in USD (Anzeigewährung): netto im Zeitraum 12,50 USD aus 1 Trades"))
    #expect(nurEuroText.contains("Summen wie auf der Steuerseite der App"))
}

// MARK: D14 Der Score einer Antwort in fremder Währung nennt seine Währung

@Test func d14ScoreInFremderWaehrungNenntWaehrungUndUnterschied() throws {
    // Je 15 Trades am 05.01. (100 → 110 USD) und am 05.10.2026 (100 → 90 USD). Kurse 1,00 und 1,25 USD je EUR.
    var trades: [Trade] = []
    for (tag, schluss) in [("2026-01-05", Decimal(110)), ("2026-10-05", Decimal(90))] {
        for i in 0..<15 {
            let auf = zeit("\(tag)T09:00:00").addingTimeInterval(Double(i) * 120)
            trades.append(Trade(id: "TEST-\(tag)-\(i)", symbol: "X", side: .buy, lots: 1, openTime: auf,
                                closeTime: auf.addingTimeInterval(60), openPrice: 100, closePrice: schluss,
                                profit: schluss - 100, waehrung: "USD"))
        }
    }
    let export = datei(trades, kurse: [try kurs("2026-01-05", "1"), try kurs("2026-10-05", "1.25")])
    let spanne = ["von": "2026-01-05", "bis": "2026-10-05"]

    // Mit `waehrung=USD` rechnet der Score in USD wie die Kennzahlen derselben Antwort: +150 und −150, Payoff und
    // Profitfaktor 1, Rückgang 150 / 150. Punkte 75, 50, 0, 50 und 0: (1.125 + 750 + 750) / 85 = 30,9.
    let inDollar = Ausgabe.tiefenanalyse(try Anfrage.lies(spanne.merging(["waehrung": "USD"]) { $1 }, export: export))
    #expect(inDollar.contains("Gesamt 31 aus 30 Trades."))
    #expect(inDollar.contains("Gerechnet in USD, der Währung dieser Antwort, nur mit ihren Trades. Die App rechnet den "
        + "Score in der Kontowährung EUR über alle Trades"))

    // Ohne Wahl in Kontowährung wie die App: +150 und −120 €, Payoff und Profitfaktor 1,25, Rückgang 120 / 150.
    // Punkte 75, 62,5, 25, 50 und 12: (1.125 + 937,5 + 625 + 750 + 180) / 85 = 42,6.
    let inEuro = Ausgabe.tiefenanalyse(try Anfrage.lies(spanne, export: export))
    #expect(inEuro.contains("Gesamt 43 aus 30 Trades."))
    #expect(!inEuro.contains("Gerechnet in"))
}

// MARK: D21 R aus dem Plan heißt auch in der Kursanalyse „angenommen“

@Test func d21KursanalyseNenntRAusDemPlanAngenommen() throws {
    // Zwei Trades in X am 06.03.2026 in Kontowährung. Mit Stop 90: 20 Gewinn bei 10 Risiko, 2 R. Ohne Stop mit Plan
    // 10: 25 / 10 = 2,5 R, angenommen. Erwartungswert (2 + 2,5) / 2 = 2,25 R.
    var mitStop = Trade(id: "TEST-S", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-03-06T08:00:00"),
                        closeTime: zeit("2026-03-06T09:00:00"), openPrice: 100, closePrice: 120, stopLoss: 90,
                        profit: 20)
    mitStop.wertJePunkt = 1
    var mitPlan = Trade(id: "TEST-P", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-03-06T10:00:00"),
                        closeTime: zeit("2026-03-06T11:00:00"), openPrice: 100, closePrice: 125, profit: 25)
    mitPlan.geplantesRisiko = 10
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: [mitStop, mitPlan])
    let export = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit("2026-03-07T12:00:00"))
    let text = Ausgabe.kursanalyse(export, symbol: "X")
    #expect(text.contains("| EUR | 2 | 45,00 | 100,0 % | 2,25 R (1 von 2 angenommen) |"))
    #expect(text.contains("Angenommen heißt: ohne Risiko aus einem Stop, R aus dem in der App eingetragenen geplanten "
        + "Risiko."))

    // Nur mit Stop: keine Kennzeichnung, kein Satz dazu.
    let nurStop = JournalExport(konten: [JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000",
                                                                  waehrung: "EUR", trades: [mitStop])],
                                zeitzone: utc, erstellt: zeit("2026-03-07T12:00:00"))
    let ohne = Ausgabe.kursanalyse(nurStop, symbol: "X")
    #expect(ohne.contains("| EUR | 1 | 20,00 | 100,0 % | 2,00 R |"))
    #expect(!ohne.contains("angenommen") && !ohne.contains("Angenommen"))
}
