import Foundation
import Testing
@testable import TradingCore

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Befunde F1, F9 und F10: Ob eine Uhrzeit bekannt ist, gilt
/// je Kauf und je Schluss, nicht je Trade, und geordnet wird nach der Stelle im Kalender des Nutzers.
/// Kontrollen (Name endet auf „Kontrolle“) zeigen den Fall daneben, der vorher schon stimmte. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private let utc = TimeZone(secondsFromGMT: 0)!
private let west = TimeZone(secondsFromGMT: -7 * 3600)!
private let ost = TimeZone(secondsFromGMT: 5 * 3600)!
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     name: String = "X", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/EUR", name: name, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", produktart: .aktie)
}

/// Hand-Trade wie aus „Trade eintragen“: ein Stück Long. Ohne `zu` ist „Ausstiegszeit bekannt“ ausgeschaltet.
private func hand(_ id: String, _ symbol: String, auf: String, zu: String?, von: Decimal, nach: Decimal) -> Trade {
    Trade(ManuellerTrade(symbol: symbol, einstieg: zeit(auf), ausstieg: zu.map(zeit), markterwartung: .buy,
                         groesse: 1, einstiegskurs: von, ausstiegskurs: nach, produktart: .aktie).position(ticket: id))
}

// MARK: F1 Hand-Trade ohne Ausstiegszeit: Der Einstieg hat seine Uhrzeit

private let f1Regeln = Handelsregeln(maxTagesverlust: 50, stoppNachVerlusten: 1, maxMonatsverlust: 50)
private let f1Soll = ["TEST-B monatsverlust", "TEST-B stoppNachVerlusten", "TEST-B tagesverlust"]

/// A 09:00 bis 09:30 mit −60. B steigt um 11:00 ein, geschlossen ohne Ausstiegszeit. Um 11:00 stehen Tag und Monat
/// bei −60 (Grenze 50), die Serie bei 1: drei Verstöße an B. Vorher trug der Einstieg das Merkmal „nur Datum“ des
/// fehlenden Schlusses, die Prüfung verglich nur die Tage, und B blieb ohne Meldung.
@Test func r5F1HandTradeOhneAusstiegszeitWirdAmEinstiegGeprueft() {
    let a = hand("TEST-A", "A", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 100, nach: 40)
    let b = hand("TEST-B", "B", auf: "2026-10-15T11:00:00", zu: nil, von: 100, nach: 100)
    #expect(kurz(Regelpruefung.pruefe([a, b], regeln: f1Regeln, zeitzone: utc)) == f1Soll)
    // Der Tagesstand der Ampel zählt den verletzten Trade.
    let stand = Regelpruefung.tagesstaende([a, b], regeln: f1Regeln, zeitzone: utc).first
    #expect(stand?.trades == 2)
    #expect(stand?.verstoesse == 1)
    #expect(stand?.netto == -60)
}

@Test func r5F1MitAusstiegszeitKontrolle() {
    let a = hand("TEST-A", "A", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 100, nach: 40)
    let b = hand("TEST-B", "B", auf: "2026-10-15T11:00:00", zu: "2026-10-15T11:30:00", von: 100, nach: 100)
    #expect(kurz(Regelpruefung.pruefe([a, b], regeln: f1Regeln, zeitzone: utc)) == f1Soll)
}

/// Der Einstieg vor dem Verlust bleibt ohne Meldung: B um 09:15, A schließt erst um 09:30.
@Test func r5F1EinstiegVorDemVerlustKontrolle() {
    let a = hand("TEST-A", "A", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 100, nach: 40)
    let b = hand("TEST-B", "B", auf: "2026-10-15T09:15:00", zu: nil, von: 100, nach: 100)
    #expect(Regelpruefung.pruefe([a, b], regeln: f1Regeln, zeitzone: utc).isEmpty)
}

/// Bekannte Grenze (Prüfkarte, bekannte Ausnahmen): Liegt der Einstieg eines Hand-Trades ohne Ausstiegszeit genau auf
/// Mitternacht UTC, gilt er weiter als Buchung nur mit Datum. Nutzer in UTC+5: A schließt um 02:30 Ortszeit mit −60,
/// B steigt um 05:00 Ortszeit ein (00:00 UTC). Am selben Tag ist die Reihenfolge dann nicht belegt: keine Meldung.
/// Eine Sekunde später ist es eine Uhrzeit, und B trägt die drei Verstöße.
@Test func r5F1EinstiegGenauAufMitternachtUTCGiltWeiterAlsDatum() {
    let a = hand("TEST-A", "A", auf: "2026-10-14T21:00:00", zu: "2026-10-14T21:30:00", von: 100, nach: 40)
    let aufMitternacht = hand("TEST-B", "B", auf: "2026-10-15T00:00:00", zu: nil, von: 100, nach: 100)
    let danach = hand("TEST-B", "B", auf: "2026-10-15T00:00:01", zu: nil, von: 100, nach: 100)
    #expect(Regelpruefung.pruefe([a, aufMitternacht], regeln: f1Regeln, zeitzone: ost).isEmpty)
    #expect(kurz(Regelpruefung.pruefe([a, danach], regeln: f1Regeln, zeitzone: ost)) == f1Soll)
}

