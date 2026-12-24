import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befund E12: Kapitalverlauf, Drawdown, Serien und die
/// Disziplin-Kurve ordnen die Trades nach ihrem Schluss. Ein Schluss nur mit Datum steht dabei an seiner Stelle im
/// Kalender des Nutzers: westlich von UTC am Beginn seines Buchungstags dort, nicht um 00:00 UTC am Vorabend. So
/// rechnet die Erweiterung schon; App und PDF nahmen die gespeicherte Zeit. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private let utc = TimeZone(secondsFromGMT: 0)!
private let west = TimeZone(secondsFromGMT: -7 * 3600)!
private let ost = TimeZone(secondsFromGMT: 9 * 3600)!

private func kalender(_ zone: TimeZone) -> Calendar {
    var k = Calendar(identifier: .gregorian)
    k.timeZone = zone
    return k
}

private func buchung(_ id: String, _ iso: String, _ seite: Side, zu preis: Decimal, name: String,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/EUR", name: name, seite: seite,
                menge: 10, preis: preis, betrag: (seite == .buy ? -1 : 1) * 10 * preis, gebuehr: 0, waehrung: "EUR",
                produktart: .aktie)
}

/// Drei Positionen zu je 10 Stück. A schließt am 14.10. um 17:00 UTC mit −50, C am 15.10. um 06:30 UTC mit −50,
/// B trägt nur das Datum 15.10. und bringt +100. Für einen Nutzer in UTC−7 schließen A und C am 14.10. (10:00 und
/// 23:30 Uhr), B gehört zum 15.10.: Reihenfolge A, C, B mit den Ständen −50, −100, 0. Nach der gespeicherten Zeit
/// (B um 00:00 UTC) stünde B zwischen A und C: −50, 50, 0.
private func dreiSchluesse() -> [Trade] {
    Positionsbildung.bilde([buchung("KA", "2026-10-13T12:00:00", .buy, zu: 100, name: "A"),
                            buchung("KB", "2026-10-13T12:10:00", .buy, zu: 100, name: "B"),
                            buchung("KC", "2026-10-13T12:20:00", .buy, zu: 100, name: "C"),
                            buchung("SA", "2026-10-14T17:00:00", .sell, zu: 95, name: "A"),
                            buchung("SB", "2026-10-15T00:00:00", .sell, zu: 110, name: "B", nurDatum: true),
                            buchung("SC", "2026-10-15T06:30:00", .sell, zu: 95, name: "C")]).trades
}

/// Die Auswertung eines Monats, wie App, PDF und Erweiterung sie bilden. Vorher: Drawdown 50, Verlustserie 1.
@Test func r4E12KapitalverlaufOrdnetNachDemKalenderDesNutzers() throws {
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: west))
    let auswertung = Auswertung(trades: dreiSchluesse(), zeitraum: oktober, zeitzone: west)
    #expect(auswertung.trades.map(\.id) == ["SA", "SC", "SB"])
    #expect(auswertung.kapitalverlauf.punkte == [-50, -100, 0])
    #expect(auswertung.kapitalverlauf.maxDrawdown == 100)
    #expect(auswertung.kapitalverlauf.laengsteVerlustserie == 2)
}

/// Der Kapitalverlauf selbst (Übersicht und Kennzahlen der App) mit dem Kalender des Nutzers. Ohne Kalender bleibt
/// die Reihenfolge der gespeicherten Zeiten.
@Test func r4E12KapitalverlaufMitKalender() {
    let verlauf = Kapitalverlauf(trades: dreiSchluesse(), kalender: kalender(west))
    #expect(verlauf.punkte == [-50, -100, 0])
    #expect(verlauf.maxDrawdown == 100)
    #expect(verlauf.laengsteVerlustserie == 2)
    #expect(verlauf.laengsteGewinnserie == 1)
    #expect(Kapitalverlauf(trades: dreiSchluesse()).punkte == [-50, 50, 0])
}

/// Kontrolle: Östlich von UTC und in UTC zählt ein Datum ab der gespeicherten Zeit (00:00 UTC, in UTC+9 ist das
/// 09:00 Uhr am Buchungstag). Die Reihenfolge bleibt A, B, C.
@Test func r4E12KapitalverlaufOestlichVonUTCBleibt() throws {
    for zone in [ost, utc] {
        let verlauf = Kapitalverlauf(trades: dreiSchluesse(), kalender: kalender(zone))
        #expect(verlauf.punkte == [-50, 50, 0])
        #expect(verlauf.maxDrawdown == 50)
        #expect(verlauf.laengsteVerlustserie == 1)
        let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: zone))
        let auswertung = Auswertung(trades: dreiSchluesse(), zeitraum: oktober, zeitzone: zone)
        #expect(auswertung.trades.map(\.id) == ["SA", "SB", "SC"])
        #expect(auswertung.kapitalverlauf.maxDrawdown == 50)
    }
}

