import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (main 9ca0096), H5 an der Erweiterung: Die Datei der App trägt an jedem
/// Trade aus Ausführungen seinen Bestand (`Trade.bestandskennung`) und an den offenen Käufen den fertigen
/// Positionsschlüssel. Die Erweiterung liest beides mit den Typen des Rechenkerns und bildet so dieselben Positionen
/// wie die App: Zwei Wertpapiere mit gleichem Namen, in derselben Sekunde gekauft, sind zwei. Eine Datei ohne das
/// Feld (App vor 0.69.0) zählt wie bisher. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     kennung: String, name: String = "Beispielfonds X") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: kennung, name: name, seite: seite, menge: menge, preis: preis,
                betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR", produktart: .aktie)
}

/// Datei der App: A und B heißen gleich, je zwei Stück um 09:00:00 gekauft. Ein Stück A geht um 10:00 mit +20 weg,
/// ein Stück B um 10:30 mit −10; um 11:00 ein Kauf in einem dritten Wert. Höchstens zwei Trades je Tag, Stopp nach
/// einem Verlust, höchstens zwei offene Positionen. Erstellt am 16.10.2026.
private func dateiDerApp() -> JournalExport {
    let a = "DE000TEST0A1", b = "DE000TEST0B2"
    let bildung = Positionsbildung.bilde([
        buchung("TEST-H5-KA", "2026-10-15T09:00:00", .buy, 2, zu: 100, kennung: a),
        buchung("TEST-H5-KB", "2026-10-15T09:00:00", .buy, 2, zu: 100, kennung: b),
        buchung("TEST-H5-SA", "2026-10-15T10:00:00", .sell, 1, zu: 120, kennung: a),
        buchung("TEST-H5-SB", "2026-10-15T10:30:00", .sell, 1, zu: 90, kennung: b),
        buchung("TEST-H5-KC", "2026-10-15T11:00:00", .buy, 1, zu: 50, kennung: "DE000TEST0C3",
                name: "Beispielfonds Y")])
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in nil })
    let regeln = Handelsregeln(maxTradesJeTag: 2, stoppNachVerlusten: 1, maxOffenePositionen: 2)
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: regeln, offen: offen)
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: zeit("2026-10-16T00:00:00"))
}

/// Die Anfrage über den Oktober aus der Datei, wie die Erweiterung sie lädt.
private func geladen(_ daten: Data) throws -> Anfrage {
    let datei = try JournalExport.lese(daten).mitTageslage().mitPositionenWieImExport()
    return try Anfrage.lies(["monat": "2026-10"], export: datei)
}

/// Dieselbe Datei, wie eine App vor 0.69.0 sie schrieb: ohne `bestandskennung` an den Trades, die offenen Käufe mit
/// dem Schlüssel aus Symbol, Richtung und Beginn.
private func alteDatei(_ datei: JournalExport) throws -> Data {
    var wurzel = try #require(try JSONSerialization.jsonObject(with: try datei.json()) as? [String: Any])
    var konten = try #require(wurzel["konten"] as? [[String: Any]])
    for i in konten.indices {
        let trades = konten[i]["trades"] as? [[String: Any]] ?? []
        konten[i]["trades"] = trades.map { $0.filter { $0.key != "bestandskennung" } }
        let offen = konten[i]["offen"] as? [[String: Any]] ?? []
        konten[i]["offen"] = offen.map { eintrag -> [String: Any] in
            var alt = eintrag
            if let schluessel = eintrag["positionsschluessel"] as? String {
                alt["positionsschluessel"] = schluessel.components(separatedBy: "|").prefix(3).joined(separator: "|")
            }
            return alt
        }
    }
    wurzel["konten"] = konten
    return try JSONSerialization.data(withJSONObject: wurzel)
}

/// Der dritte Kauf ist der dritte Einstieg, folgt auf den Verlust in B und trifft auf zwei offene Positionen: drei
/// Verstöße, in der App und aus der Datei gleich. Verkaufter Teil und offener Rest jedes Werts bleiben ein Einstieg
/// und eine Position; sonst trügen auch die Verkäufe von A und B einen Verstoß.
@Test func r7H5ErweiterungBildetDieselbenPositionenWieDieApp() throws {
    let datei = dateiDerApp()
    let erwartet = ["TEST-H5-KC offenePositionen", "TEST-H5-KC stoppNachVerlusten", "TEST-H5-KC tradesJeTag"]
    let inDerApp = kurz(try Anfrage.lies(["monat": "2026-10"], export: datei).kontoverstoesse)
    #expect(inDerApp == erwartet)
    let anfrage = try geladen(try datei.json())
    let bestaende: [String?] = anfrage.alleTrades.map(\.bestandskennung)
    #expect(bestaende == ["DE000TEST0A1|EUR", "DE000TEST0B2|EUR"])
    #expect(kurz(anfrage.kontoverstoesse) == erwartet)
    #expect(OffenerTrade.positionen(anfrage.offenZumStand) == 3)
    let satz = try #require(anfrage.jetztOffenSatz())
    #expect(satz.contains("1 von 3 offenen Positionen mit Verstoß"))
}

/// Datei einer App vor 0.69.0: ohne das Feld tragen A und B wieder einen Schlüssel, an den Trades wie an den offenen
/// Käufen. Die Erweiterung zählt dann wie diese App: A und B sind ein Einstieg und eine Position mit zusammen +10,
/// mit dem dritten Wert sind zwei Positionen offen, kein Verstoß. Erst die neu geschriebene Datei trennt die beiden.
@Test func r7H5DateiOhneBestandskennungZaehltWieBisher() throws {
    let anfrage = try geladen(try alteDatei(dateiDerApp()))
    let bestaende: [String?] = anfrage.alleTrades.map(\.bestandskennung)
    #expect(bestaende == [nil, nil])
    #expect(kurz(anfrage.kontoverstoesse) == [])
    #expect(OffenerTrade.positionen(anfrage.offenZumStand) == 2)
    #expect(anfrage.jetztOffenSatz() == nil)
}