/// Ein Trade ohne bekannte Käufe nur mit Datum steht in der Datei auf 00:00 UTC; westlich von UTC rückt die
/// Erweiterung ihn auf den Tagesbeginn des Nutzers (hier 07:00 UTC). Er bleibt dort ein Datum und steht vor dem
/// Einstieg mit Uhrzeit zur selben Zeit, gleich welche ID er trägt: In beiden Fassungen ist TEST-A der zweite
/// Einstieg des Tages. Das galt schon vorher; der Test hält fest, dass die Korrektur den Kalender des Nutzers
/// braucht: Nur nach der gespeicherten Zeit wäre das gerückte Datum eine Uhrzeit, und TEST-Z trüge den Verstoß.
@Test func r5F1GeruecktesDatumOhneKaeufeBleibtEinDatumKontrolle() {
    func datum(_ iso: String) -> Trade {
        Trade(id: "TEST-Z", symbol: "X", side: .buy, lots: 1, openTime: zeit(iso), closeTime: zeit(iso),
              openPrice: 100, closePrice: 100, profit: 0, nurDatum: true)
    }
    let mitUhrzeit = Trade(id: "TEST-A", symbol: "Y", side: .buy, lots: 1, openTime: zeit("2026-10-15T07:00:00"),
                           closeTime: zeit("2026-10-15T08:00:00"), openPrice: 100, closePrice: 100, profit: 0)
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    for fassung in [datum("2026-10-15T00:00:00"), datum("2026-10-15T07:00:00")] {
        #expect(kurz(Regelpruefung.pruefe([mitUhrzeit, fassung], regeln: regeln, zeitzone: west)) == ["TEST-A tradesJeTag"])
    }
}

// MARK: F9 Zwei Schlüsse an derselben Stelle: Die ID entscheidet

private func f9Tagesstand(_ trades: [Trade]) -> Regelpruefung.Tagesstand? {
    Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(stoppNachVerlusten: 1), zeitzone: west,
                               jetzt: zeit("2026-10-16T12:00:00")).first { $0.tag == zeit("2026-10-15T07:00:00") }
}

/// Nutzer in UTC−7. X schließt nur mit Datum 15.10. (ID Z, +10), Y am 15.10. um 07:00 UTC (ID A, −10): beide an
/// derselben Stelle, dem Tagesbeginn des Nutzers. Nach ID: A, dann Z. Am Tagesende 0 Verluste in Folge. Vorher
/// ordnete die gespeicherte Zeit (00:00 UTC vor 07:00 UTC): Z, dann A, also 1.
@Test func r5F9TagesstandOrdnetSchluesseNachStelleUndID() {
    let trades = Positionsbildung.bilde([
        buchung("KX", "2026-10-14T12:00:00", .buy, 1, zu: 100),
        buchung("KY", "2026-10-14T13:00:00", .buy, 1, zu: 100, name: "Y"),
        buchung("Z", "2026-10-15T00:00:00", .sell, 1, zu: 110, nurDatum: true),
        buchung("A", "2026-10-15T07:00:00", .sell, 1, zu: 90, name: "Y")]).trades
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = west
    #expect(trades.map { $0.schlussstelle(kalender) } == [zeit("2026-10-15T07:00:00"), zeit("2026-10-15T07:00:00")])
    let stand = f9Tagesstand(trades)
    #expect(stand?.netto == 0)
    #expect(stand?.verlusteInFolge == 0)
}

/// Der Verlust schließt eine Stunde nach dem Tagesbeginn: Er steht hinter dem Datum, die Serie endet bei 1.
@Test func r5F9SpaetererVerlustBleibtDerLetzteKontrolle() {
    let trades = Positionsbildung.bilde([
        buchung("KX", "2026-10-14T12:00:00", .buy, 1, zu: 100),
        buchung("KY", "2026-10-14T13:00:00", .buy, 1, zu: 100, name: "Y"),
        buchung("Z", "2026-10-15T00:00:00", .sell, 1, zu: 110, nurDatum: true),
        buchung("A", "2026-10-15T08:00:00", .sell, 1, zu: 90, name: "Y")]).trades
    let stand = f9Tagesstand(trades)
    #expect(stand?.netto == 0)
    #expect(stand?.verlusteInFolge == 1)
}

