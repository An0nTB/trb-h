import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D9 und D10 an der Erweiterung: Westlich von UTC
/// rückt sie Buchungen nur mit Datum auf den Beginn ihres Buchungstags beim Nutzer. Die Datei, wie die App sie
/// schrieb, und die gerückte ergeben dieselben Verstöße. Nur erfundene Daten.

/// Feste Zone UTC−4, ohne Sommerzeit.
private let atlantik = TimeZone(identifier: "America/Puerto_Rico")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X",
                  nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "TEST0000-" + name, name: name, seite: .buy,
                menge: menge, preis: preis, betrag: -menge * preis, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: false, kennung: "TEST0000-" + name, name: name, seite: .sell,
                menge: menge, preis: preis, betrag: menge * preis, waehrung: "EUR")
}

/// Export eines Kontos in der Zone UTC−4 mit den Trades und offenen Käufen aus `buchungen`, dazu Trades von Hand.
private func export(_ buchungen: [Ausfuehrung], regeln: Handelsregeln, hand: [Trade] = []) -> JournalExport {
    let bildung = Positionsbildung.bilde(buchungen)
    var konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: hand + bildung.trades, regeln: regeln)
    konto.offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                      geplant: { _ in nil })
    return JournalExport(konten: [konto], zeitzone: atlantik, erstellt: zeit("2026-10-20T14:00:00"))
}

private func kurz(_ verstoesse: [Regelverstoss]) -> [String] {
    verstoesse.map { "\($0.trade) \($0.art) \(Int($0.tag.timeIntervalSince(zeit("2026-10-15T00:00:00")) / 3600))" }
}

// MARK: D10 Ein Kauf nur mit Datum verschmilzt nicht mit einem Kauf mit Uhrzeit

@Test func d10KaufOhneUhrzeitUndKaufUmZwoelfUhrBleibenZweiEinstiege() throws {
    // X: Kauf am 15.10. nur mit Datum, Kauf um 12:00 UTC, Verkauf beider Stücke um 15:00 UTC. Höchstens ein Trade
    // je Tag: Der zweite Kauf ist einer zu viel. Bis 0.33.0 rückte das Datum auf 12:00 UTC und fiel mit dem
    // echten Kauf zusammen.
    let roh = export([kauf("TEST-K1", "2026-10-15T00:00:00", menge: 1, preis: 100, nurDatum: true),
                      kauf("TEST-K2", "2026-10-15T12:00:00", menge: 1, preis: 110),
                      verkauf("TEST-S", "2026-10-15T15:00:00", menge: 2, preis: 120)],
                     regeln: Handelsregeln(maxTradesJeTag: 1))
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        // Der Tag des Verstoßes beginnt um 04:00 UTC: der 15.10. beim Nutzer.
        #expect(kurz(anfrage.bericht().regelverstoesse) == ["TEST-S tradesJeTag 4"])
        let befund = try #require(anfrage.auswertung().befunde.first { $0.muster == .ueberhandeln })
        #expect(befund.trades == ["TEST-S"] && befund.netto == 30)
    }
}

@Test func d10KaufGenauZumTagesbeginnDesNutzersBleibtEinEigenerEinstieg() throws {
    // Der Kauf mit Uhrzeit liegt genau auf 00:00 Ortszeit (04:00 UTC), wohin die Erweiterung das Datum rückt.
    let roh = export([kauf("TEST-K1", "2026-10-15T00:00:00", menge: 1, preis: 100, nurDatum: true),
                      kauf("TEST-K2", "2026-10-15T04:00:00", menge: 1, preis: 110),
                      verkauf("TEST-S", "2026-10-15T15:00:00", menge: 2, preis: 120)],
                     regeln: Handelsregeln(maxTradesJeTag: 1))
    let gerueckt = try #require(roh.mitTageslage().konten.first?.trades.first)
    #expect(gerueckt.kaufzeiten.map(\.zeit) == [zeit("2026-10-15T04:00:00"), zeit("2026-10-15T04:00:00")])
    #expect(gerueckt.kaufzeiten.map(\.nurDatum) == [true, false])
    #expect(gerueckt.openTime == zeit("2026-10-15T04:00:00") && gerueckt.closeTime == zeit("2026-10-15T15:00:00"))
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(kurz(anfrage.bericht().regelverstoesse) == ["TEST-S tradesJeTag 4"])
    }
}

