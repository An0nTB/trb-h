import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 6, Teil Erweiterung. G9: Best-Exit eines Trades in
/// fremder Währung mit Kontoplan kommt aus der App nach dem Angleich; die Erweiterung zählt ihn mit. GÜ1: Ein Trade
/// ohne Kursbewegung steht nicht mehr als „ohne Minutenkerzen“. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-20T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func dez(_ text: String) -> Decimal { Decimal(string: text)! }

private func kauf(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, stop: Decimal? = nil,
                  waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: "BEISPIEL-\(id)", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu),
          openPrice: von, closePrice: nach, stopLoss: stop, profit: nach - von, waehrung: waehrung)
}

/// Eine Minutenkerze ab Einstieg: Eröffnung und Tief am Einstieg, Hoch und Schluss am Ausstieg.
private func kerze(_ t: Trade) -> Zeitkerze {
    Zeitkerze(beginn: t.openTime, dauer: 60, open: t.openPrice, high: max(t.openPrice, t.closePrice),
              low: min(t.openPrice, t.closePrice), close: t.closePrice)
}

/// Export eines EUR-Kontos mit 1,25 USD je Euro am 09.12.2026. Best-Exit je Trade rechnet wie die App
/// (`ExportOrdner.bestExits`): aus der Fassung für R nach dem Angleich mit den Kursen der Datei.
private func datei(_ trades: [Trade]) throws -> JournalExport {
    let tag = try #require(Journaltag("2026-12-09"))
    let kurse = Referenzkurse(kurse: [tag: ["USD": dez("1.25")]])
    let fuerR = Waehrungsangleich(trades, kontowaehrung: "EUR", kurse: kurse).fuerR(trades)
    let analysen = try zip(trades, fuerR).map { roh, r in
        JournalExport.Ausstieg(try #require(Ausstiegsanalyse(trade: roh, kerzen: [kerze(roh)])),
                               bestExit: BestExit(trade: r, kerzen: [kerze(roh)]))
    }
    let export = JournalExport(
        konten: [.init(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                       ausstieg: analysen)],
        zeitzone: utc, erstellt: erstellt, referenzkurse: [.init(tag: tag, kurse: ["USD": dez("1.25")])])
    return try JournalExport.lese(try export.json())
}

private func zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

// MARK: G9 Fremdwährung mit Kontoplan

/// A: 100 auf 105 EUR mit Stop 95 (1 R). B: 100 auf 112,50 USD ohne Stop, Kontoplan 5 EUR: 10 EUR gegen 5 EUR sind
/// 2 R. Beide haben Minutenkerzen. Ausgewertet werden zwei Trades mit 3 R; vorher fehlte B als „ohne Minutenkerzen“.
/// 1 R steht bei beiden in EUR (Stop in EUR, Plan in EUR), also gibt es Beträge.
@Test func r6G9ErweiterungZaehltDenTradeMitKontoplan() throws {
    let a = kauf("A", "2026-12-09T10:00:00", "2026-12-09T10:01:00", von: 100, nach: 105, stop: 95)
        .mitGeplantemRisiko(5)
    let b = kauf("B", "2026-12-09T16:00:00", "2026-12-09T16:01:00", von: 100, nach: dez("112.5"), waehrung: "USD")
        .mitGeplantemRisiko(5)
    let export = try datei([a, b])
    let text = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-12"], export: export))
    #expect(text.contains("## Best-Exit (feste Ziele in R gegen den tatsächlichen Ausstieg)"))
    #expect(text.contains("Differenz R (Betrag in EUR)"), "\(zeilen(text, mit: "Differenz R"))")
    // Ziel 2 R: bei B (112,50) in der Kerze erreicht, bei A (110) nicht, dort gilt der tatsächliche Ausstieg.
    #expect(text.contains("| 2,00 R | 2 | 1 | 0 | 1 | 3,00 R | 1,50 R | 0,00 R (0,00) |"),
            "\(zeilen(text, mit: "| 2,00 R"))")
    // Ziel 1 R: bei beiden erreicht, zusammen 2 R statt 3 R. Die fehlenden 1 R sind die von B, in Kontowährung
    // 5,00 EUR (sein Plan), nicht 6,25 USD: Der Betrag steht nur in EUR richtig.
    #expect(text.contains("| 1,00 R | 2 | 2 | 0 | 0 | 2,00 R | 1,00 R | -1,00 R (-5,00) |"),
            "\(zeilen(text, mit: "| 1,00 R"))")
    #expect(text.contains("Tatsächlich: Summe 3,00 R, Ø 1,50 R aus 2 Trades; höchste Summe bei 2,00 R."),
            "\(zeilen(text, mit: "Tatsächlich"))")
    #expect(text.contains("Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen."), "\(zeilen(text, mit: "Ausgelassen"))")
    #expect(text.contains("1 Trades mit angenommenem Risiko"), "\(zeilen(text, mit: "Ausgelassen"))")
    #expect(!text.contains("ohne Kursbewegung"))

    // Mit `waehrung=USD` fehlt B der Plan (er lautet auf EUR): kein R, also kein Best-Exit in dieser Antwort. Der
    // Abschnitt steht seit der siebten ChatGPT-Prüfung (28.12.2026, H19) trotzdem da und nennt den Grund, ohne
    // Tabelle; vorher fehlte er ganz.
    let usd = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-12", "waehrung": "USD"], export: export))
    #expect(usd.contains("Kein Trade des Zeitraums ausgewertet. Ausgelassen: 1 ohne R, 0 ohne Minutenkerzen."),
            "\(zeilen(usd, mit: "Ausgelassen"))")
    #expect(!usd.contains("| Ziel | Trades |"))
}