/// „Drawdown und Serien“ der Auswertungsseite: dieselbe Reihenfolge und dieselben Werte wie der Kapitalverlauf.
/// Die Zeiten sind die Stellen im Kalender des Nutzers: B steht am Beginn seines Buchungstags (07:00 UTC), eine
/// halbe Stunde nach dem Tiefpunkt. Mit der gespeicherten Zeit läge die Erholung vor dem Tiefpunkt.
@Test func r4E12DrawdownanalyseOrdnetNachDemKalenderDesNutzers() {
    let analyse = Tiefenanalyse.drawdown(dreiSchluesse(), zeitzone: west)
    #expect(analyse.punkte.map(\.tradeID) == ["SA", "SC", "SB"])
    #expect(analyse.punkte.map(\.kapital) == [-50, -100, 0])
    #expect(analyse.punkte.map(\.zeit) == [zeit("2026-10-14T17:00:00"), zeit("2026-10-15T06:30:00"),
                                           zeit("2026-10-15T07:00:00")])
    #expect(analyse.maxDrawdown == 100)
    #expect(analyse.tiefpunkt == zeit("2026-10-15T06:30:00"))
    #expect(analyse.erholt == zeit("2026-10-15T07:00:00"))
    #expect(analyse.dauerBisErholung == 1800)
    #expect(analyse.laengsteVerlustserie.anzahl == 2)
    #expect(analyse.laengsteVerlustserie.tradeIDs == ["SA", "SC"])
    #expect(analyse.laengsteVerlustserie.bis == zeit("2026-10-15T06:30:00"))
    #expect(analyse.laengsteGewinnserie.von == zeit("2026-10-15T07:00:00"))
}

/// Kontrolle: Ohne Zeitzone und östlich von UTC bleibt die Analyse bei den gespeicherten Zeiten.
@Test func r4E12DrawdownanalyseOhneZeitzoneBleibt() {
    for analyse in [Tiefenanalyse.drawdown(dreiSchluesse()), Tiefenanalyse.drawdown(dreiSchluesse(), zeitzone: ost)] {
        #expect(analyse.punkte.map(\.tradeID) == ["SA", "SB", "SC"])
        #expect(analyse.punkte.map(\.zeit) == [zeit("2026-10-14T17:00:00"), zeit("2026-10-15T00:00:00"),
                                               zeit("2026-10-15T06:30:00")])
        #expect(analyse.maxDrawdown == 50)
        #expect(analyse.laengsteVerlustserie.anzahl == 1)
    }
}

/// Die Disziplin-Kurve steht neben der Kapitalkurve und ordnet wie sie.
@Test func r4E12DisziplinOrdnetWieDerKapitalverlauf() {
    let verstoss = Regelverstoss(art: .manuell, trade: "SC", tag: zeit("2026-10-15T06:30:00"))
    let kurve = Disziplin(trades: dreiSchluesse(), verstoesse: [verstoss], kalender: kalender(west))
    #expect(kurve.punkte.map(\.trade) == ["SA", "SC", "SB"])
    #expect(kurve.punkte.map(\.kapital) == [-50, -100, 0])
    #expect(kurve.punkte.map(\.wert) == [1, 0, 1])
    let ohneKalender = Disziplin(trades: dreiSchluesse(), verstoesse: [verstoss])
    #expect(ohneKalender.punkte.map(\.trade) == ["SA", "SB", "SC"])
    #expect(ohneKalender.punkte.map(\.wert) == [1, 2, 1])
}

/// Der Bericht eines Zeitraums (PDF und Erweiterung): Kapitalverlauf und Disziplin-Kurve im Kalender des Nutzers.
@Test func r4E12ZeitraumberichtOrdnetNachDemKalenderDesNutzers() throws {
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: west))
    let bericht = Zeitraumbericht(trades: dreiSchluesse(), zeitraum: oktober, zeitzone: west, kontowaehrung: "EUR")
    #expect(bericht.auswertung.kapitalverlauf.maxDrawdown == 100)
    #expect(bericht.auswertung.kapitalverlauf.laengsteVerlustserie == 2)
    #expect(bericht.disziplin.punkte.map(\.trade) == ["SA", "SC", "SB"])
    #expect(bericht.disziplin.punkte.map(\.kapital) == [-50, -100, 0])
}

