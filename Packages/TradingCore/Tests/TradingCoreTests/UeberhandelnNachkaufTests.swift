import Foundation
import Testing
@testable import TradingCore

/// „Überhandeln“ zählt Nachkäufe mit, wie die Regel „Höchstens Trades je Tag“ (Tim 23.12.2026, Doc 02 Nr. 83).
/// Erfundene Ausführungen, Sollwerte von Hand.
private func nkZeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let nkUTC = TimeZone(secondsFromGMT: 0)!

private func nkKauf(_ id: String, _ iso: String, menge: Decimal, name: String = "SAP") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: nkZeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .buy, menge: menge,
                preis: 100, betrag: -menge * 100, gebuehr: 0, waehrung: "EUR")
}

private func nkVerkauf(_ id: String, _ iso: String, menge: Decimal, name: String = "SAP") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: nkZeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .sell, menge: menge,
                preis: 101, betrag: menge * 101, gebuehr: 0, waehrung: "EUR")
}

/// Trades des Befunds „Überhandeln“ bei eigener Grenze; `nil` ohne Befund.
private func nkUeberhandelt(_ trades: [Trade], grenze: Int) -> [String]? {
    var s = Fehlermuster.Schwellen()
    s.maxTradesProTag = grenze
    return Fehlermuster.pruefe(trades, zeitzone: nkUTC, schwellen: s).first { $0.muster == .ueberhandeln }?.trades
}

/// Trades, die die Regel „Höchstens Trades je Tag“ bei derselben Grenze meldet.
private func nkRegel(_ trades: [Trade], grenze: Int) -> [String] {
    Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxTradesJeTag: grenze), zeitzone: nkUTC)
        .filter { $0.art == .tradesJeTag }.map(\.trade)
}

@Test func ueberhandelnZaehltDenNachkaufMit() {
    // Kauf und Nachkauf einer Aktie, zusammen verkauft, danach eine zweite Aktie: drei Käufe, zwei Trades.
    // Grenze 2: Der dritte Kauf ist zu viel. Vorher zählte der Nachkauf nicht, und es gab keinen Befund.
    let trades = Positionsbildung.bilde([nkKauf("K1", "2026-10-15T09:00:00Z", menge: 10),
                                         nkKauf("K2", "2026-10-15T10:00:00Z", menge: 10),
                                         nkVerkauf("S", "2026-10-15T11:00:00Z", menge: 20),
                                         nkKauf("K3", "2026-10-15T12:00:00Z", menge: 5, name: "BMW"),
                                         nkVerkauf("S3", "2026-10-15T13:00:00Z", menge: 5, name: "BMW")]).trades
    #expect(trades.map(\.id).sorted() == ["S", "S3"])
    #expect(Fehlermuster.tradesJeTag(trades, zeitzone: nkUTC) == [nkZeit("2026-10-15T00:00:00Z"): 3])
    #expect(nkUeberhandelt(trades, grenze: 2) == ["S3"])
    // Dieselbe Zahl wie die Regel: Sie meldet bei Grenze 2 denselben Trade.
    #expect(nkRegel(trades, grenze: 2) == ["S3"])
    #expect(nkUeberhandelt(trades, grenze: 3) == nil && nkRegel(trades, grenze: 3).isEmpty)
}

@Test func ueberhandelnTrifftDenTradeHinterDemNachkauf() {
    // Der Nachkauf ist der dritte Kauf des Tages: Zu viel ist der Trade, in dem er steckt, nicht die zweite Aktie.
    let trades = Positionsbildung.bilde([nkKauf("K1", "2026-10-15T09:00:00Z", menge: 10),
                                         nkKauf("K3", "2026-10-15T09:30:00Z", menge: 5, name: "BMW"),
                                         nkKauf("K2", "2026-10-15T10:00:00Z", menge: 10),
                                         nkVerkauf("S", "2026-10-15T11:00:00Z", menge: 20),
                                         nkVerkauf("S3", "2026-10-15T12:00:00Z", menge: 5, name: "BMW")]).trades
    #expect(nkUeberhandelt(trades, grenze: 2) == ["S"])
    #expect(nkRegel(trades, grenze: 2) == ["S"])
}

@Test func ueberhandelnNachkaufZaehltAmTagSeinesKaufs() {
    // Kauf am 15., Nachkauf am 16., dazu am 16. eine zweite Aktie: Am 16. sind es zwei Käufe. Vorher zählte der
    // Nachkauf am Tag der Eröffnung mit, also gar nicht.
    let trades = Positionsbildung.bilde([nkKauf("K1", "2026-10-15T09:00:00Z", menge: 10),
                                         nkKauf("K2", "2026-10-16T09:00:00Z", menge: 10),
                                         nkKauf("K3", "2026-10-16T10:00:00Z", menge: 5, name: "BMW"),
                                         nkVerkauf("S", "2026-10-16T11:00:00Z", menge: 20),
                                         nkVerkauf("S3", "2026-10-16T12:00:00Z", menge: 5, name: "BMW")]).trades
    #expect(Fehlermuster.tradesJeTag(trades, zeitzone: nkUTC)
        == [nkZeit("2026-10-15T00:00:00Z"): 1, nkZeit("2026-10-16T00:00:00Z"): 2])
    #expect(nkUeberhandelt(trades, grenze: 1) == ["S3"])
    #expect(nkRegel(trades, grenze: 1) == ["S3"])
}

@Test func ueberhandelnTeilverkaeufeEinesKaufsBleibenEinEinstieg() {
    // Ein Kauf, in zwei Teilen verkauft, danach eine zweite Aktie: zwei Käufe, drei Trades. Bei Grenze 1 ist nur
    // die zweite Aktie zu viel; die beiden Teile des ersten Kaufs zählen zusammen einmal.
    let trades = Positionsbildung.bilde([nkKauf("K1", "2026-10-15T09:00:00Z", menge: 20),
                                         nkVerkauf("S1", "2026-10-15T10:00:00Z", menge: 10),
                                         nkVerkauf("S2", "2026-10-15T11:00:00Z", menge: 10),
                                         nkKauf("K3", "2026-10-15T12:00:00Z", menge: 5, name: "BMW"),
                                         nkVerkauf("S3", "2026-10-15T13:00:00Z", menge: 5, name: "BMW")]).trades
    #expect(Fehlermuster.tradesJeTag(trades, zeitzone: nkUTC) == [nkZeit("2026-10-15T00:00:00Z"): 2])
    #expect(nkUeberhandelt(trades, grenze: 1) == ["S3"])
    #expect(nkRegel(trades, grenze: 1) == ["S3"])
}
