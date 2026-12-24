import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Befunde F1, F9 und F10 an der Erweiterung: Die Datei, wie
/// die App sie schrieb, und dieselbe Datei, wie die Erweiterung sie liest und rückt, ergeben dieselben Urteile.
/// Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
/// Feste Zone UTC−7, ohne Sommerzeit.
private let west = TimeZone(identifier: "America/Phoenix")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     name: String = "X", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "TEST0000-" + name, name: name, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR")
}

/// Hand-Trade wie aus „Trade eintragen“: ein Stück Long. Ohne `zu` ist „Ausstiegszeit bekannt“ ausgeschaltet.
private func hand(_ id: String, _ symbol: String, auf: String, zu: String?, von: Decimal, nach: Decimal) -> Trade {
    Trade(ManuellerTrade(symbol: symbol, einstieg: zeit(auf), ausstieg: zu.map(zeit), markterwartung: .buy,
                         groesse: 1, einstiegskurs: von, ausstiegskurs: nach, produktart: .aktie).position(ticket: id))
}

/// Die Datei der App und dieselbe Datei, wie die Erweiterung sie lädt (`Exportdatei`): gelesen und gerückt.
private func fassungen(_ trades: [Trade], regeln: Handelsregeln, zone: TimeZone) throws -> [JournalExport] {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: regeln)
    let app = JournalExport(konten: [konto], zeitzone: zone, erstellt: zeit("2026-10-20T14:00:00"))
    return [app, try JournalExport.lese(try app.json()).mitTageslage().mitPositionenWieImExport()]
}

// MARK: F1 Hand-Trade ohne Ausstiegszeit

/// A 09:00 bis 09:30 mit −60, B ab 11:00 ohne Ausstiegszeit: drei Verstöße an B, auch aus der Datei gelesen.
@Test func r5F1ErweiterungPrueftDenHandTradeAmEinstieg() throws {
    let a = hand("TEST-A", "A", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 100, nach: 40)
    let b = hand("TEST-B", "B", auf: "2026-10-15T11:00:00", zu: nil, von: 100, nach: 100)
    let regeln = Handelsregeln(maxTagesverlust: 50, stoppNachVerlusten: 1, maxMonatsverlust: 50)
    for datei in try fassungen([a, b], regeln: regeln, zone: utc) {
        #expect(datei.konten[0].trades.map(\.nurDatum) == [false, true])
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(kurz(anfrage.bericht().regelverstoesse)
            == ["TEST-B monatsverlust", "TEST-B stoppNachVerlusten", "TEST-B tagesverlust"])
    }
}

/// Ein Trade ohne bekannte Käufe nur mit Datum (00:00 UTC) und ein Einstieg mit Uhrzeit genau auf dem Tagesbeginn
/// des Nutzers (07:00 UTC). Die Erweiterung rückt das Datum auf 07:00 UTC; es bleibt ein Datum und steht vor der
/// Uhrzeit, obwohl seine ID später sortiert: In beiden Fassungen ist TEST-A der zweite Einstieg des Tages. Das galt
/// schon vorher; der Test hält fest, dass die Korrektur von F1 das gerückte Datum weiter als Datum erkennt.
@Test func r5F1GeruecktesDatumOhneKaeufeZaehltWieInDerAppKontrolle() throws {
    let datum = Trade(id: "TEST-Z", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-15T00:00:00"),
                      closeTime: zeit("2026-10-15T00:00:00"), openPrice: 100, closePrice: 100, profit: 0, nurDatum: true)
    let mitUhrzeit = Trade(id: "TEST-A", symbol: "Y", side: .buy, lots: 1, openTime: zeit("2026-10-15T07:00:00"),
                           closeTime: zeit("2026-10-15T08:00:00"), openPrice: 100, closePrice: 100, profit: 0)
    let dateien = try fassungen([mitUhrzeit, datum], regeln: Handelsregeln(maxTradesJeTag: 1), zone: west)
    #expect(dateien.map { $0.konten[0].trades[1].openTime }
        == [zeit("2026-10-15T00:00:00"), zeit("2026-10-15T07:00:00")])
    for datei in dateien {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(kurz(anfrage.bericht().regelverstoesse) == ["TEST-A tradesJeTag"])
    }
}