// MARK: F10 Prop-Firm: Eröffnung ist der früheste Kauf im Kalender des Nutzers

private let f10Regeln = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC",
                                       tageswechselMinuten: 405, keinHaltenUeberTageswechsel: true)
private func f10Verstoesse(_ trades: [Trade]) -> [String] {
    PropFirmPruefung.pruefe(trades, regeln: f10Regeln, zeitzone: west).verstoesse.map { "\($0.trade) \($0.art)" }
}

/// Nutzer in UTC−7, Firma in UTC mit Tageswechsel 06:45. Ein Kauf nur mit Datum 15.10. (beim Nutzer ab 07:00 UTC),
/// einer um 06:30 UTC, Verkauf beider um 12:00 UTC. Das Stück von 06:30 liegt über dem Tageswechsel im Bestand.
/// Vorher galt als Eröffnung das gerückte Datum (07:00 UTC), und der Verstoß fehlte.
@Test func r5F10PropFirmNimmtDenFruehestenKauf() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 110),
        buchung("S", "2026-10-15T12:00:00", .sell, 2, zu: 120)]).trades
    #expect(trades.map(\.netProfit) == [30])
    #expect(f10Verstoesse(trades) == ["S haltenUeberTageswechsel"])
}

/// Nur der Kauf um 06:30 UTC: Verstoß wie erwartet.
@Test func r5F10NurDerKaufMitUhrzeitKontrolle() {
    let trades = Positionsbildung.bilde([buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 110),
                                         buchung("S", "2026-10-15T12:00:00", .sell, 1, zu: 120)]).trades
    #expect(f10Verstoesse(trades) == ["S haltenUeberTageswechsel"])
}

/// Der Kauf mit Uhrzeit liegt nach dem Tageswechsel (06:50 UTC), das Datum steht beim Nutzer ab 07:00 UTC: Beide
/// Käufe und der Verkauf liegen im selben Handelstag der Firma, kein Verstoß.
@Test func r5F10BeideKaeufeNachDemTageswechselKontrolle() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T06:50:00", .buy, 1, zu: 110),
        buchung("S", "2026-10-15T12:00:00", .sell, 2, zu: 120)]).trades
    #expect(f10Verstoesse(trades).isEmpty)
}

// MARK: Wie F10 bei der Haltedauer einer Karte: Gemessen wird ab dem frühesten Kauf

private func haltedauerVerstoesse(_ trades: [Trade]) -> [String] {
    kurz(Regelpruefung.pruefe(trades, regeln: Handelsregeln(), zeitzone: west, setups: ["S": "Tagestrade"],
                              playbook: [Setup(name: "Tagestrade", haltedauer: .gleicherTag)]))
}

/// Dieselben Buchungen wie bei F10, Nutzer in UTC−7, Karte „Tagestrade“ (gleicher Tag). Der Kauf um 06:30 UTC liegt
/// beim Nutzer am 14.10. um 23:30, der Verkauf um 12:00 UTC am 15.10. um 05:00: über Nacht gehalten. Vorher zählte
/// die gespeicherte Eröffnung, das Datum vom 15.10., und der Verstoß fehlte.
@Test func r5F10HaltedauerMisstAbDemFruehestenKauf() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 110),
        buchung("S", "2026-10-15T12:00:00", .sell, 2, zu: 120)]).trades
    #expect(haltedauerVerstoesse(trades) == ["S haltedauer"])
}

/// Der Kauf mit Uhrzeit liegt um 08:00 UTC, beim Nutzer am 15.10. um 01:00: derselbe Tag wie der Verkauf.
@Test func r5F10HaltedauerAmSelbenTagKontrolle() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T08:00:00", .buy, 1, zu: 110),
        buchung("S", "2026-10-15T12:00:00", .sell, 2, zu: 120)]).trades
    #expect(haltedauerVerstoesse(trades).isEmpty)
}

/// Hand-Trade ohne Ausstiegszeit: Er schließt am Tag seines Einstiegs, die Karte „Tagestrade“ ist eingehalten.
@Test func r5F1HandTradeOhneAusstiegszeitHaeltDenTagKontrolle() {
    let b = hand("S", "B", auf: "2026-10-15T06:30:00", zu: nil, von: 100, nach: 100)
    #expect(haltedauerVerstoesse([b]).isEmpty)
}