@Test func d10KaufMitUhrzeitHinterTradeNurMitDatumBleibtAnSeinerZeit() throws {
    // Kauf im September nur mit Datum, Nachkauf am 15.10. um 01:00 UTC (21:00 Ortszeit am 14.10.), Verkauf nur
    // mit Datum am 16.10. Gerückt werden das Datum des ersten Kaufs und des Verkaufs, nicht der Nachkauf.
    let roh = export([kauf("TEST-K1", "2026-09-30T00:00:00", menge: 1, preis: 100, nurDatum: true),
                      kauf("TEST-K2", "2026-10-15T01:00:00", menge: 1, preis: 110),
                      Ausfuehrung(id: "TEST-S", zeit: zeit("2026-10-16T00:00:00"), nurDatum: true,
                                  kennung: "TEST0000-X", name: "X", seite: .sell, menge: 2, preis: 120, betrag: 240,
                                  waehrung: "EUR")],
                     regeln: Handelsregeln(maxTradesJeTag: 1))
    let gerueckt = try #require(roh.mitTageslage().konten.first?.trades.first)
    #expect(gerueckt.kaufzeiten.map(\.zeit) == [zeit("2026-09-30T04:00:00"), zeit("2026-10-15T01:00:00")])
    #expect(gerueckt.closeTime == zeit("2026-10-16T04:00:00"))
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.bericht().regelverstoesse.isEmpty)
        // Der Trade schließt am 16.10. beim Nutzer und steht im Oktober.
        #expect(anfrage.auswertung().trades.map(\.id) == ["TEST-S"])
    }
}

// MARK: Gerückte Datei und Datei der App zählen gleich

@Test func jeTradeGeprueftWirdAmErstenEinstiegInDerFolgeDerTage() throws {
    // K1 nur mit Datum am 15.10., K2 um 02:00 UTC am 15.10.: Beim Nutzer ist das 22:00 am 14.10., also der frühere
    // Tag. Verkauf mit −40 bei höchstens 30 Risiko je Trade. Der Verstoß steht einmal und am 14.10., dem ersten
    // Einstieg in der Folge der Tage, in beiden Dateien.
    let roh = export([kauf("TEST-K1", "2026-10-15T00:00:00", menge: 1, preis: 100, nurDatum: true),
                      kauf("TEST-K2", "2026-10-15T02:00:00", menge: 1, preis: 100),
                      verkauf("TEST-S", "2026-10-16T15:00:00", menge: 2, preis: 80)],
                     regeln: Handelsregeln(maxRisikoJeTrade: 30))
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(kurz(anfrage.bericht().regelverstoesse) == ["TEST-S risikoJeTrade -20"])
    }
}

@Test func eroeffnungJeTagZaehltInGerueckterDateiWieInDerApp() throws {
    // Zwei Verkäufe am 16.10. aus derselben Eröffnung: S1 nimmt nur Stücke von K1, S2 den Rest von K1 und K2.
    // Gerückt liegt K2 (02:00 UTC) vor K1 (04:00 UTC); die Eröffnung bleibt K1 wie in der App.
    let roh = export([kauf("TEST-K1", "2026-10-15T00:00:00", menge: 10, preis: 100, nurDatum: true),
                      kauf("TEST-K2", "2026-10-15T02:00:00", menge: 10, preis: 100),
                      verkauf("TEST-S1", "2026-10-16T15:00:00", menge: 5, preis: 110),
                      verkauf("TEST-S2", "2026-10-16T16:00:00", menge: 15, preis: 110)],
                     regeln: Handelsregeln())
    for datei in [roh, roh.mitTageslage()] {
        let trades = try #require(datei.konten.first?.trades)
        #expect(Tiefenanalyse.tradesJeTag(trades, zeitzone: atlantik).punkte.map(\.trades) == [1])
    }
}

// MARK: D9 Ein Kauf nur mit Datum überlappt nicht mit einer Position vom Vorabend

/// A von Hand: eröffnet am 14.10. um 19:00 Ortszeit, geschlossen zu `schluss` (UTC).
private func hand(schluss: String) -> Trade {
    Trade(id: "TEST-A", symbol: "A", side: .buy, lots: 1, openTime: zeit("2026-10-14T23:00:00"),
          closeTime: zeit(schluss), openPrice: 100, closePrice: 101, profit: 1)
}

@Test func d9KaufOhneUhrzeitUeberlapptInDerErweiterungNichtMitDemVorabend() throws {
    // A schließt um 21:00 Ortszeit am 14.10. B: Kauf am 15.10. nur mit Datum, noch offen.
    let roh = export([kauf("TEST-B", "2026-10-15T00:00:00", menge: 1, preis: 50, name: "B", nurDatum: true)],
                     regeln: Handelsregeln(maxOffenePositionen: 1), hand: [hand(schluss: "2026-10-15T01:00:00")])
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.offeneVerstoesse().isEmpty)
        #expect(anfrage.bericht().regelverstoesse.isEmpty)
    }
}

@Test func d9KaufOhneUhrzeitZaehltInDerErweiterungAbDemTagesbeginnDesNutzers() throws {
    // A schließt erst um 01:00 Ortszeit am 15.10. (05:00 UTC): Zu Beginn des Buchungstags von B ist A noch offen.
    let roh = export([kauf("TEST-B", "2026-10-15T00:00:00", menge: 1, preis: 50, name: "B", nurDatum: true)],
                     regeln: Handelsregeln(maxOffenePositionen: 1), hand: [hand(schluss: "2026-10-15T05:00:00")])
    for datei in [roh, roh.mitTageslage()] {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(kurz(anfrage.offeneVerstoesse()) == ["TEST-B offenePositionen 4"])
    }
}
