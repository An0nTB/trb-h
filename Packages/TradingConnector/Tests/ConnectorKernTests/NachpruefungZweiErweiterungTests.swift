import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// ChatGPT-Nachprüfung vom 23.12.2026 (main ab29cd3), Befunde N3, N14 und X1 an der Erweiterung, als Tests.
/// Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, auf: String, zu: String, netto: Decimal, waehrung: String? = nil,
                   symbol: String = "BEISPIEL") -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 100,
          closePrice: 100 + netto, profit: netto, produktart: .aktie, waehrung: waehrung)
}

// MARK: - N3 Regeln nur an den Playbook-Karten zählen beim Score

@Test func n3ScoreKenntRegelnNurAnDenKarten() throws {
    // 30 Gewinner an einem Tag mit Setup „A“, dessen Karte einen Trade je Tag erlaubt: 29 Verstöße.
    var trades: [Trade] = []
    var journal: [String: Journalangaben] = [:]
    for i in 0..<30 {
        let auf = zeit("2026-10-05T07:00:00").addingTimeInterval(Double(i) * 120)
        trades.append(Trade(id: "TEST-\(i)", symbol: "BEISPIEL", side: .buy, lots: 1, openTime: auf,
                            closeTime: auf.addingTimeInterval(60), openPrice: 100, closePrice: 101, profit: 1))
        journal["TEST-\(i)"] = Journalangaben(setup: "A")
    }
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, journal: journal)
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt,
                              playbook: [JournalExport.Playbookkarte(name: "A", maxTradesJeTag: 1)])
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
    let text = Ausgabe.tiefenanalyse(anfrage)
    #expect(!text.contains("Ohne Regeltreue: keine Handelsregeln"))
    #expect(text.contains("Gesamt 85 aus 30 Trades."))
}

// MARK: - N14 Ausdrücklich gewählte Währung gilt in der ganzen Antwort

@Test func n14AusdruecklicheKontowaehrungGiltInDerGanzenAntwort() throws {
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10, waehrung: "USD")
    let b = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: 10, waehrung: "USDC")
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "USD", trades: [a, b])
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt)
    // Ohne Wahl zählt Gleichgesetztes mit, in Kennzahlen und Bericht.
    let ohne = try Anfrage.lies(["monat": "2026-05"], export: datei)
    #expect(ohne.auswertung().trades.map(\.id) == ["TEST-A", "TEST-B"])
    #expect(ohne.bericht().auswertung.trades.map(\.id) == ["TEST-A", "TEST-B"])
    // Mit `waehrung` nur die Originalwährung (Stand-Doc 69), und zwar in Kennzahlen und Bericht derselben Antwort.
    let mit = try Anfrage.lies(["monat": "2026-05", "waehrung": "USD"], export: datei)
    #expect(mit.auswertung().trades.map(\.id) == ["TEST-A"])
    #expect(mit.bericht().auswertung.trades.map(\.id) == ["TEST-A"])
    #expect(mit.bericht().auswertung.kennzahlen.netto == 10)
    let text = Ausgabe.auswertung(mit)
    #expect(text.contains("| Trades (Gewinner/Verlierer) | 1 (1/0) |"))
    // Beide Trades wären in USD auswertbar; gewählt ist einer. „davon 1 in USD auswertbar“ wäre falsch.
    #expect(text.contains("Gespeichert insgesamt (alle Zeiträume): 2 Trades, geschlossen 05.05.2026 bis 05.05.2026; "
        + "mit waehrung gewählt: 1 mit Originalwährung USD."))
    #expect(!text.contains("auswertbar"))
}

@Test func n14ZaehlzeileTrenntBestandAuswertbaresUndAuswahl() throws {
    // USD-Konto ohne Kurse: A in USD, B in USDC (gleichgesetzt), C in EUR (ohne Kurs nicht auswertbar).
    let a = trade("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10, waehrung: "USD")
    let b = trade("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: 10, waehrung: "USDC")
    let c = trade("TEST-C", auf: "2026-05-06T11:00:00", zu: "2026-05-06T12:00:00", netto: 10, waehrung: "EUR")
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "USD",
                                         trades: [a, b, c])
    let datei = JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt)
    #expect(Ausgabe.kopf(try Anfrage.lies(["monat": "2026-05"], export: datei))
        .contains("3 Trades, geschlossen 05.05.2026 bis 06.05.2026, davon 2 in USD auswertbar."))
    #expect(Ausgabe.kopf(try Anfrage.lies(["monat": "2026-05", "waehrung": "USD"], export: datei))
        .contains("3 Trades, geschlossen 05.05.2026 bis 06.05.2026, davon 2 in USD auswertbar; "
            + "mit waehrung gewählt: 1 mit Originalwährung USD."))
    // Fremde Währung gewählt: Auswertbar in ihr ist genau die Auswahl, also nur diese Zahl.
    #expect(Ausgabe.kopf(try Anfrage.lies(["monat": "2026-05", "waehrung": "EUR"], export: datei))
        .contains("3 Trades, geschlossen 05.05.2026 bis 06.05.2026; mit waehrung gewählt: 1 mit Originalwährung EUR."))
}

