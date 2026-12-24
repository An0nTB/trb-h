import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E13 und E14 im Rechenkern: Ein Bericht über einen
/// Teil des Kontos prüft Regeln und Prop-Firm-Grenzen über das ganze Konto in dessen Währung (`regelkonto`). Dazu
/// die Prop-Firm-Prüfung mit Buchungen nur mit Datum im Kalender des Nutzers. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private let utc = TimeZone(secondsFromGMT: 0)!
private let west = TimeZone(secondsFromGMT: -7 * 3600)!
private let ost = TimeZone(secondsFromGMT: 9 * 3600)!

private func trade(_ id: String, auf: String, zu: String, ergebnis: Decimal, waehrung: String? = nil,
                   nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: "BEISPIEL", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 1000,
          closePrice: 1000 + ergebnis, profit: ergebnis, produktart: .krypto, nurDatum: nurDatum, waehrung: waehrung)
}

private func kurse() throws -> Referenzkurse {
    Referenzkurse(kurse: [try #require(Journaltag("2026-10-15")): ["USD": zahl("1.25")]])
}

private func oktober() throws -> Zeitspanne { try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc)) }

// MARK: E13 Regeln über das ganze Konto

/// EUR-Konto, Tagesverlust höchstens 50. ETH −75 USD (= −60 EUR) schließt um 09:30, BTC in EUR öffnet um 10:00.
/// Ein Bericht nur über die Trades in EUR nennt den Verstoß an BTC, wenn er das ganze Konto zur Prüfung bekommt.
@Test func r4E13BerichtPrueftRegelnUeberDasGanzeKonto() throws {
    let eth = trade("TEST-ETH", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", ergebnis: -75, waehrung: "USD")
    let btc = trade("TEST-BTC", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", ergebnis: 10)
    let regeln = Handelsregeln(maxTagesverlust: 50)
    let konto = Waehrungsangleich([eth, btc], kontowaehrung: "EUR", kurse: try kurse())
    let teil = Zeitraumbericht(trades: [btc], umfeld: [eth], zeitraum: try oktober(), zeitzone: utc,
                               kontowaehrung: "EUR", regeln: regeln, regelkonto: konto)
    #expect(kurz(teil.regelverstoesse) == ["TEST-BTC tagesverlust"])
    #expect(teil.disziplin.verletzt == 1 && teil.disziplin.regeltreu == 0)
    // Summen und Listen bleiben bei den Trades des Berichts.
    #expect(teil.auswertung.trades.map(\.id) == ["TEST-BTC"])
    #expect(teil.auswertung.kennzahlen.netto == 10)
    // Dasselbe Urteil wie der Bericht über das ganze Konto, den die App schreibt.
    let ganz = Zeitraumbericht(trades: [eth, btc], zeitraum: try oktober(), zeitzone: utc, kontowaehrung: "EUR",
                               regeln: regeln, kurse: try kurse())
    #expect(kurz(ganz.regelverstoesse) == ["TEST-BTC tagesverlust"])
    // Ohne `regelkonto` wie bisher: Das Umfeld zählt nur bei den Anzahl-Regeln.
    let ohne = Zeitraumbericht(trades: [btc], umfeld: [eth], zeitraum: try oktober(), zeitzone: utc,
                               kontowaehrung: "EUR", regeln: regeln)
    #expect(ohne.regelverstoesse.isEmpty)
}

/// Ein Trade des Kontos ohne Kurs zählt auch über `regelkonto` nur bei den Anzahl-Regeln: −500 USD am 26.10. ohne
/// Kurs reißen keinen Tagesverlust, der zweite Trade des Tages verstößt gegen „höchstens ein Trade je Tag“.
@Test func r4E13RegelkontoOhneKursZaehltNurBeiAnzahlRegeln() throws {
    let eth = trade("TEST-ETH", auf: "2026-10-26T09:00:00", zu: "2026-10-26T09:30:00", ergebnis: -500, waehrung: "USD")
    let btc = trade("TEST-BTC", auf: "2026-10-26T10:00:00", zu: "2026-10-26T11:00:00", ergebnis: 10)
    let konto = Waehrungsangleich([eth, btc], kontowaehrung: "EUR", kurse: try kurse())
    #expect(konto.ohneKursIDs == ["TEST-ETH"])
    let teil = Zeitraumbericht(trades: [btc], umfeld: [eth], zeitraum: try oktober(), zeitzone: utc,
                               kontowaehrung: "EUR", regeln: Handelsregeln(maxTagesverlust: 50, maxTradesJeTag: 1),
                               regelkonto: konto)
    #expect(kurz(teil.regelverstoesse) == ["TEST-BTC tradesJeTag"])
}

// MARK: E14 Prop-Firm-Grenze über das ganze Konto in Kontowährung

/// 30 Trades zu je −4 USD (= −3,20 EUR), Tagesgrenze der Firma 100 EUR. Ein Bericht in USD über dieselben Trades
/// misst die Grenze am Konto in EUR: −96 EUR, kein Verstoß. Ohne `regelkonto` mäße er an −120 USD.
@Test func r4E14BerichtPrueftDiePropFirmGrenzeInKontowaehrung() throws {
    let start = zeit("2026-10-15T09:00:00")
    let trades = (0..<30).map { i in
        Trade(id: "TEST-\(String(format: "%02d", i))", symbol: "BEISPIEL", side: .buy, lots: 1,
              openTime: start.addingTimeInterval(Double(i) * 120),
              closeTime: start.addingTimeInterval(Double(i) * 120 + 60), openPrice: 2000, closePrice: 1996,
              profit: -4, produktart: .krypto, waehrung: "USD")
    }
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)
    let regeln = Handelsregeln(propFirm: firma)
    let konto = Waehrungsangleich(trades, kontowaehrung: "EUR", kurse: try kurse())
    let inUSD = Zeitraumbericht(trades: trades, zeitraum: try oktober(), zeitzone: utc, kontowaehrung: "USD",
                                regeln: regeln, regelkonto: konto)
    #expect(inUSD.auswertung.kennzahlen.netto == -120)
    #expect(inUSD.propFirmVerstoesse.isEmpty)
    #expect(inUSD.disziplin.verletzt == 0)
    let roh = Zeitraumbericht(trades: trades, zeitraum: try oktober(), zeitzone: utc, kontowaehrung: "USD",
                              regeln: regeln)
    #expect(roh.propFirmVerstoesse.map(\.trade) == ["TEST-25"])
}

// MARK: E14 Prop-Firm-Prüfung im Kalender des Nutzers

/// Firma in UTC, Tagesgrenze 100. T schließt am 15.10. um 02:00 UTC mit +50; D trägt nur das Datum 15.10. und bringt
/// −120. Für einen Nutzer in UTC−7 steht D am Tagesbeginn dort (07:00 UTC) und damit nach T: Der Saldo fällt nie
/// unter 9.930, kein Verstoß. Östlich von UTC und ohne Zeitzone steht D wie gespeichert um 00:00 UTC vor T: 9.880.
@Test func r4E14PropFirmOrdnetEinDatumImKalenderDesNutzers() {
    let mitUhrzeit = trade("TEST-T", auf: "2026-10-15T01:00:00", zu: "2026-10-15T02:00:00", ergebnis: 50)
    let nurDatum = trade("TEST-D", auf: "2026-10-14T00:00:00", zu: "2026-10-15T00:00:00", ergebnis: -120,
                         nurDatum: true)
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)
    let imWesten = PropFirmPruefung.pruefe([mitUhrzeit, nurDatum], regeln: firma, zeitzone: west)
    #expect(imWesten.verstoesse.isEmpty)
    #expect(imWesten.tage.map(\.tiefsterSaldo) == [9930])
    for zone in [nil, utc, ost] {
        let wieGespeichert = PropFirmPruefung.pruefe([mitUhrzeit, nurDatum], regeln: firma, zeitzone: zone)
        #expect(wieGespeichert.verstoesse.map(\.trade) == ["TEST-D"])
        #expect(wieGespeichert.tage.map(\.tiefsterSaldo) == [9880])
    }
    // Schon gerückt, wie die Erweiterung den Trade hält: dieselbe Stelle, dasselbe Ergebnis.
    var gerueckt = nurDatum
    gerueckt.openTime = zeit("2026-10-14T07:00:00")
    gerueckt.closeTime = zeit("2026-10-15T07:00:00")
    #expect(PropFirmPruefung.pruefe([mitUhrzeit, gerueckt], regeln: firma, zeitzone: west) == imWesten)
}