/// Der Score misst den größten Rückgang an der Summe der Gewinne: 100 ÷ 100 im Kalender des Nutzers, nach der
/// gespeicherten Zeit wären es 50 ÷ 100.
@Test func r4E12ScoreNimmtDenRueckgangImKalenderDesNutzers() throws {
    func rueckgang(_ zone: TimeZone) throws -> Decimal? {
        let score = try #require(Leistungsscore(trades: dreiSchluesse(), zeitzone: zone, mindestanzahl: 3))
        return score.komponenten.first { $0.komponente == .drawdown }?.rohwert
    }
    let westwert = try rueckgang(west)
    let ostwert = try rueckgang(ost)
    #expect(westwert == 1)
    #expect(ostwert == Decimal(string: "0.5"))
}

// MARK: Zufallsanteil des Muster-Finders: dieselbe Reihenfolge

/// 60 Trades an 30 Tagen: je Tag ein Kauf mit Schluss nur mit Datum und ein Verkauf mit Schluss um 03:00 UTC. In
/// UTC−7 liegt 03:00 UTC am Vorabend, der Schluss nur mit Datum danach. `gerueckt`: dieselben Trades, wie die
/// Erweiterung sie hält (Datum auf dem Tagesbeginn des Nutzers, 07:00 UTC).
private func sechzig(gerueckt: Bool) -> [Trade] {
    let start = zeit("2026-09-01T00:00:00")
    return (0..<30).flatMap { i -> [Trade] in
        let tag = start.addingTimeInterval(Double(i) * 86_400)
        let nummer = (i < 10 ? "0" : "") + String(i)
        let datum = Trade(id: "TEST-D\(nummer)", symbol: "X", side: .buy, lots: 1,
                          openTime: tag.addingTimeInterval(-38 * 3600),
                          closeTime: tag.addingTimeInterval(gerueckt ? 7 * 3600 : 0), openPrice: 100, closePrice: 100,
                          profit: Decimal((i * 37) % 23 - 10), nurDatum: true)
        let uhrzeit = Trade(id: "TEST-U\(nummer)", symbol: "X", side: .sell, lots: 1,
                            openTime: tag.addingTimeInterval(-14 * 3600), closeTime: tag.addingTimeInterval(3 * 3600),
                            openPrice: 100, closePrice: 100, profit: Decimal((i * 17) % 19 - 9))
        return [datum, uhrzeit]
    }
}

/// Der Zufallsanteil zieht nach der Stelle in der Liste der Schlüsse. App (Zeiten wie gespeichert) und Erweiterung
/// (gerückt) müssen dieselbe Liste bilden, sonst nennen PDF und Erweiterung für dasselbe Muster zwei Anteile.
/// Kontrolle: Nach der gespeicherten Zeit ist die Liste eine andere und mit ihr der Anteil.
@Test func r4E12ZufallsanteilZiehtInDerReihenfolgeDesKalenders() throws {
    let roh = sechzig(gerueckt: false)
    let gerueckt = sechzig(gerueckt: true)
    let k = kalender(west)
    #expect(Trade.nachSchluss(roh, kalender: k).prefix(3).map(\.id) == ["TEST-U00", "TEST-D00", "TEST-U01"])
    #expect(Trade.nachSchluss(roh, kalender: nil).prefix(3).map(\.id) == ["TEST-D00", "TEST-U00", "TEST-D01"])
    #expect(Zufallspruefung.nettoSortiert(roh, kalender: k) == Zufallspruefung.nettoSortiert(gerueckt, kalender: k))
    #expect(Zufallspruefung.nettoSortiert(roh, kalender: k) == Zufallspruefung.nettoSortiert(gerueckt))
    let muster = try #require(MusterFinder.finde(roh, zeitzone: west, aufteilungen: [.richtung]).first)
    #expect(muster.anzahl == 30)
    let imKalender = muster.zufallsanteil(trades: roh, laeufe: 500, seed: 7, zeitzone: west)
    #expect(imKalender != nil)
    #expect(imKalender == muster.zufallsanteil(trades: gerueckt, laeufe: 500, seed: 7, zeitzone: west))
    #expect(imKalender == muster.zufallsanteil(trades: gerueckt, laeufe: 500, seed: 7))
    #expect(imKalender != muster.zufallsanteil(trades: roh, laeufe: 500, seed: 7))
}

// MARK: Weitere Stellen mit der Reihenfolge der Schlüsse (unabhängige Gegenprüfung des Pakets)

/// „Nach vorherigem Ergebnis“ nimmt dieselbe Reihenfolge wie Kapitalverlauf und Serien. Für den Nutzer in UTC−7
/// folgt C auf A und B auf C: zwei Trades nach einem Verlust. Nach der gespeicherten Zeit stand B zwischen A und C,
/// und die Gruppen des Muster-Finders waren in PDF und Erweiterung verschieden.
@Test func r4E12NachVorherigemOrdnetImKalenderDesNutzers() {
    func gruppen(_ zone: TimeZone) -> [String: [Decimal]] {
        let gruppen = Kennzahlen.aufschluesseln(dreiSchluesse(), nach: .nachVorherigem, zeitzone: zone)
        return Dictionary(uniqueKeysWithValues: gruppen.map {
            ($0.schluessel, [Decimal($0.kennzahlen.anzahl), $0.kennzahlen.netto])
        })
    }
    #expect(gruppen(west) == ["erster": [1, -50], "nachVerlust": [2, 50]])
    #expect(gruppen(utc) == ["erster": [1, -50], "nachVerlust": [1, 100], "nachGewinn": [1, -50]])
    #expect(gruppen(ost) == gruppen(utc))
}