// MARK: - X1 R in der Kursanalyse bei Trades in fremder Währung

@Test func x1KursanalyseRechnetRNichtUeberWaehrungenHinweg() throws {
    // 25 USD Gewinn, Plan 10 EUR, Kurs 1,25 USD je EUR: 20 EUR, also 2 R; ohne Umrechnung wären es 2,5 R.
    var t = Trade(id: "TEST-X", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-03-06T08:00:00"),
                  closeTime: zeit("2026-03-06T09:00:00"), openPrice: 100, closePrice: 125, profit: 25, waehrung: "USD")
    t.geplantesRisiko = 10
    let kurs = JournalExport.Tageskurse(tag: try #require(Journaltag("2026-03-06")),
                                        kurse: ["USD": try #require(Decimal(string: "1.25"))])
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [t])
    let datei = JournalExport(konten: [konto], zeitzone: TimeZone(identifier: "Europe/Berlin")!,
                              erstellt: zeit("2026-03-07T12:00:00"), referenzkurse: [kurs])
    let text = Ausgabe.kursanalyse(datei, symbol: "X")
    #expect(!text.contains("2,50 R"))
    // Ohne Stop kommt das R aus dem Plan und heißt „angenommen“ (dritte Prüfung 23.12.2026, D21).
    #expect(text.contains("| USD | 1 | 25,00 | 100,0 % | 2,00 R (1 von 1 angenommen) |"))
}

@Test func x1OhneKursBleibtNurRAusDemStop() throws {
    // Zwei USD-Trades im EUR-Konto, keine Kurse in der Datei. Mit Stop: 20 USD Gewinn bei 10 USD Risiko, 2 R in jeder
    // Währung. Nur mit Plan (10 EUR): ohne Kurs kein R, statt 25 USD durch 10 EUR.
    var mitStop = Trade(id: "TEST-S", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-03-05T08:00:00"),
                        closeTime: zeit("2026-03-05T09:00:00"), openPrice: 100, closePrice: 120, stopLoss: 90,
                        profit: 20, waehrung: "USD")
    mitStop.wertJePunkt = 1
    var mitPlan = Trade(id: "TEST-P", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-03-06T08:00:00"),
                        closeTime: zeit("2026-03-06T09:00:00"), openPrice: 100, closePrice: 125, profit: 25,
                        waehrung: "USD")
    mitPlan.geplantesRisiko = 10
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: [mitStop, mitPlan])
    let datei = JournalExport(konten: [konto], zeitzone: TimeZone(identifier: "Europe/Berlin")!,
                              erstellt: zeit("2026-03-07T12:00:00"))
    let text = Ausgabe.kursanalyse(datei, symbol: "X")
    #expect(text.contains("| USD | 2 | 45,00 | 100,0 % | 2,00 R |"))
    #expect(text.contains("1 Trades in fremder Währung ohne EZB-Kurs am Schlusstag: Ihr R aus dem geplanten Risiko fehlt"))
}

@Test func x1InKontowaehrungBleibtRWieBisher() throws {
    var t = Trade(id: "TEST-E", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-03-06T08:00:00"),
                  closeTime: zeit("2026-03-06T09:00:00"), openPrice: 100, closePrice: 125, profit: 25)
    t.geplantesRisiko = 10
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [t])
    let datei = JournalExport(konten: [konto], zeitzone: TimeZone(identifier: "Europe/Berlin")!,
                              erstellt: zeit("2026-03-07T12:00:00"))
    let text = Ausgabe.kursanalyse(datei, symbol: "X")
    #expect(text.contains("| EUR | 1 | 25,00 | 100,0 % | 2,50 R (1 von 1 angenommen) |"))
    #expect(!text.contains("ohne EZB-Kurs am Schlusstag"))
}