/// Ein Trade nur mit Datum über Nacht: Der Handelstag der Firma richtet sich für Eröffnung und Schluss nach der
/// Stelle im Kalender des Nutzers. Firma in UTC mit Tageswechsel um 05:00, Nutzer in UTC−7: Kauf am 14.10. und
/// Verkauf am 15.10. stehen um 07:00 UTC, also an zwei Handelstagen der Firma (Halten über den Tageswechsel).
@Test func r4E14PropFirmNimmtFuerDenHandelstagDieStelleDesNutzers() {
    let nurDatum = trade("TEST-D", auf: "2026-10-14T00:00:00", zu: "2026-10-15T00:00:00", ergebnis: 10, nurDatum: true)
    var gerueckt = nurDatum
    gerueckt.openTime = zeit("2026-10-14T07:00:00")
    gerueckt.closeTime = zeit("2026-10-15T07:00:00")
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", tageswechselMinuten: 300,
                               keinHaltenUeberTageswechsel: true)
    let roh = PropFirmPruefung.pruefe([nurDatum], regeln: firma, zeitzone: west)
    #expect(roh.verstoesse.map(\.art) == [.haltenUeberTageswechsel])
    #expect(roh.verstoesse.map(\.tag) == [zeit("2026-10-15T05:00:00")])
    #expect(PropFirmPruefung.pruefe([gerueckt], regeln: firma, zeitzone: west) == roh)
    // Ohne Zeitzone liegt der Schluss um 00:00 UTC noch im Handelstag der Firma vom 14.10. ab 05:00.
    #expect(PropFirmPruefung.pruefe([nurDatum], regeln: firma).verstoesse.map(\.tag) == [zeit("2026-10-14T05:00:00")])
}