/// Die Punkte der Disziplin-Kurve tragen die Stelle, nach der sie geordnet sind: Die Zeit läuft nie rückwärts.
@Test func r4E12DisziplinKurveNenntDieStelleImKalender() {
    let kurve = Disziplin(trades: dreiSchluesse(), verstoesse: [], kalender: kalender(west))
    #expect(kurve.punkte.map(\.trade) == ["SA", "SC", "SB"])
    #expect(kurve.punkte.map(\.zeit)
        == [zeit("2026-10-14T17:00:00"), zeit("2026-10-15T06:30:00"), zeit("2026-10-15T07:00:00")])
    // Ohne Kalender wie gespeichert.
    #expect(Disziplin(trades: dreiSchluesse(), verstoesse: []).punkte.map(\.zeit)
        == [zeit("2026-10-14T17:00:00"), zeit("2026-10-15T00:00:00"), zeit("2026-10-15T06:30:00")])
}

/// Das Ende des Buchungstags eines Datums ist 00:00 UTC des Folgetags, gleich ob das Datum noch auf 00:00 UTC steht
/// (App) oder am Tagesbeginn des Nutzers (Erweiterung). Das gilt an jedem Tag, auch wo die Uhr um Mitternacht
/// umgestellt wird (Havanna, Santiago, Azoren): Dort beginnt der Tag um 01:00 Uhr, und zur gerückten Zeit gilt schon
/// der neue Versatz. Vorher endete der Tag dort in der Erweiterung eine Stunde später oder gar nicht.
@Test(arguments: ["America/Havana", "America/Santiago", "Atlantic/Azores", "America/Asuncion", "America/Phoenix",
                  "America/St_Johns", "Pacific/Pago_Pago"])
func r4TagesendeIstInBeidenDarstellungenGleich(_ name: String) throws {
    let zone = try #require(TimeZone(identifier: name))
    let k = kalender(zone)
    var abweichend: [String] = []
    var geprueft = 0
    for n in 0..<730 {
        let roh = zeit("2026-01-01T00:00:00").addingTimeInterval(Double(n) * 86_400)
        guard zone.secondsFromGMT(for: roh) < 0 else { continue }
        let gerueckt = Trade.tagesbeginn(roh, nurDatum: true, kalender: k)
        let ende = roh.addingTimeInterval(86_400)
        geprueft += 1
        if Trade.tagesende(roh, nurDatum: true, kalender: k) != ende
            || Trade.tagesende(gerueckt, nurDatum: true, kalender: k) != ende {
            abweichend.append(ISO8601DateFormatter().string(from: roh))
        }
    }
    #expect(abweichend == [])
    #expect(geprueft > 100)
}

/// Festlegung: Stehen Schlüsse an derselben Stelle, entscheidet die ID. Ein Datum (15.10., für UTC−7 ab 07:00 UTC)
/// und zwei Schlüsse mit Uhrzeit genau um 07:00 UTC ordnen sich in beiden Darstellungen gleich.
@Test func r4E12GleicheStelleOrdnetNachID() {
    func trades(gerueckt: Bool) -> [Trade] {
        func trade(_ id: String, zu: String, nurDatum: Bool = false) -> Trade {
            Trade(id: id, symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-13T12:00:00"), closeTime: zeit(zu),
                  openPrice: 100, closePrice: 101, profit: 1, nurDatum: nurDatum)
        }
        return [trade("TEST-C", zu: "2026-10-15T07:00:00"),
                trade("TEST-B", zu: gerueckt ? "2026-10-15T07:00:00" : "2026-10-15T00:00:00", nurDatum: true),
                trade("TEST-A", zu: "2026-10-15T07:00:00")]
    }
    let k = kalender(west)
    #expect(Trade.nachSchluss(trades(gerueckt: false), kalender: k).map(\.id) == ["TEST-A", "TEST-B", "TEST-C"])
    #expect(Trade.nachSchluss(trades(gerueckt: true), kalender: k).map(\.id) == ["TEST-A", "TEST-B", "TEST-C"])
    // Nach der gespeicherten Zeit stünde das Datum vorn.
    #expect(Trade.nachSchluss(trades(gerueckt: false), kalender: nil).map(\.id) == ["TEST-B", "TEST-A", "TEST-C"])
}
