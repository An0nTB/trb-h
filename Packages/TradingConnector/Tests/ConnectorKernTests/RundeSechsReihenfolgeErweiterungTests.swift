import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 2: Reihenfolge wie der Kern.
/// G2: App (Trades, wie sie gespeichert sind) und Erweiterung (Trades nach `mitTageslage`) nennen bei „offene
/// Positionen“ dieselben Trades, auch wenn zwei Positionen an derselben Stelle eröffnen. Nur erfundene Daten.

/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ wert: String, _ menge: Decimal, zu preis: Decimal,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(wert)", name: wert, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", sparplan: false, produktart: .aktie)
}

/// X: zwei Stück nur mit Datum und ein Nachkauf mit Uhrzeit um `nachkauf`; Y: ein Stück nur mit Datum.
private func zweiPositionen(nachkauf: String) -> [Trade] {
    Positionsbildung.bilde([
        buchung("KX1", "2026-10-15T00:00:00", .buy, "X", 2, zu: 100, nurDatum: true),
        buchung("KY1", "2026-10-15T00:00:00", .buy, "Y", 1, zu: 100, nurDatum: true),
        buchung("KX2", nachkauf, .buy, "X", 1, zu: 100),
        buchung("Z", "2026-10-15T10:00:00", .sell, "X", 1, zu: 110),
        buchung("P", "2026-10-15T10:30:00", .sell, "X", 1, zu: 110),
        buchung("A", "2026-10-15T11:00:00", .sell, "X", 1, zu: 100),
        buchung("M", "2026-10-15T12:00:00", .sell, "Y", 1, zu: 90)]).trades
}

/// Trades mit Verstoß „offene Positionen“ bei Grenze 1: in der App und nach dem Weg durch Datei und Erweiterung.
private func verstoesse(_ trades: [Trade]) throws -> (app: [String], erweiterung: [String]) {
    let regeln = Handelsregeln(maxOffenePositionen: 1)
    let app = Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: phoenix, jetzt: erstellt)
        .filter { $0.art == .offenePositionen }.map(\.trade).sorted()
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: regeln)
    let datei = JournalExport(konten: [konto], zeitzone: phoenix, erstellt: erstellt)
    let export = try JournalExport.lese(try datei.json()).mitTageslage()
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    let erweiterung = anfrage.kontoverstoesse.filter { $0.art == .offenePositionen }.map(\.trade).sorted()
    return (app, erweiterung)
}

/// Der Nachkauf von X steht um 07:00 UTC, auf die Sekunde am Tagesbeginn des Nutzers. Die Erweiterung rückt die
/// Käufe nur mit Datum dorthin; nach gespeicherter Zeit stand bei ihr dann der Verkauf A (aus dem Nachkauf) vorn,
/// X galt als erste Position, und Y mit M trug den Verstoß. In der App stand Y vorn, und X mit P und Z trug ihn.
@Test func r6G2AppUndErweiterungNennenDieselbenTrades() throws {
    let beide = try verstoesse(zweiPositionen(nachkauf: "2026-10-15T07:00:00"))
    #expect(beide.app == ["A", "P", "Z"])
    #expect(beide.erweiterung == beide.app, "App \(beide.app), Erweiterung \(beide.erweiterung)")
}

/// Kontrolle: Der Nachkauf liegt eine Stunde nach dem Tagesbeginn. Beide nennen dieselben Trades.
@Test func r6G2NachkaufNachTagesbeginnKontrolle() throws {
    let beide = try verstoesse(zweiPositionen(nachkauf: "2026-10-15T08:00:00"))
    #expect(beide.app == ["A", "P", "Z"])
    #expect(beide.erweiterung == beide.app, "App \(beide.app), Erweiterung \(beide.erweiterung)")
}

/// G8, Gegenstück zur App: Die Erweiterung rückt ein Datum an den Tagesbeginn des Nutzers. `Trade.neuesteZuerst`
/// nennt für die gerückten Trades dieselbe Folge wie für die der App. Die Erweiterung selbst sortiert nirgends
/// „neueste zuerst“; der Test hält nur fest, dass beide Fassungen derselben Trades gleich geordnet sind.
@Test func r6G8NeuesteZuerstGleichNachDemRuecken() throws {
    let trades = Positionsbildung.bilde([
        buchung("KA", "2026-10-13T12:00:00", .buy, "A", 1, zu: 100),
        buchung("KB", "2026-10-13T12:00:00", .buy, "B", 1, zu: 100),
        buchung("KC", "2026-10-13T12:00:00", .buy, "C", 1, zu: 100),
        buchung("A", "2026-10-15T00:00:00", .sell, "A", 1, zu: 110, nurDatum: true),
        buchung("B", "2026-10-15T02:00:00", .sell, "B", 1, zu: 90),
        buchung("C", "2026-10-15T08:00:00", .sell, "C", 1, zu: 100)]).trades
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades)
    let datei = JournalExport(konten: [konto], zeitzone: phoenix, erstellt: erstellt)
    let gerueckt = try JournalExport.lese(try datei.json()).mitTageslage().konten[0].trades
    let app: [String] = Trade.neuesteZuerst(trades, zeitzone: phoenix).map(\.id)
    let erweiterung: [String] = Trade.neuesteZuerst(gerueckt, zeitzone: phoenix).map(\.id)
    #expect(app == ["C", "A", "B"])
    #expect(erweiterung == app)
}
