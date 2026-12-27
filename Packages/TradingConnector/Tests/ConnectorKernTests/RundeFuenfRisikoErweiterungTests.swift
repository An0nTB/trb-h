import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Offenes Risiko“ an der Erweiterung: F7 (kleines
/// Stoprisiko am offenen Ticket) und F8 (offenes Risiko im Kalender des Nutzers). Die Datei, wie die App sie
/// schrieb, und dieselbe Datei, wie die Erweiterung sie liest und rückt, ergeben dieselben Urteile und dieselbe
/// Zahl. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
/// Feste Zone UTC−7, ohne Sommerzeit.
private let west = TimeZone(identifier: "America/Phoenix")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "TEST0000-X", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR")
}

/// Die Datei der App und dieselbe Datei, wie die Erweiterung sie lädt (`Exportdatei`): gelesen und gerückt.
/// Erstellt am 15.10.2026 um 20:00 UTC.
private func fassungen(_ trades: [Trade], offen: [OffenerTrade], zone: TimeZone) throws -> [JournalExport] {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: Handelsregeln(maxOffenesRisiko: 70), offen: offen)
    let app = JournalExport(konten: [konto], zeitzone: zone, erstellt: zeit("2026-10-15T20:00:00"))
    return [app, try JournalExport.lese(try app.json()).mitTageslage().mitPositionenWieImExport()]
}

// MARK: F7 Kleines Stoprisiko am offenen Ticket

/// Offenes Ticket: 0,01 Lot zu 100, Kurs 150, +0,50, Stop 99,60: Risiko 0,004 aus dem Stop, der Plan von 100 bleibt
/// außen vor. Grenze 70: Die Erweiterung meldet an der offenen Position keinen Verstoß. Vorher schrieb die App als
/// Risiko aus dem Stop 0 in die Datei; damit galt der Plan, und die Erweiterung meldete den Verstoß.
@Test func r5F7ErweiterungMeldetKeinenVerstossAmKleinenStoprisiko() throws {
    let ticket = OpenPosition(ticket: "TEST-1", rohzeile: [], side: .buy, lots: zahl("0.01"), symbol: "X",
                              openTime: zeit("2026-10-15T09:00:00"), openPrice: 100, stopLoss: zahl("99.60"),
                              currentPrice: 150, commission: 0, swap: 0, profit: zahl("0.50"))
    let offen = OffenerTrade.sammle(auszug: [ticket], kaeufe: [], hand: [], geschlossen: [], geplant: { _ in 100 })
    for datei in try fassungen([], offen: offen, zone: utc) {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(anfrage.offen.count == 1)
        #expect(kurz(anfrage.offeneVerstoesse()) == [])
        #expect(Regelpruefung.offenesRisiko([], offene: anfrage.offen, zeitzone: utc, jetzt: datei.erstellt)
            == zahl("0.004"))
    }
}

/// Dasselbe Ticket mit Stop 20 unter dem Einstieg: 20 × 0,01 = 0,20 aus dem Stop, weiter kein Verstoß. Ohne Stop
/// gilt der Plan von 100, und die Erweiterung meldet den Verstoß.
@Test func r5F7OhneStopGiltDerPlanKontrolle() throws {
    func ticket(stop: Decimal?) -> OpenPosition {
        OpenPosition(ticket: "TEST-1", rohzeile: [], side: .buy, lots: zahl("0.01"), symbol: "X",
                     openTime: zeit("2026-10-15T09:00:00"), openPrice: 100, stopLoss: stop, currentPrice: 150,
                     commission: 0, swap: 0, profit: zahl("0.50"))
    }
    func gemeldet(stop: Decimal?) throws -> [[String]] {
        let offen = OffenerTrade.sammle(auszug: [ticket(stop: stop)], kaeufe: [], hand: [], geschlossen: [],
                                        geplant: { _ in 100 })
        return try fassungen([], offen: offen, zone: utc).map { datei in
            kurz(try Anfrage.lies(["monat": "2026-10"], export: datei).offeneVerstoesse())
        }
    }
    #expect(try gemeldet(stop: 80) == [[], []])
    #expect(try gemeldet(stop: nil) == [["TEST-1 offenesRisiko"], ["TEST-1 offenesRisiko"]])
}

// MARK: F8 Offenes Risiko im Kalender des Nutzers

/// K1 am 14.10. 12:00 UTC, K2 nur mit Datum 15.10., S1 am 15.10. um 06:00 UTC verkauft K1; Plan 100, Nutzer in
/// UTC−7. Die Erweiterung rückt K2 auf den Tagesbeginn des Nutzers (07:00 UTC). In beiden Fassungen tragen beide
/// Käufe den Verstoß, und das offene Risiko zum Stand des Exports ist 100. Vorher gab die Fassung der App 50, die
/// gerückte 100.
@Test func r5F8OffenesRisikoIstMitGeruecktemDatumDasselbe() throws {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100),
        buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("S1", "2026-10-15T06:00:00", .sell, 1, zu: 100)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in 100 })
    let dateien = try fassungen(trades, offen: offen, zone: west)
    #expect(dateien.map { $0.konten[0].offen?.first?.openTime ?? .distantPast }
        == [zeit("2026-10-15T00:00:00"), zeit("2026-10-15T07:00:00")])
    for datei in dateien {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(kurz(anfrage.kontoverstoesse) == ["K2 offenesRisiko", "S1 offenesRisiko"])
        #expect(Regelpruefung.offenesRisiko(anfrage.regelkonto, offene: anfrage.offen, zeitzone: west,
                                            jetzt: datei.erstellt) == 100)
    }
}

/// Ein Kauf nur mit Datum 15.10., gefragt wird nach dem Stand um 03:00 UTC: Beim Nutzer in UTC−7 hat der 15.10.
/// noch nicht begonnen, gebucht ist der Kauf trotzdem. Er zählt mit dem Plan, gleich in welcher Fassung die Datei
/// vorliegt. Vorher zählte er nur mit der gespeicherten Zeit der App; auf 07:00 UTC gerückt, fehlte er bis dahin.
@Test func r5F8KaufNurMitDatumZaehltInBeidenFassungenVorDemTagesbeginn() throws {
    let bildung = Positionsbildung.bilde([buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true)])
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in 100 })
    let frueh = zeit("2026-10-15T03:00:00")
    for datei in try fassungen([], offen: offen, zone: west) {
        let anfrage = try Anfrage.lies(["monat": "2026-10"], export: datei)
        #expect(Regelpruefung.offenesRisiko(anfrage.regelkonto, offene: anfrage.offen, zeitzone: west, jetzt: frueh)
            == 100)
    }
}
