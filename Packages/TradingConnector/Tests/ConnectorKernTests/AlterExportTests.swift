import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Exportdatei einer App vor Rechenkern 0.31.0 in der neuen Erweiterung (Durchsicht nach #313, 22.12.2026): Dort
/// fehlen die Käufe hinter einem Trade (`Trade.lose`), und offene Positionen tragen den Schlüssel ohne
/// Einstiegskurs. Gelesen über den echten Ladeweg (`Exportdatei.lade`). Erfundene Trades.

private let berlin = TimeZone(identifier: "Europe/Berlin")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

/// Teil einer Position, eröffnet am 15.10.2026 um 08:00 UTC; ohne `lose`, wie ein Export vor 0.31.0 ihn schreibt.
private func teil(_ id: String, _ symbol: String, bis: String, einstieg: Decimal, menge: Decimal) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: menge, openTime: zeit("2026-10-15T08:00:00Z"), closeTime: zeit(bis),
          openPrice: einstieg, closePrice: 112, profit: (112 - einstieg) * menge)
}

private func export(_ trades: [Trade], regeln: Handelsregeln, offen: [OffenerTrade] = []) -> JournalExport {
    JournalExport(konten: [.init(broker: "Scalable", kontonummer: "TEST0001", waehrung: "EUR", trades: trades,
                                 regeln: regeln, offen: offen)],
                  zeitzone: berlin, erstellt: zeit("2026-10-15T18:00:00Z"))
}

/// Schreibt die Datei mit dem Rechenkern `rechenkern` in einen eigenen Ordner und liest sie wie die Erweiterung.
private func geladen(_ export: JournalExport, rechenkern: String) throws -> JournalExport {
    var datei = export
    datei.rechenkern = rechenkern
    let ordner = FileManager.default.temporaryDirectory
        .appending(path: "tb-test-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: ordner) }
    try datei.json().write(to: ordner.appending(path: JournalExport.dateiname))
    guard case let .geladen(gelesen) = Exportdatei.lade(ordner: ordner.path) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    return gelesen
}

@Test func alterExportZaehltTeilverkaeufeEinerPositionAlsEinenTrade() throws {
    // Kauf 2 × 100 um 08 Uhr, Nachkauf 1 × 110. S1 verkauft 1 Stück (Einstand 100), S2 den Rest (Einstand im
    // Schnitt 105). Beide tragen die Eröffnung 08 Uhr: eine Position, ein Trade des Tages.
    let trades = [teil("S1", "SAP", bis: "2026-10-15T10:00:00Z", einstieg: 100, menge: 1),
                  teil("S2", "SAP", bis: "2026-10-15T11:00:00Z", einstieg: 105, menge: 2)]
    let datei = export(trades, regeln: Handelsregeln(maxTradesJeTag: 1))

    let alt = try geladen(datei, rechenkern: "0.30.0")
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: alt)
    #expect(anfrage.verstoesse(anfrage.konto.trades).isEmpty)

    // Datei der jetzigen App: Ohne `lose` sind es Tickets, und zwei Tickets mit anderem Einstiegskurs sind zwei
    // Positionen (ChatGPT-Gegenprüfung, Befund 10).
    let neu = try geladen(datei, rechenkern: TradingCore.version)
    let anfrageNeu = try Anfrage.lies(["monat": "2026-10"], export: neu)
    #expect(kurz(anfrageNeu.verstoesse(anfrageNeu.konto.trades)) == ["S2 tradesJeTag"])
}

@Test func alterExportHaeltDenOffenenRestBeiSeinerTeilgeschlossenenPosition() throws {
    // MetaTrader: T1 ist die Teilschließung, T2 der offene Rest mit derselben Eröffnung. Die alte App schrieb den
    // Schlüssel des offenen Rests ohne Einstiegskurs.
    let eroeffnung = zeit("2026-10-15T08:00:00Z")
    let rest = OffenerTrade(id: "T2", openTime: eroeffnung,
                            positionsschluessel: "DE40|\(Side.buy)|\(eroeffnung.timeIntervalSinceReferenceDate)")
    let datei = export([teil("T1", "DE40", bis: "2026-10-15T10:00:00Z", einstieg: 100, menge: 1)],
                       regeln: Handelsregeln(maxTradesJeTag: 1, maxOffenePositionen: 1), offen: [rest])
    let alt = try geladen(datei, rechenkern: "0.30.0")
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: alt)
    #expect(anfrage.verstoesse(anfrage.konto.trades).isEmpty)
    #expect(anfrage.offeneVerstoesse().isEmpty)
}

@Test func doppelterPruefstandAusAeltererDateiErscheintEinmal() throws {
    // Zwei Karten „Day“ und „day“: Die App vor 0.34.0 schrieb beiden Karten beide Prüfstände in die Datei
    // (ChatGPT-Gegenprüfung, Befund 23). Je Setup und Kontoart zählt einer.
    var verlust = Trade(id: "A", symbol: "DE40", side: .buy, lots: 1, openTime: zeit("2026-10-15T08:00:00Z"),
                        closeTime: zeit("2026-10-15T09:00:00Z"), openPrice: 100, closePrice: 90, stopLoss: 90, profit: -10)
    verlust.wertJePunkt = 1
    let staende = ["Day", "day"].map { Setuppruefung(setup: $0, kontoart: .echt, trades: [verlust], schwelle: 1) }
    var datei = JournalExport(konten: [.init(broker: "XTB", kontonummer: "TEST0002", waehrung: "EUR", trades: [verlust],
                                             journal: ["A": Journalangaben(setup: "Day")])],
                              zeitzone: berlin, erstellt: zeit("2026-10-15T18:00:00Z"))
    datei.playbook = ["Day", "day"].map {
        JournalExport.Playbookkarte(name: $0, pruefungNachTrades: 1, pruefung: staende)
    }
    #expect(datei.pruefstaende.map(\.setup) == ["Day"])
    let status = Verbindungsstatus.pruefstand(datei).joined()
    #expect(status.components(separatedBy: "(Echtgeld)").count == 2)
    let abschnitt = try Anfrage.lies(["monat": "2026-10"], export: datei).setuppruefungAbschnitt().joined(separator: "\n")
    #expect(abschnitt.components(separatedBy: "\n").filter { $0.lowercased().hasPrefix("| day ") }.count == 1)
}