/// Kontrolle: C mit Stop in USD. Best-Exit rechnet roh, 1 R steht in USD: ausgewertet, aber ohne Beträge.
@Test func r6G9StopInFremdwaehrungOhneBetraegeKontrolle() throws {
    let c = kauf("C", "2026-12-09T17:00:00", "2026-12-09T17:01:00", von: 100, nach: 110, stop: 95, waehrung: "USD")
        .mitGeplantemRisiko(5)
    let text = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-12"], export: try datei([c])))
    #expect(text.contains("Tatsächlich: Summe 2,00 R, Ø 2,00 R aus 1 Trades"), "\(zeilen(text, mit: "Tatsächlich"))")
    #expect(!text.contains("Betrag in"), "\(zeilen(text, mit: "Differenz R"))")
    #expect(text.contains("Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen."), "\(zeilen(text, mit: "Ausgelassen"))")
}

// MARK: GÜ1 Vorhandene Minutenkerzen als fehlend gezählt

/// Zwei Trades ohne Stop mit Plan 10 EUR. X: 100 auf 101. Y: 101 auf 101, also ohne Kursbewegung und ohne Abstand
/// für 1 R. Für beide liegen Minutenkerzen vor. Y steht mit seinem Grund, nicht als „ohne Minutenkerzen“.
@Test func r6GUe1OhneAbstandIstNichtOhneMinutenkerzen() throws {
    let x = kauf("X", "2026-12-09T09:00:00", "2026-12-09T09:01:00", von: 100, nach: 101).mitGeplantemRisiko(10)
    let y = kauf("Y", "2026-12-09T09:01:00", "2026-12-09T09:02:00", von: 101, nach: 101).mitGeplantemRisiko(10)
    #expect(BestExit(trade: y, kerzen: [kerze(y)]) == nil)
    let text = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-12"], export: try datei([x, y])))
    #expect(text.contains("## Best-Exit"))
    #expect(!text.contains("1 ohne Minutenkerzen"), "\(zeilen(text, mit: "Ausgelassen"))")
    #expect(text.contains("Ausgelassen: 0 ohne R, 0 ohne Minutenkerzen. 1 weitere ohne Kursbewegung: Aus dem "
        + "geplanten Risiko lässt sich dort kein Kursabstand für 1 R bestimmen."), "\(zeilen(text, mit: "Ausgelassen"))")
}

/// Kontrolle: Z hat ein R aus dem Plan und eine Kursbewegung, aber die App hat keine Kerzen für ihn. Er bleibt
/// „ohne Minutenkerzen“; W ohne Stop und ohne Plan bleibt „ohne R“.
@Test func r6GUe1OhneKerzenUndOhneRKontrolle() throws {
    let x = kauf("X", "2026-12-09T09:00:00", "2026-12-09T09:01:00", von: 100, nach: 101).mitGeplantemRisiko(10)
    let z = kauf("Z", "2026-12-09T11:00:00", "2026-12-09T11:01:00", von: 100, nach: 102).mitGeplantemRisiko(10)
    let w = kauf("W", "2026-12-09T12:00:00", "2026-12-09T12:01:00", von: 100, nach: 103)
    let analyse = JournalExport.Ausstieg(try #require(Ausstiegsanalyse(trade: x, kerzen: [kerze(x)])),
                                         bestExit: BestExit(trade: x, kerzen: [kerze(x)]))
    let export = JournalExport(
        konten: [.init(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: [x, z, w],
                       ausstieg: [analyse])],
        zeitzone: utc, erstellt: erstellt)
    let gelesen = try JournalExport.lese(try export.json())
    let text = Ausgabe.tiefenanalyse(try Anfrage.lies(["monat": "2026-12"], export: gelesen))
    #expect(text.contains("Ausgelassen: 1 ohne R, 1 ohne Minutenkerzen."), "\(zeilen(text, mit: "Ausgelassen"))")
    #expect(!text.contains("ohne Kursbewegung"))
}
