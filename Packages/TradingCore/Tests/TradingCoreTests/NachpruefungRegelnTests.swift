import Foundation
import Testing
@testable import TradingCore

/// Nachbesserungen aus der Durchsicht der Fixes zur ChatGPT-Gegenprüfung (22.12.2026, nach #313), als Tests.
/// Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let berlin = TimeZone(identifier: "Europe/Berlin")!
private let newYork = TimeZone(identifier: "America/New_York")!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kalender(_ zone: TimeZone) -> Calendar {
    var k = Calendar(identifier: .gregorian)
    k.timeZone = zone
    return k
}

private func handel(_ id: String, von: String, bis: String, ergebnis: Decimal) -> Trade {
    Trade(id: id, symbol: "DE40", side: .buy, lots: 1, openTime: zeit(von), closeTime: zeit(bis), openPrice: 100,
          closePrice: 100 + ergebnis, profit: ergebnis)
}

/// Buchung nur mit Datum, wie Trade Republic und Scalable sie liefern: 00:00 UTC des Buchungstags.
private func buchung(_ id: String, _ tag: String, _ ergebnis: Decimal) -> Trade {
    Trade(id: id, symbol: id, side: .buy, lots: 1, openTime: zeit(tag), closeTime: zeit(tag), openPrice: 100,
          closePrice: 100 + ergebnis, profit: ergebnis, nurDatum: true)
}

private func krypto(_ id: String, _ iso: String, _ kennung: String, _ seite: Side, menge: Decimal,
                    preis: Decimal, waehrung: String) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: kennung, name: "", seite: seite, menge: menge, preis: preis,
                betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: waehrung, produktart: .krypto)
}

// MARK: Buchung nur mit Datum neben einem Trade mit Uhrzeit am selben Tag

@Test func datumsbuchungNebenTradeMitUhrzeitZaehltInDerGuenstigstenReihenfolge() {
    // A +50 um 08 Uhr, B −120 nur mit Datum am selben Tag. Lag B vor A, stand der Monat bei −120; lag B nach A,
    // bei −70. Die Reihenfolge ist unbekannt, die Grenze von 100 also nicht sicher erreicht.
    let regeln = Handelsregeln(maxMonatsverlust: 100)
    let trades = [handel("A", von: "2026-10-05T08:00:00Z", bis: "2026-10-05T09:00:00Z", ergebnis: 50),
                  buchung("B", "2026-10-05T00:00:00Z", -120),
                  handel("C", von: "2026-10-07T08:00:00Z", bis: "2026-10-07T09:00:00Z", ergebnis: 10)]
    #expect(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: berlin).isEmpty)
    let nachSchluss = trades.prefix(2).sorted { $0.closeTime < $1.closeTime }
    #expect(Regelpruefung.tiefststand(nachSchluss, kalender: kalender(berlin)) == -70)
}

@Test func datumsbuchungErreichtDieGrenzeInJederReihenfolge() {
    // A +10 und B −120: −120 oder −110. In beiden Reihenfolgen ist die Grenze von 100 erreicht.
    let regeln = Handelsregeln(maxMonatsverlust: 100)
    let trades = [handel("A", von: "2026-10-05T08:00:00Z", bis: "2026-10-05T09:00:00Z", ergebnis: 10),
                  buchung("B", "2026-10-05T00:00:00Z", -120),
                  handel("C", von: "2026-10-07T08:00:00Z", bis: "2026-10-07T09:00:00Z", ergebnis: 10)]
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: berlin)) == ["C monatsverlust"])
}

@Test func datumsbuchungStehtAnDerStelleMitDemHoechstenTiefststand() {
    // A −30 um 08 Uhr, C +40 um 10 Uhr, B −80 nur mit Datum. B zuerst: −80, −110, −70. B in der Mitte: −30, −110,
    // −70. B zuletzt: −30, +10, −70. Sicher ist nur ein Tiefststand von −70.
    let trades = [buchung("B", "2026-10-05T00:00:00Z", -80),
                  handel("A", von: "2026-10-05T07:00:00Z", bis: "2026-10-05T08:00:00Z", ergebnis: -30),
                  handel("C", von: "2026-10-05T09:00:00Z", bis: "2026-10-05T10:00:00Z", ergebnis: 40)]
    #expect(Regelpruefung.tiefststand(trades, kalender: kalender(berlin)) == -70)
    // Ohne Buchung nur mit Datum bleibt die Schlussreihenfolge maßgeblich: −30, dann +10.
    #expect(Regelpruefung.tiefststand(Array(trades.dropFirst()), kalender: kalender(berlin)) == -30)
}

