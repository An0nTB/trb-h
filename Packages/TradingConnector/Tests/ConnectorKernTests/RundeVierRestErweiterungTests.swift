import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befund E2 über die Erweiterung: Sie liest aus der Datei,
/// welche Stücke beim Schluss einer Position als Rest blieben und welcher Verkauf aus dem Rest kam, und kommt zum
/// selben Urteil wie der Rechenkern in der App. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func buchung(_ id: String, _ iso: String, _ seite: Side, menge: Decimal, preis: Decimal, name: String = "ETH",
                     nurDatum: Bool = false, ertrag: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/EUR", name: name, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", ertrag: ertrag)
}

private func offene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

/// Die Abfrage eines Monats über die Datei, wie die App sie schreibt und die Erweiterung sie lädt (`Exportdatei`):
/// einmal als JSON geschrieben und wieder gelesen.
private func abfrage(_ bildung: Positionsbildung.Ergebnis, _ regeln: Handelsregeln, monat: String, erstellt: String,
                     zone: TimeZone = TimeZone(identifier: "UTC")!) throws -> Anfrage {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: regeln, offen: offene(bildung))
    let datei = try JournalExport(konten: [konto], zeitzone: zone, erstellt: zeit(erstellt)).json()
    return try Anfrage.lies(["monat": monat],
                            export: try JournalExport.lese(datei).mitTageslage().mitPositionenWieImExport())
}

/// Höchstens eine offene Position. 1 ETH gekauft, 0,998 verkauft: 0,002 ETH bleiben als Rest, ETH ist zu. Der
/// BTC-Kauf danach ist die einzige offene Position, auch nachdem der Rest am 20.09. verkauft ist. Vorher zählte die
/// Erweiterung ETH bis zum 20.09. als offen und meldete den BTC-Kauf.
@Test func r4E2ErweiterungLaesstDenRestverkaufDiePositionNichtOeffnen() throws {
    let bildung = Positionsbildung.bilde([
        buchung("KE", "2026-09-01T09:00:00Z", .buy, menge: 1, preis: 2000),
        buchung("SE1", "2026-09-01T10:00:00Z", .sell, menge: zahl("0.998"), preis: 2000),
        buchung("KB", "2026-09-01T11:00:00Z", .buy, menge: zahl("0.01"), preis: 60000, name: "BTC"),
        buchung("SE2", "2026-09-20T12:00:00Z", .sell, menge: zahl("0.002"), preis: 3000)])
    let anfrage = try abfrage(bildung, Handelsregeln(maxOffenePositionen: 1), monat: "2026-09",
                              erstellt: "2026-09-21T00:00:00Z")
    #expect(anfrage.konto.trades.map(\.id) == ["SE1", "SE2"])
    #expect(kurz(anfrage.offeneVerstoesse()) == [])
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades)) == [])
}

/// Höchstens ein Trade je Tag. Der Nachkauf um 10:00 in die laufende Position ist Einstieg 2, auch wenn er nach
/// dem Verkauf um 11:00 als Rest liegen bleibt. Vorher fehlte er in der Datei ganz, die Erweiterung meldete nichts.
@Test func r4E2ErweiterungZaehltDenNachkaufImRestAlsEinstieg() throws {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-09-01T09:00:00Z", .buy, menge: 1, preis: 2000),
        buchung("K2", "2026-09-01T10:00:00Z", .buy, menge: zahl("0.002"), preis: 2000),
        buchung("S1", "2026-09-01T11:00:00Z", .sell, menge: 1, preis: 2000)])
    let anfrage = try abfrage(bildung, Handelsregeln(maxTradesJeTag: 1), monat: "2026-09",
                              erstellt: "2026-09-02T00:00:00Z")
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades)) == ["S1 tradesJeTag"])
}

/// Nutzer in UTC−4, höchstens ein Trade je Tag. Ein Kauf nur mit Datum, davon 0,998 verkauft und 0,002 als Rest:
/// ein Einstieg. Die Erweiterung rückt das Datum auf den Tagesbeginn des Nutzers, im verkauften Teil und im Rest
/// gleich; sonst stünde derselbe Kauf an zwei Stellen und zählte als zwei Einstiege.
@Test func r4E2ErweiterungRuecktDenKaufImRestWieImVerkauftenTeil() throws {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00Z", .buy, menge: 1, preis: 2000, nurDatum: true),
        buchung("S1", "2026-10-15T15:00:00Z", .sell, menge: zahl("0.998"), preis: 2000)])
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let anfrage = try abfrage(bildung, regeln, monat: "2026-10", erstellt: "2026-10-16T12:00:00Z", zone: zone)
    let trade = try #require(anfrage.konto.trades.first)
    #expect(trade.lose?.map(\.zeit) == [zeit("2026-10-15T04:00:00Z")])
    #expect(trade.rest?.map(\.zeit) == [zeit("2026-10-15T04:00:00Z")])
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades)) == [])
    // Dasselbe Urteil wie in der App, die nicht rückt.
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: zone)) == [])
}

/// Nutzer in UTC−4. Ein Kauf nur mit Datum bleibt als Rest hinter einem Verkauf, dessen eigener Kauf und Schluss
/// eine Uhrzeit haben: Der Trade trägt kein „nur Datum“, der Kauf im Rest schon. Die Erweiterung rückt ihn trotzdem
/// auf den Tagesbeginn des Nutzers und zählt ihn am 16.10. wie die App.
@Test func r4E2ErweiterungRuecktDenKaufImRestAuchHinterEinemTradeMitUhrzeit() throws {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00Z", .buy, menge: 1, preis: 2000),
        buchung("K2", "2026-10-16T00:00:00Z", .buy, menge: zahl("0.002"), preis: 2000, nurDatum: true),
        buchung("S1", "2026-10-16T15:00:00Z", .sell, menge: 1, preis: 2000)])
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let anfrage = try abfrage(bildung, regeln, monat: "2026-10", erstellt: "2026-10-17T12:00:00Z", zone: zone)
    let trade = try #require(anfrage.konto.trades.first)
    #expect(!trade.nurDatum)
    #expect(trade.lose?.map(\.zeit) == [zeit("2026-10-15T09:00:00Z")])
    #expect(trade.rest == [Einstiegslos(zeit: zeit("2026-10-16T04:00:00Z"), menge: zahl("0.002"), preis: 2000,
                                        nurDatum: true)])
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades)) == [])
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: zone)) == [])
}

/// Eine Gutschrift, die beim Schluss der Position als Rest blieb, ist kein Einstieg. Die Antwort zählt den Trade im
/// Satz zu den Käufen ohne Einstieg mit: Sonst bliebe offen, warum zwei Käufe die Grenze eins nicht reißen.
@Test func r4E2ErweiterungNenntDieGutschriftImRest() throws {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-09-01T09:00:00Z", .buy, menge: 1, preis: 2000),
        buchung("G1", "2026-09-01T10:00:00Z", .buy, menge: zahl("0.002"), preis: 2000, ertrag: true),
        buchung("S1", "2026-09-01T11:00:00Z", .sell, menge: 1, preis: 2000)])
    let anfrage = try abfrage(bildung, Handelsregeln(maxTradesJeTag: 1), monat: "2026-09",
                              erstellt: "2026-09-02T00:00:00Z")
    #expect(anfrage.konto.trades.first?.rest?.map(\.automatisch) == [true])
    #expect(kurz(anfrage.verstoesse(anfrage.konto.trades)) == [])
    #expect(Ausgabe.auswertung(anfrage).contains("Betroffen: Trades im Zeitraum 1, jetzt offene Käufe 0."))
}