// MARK: F9 Zwei Schlüsse an derselben Stelle

/// X schließt nur mit Datum 15.10. (ID Z, +10), Y um 07:00 UTC (ID A, −10), Nutzer in UTC−7. Beide stehen am
/// Tagesbeginn des Nutzers, die ID entscheidet: A, dann Z, am Tagesende 0 Verluste in Folge. Die App zählte aus
/// den gespeicherten Zeiten 1, mit den gerückten der Erweiterung 0.
@Test func r5F9TagesstandIstMitGeruecktemDatumDerselbe() throws {
    let trades = Positionsbildung.bilde([
        buchung("KX", "2026-10-14T12:00:00", .buy, 1, zu: 100),
        buchung("KY", "2026-10-14T13:00:00", .buy, 1, zu: 100, name: "Y"),
        buchung("Z", "2026-10-15T00:00:00", .sell, 1, zu: 110, nurDatum: true),
        buchung("A", "2026-10-15T07:00:00", .sell, 1, zu: 90, name: "Y")]).trades
    let regeln = Handelsregeln(stoppNachVerlusten: 1)
    let dateien = try fassungen(trades, regeln: regeln, zone: west)
    #expect(dateien.map { datei in datei.konten[0].trades.first { $0.id == "Z" }?.closeTime }
        == [zeit("2026-10-15T00:00:00"), zeit("2026-10-15T07:00:00")])
    for datei in dateien {
        let staende = Regelpruefung.tagesstaende(datei.konten[0].trades, regeln: regeln, zeitzone: west,
                                                 jetzt: zeit("2026-10-16T12:00:00"))
        let stand = staende.first { $0.tag == zeit("2026-10-15T07:00:00") }
        #expect(stand?.netto == 0)
        #expect(stand?.verlusteInFolge == 0)
    }
}

// MARK: F10 Prop-Firm: frühester Kauf im Kalender des Nutzers

/// Kauf nur mit Datum 15.10. und Kauf um 06:30 UTC, Verkauf beider um 12:00 UTC; Firma in UTC mit Tageswechsel
/// 06:45, Nutzer in UTC−7. Das Stück von 06:30 lief über den Tageswechsel: ein Verstoß, in der Datei der App und
/// in der gerückten, deren Eröffnung auf 07:00 UTC steht.
@Test func r5F10ErweiterungMeldetDasHaltenUeberDenTageswechsel() throws {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 110),
        buchung("S", "2026-10-15T12:00:00", .sell, 2, zu: 120)]).trades
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", tageswechselMinuten: 405,
                               keinHaltenUeberTageswechsel: true)
    let dateien = try fassungen(trades, regeln: Handelsregeln(propFirm: firma), zone: west)
    #expect(dateien.map { $0.konten[0].trades[0].openTime }
        == [zeit("2026-10-15T00:00:00"), zeit("2026-10-15T07:00:00")])
    for datei in dateien {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.bericht().propFirmVerstoesse.map { "\($0.trade) \($0.art)" } == ["S haltenUeberTageswechsel"])
        // Dieselben Buchungen unter der Karte „Tagestrade“ (gleicher Tag): Das Stück von 06:30 UTC lag beim Nutzer
        // über Nacht im Bestand (14.10. 23:30 bis 15.10. 05:00).
        let verstoesse = Regelpruefung.pruefe(datei.konten[0].trades, regeln: Handelsregeln(), zeitzone: west,
                                              setups: ["S": "Tagestrade"],
                                              playbook: [Setup(name: "Tagestrade", haltedauer: .gleicherTag)])
        #expect(kurz(verstoesse) == ["S haltedauer"])
    }
}
