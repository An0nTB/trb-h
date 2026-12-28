import Foundation
import Testing
@testable import TradingCore

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (main 9ca0096), H14: Die Steuer, die ein Kauf selbst gebucht hat, steht im
/// Netto der offenen Position, wie sie nach dem Verkauf im Ergebnis des Trades steht. Kontrollen (Name endet auf
/// „Kontrolle“) prüfen den Fall daneben, der schon vorher stimmte. Nur erfundene Daten.

private let h14Kopf = "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

/// Zeile eines Scalable-Exports vom 15.10.2026 über den erfundenen Wert DE000TEST0R7.
private func h14Zeile(_ uhrzeit: String, _ nr: Int, _ art: String, stueck: String = "10", preis: String,
                      betrag: String, gebuehr: String, steuer: String) -> String {
    "2026-10-15;\(uhrzeit);Executed;TEST-R7-000\(nr);Testwert Steuer;Security;\(art);DE000TEST0R7;\(stueck);\(preis);"
        + "\(betrag);\(gebuehr);\(steuer);EUR"
}

/// Liest die Zeilen mit dem Scalable-Importer.
private func h14Lies(_ zeilen: [String]) throws -> [Ausfuehrung] {
    let csv = ([h14Kopf] + zeilen + [""]).joined(separator: "\n")
    return try ScalableCSV.lies(csv).ausfuehrungen
}

private func h14Kauf(steuer: String) -> String {
    h14Zeile("09:00:00", 1, "Buy", preis: "100,00", betrag: "-1.000,00", gebuehr: "-1,00", steuer: steuer)
}

/// Kauf 10 × 100 mit Gebühr 1 und Steuer 4: Kasse −1.005. Zum Kurs 120 ist die Position 1.200 wert: netto +195,
/// wie nach einem Verkauf zu 120 ohne weitere Kosten. Vorher führte die Bewertung nur die Gebühr als Kosten: +199.
@Test func r7H14KaufsteuerStehtImOffenenNetto() throws {
    let buchungen = try h14Lies([h14Kauf(steuer: "-4,00")])
    let kauf = try #require(buchungen.first)
    #expect(kauf.steuer == -4)
    let kasse = kauf.betrag + kauf.gebuehr + kauf.steuer
    #expect(kasse == -1005)
    let offen = try #require(Positionsbildung.bilde(buchungen).offen.first)
    #expect(offen.steuer == -4)
    let ergebnis = OffeneBewertung.bewerte(offen, kurs: 120)
    #expect(ergebnis.brutto == 200)
    #expect(ergebnis.kosten == -5)
    #expect(ergebnis.netto == 195)
    let summe = OffeneBewertung.summe([ergebnis], kontowaehrung: "EUR")
    let betrag = summe?.betrag
    #expect(betrag == 195)
}

/// Fünf der zehn Stück sind verkauft: Der offene Rest trägt die halbe Gebühr und die halbe Steuer des Kaufs.
/// Zum Kurs 120 ist er 600 wert gegen 500 Einstand: 100 − 0,50 − 2 = +97,50. Der verkaufte Teil trägt die andere
/// Hälfte: 100 − 0,50 − 2 = +97,50. Zusammen 195, wie der ganze Kauf.
@Test func r7H14RestNachTeilverkaufTraegtSeinenAnteilDerKaufsteuer() throws {
    let verkauf = h14Zeile("15:00:00", 2, "Sell", stueck: "5", preis: "120,00", betrag: "600,00", gebuehr: "0,00",
                           steuer: "0,00")
    let bildung = Positionsbildung.bilde(try h14Lies([h14Kauf(steuer: "-4,00"), verkauf]))
    let rest = try #require(bildung.offen.first)
    #expect(rest.menge == 5)
    #expect(rest.steuer == -2)
    let ergebnis = OffeneBewertung.bewerte(rest, kurs: 120)
    #expect(ergebnis.brutto == 100)
    #expect(ergebnis.netto == Decimal(string: "97.5"))
    let trade = try #require(bildung.trades.first)
    #expect(trade.netProfit == Decimal(string: "97.5"))
}

/// Kontrolle: Ohne Steuer am Kauf stimmt das offene Netto (200 − 1 Gebühr = 199). Und derselbe Kauf mit Steuer,
/// zu 120 verkauft, ergibt als geschlossener Trade 195: Dort ging die Kaufsteuer schon vorher ein.
@Test func r7H14OhneKaufsteuerUndNachVerkaufKontrolle() throws {
    let ohne = try h14Lies([h14Kauf(steuer: "0,00")])
    let offen = try #require(Positionsbildung.bilde(ohne).offen.first)
    let ergebnis = OffeneBewertung.bewerte(offen, kurs: 120)
    #expect(ergebnis.netto == 199)
    let verkauf = h14Zeile("15:00:00", 3, "Sell", preis: "120,00", betrag: "1.200,00", gebuehr: "0,00", steuer: "0,00")
    let verkauft = try h14Lies([h14Kauf(steuer: "-4,00"), verkauf])
    let bildung = Positionsbildung.bilde(verkauft)
    let trade = try #require(bildung.trades.first)
    #expect(trade.taxes == -4)
    #expect(trade.netProfit == 195)
    #expect(bildung.offen.isEmpty)
}