/// Der Bericht reicht die Zeitzone des Nutzers an die Prop-Firm-Prüfung weiter: derselbe Fall wie oben über
/// `Zeitraumbericht`, wie App und PDF ihn rechnen. Vorher prüfte der Bericht mit den gespeicherten Zeiten.
@Test func r4E14BerichtPrueftDiePropFirmGrenzeImKalenderDesNutzers() throws {
    let mitUhrzeit = trade("TEST-T", auf: "2026-10-15T01:00:00", zu: "2026-10-15T02:00:00", ergebnis: 50)
    let nurDatum = trade("TEST-D", auf: "2026-10-14T00:00:00", zu: "2026-10-15T00:00:00", ergebnis: -120,
                         nurDatum: true)
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)
    func bericht(_ zone: TimeZone) throws -> Zeitraumbericht {
        Zeitraumbericht(trades: [mitUhrzeit, nurDatum],
                        zeitraum: try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: zone)),
                        zeitzone: zone, kontowaehrung: "EUR", regeln: Handelsregeln(propFirm: firma))
    }
    #expect(try bericht(west).auswertung.trades.count == 2)
    #expect(try bericht(west).propFirmVerstoesse.isEmpty)
    #expect(try bericht(west).disziplin.verletzt == 0)
    #expect(try bericht(utc).propFirmVerstoesse.map(\.trade) == ["TEST-D"])
}

/// Auch die Eröffnung nur mit Datum steht für den Handelstag der Firma an ihrer Stelle im Kalender des Nutzers.
/// Kauf nur mit Datum 15.10., Verkauf am 15.10. um 20:00 UTC, Firma in UTC mit Tageswechsel um 05:00, Nutzer in
/// UTC−7: Der Kauf zählt ab 07:00 UTC, im selben Handelstag wie der Verkauf. Nach der gespeicherten Zeit (00:00 UTC)
/// läge er im Handelstag davor: Halten über den Tageswechsel.
@Test func r4E14PropFirmNimmtDieEroeffnungImKalenderDesNutzers() throws {
    func ausfuehrung(_ id: String, _ iso: String, _ seite: Side, nurDatum: Bool = false) -> Ausfuehrung {
        Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-BEISPIEL/EUR", name: "BEISPIEL",
                    seite: seite, menge: 1, preis: 100, betrag: seite == .buy ? -100 : 100, gebuehr: 0,
                    waehrung: "EUR", produktart: .aktie)
    }
    let app = try #require(Positionsbildung.bilde([
        ausfuehrung("KD", "2026-10-15T00:00:00", .buy, nurDatum: true),
        ausfuehrung("SD", "2026-10-15T20:00:00", .sell)]).trades.first)
    #expect(app.nurDatum && !app.schlussOhneUhrzeit && app.kaufzeiten[0].nurDatum)
    // Wie die Erweiterung den Trade hält: Kauf und Eröffnung auf den Tagesbeginn des Nutzers gerückt.
    var erweiterung = app
    erweiterung.openTime = zeit("2026-10-15T07:00:00")
    erweiterung.lose = app.lose?.map { kauf in
        var k = kauf
        k.zeit = zeit("2026-10-15T07:00:00")
        k.nurDatum = true
        return k
    }
    erweiterung.positionsbeginn = app.openTime
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", tageswechselMinuten: 300,
                               keinHaltenUeberTageswechsel: true)
    let inDerApp = PropFirmPruefung.pruefe([app], regeln: firma, zeitzone: west)
    #expect(inDerApp.verstoesse.isEmpty)
    #expect(PropFirmPruefung.pruefe([erweiterung], regeln: firma, zeitzone: west) == inDerApp)
    #expect(PropFirmPruefung.pruefe([app], regeln: firma).verstoesse.map(\.art) == [.haltenUeberTageswechsel])
}