@Test func buchungAmFolgetagWestlichVonUTCHebtDenVerlustVomVortagNichtAuf() {
    // New York: A schließt am 19.10. um 22 Uhr Ortszeit (20.10. 02:00 UTC) mit −120. B ist am 20.10. nur mit Datum
    // gebucht (00:00 UTC) und liegt nach Uhrzeit sortiert vor A, gehört aber zum Folgetag. Die Grenze von 100 war
    // am 19.10. erreicht: B ist schon ein Einstieg danach, und sein Gewinn hebt sie nicht wieder auf.
    let regeln = Handelsregeln(maxMonatsverlust: 100)
    let trades = [handel("A", von: "2026-10-20T01:00:00Z", bis: "2026-10-20T02:00:00Z", ergebnis: -120),
                  buchung("B", "2026-10-20T00:00:00Z", 50),
                  handel("C", von: "2026-10-22T15:00:00Z", bis: "2026-10-22T16:00:00Z", ergebnis: 10)]
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: newYork)) == ["B monatsverlust", "C monatsverlust"])
}

// MARK: Käufe hinter dem Trade im Export unlesbar

@Test func unlesbareKaeufeLassenDenTradeEinenAusAusfuehrungenBleiben() throws {
    var trade = handel("S1", von: "2026-10-15T08:00:00Z", bis: "2026-10-15T10:00:00Z", ergebnis: 12)
    trade.lose = [Einstiegslos(zeit: zeit("2026-10-15T08:00:00Z"), menge: 1)]
    var json = try #require(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(trade)) as? [String: Any])
    json["lose"] = [["zeit": "kaputt", "menge": "1"]]
    let gelesen = try JSONDecoder().decode(Trade.self, from: try JSONSerialization.data(withJSONObject: json))
    // Leer, nicht `nil`: Der Trade stammt weiter aus Ausführungen, sein Schlüssel trägt keinen Einstiegskurs.
    #expect(gelesen.lose == [])
    #expect(gelesen.positionsschluessel == trade.positionsschluessel)
    // Ohne das Feld ist es ein Ticket: Schlüssel mit Einstiegskurs.
    json["lose"] = nil
    let ticket = try JSONDecoder().decode(Trade.self, from: try JSONSerialization.data(withJSONObject: json))
    #expect(ticket.lose == nil && ticket.positionsschluessel != trade.positionsschluessel)
}

// MARK: 16 Nachtrag: gleichgesetzte Währung in der Kennung

@Test func teilverkaufUeberUSDTUndOffenerRestAusUSDSindEinePosition() {
    // 2 ETH über ETH/USD gekauft, 1 über ETH/USDT verkauft, Namen leer. Verkaufter Teil und offener Rest gehören
    // zur selben Position und zählen bei „Trades je Tag“ als einer.
    let bildung = Positionsbildung.bilde([
        krypto("KTEST1", "2026-03-06T09:00:00Z", "ETH/USD", .buy, menge: 2, preis: 2500, waehrung: "USD"),
        krypto("KTEST2", "2026-03-06T10:00:00Z", "ETH/USDT", .sell, menge: 1, preis: 2600, waehrung: "USDT")])
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
    #expect(bildung.trades.map(\.symbol) == ["ETH/USD"])
    #expect(offen.compactMap(\.positionsschluessel) == bildung.trades.map(\.positionsschluessel))
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    #expect(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: berlin, offene: offen,
                                 jetzt: zeit("2026-03-06T12:00:00Z")).isEmpty)
    // Kauf und Verkauf über dasselbe Paar: Der Trade trägt weiter dessen Kennung.
    let nurUSDT = Positionsbildung.bilde([
        krypto("KTEST3", "2026-03-06T09:00:00Z", "ETH/USDT", .buy, menge: 1, preis: 2500, waehrung: "USDT"),
        krypto("KTEST4", "2026-03-06T10:00:00Z", "ETH/USDT", .sell, menge: 1, preis: 2600, waehrung: "USDT")])
    #expect(nurUSDT.trades.map(\.symbol) == ["ETH/USDT"])
}

@Test func splitAufUSDTPaarTrifftDenGleichgesetztenBestand() {
    let kauf = krypto("KTEST1", "2026-03-06T09:00:00Z", "ETH/USDT", .buy, menge: 1, preis: 2000, waehrung: "USDT")
    let split = Kapitalmassnahme(id: "MTEST1", zeit: zeit("2026-03-07T00:00:00Z"), art: .split, vorgang: "SPLIT",
                                 kennung: "ETH/USDT", menge: 1)
    let bildung = Positionsbildung.bilde([kauf], kapitalmassnahmen: [split])
    #expect(bildung.offen.map(\.menge) == [2] && bildung.offen.map(\.preis) == [1000])
}
