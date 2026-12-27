import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 3 (G6): „Plan vor dem Handel“ liest den Plan am
/// Eröffnungstag. Wer Notizen für einen Zeitraum lädt, braucht die der Eröffnungstage (`Planwirkung.tage`), auch
/// wenn sie vor dem Zeitraum liegen. Die Ladewege prüfen `RundeSechsPlanErweiterungTests` und die App-Tests.
/// Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!

private func trade(_ id: String, _ auf: String, _ zu: String, gewinn: Decimal, nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: "SAP", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 100,
          closePrice: 100 + gewinn, profit: gewinn, nurDatum: nurDatum)
}

private func plan(_ tag: String, um iso: String) -> Tagesnotiz {
    Tagesnotiz(tag: Journaltag(tag)!, plan: "Nur Ausbruch", planErstellt: zeit(iso), erstellt: zeit(iso))
}

/// A eröffnet am 30.09. und schließt am 01.10., B handelt am 02.10. Die Notizen, die zählen, sind die vom 30.09.
/// und vom 02.10.
@Test func r6G6TageSindDieEroeffnungstage() {
    let trades = [trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", gewinn: 10),
                  trade("TEST-B", "2026-10-02T09:00:00", "2026-10-02T10:00:00", gewinn: 20)]
    let tage: [String] = Planwirkung.tage(fuer: trades, zeitzone: utc).sorted().map(\.description)
    #expect(tage == ["2026-09-30", "2026-10-02"])
    #expect(Planwirkung.tage(fuer: [], zeitzone: utc).isEmpty)
}

/// Im Kalender des Nutzers: Ein Einstieg um 03:00 UTC liegt in UTC−7 am Vorabend; eine Buchung nur mit Datum
/// behält ihren Buchungstag.
@Test func r6G6TageImKalenderDesNutzers() {
    let trades = [trade("TEST-A", "2026-10-01T03:00:00", "2026-10-01T18:00:00", gewinn: 10),
                  trade("TEST-B", "2026-10-01T00:00:00", "2026-10-05T00:00:00", gewinn: 20, nurDatum: true)]
    let west: [String] = Planwirkung.tage(fuer: trades, zeitzone: phoenix).sorted().map(\.description)
    #expect(west == ["2026-09-30", "2026-10-01"])
    let mitte: [String] = Planwirkung.tage(fuer: trades, zeitzone: utc).sorted().map(\.description)
    #expect(mitte == ["2026-10-01"])
}

/// Der Bericht über Oktober mit den Notizen der Eröffnungstage: 2 Tage mit Plan, 2 Trades, 30. Nur mit den
/// Notizen des Oktobers steht A unter „ohne Plan“; das ist der gemeldete Fall, hier als Gegenstück.
@Test func r6G6BerichtMitDenNotizenDerEroeffnungstage() throws {
    let trades = [trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", gewinn: 10),
                  trade("TEST-B", "2026-10-02T09:00:00", "2026-10-02T10:00:00", gewinn: 20)]
    let notizen = [plan("2026-09-30", um: "2026-09-30T08:00:00"), plan("2026-10-02", um: "2026-10-02T08:00:00")]
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    let tage = Planwirkung.tage(fuer: trades.filter { oktober.enthaelt($0, zeitzone: utc) }, zeitzone: utc)
    let geladen = notizen.filter { tage.contains($0.tag) }
    let voll = Zeitraumbericht(trades: trades, zeitraum: oktober, zeitzone: utc, kontowaehrung: "EUR",
                               notizen: geladen).planwirkung
    #expect(voll.tageMitPlan == 2)
    #expect(voll.tradesMitPlan == 2)
    #expect(voll.nettoMitPlan == 30)
    #expect(voll.nettoJeTagMitPlan == 15)
    #expect(voll.tageOhnePlan == 0)
    let nurOktober = Zeitraumbericht(trades: trades, zeitraum: oktober, zeitzone: utc, kontowaehrung: "EUR",
                                     notizen: [notizen[1]]).planwirkung
    #expect(nurOktober.tageMitPlan == 1)
    #expect(nurOktober.tageOhnePlan == 1)
}