/// Buchungen nur mit Datum westlich von UTC, über die Zeitumstellung hinweg (Denver: bis 31.10.2026 UTC−6, danach
/// UTC−7): Die Prüfung der Firma ergibt dasselbe wie für dieselben Trades mit Uhrzeit am Tagesbeginn des Nutzers,
/// für Wochenende, Gesamtgrenze, Handelstage und Gewinnziel. Firma in UTC: W (Kauf Freitag, Verkauf Samstag) liegt
/// für den Nutzer von 06:00 bis 06:00 UTC und damit über Samstag 00:00 der Firma. Wie gespeichert (00:00 UTC) endete
/// W genau am Samstagsbeginn, ohne Verstoß: Das Urteil über ein Datum hängt an der Zeitzone des Nutzers.
@Test func r4E14PropFirmDatumGleichtDerUhrzeitAmTagesbeginnDesNutzers() throws {
    let denver = try #require(TimeZone(identifier: "America/Denver"))
    let tage = [("TEST-W", "2026-10-16", "2026-10-17", Decimal(100), "06"),
                ("TEST-G", "2026-10-20", "2026-10-21", Decimal(-300), "06"),
                ("TEST-Z", "2026-11-03", "2026-11-04", Decimal(400), "07")]
    let nurDatum = tage.map {
        trade($0.0, auf: "\($0.1)T00:00:00", zu: "\($0.2)T00:00:00", ergebnis: $0.3, nurDatum: true)
    }
    let mitUhrzeit = tage.map { trade($0.0, auf: "\($0.1)T\($0.4):00:00", zu: "\($0.2)T\($0.4):00:00", ergebnis: $0.3) }
    // Wie die Erweiterung die Trades hält: nur Datum, schon auf den Tagesbeginn des Nutzers gerückt.
    let gerueckt = tage.map {
        trade($0.0, auf: "\($0.1)T\($0.4):00:00", zu: "\($0.2)T\($0.4):00:00", ergebnis: $0.3, nurDatum: true)
    }
    let firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxGesamtverlust: 150,
                               gewinnziel: 150, mindestHandelstage: 3, keinHaltenUeberWochenende: true)
    let ergebnis = PropFirmPruefung.pruefe(nurDatum, regeln: firma, zeitzone: denver)
    #expect(ergebnis.verstoesse.map { "\($0.trade) \($0.art.rawValue)" }
        == ["TEST-W haltenUeberWochenende", "TEST-G gesamtverlust"])
    #expect(ergebnis.handelstage == 3)
    #expect(ergebnis.gewinnzielErreicht == zeit("2026-11-04T07:00:00"))
    #expect(ergebnis.saldo == 10200)
    #expect(PropFirmPruefung.pruefe(mitUhrzeit, regeln: firma, zeitzone: denver) == ergebnis)
    #expect(PropFirmPruefung.pruefe(mitUhrzeit, regeln: firma) == ergebnis)
    #expect(PropFirmPruefung.pruefe(gerueckt, regeln: firma, zeitzone: denver) == ergebnis)
    // Nach den gespeicherten Zeiten (ohne Zeitzone des Nutzers) fehlt der Verstoß am Wochenende.
    #expect(PropFirmPruefung.pruefe(nurDatum, regeln: firma).verstoesse.map(\.trade) == ["TEST-G"])
}
