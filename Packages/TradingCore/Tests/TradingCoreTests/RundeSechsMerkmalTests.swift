import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 8 (G18): Die Karte „Tags, Zustand und Marktumfeld“ nannte die Trades
/// ohne Eintrag nur als Zahl; ihr Netto fehlte, während die Aufschlüsselung nach Setup sie als Gruppe führt. Der
/// Kern gibt sie jetzt als Gruppe mit denselben Kennzahlen. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, stunde: Int, ergebnis: Decimal, stop: Decimal? = nil) -> Trade {
    Trade(id: id, symbol: "TESTWERT", side: .buy, lots: 1,
          openTime: zeit("2026-10-15T\(String(format: "%02d", stunde)):00:00"),
          closeTime: zeit("2026-10-15T\(String(format: "%02d", stunde)):30:00"),
          openPrice: 100, closePrice: 100 + ergebnis, stopLoss: stop, profit: ergebnis)
}

/// A trägt das Merkmal „Plan“, B keines, C nur Leerraum: B und C sind die Gruppe ohne Eintrag.
@Test func r6G18TradesOhneMerkmalSindEineGruppe() throws {
    let trades = [trade("C", stunde: 11, ergebnis: 5), trade("A", stunde: 9, ergebnis: 10),
                  trade("B", stunde: 10, ergebnis: -30, stop: 90)]
    let a = Merkmalauswertung(trades: trades, merkmale: ["A": ["Plan"], "C": ["  "]])
    #expect(a.merkmale.map(\.merkmal) == ["Plan"])
    #expect(a.ohneMerkmal == 2)
    let ohne = try #require(a.ohneGruppe)
    #expect(ohne.merkmal == "")
    #expect(ohne.anzahl == 2)
    #expect(ohne.netto == -25)
    #expect(ohne.trefferquote == Decimal(1) / 2)
    #expect(ohne.verlierer == 1)
    // B: −30 gegen 10 Risiko bis zum Stop, also −3 R; C hat kein Risiko.
    #expect(ohne.durchschnittR == -3)
    // Der einzige Verlierer der Auswahl steht in dieser Gruppe.
    #expect(ohne.anteilAnVerlierern == 1)
    #expect(ohne.tradeIDs == ["B", "C"])
    // Gruppen und Gruppe ohne Eintrag zusammen sind die Auswahl, wenn jeder Trade höchstens ein Merkmal trägt.
    #expect(a.merkmale.map(\.netto).reduce(0, +) + ohne.netto == trades.map(\.netProfit).reduce(0, +))
}

/// Trägt jeder Trade ein Merkmal, gibt es die Gruppe nicht; ohne Trades auch nicht.
@Test func r6G18OhneLueckeKeineGruppe() {
    let trades = [trade("A", stunde: 9, ergebnis: 10), trade("B", stunde: 10, ergebnis: -30)]
    let alle = Merkmalauswertung(trades: trades, merkmale: ["A": ["Plan"], "B": ["plan ", "Zweites"]])
    #expect(alle.ohneMerkmal == 0)
    #expect(alle.ohneGruppe == nil)
    #expect(Merkmalauswertung(trades: [], merkmale: [:]).ohneGruppe == nil)
}

/// Ohne ein einziges Merkmal ist die Gruppe die ganze Auswahl.
@Test func r6G18OhneMerkmaleIstDieGruppeDieAuswahl() throws {
    let trades = [trade("A", stunde: 9, ergebnis: 10), trade("B", stunde: 10, ergebnis: -30)]
    let a = Merkmalauswertung(trades: trades, merkmale: [:])
    #expect(a.merkmale.isEmpty)
    let ohne = try #require(a.ohneGruppe)
    #expect(ohne.anzahl == 2)
    #expect(ohne.netto == -20)
    #expect(ohne.tradeIDs == ["A", "B"])
}
