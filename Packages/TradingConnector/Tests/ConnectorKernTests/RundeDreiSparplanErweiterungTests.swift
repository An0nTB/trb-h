import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Sparplan-Ausführungen und Gutschriften sind keine Einstiege (Doc 02 Nr. 88, 23.12.2026), hier an der
/// Erweiterung: Sie liest das Merkmal aus der Exportdatei und urteilt wie die App. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-10-15T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func kauf(_ id: String, _ iso: String, name: String, sparplan: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .buy, menge: 1, preis: 50,
                betrag: -50, waehrung: "EUR", sparplan: sparplan, produktart: .fonds)
}

private func verkauf(_ id: String, _ iso: String, name: String) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .sell, menge: 1, preis: 51,
                betrag: 51, waehrung: "EUR", produktart: .fonds)
}

/// 15.10.2026: zwei Sparplan-Ausführungen und zwei eigene Trades, am selben Tag wieder verkauft; dazu ein
/// Sparplan-Kauf, der offen bleibt. Regel: höchstens zwei Trades je Tag. So, wie die App die Datei schreibt.
private func export() -> JournalExport {
    let bildung = Positionsbildung.bilde([
        kauf("TEST-KP1", "2026-10-15T08:00:00", name: "Fonds 1", sparplan: true),
        kauf("TEST-KP2", "2026-10-15T08:10:00", name: "Fonds 2", sparplan: true),
        kauf("TEST-KM1", "2026-10-15T10:00:00", name: "Aktie 1"),
        kauf("TEST-KM2", "2026-10-15T11:00:00", name: "Aktie 2"),
        kauf("TEST-KQ", "2026-10-15T12:00:00", name: "Fonds 3", sparplan: true),
        verkauf("TEST-P1", "2026-10-15T16:00:00", name: "Fonds 1"),
        verkauf("TEST-P2", "2026-10-15T16:10:00", name: "Fonds 2"),
        verkauf("TEST-M1", "2026-10-15T17:00:00", name: "Aktie 1"),
        verkauf("TEST-M2", "2026-10-15T17:10:00", name: "Aktie 2")])
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in nil })
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: Handelsregeln(maxTradesJeTag: 2), offen: offen)
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt)
}

@Test func nr88ErweiterungZaehltSparplaeneNichtAlsEinstieg() throws {
    // Durch die Datei gelesen, wie die Erweiterung es tut.
    let gelesen = try JournalExport.lese(try export().json()).mitTageslage()
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: gelesen)
    let a = anfrage.auswertung()
    #expect(Set(a.trades.map(\.id)) == ["TEST-P1", "TEST-P2", "TEST-M1", "TEST-M2"])
    // Zwei eigene Einstiege bei Grenze zwei: kein Verstoß, auch nicht am offenen Sparplan-Kauf, kein Überhandeln.
    #expect(anfrage.verstoesse(a.trades).isEmpty)
    #expect(anfrage.offeneVerstoesse().isEmpty)
    #expect(!a.befunde.contains { $0.muster == .ueberhandeln })
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Kein Verstoß im Zeitraum (4 Trades geprüft)."))
    // Die Antwort sagt, warum fünf Käufe an einem Tag die Grenze zwei nicht reißen.
    #expect(text.contains("Sparplan-Ausführungen und Gutschriften (Staking, Erträge) sind keine Einstiege: Sie zählen "
        + "nicht bei „Trades am Tag“ und werden an keiner Verlust- oder Positionsgrenze geprüft. Betroffen: Trades im "
        + "Zeitraum 2, jetzt offene Käufe 1."))
}

@Test func nr88DateiOhneMerkmalZaehltWieBisher() throws {
    // Eine App vor Rechenkern 0.43.0 schreibt das Merkmal nicht. Dann zählt jeder Kauf wie bisher, bis die App neu
    // exportiert: Einstiege P1, P2, M1, M2 und der offene Kauf, ab dem dritten über der Grenze.
    var alt = export()
    alt.konten[0].trades = alt.konten[0].trades.map { trade in
        var t = trade
        t.lose = trade.lose?.map { kauf in
            var k = kauf
            k.automatisch = nil
            return k
        }
        return t
    }
    alt.konten[0].offen = alt.konten[0].offen?.map { offen in
        var o = offen
        o.automatisch = nil
        return o
    }
    let daten = try alt.json()
    #expect(!String(decoding: daten, as: UTF8.self).contains("automatisch"))
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: try JournalExport.lese(daten).mitTageslage())
    let a = anfrage.auswertung()
    #expect(Set(anfrage.verstoesse(a.trades).filter { $0.art == .tradesJeTag }.map(\.trade)) == ["TEST-M1", "TEST-M2"])
    #expect(anfrage.offeneVerstoesse().map(\.trade) == ["TEST-KQ"])
    #expect(!Ausgabe.auswertung(anfrage).contains("sind keine Einstiege"))
}
