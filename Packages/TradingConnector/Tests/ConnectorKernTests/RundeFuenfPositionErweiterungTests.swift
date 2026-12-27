import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Rest und Währung der Position“ an der Erweiterung:
/// F5. Die Stückzahl für die Regeln steht an der offenen Position in der Datei; die Erweiterung urteilt damit wie
/// die App, solange die Position offen ist und danach. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     name: String) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "TEST0000-\(name)", name: name, seite: seite, menge: menge,
                preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR", produktart: .krypto)
}

/// 100 XRP gekauft, 96 verkauft: 4 bleiben als Rest. Der Kauf von 6 beginnt eine neue Position aus 10 Stück, der
/// Nachkauf um 12:00 hebt sie auf 20. Dazwischen ein BTC-Trade von 10:00 bis 11:00.
private func f5Buchungen() -> [Ausfuehrung] {
    [buchung("KX1", "2026-09-01T09:00:00", .buy, 100, zu: 1, name: "XRP"),
     buchung("SX1", "2026-09-01T10:00:00", .sell, 96, zu: 1, name: "XRP"),
     buchung("KX2", "2026-09-02T09:00:00", .buy, 6, zu: 1, name: "XRP"),
     buchung("KB", "2026-09-02T10:00:00", .buy, zahl("0.01"), zu: 60000, name: "BTC"),
     buchung("SB", "2026-09-02T11:00:00", .sell, zahl("0.01"), zu: 60000, name: "BTC"),
     buchung("KX3", "2026-09-02T12:00:00", .buy, 10, zu: 1, name: "XRP")]
}

/// Verstöße des Kontos aus der Datei der App und aus derselben Datei, wie die Erweiterung sie lädt. Plan 100 je
/// Position, Grenze für das offene Risiko 145, erstellt am 04.09.2026.
private func f5Gemeldet(_ buchungen: [Ausfuehrung]) throws -> [[String]] {
    let bildung = Positionsbildung.bilde(buchungen)
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in 100 })
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades.map { $0.mitGeplantemRisiko(100) },
                                         regeln: Handelsregeln(maxOffenesRisiko: 145), offen: offen)
    let app = JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit("2026-09-04T00:00:00"))
    return try [app, try JournalExport.lese(try app.json()).mitTageslage().mitPositionenWieImExport()].map { datei in
        kurz(try Anfrage.lies(["monat": "2026-09"], export: datei).kontoverstoesse)
    }
}

/// Um 10:00 trägt die XRP-Position 100 × 10/20 = 50, mit BTC 150 über der Grenze 145. Die Erweiterung meldet den
/// Verstoß am BTC-Trade, solange XRP offen ist, und danach. Vorher standen an der offenen Position nur die 6 und
/// 10 gekauften Stück in der Datei: 37,50 und 100, kein Verstoß; mit dem Verkauf der 20 Stück kam er dazu.
@Test func r5F5ErweiterungUrteiltOffenWieGeschlossen() throws {
    let offen = try f5Gemeldet(f5Buchungen())
    let zu = try f5Gemeldet(f5Buchungen() + [buchung("SX2", "2026-09-03T09:00:00", .sell, 20, zu: 1, name: "XRP")])
    #expect(offen == [["SB offenesRisiko"], ["SB offenesRisiko"]])
    #expect(zu == [["SB offenesRisiko"], ["SB offenesRisiko"]])
}

/// Ohne Rest davor: 6 und 10 Stück, um 10:00 trägt die Position 100 × 6/16 = 37,50, mit BTC 137,50 unter der
/// Grenze. Offen wie geschlossen kein Verstoß.
@Test func r5F5ErweiterungOhneRestKontrolle() throws {
    let ohneRest = Array(f5Buchungen().dropFirst(2))
    let zu = ohneRest + [buchung("SX2", "2026-09-03T09:00:00", .sell, 16, zu: 1, name: "XRP")]
    #expect(try f5Gemeldet(ohneRest) == [[], []])
    #expect(try f5Gemeldet(zu) == [[], []])
}
