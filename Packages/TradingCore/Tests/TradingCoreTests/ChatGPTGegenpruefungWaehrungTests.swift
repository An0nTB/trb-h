import Foundation
import Testing
@testable import TradingCore

/// ChatGPT-Gegenprüfung vom 22.12.2026 (main bd63baa): USDC wie USD (Tim 22.12.2026, Doc 02 Nr. 69), Befund 20
/// (Buchungen nur mit Datum westlich von UTC im Zeitraumbericht) und Befund 21 (Topf ohne bewertbaren Betrag).
/// Nur erfundene Daten.

private func zeitpunkt(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
/// UTC−4 ohne Sommerzeit: Mitternacht UTC ist dort der Vorabend.
private let atlantik = TimeZone(identifier: "America/Puerto_Rico")!

private func buchung(_ id: String, auf: String, zu: String, netto: Decimal, waehrung: String? = nil,
                     nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeitpunkt(auf), closeTime: zeitpunkt(zu),
          openPrice: 100, closePrice: 100 + netto, profit: netto, produktart: .aktie, nurDatum: nurDatum,
          waehrung: waehrung)
}

// MARK: - USDC wie USD

@Test func usdcZaehltWieUSD() throws {
    // Ohne Kurse: eins zu eins wie USDT.
    let leer = Referenzkurse(kurse: [:])
    let tag = zeitpunkt("2026-03-06T10:00:00")
    #expect(leer.umrechnen(10, von: "USDC", nach: "USD", am: tag) == 10)
    #expect(leer.umrechnen(10, von: "usdc", nach: "USDT", am: tag) == 10)
    // In Euro mit dem Dollarkurs.
    let kurse = Referenzkurse(kurse: [try #require(Journaltag("2026-03-06")): ["USD": try #require(Decimal(string: "1.25"))]])
    #expect(kurse.inEuro(125, waehrung: "USDC", am: tag) == 100)

    // Ein USDC-Trade im USD-Konto steht in den Summen, auch ohne Kursdatei.
    let trade = buchung("TEST-C", auf: "2026-03-06T09:00:00", zu: "2026-03-06T10:00:00", netto: 12, waehrung: "USDC")
    let angleich = Waehrungsangleich([trade], kontowaehrung: "USD", kurse: nil)
    #expect(angleich.ohneKurs.isEmpty && angleich.trades.map(\.netProfit) == [12])
}

@Test func kaufInUSDCUndVerkaufInUSDSchliessenEinePosition() throws {
    let kauf = Ausfuehrung(id: "KTEST-C1", zeit: zeitpunkt("2026-03-06T09:00:00"), kennung: "ETH/USDC", name: "ETH",
                           seite: .buy, menge: 1, preis: 2000, betrag: -2000, waehrung: "USDC", produktart: .krypto)
    let verkauf = Ausfuehrung(id: "KTEST-C2", zeit: zeitpunkt("2026-03-06T10:00:00"), kennung: "ETH/USD", name: "ETH",
                              seite: .sell, menge: 1, preis: 2100, betrag: 2100, waehrung: "USD", produktart: .krypto)
    let ergebnis = Positionsbildung.bilde([kauf, verkauf])
    #expect(ergebnis.offen.isEmpty && ergebnis.ohneBestand.isEmpty)
    #expect(ergebnis.trades.map(\.profit) == [100])
}

// MARK: - Befund 20

@Test func berichtZaehltDatumsbuchungenWestlichVonUTCAmBuchungstag() throws {
    // Nur mit Datum am 01.10.2026 gebucht (00:00 UTC), in USD ohne Kurs. In UTC−4 ist der Zeitpunkt der 30.09.
    let oktober = buchung("TEST-A", auf: "2026-09-30T00:00:00", zu: "2026-10-01T00:00:00", netto: 10, waehrung: "USD",
                          nurDatum: true)
    // Buchung am 01.11.: gehört nicht zu „bis Ende Oktober“.
    let november = buchung("TEST-N", auf: "2026-11-01T00:00:00", zu: "2026-11-01T00:00:00", netto: 7, nurDatum: true)
    let zeitraum = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: atlantik))
    let bericht = Zeitraumbericht(trades: [oktober, november], zeitraum: zeitraum, zeitzone: atlantik,
                                  kontowaehrung: "EUR", manuell: ["TEST-A"])
    // Der Trade ohne Kurs gehört in den Oktober: als „ohne Kurs“ genannt und bei den Regeln geprüft.
    #expect(bericht.ohneKurs == 1 && bericht.fremdwaehrungen == ["USD"])
    #expect(bericht.regelverstoesse.map { "\($0.trade) \($0.art)" } == ["TEST-A manuell"])
    // Steuer-Orientierung bis Ende Oktober: nur die Buchung vom 01.10.
    #expect(bericht.steuerBisEnde.map(\.anzahl) == [1])

    // Der Trade selbst liegt im Zeitraum, mit Uhrzeit bleibt es bei der Schlusszeit.
    #expect(zeitraum.enthaelt(oktober, zeitzone: atlantik) && !zeitraum.enthaelt(november, zeitzone: atlantik))
    let mitUhrzeit = buchung("TEST-U", auf: "2026-09-30T00:00:00", zu: "2026-10-01T00:00:00", netto: 1)
    #expect(!zeitraum.enthaelt(mitUhrzeit, zeitzone: atlantik))
}

// MARK: - Befund 21

@Test func topfOhneBewertbarenBetragIstUnbewertet() throws {
    let ohneKurs = buchung("TEST-B", auf: "2026-05-05T11:00:00", zu: "2026-05-05T12:00:00", netto: -10, waehrung: "USD")
    let inEuro = buchung("TEST-A", auf: "2026-05-05T09:00:00", zu: "2026-05-05T10:00:00", netto: 10)
    let nurOhne = try #require(Steuerorientierung.toepfe([ohneKurs], kontowaehrung: "EUR", jahr: 2026).first)
    #expect(nurOhne.unbewertet && nurOhne.anzahl == 1)
    // Ein bewertbarer Trade reicht für eine Summe; der andere steht weiter in `ohneEuro`.
    let gemischt = try #require(Steuerorientierung.toepfe([ohneKurs, inEuro], kontowaehrung: "EUR", jahr: 2026).first)
    #expect(!gemischt.unbewertet && gemischt.saldo == 10 && gemischt.ohneEuro == 1)
    #expect(!Topfsumme(topf: .aktien, jahr: 2026).unbewertet)
}
