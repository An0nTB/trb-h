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

// MARK: Erster Trade des Tages über die Zeitraumgrenze (Durchsicht zu Paket 3)

/// S handelt am 30.09. von 08:00 bis 08:30. A eröffnet am 30.09. um 09:00 und schließt am 01.10. Der Plan für den
/// 30.09. entstand um 08:45, nach dem ersten Trade des Tages. Im Bericht für Oktober zählt nur A, der erste Trade
/// des Tages bleibt S: ohne Plan. Im September steht S ebenso. Mit dem Plan von 07:45 stehen beide unter „mit Plan“.
@Test func r6G6ErsterTradeDesTagesZaehltAuchAusDemVormonat() throws {
    let s = trade("TEST-S", "2026-09-30T08:00:00", "2026-09-30T08:30:00", gewinn: 5)
    let a = trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", gewinn: 10)
    let spaet = plan("2026-09-30", um: "2026-09-30T08:45:00")
    let frueh = plan("2026-09-30", um: "2026-09-30T07:45:00")
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    let september = try #require(Zeitspanne.monat(jahr: 2026, monat: 9, zeitzone: utc))
    func wirkung(_ zeitraum: Zeitspanne, _ notiz: Tagesnotiz) -> Planwirkung {
        Zeitraumbericht(trades: [s, a], zeitraum: zeitraum, zeitzone: utc, kontowaehrung: "EUR",
                        notizen: [notiz]).planwirkung
    }
    let imOktober = wirkung(oktober, spaet)
    #expect(imOktober.tageMitPlan == 0)
    #expect(imOktober.tageOhnePlan == 1 && imOktober.tradesOhnePlan == 1 && imOktober.nettoOhnePlan == 10)
    let imSeptember = wirkung(september, spaet)
    #expect(imSeptember.tageMitPlan == 0)
    #expect(imSeptember.tageOhnePlan == 1 && imSeptember.tradesOhnePlan == 1 && imSeptember.nettoOhnePlan == 5)
    let mitPlan = wirkung(oktober, frueh)
    #expect(mitPlan.tageMitPlan == 1 && mitPlan.tradesMitPlan == 1 && mitPlan.nettoMitPlan == 10)
    #expect(mitPlan.tageOhnePlan == 0)
}

/// Spiegelbild am Ende des Zeitraums: S eröffnet am 15.10. um 08:00 und schließt erst am 02.11., A handelt am 15.10.
/// von 09:00 bis 10:00, der Plan entstand um 08:45. Im Oktober zählt nur A; der erste Trade des Tages war S.
@Test func r6G6ErsterTradeDesTagesSchliesstErstImFolgemonat() throws {
    let s = trade("TEST-S", "2026-10-15T08:00:00", "2026-11-02T09:00:00", gewinn: 5)
    let a = trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T10:00:00", gewinn: 20)
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    let w = Zeitraumbericht(trades: [s, a], zeitraum: oktober, zeitzone: utc, kontowaehrung: "EUR",
                            notizen: [plan("2026-10-15", um: "2026-10-15T08:45:00")]).planwirkung
    #expect(w.tageMitPlan == 0)
    #expect(w.tageOhnePlan == 1 && w.tradesOhnePlan == 1 && w.nettoOhnePlan == 20)
}

/// `umfeld` zählt nicht mit und bestimmt nur den ersten Einstieg. Ohne Umfeld gilt der erste der Trades wie bisher;
/// ein Umfeld-Trade nur mit Datum sagt nichts über die Uhrzeit; einer an einem anderen Tag ändert nichts.
@Test func r6G6UmfeldBestimmtNurDenErstenEinstieg() {
    let s = trade("TEST-S", "2026-09-30T08:00:00", "2026-09-30T08:30:00", gewinn: 5)
    let a = trade("TEST-A", "2026-09-30T09:00:00", "2026-10-01T10:00:00", gewinn: 10)
    let notiz = plan("2026-09-30", um: "2026-09-30T08:45:00")
    let mit = Planwirkung(trades: [a], notizen: [notiz], zeitzone: utc, umfeld: [s, a])
    #expect(mit.tageOhnePlan == 1 && mit.tradesOhnePlan == 1 && mit.nettoOhnePlan == 10 && mit.tageMitPlan == 0)
    let ohne = Planwirkung(trades: [a], notizen: [notiz], zeitzone: utc)
    #expect(ohne.tageMitPlan == 1 && ohne.tradesMitPlan == 1 && ohne.tageOhnePlan == 0)
    let nurDatum = trade("TEST-D", "2026-09-30T00:00:00", "2026-09-30T00:00:00", gewinn: 1, nurDatum: true)
    #expect(Planwirkung(trades: [a], notizen: [notiz], zeitzone: utc, umfeld: [nurDatum]).tageMitPlan == 1)
    let vortag = trade("TEST-V", "2026-09-29T08:00:00", "2026-09-29T08:30:00", gewinn: 1)
    #expect(Planwirkung(trades: [a], notizen: [notiz], zeitzone: utc, umfeld: [vortag]).tageMitPlan == 1)
}
