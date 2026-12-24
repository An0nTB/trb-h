import Foundation
import Testing
@testable import TradingCore

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Offenes Risiko“: F7 (kleines Stoprisiko am offenen
/// Ticket), F8 (Zahl der Ampel im Kalender des Nutzers) und F12 (Ticket mit Stop ohne Wert je Kurspunkt). Tests mit
/// „Kontrolle“ am Namensende waren schon vorher grün und zeigen den Fall daneben. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private let utc = TimeZone(secondsFromGMT: 0)!
/// Feste Zone UTC−7.
private let west = TimeZone(secondsFromGMT: -7 * 3600)!
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-X/EUR", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", produktart: .aktie)
}

private func offene(_ bildung: Positionsbildung.Ergebnis, plan: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in plan })
}

/// Offenes Ticket aus einem Auszug: um 09:00 zu 100 eröffnet, jetzt bei `kurs` mit `ergebnis`.
private func ticket(_ id: String, _ seite: Side, lots: Decimal = 1, kurs: Decimal, ergebnis: Decimal,
                    stop: Decimal?) -> OpenPosition {
    OpenPosition(ticket: id, rohzeile: [], side: seite, lots: lots, symbol: "X",
                 openTime: zeit("2026-10-15T09:00:00"), openPrice: 100, stopLoss: stop, currentPrice: kurs,
                 commission: 0, swap: 0, profit: ergebnis)
}

/// Dasselbe Ticket, um 13:00 bei `kurs` geschlossen.
private func geschlossen(_ id: String, _ seite: Side, lots: Decimal = 1, kurs: Decimal, ergebnis: Decimal,
                         stop: Decimal?) -> Trade {
    Trade(id: id, symbol: "X", side: seite, lots: lots, openTime: zeit("2026-10-15T09:00:00"),
          closeTime: zeit("2026-10-15T13:00:00"), openPrice: 100, closePrice: kurs, stopLoss: stop, profit: ergebnis)
}

private func ausAuszug(_ position: OpenPosition, plan: Decimal?) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [position], kaeufe: [], hand: [], geschlossen: [], geplant: { _ in plan })
}

private let mittag = zeit("2026-10-15T12:00:00")
private let grenze70 = Handelsregeln(maxOffenesRisiko: 70)

// MARK: F7 Kleines Stoprisiko am offenen Ticket

/// Offenes Ticket: 0,01 Lot zu 100, Kurs 150, +0,50; Wert je Kurspunkt 0,01. Stop 99,60: Risiko 0,40 × 0,01 = 0,004.
/// Das ist ein Risiko aus dem Stop; der Plan von 100 bleibt außen vor. Grenze 70: kein Verstoß. Vorher rundete die
/// Bewertung am Stop auf 0,00, und statt des Stops galt der Plan.
@Test func r5F7KleinesStoprisikoGehtDemPlanVor() {
    let offen = ausAuszug(ticket("TEST-1", .buy, lots: zahl("0.01"), kurs: 150, ergebnis: zahl("0.50"),
                                 stop: zahl("99.60")), plan: 100)
    #expect(offen.first?.risiko == zahl("0.004"))
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == zahl("0.004"))
    #expect(kurz(Regelpruefung.pruefe([], regeln: grenze70, zeitzone: utc, offene: offen, jetzt: mittag)) == [])
}

/// Dasselbe Ticket geschlossen um 13:00 bei 150: Risiko 0,004, kein Verstoß.
@Test func r5F7GeschlossenKontrolle() {
    let t = geschlossen("TEST-1", .buy, lots: zahl("0.01"), kurs: 150, ergebnis: zahl("0.50"), stop: zahl("99.60"))
        .mitGeplantemRisiko(100)
    #expect(t.stopRisiko == zahl("0.004"))
    #expect(kurz(Regelpruefung.pruefe([t], regeln: grenze70, zeitzone: utc)) == [])
}

/// Offen und geschlossen tragen denselben Betrag, auch über einem Cent: +1 bei 3 Punkten Kursbewegung ist ein
/// Drittel je Punkt, der Stop liegt 0,50 unter dem Einstieg, das Risiko ist ein Sechstel. Vorher trug das offene
/// Ticket 0,17, das geschlossene 0,1666…
@Test func r5F7OffenUndGeschlossenTragenDenselbenBetrag() throws {
    let risiko = try #require(OffenerTrade.stopRisiko(ticket("TEST-1", .buy, kurs: 103, ergebnis: 1,
                                                             stop: zahl("99.50"))))
    #expect(risiko == geschlossen("TEST-1", .buy, kurs: 103, ergebnis: 1, stop: zahl("99.50")).stopRisiko)
    #expect(risiko > zahl("0.166") && risiko < zahl("0.167"))
}

/// Aus der Durchsicht: Steht das Ergebnis des Auszugs gegen die Kursbewegung (Kurs 110 über dem Einstieg, Ergebnis
/// −5), gibt es keinen brauchbaren Wert je Kurspunkt. Ein Stop im Gewinn (105) ist dann kein Risiko: Es gilt der
/// Plan, wie beim geschlossenen Ticket. Vorher ergab die Rechnung 2,50 Risiko aus einem Stop im Gewinn.
@Test func r5F7ErgebnisGegenDieKursbewegungNimmtDenPlan() {
    let offen = ausAuszug(ticket("TEST-1", .buy, kurs: 110, ergebnis: -5, stop: 105), plan: 100)
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == 100)
    #expect(geschlossen("TEST-1", .buy, kurs: 110, ergebnis: -5, stop: 105).stopRisiko == nil)
}

/// Derselbe Auszug mit dem Stop im Verlust (95): Ohne brauchbaren Wert je Kurspunkt gibt es keinen Betrag aus dem
/// Stop, es gilt der Plan. Das war schon vorher so.
@Test func r5F7StopImVerlustBeiErgebnisGegenDieKursbewegungKontrolle() {
    let offen = ausAuszug(ticket("TEST-1", .buy, kurs: 110, ergebnis: -5, stop: 95), plan: 100)
    #expect(offen.first?.risiko == 0)
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == 100)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == 0)
}

// MARK: F12 Stop ohne Wert je Kurspunkt

/// Offenes Verkaufsticket zu 100, Kurs 100, Ergebnis 0, Stop 100, kein Plan. Der Stop ist angegeben: Die Position
/// steht nicht unter „ohne Stop und Risiko“; ihr Risiko ist 0. Vorher zählte sie wie ohne Stop.
@Test func r5F12TicketMitStopZaehltNichtAlsOhneStop() {
    let offen = ausAuszug(ticket("TEST-2", .sell, kurs: 100, ergebnis: 0, stop: 100), plan: nil)
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == 0)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == 0)
}

/// Der Stop liegt im Verlust (105 beim Verkauf zu 100), der Kurs steht noch auf dem Einstieg: Der Auszug gibt
/// keinen Wert je Kurspunkt her, der Betrag aus dem Stop ist nicht bestimmbar. Es gilt der Plan (80, Grenze 70:
/// Verstoß); ohne Plan 0, und das Ticket steht nicht unter „ohne Stop und Risiko“.
@Test func r5F12StopImVerlustOhneKursbewegungNimmtDenPlan() {
    let position = ticket("TEST-2", .sell, kurs: 100, ergebnis: 0, stop: 105)
    let mitPlan = ausAuszug(position, plan: 80)
    #expect(Regelpruefung.offenesRisiko([], offene: mitPlan, zeitzone: utc, jetzt: mittag) == 80)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: mitPlan, zeitzone: utc, jetzt: mittag) == 0)
    #expect(kurz(Regelpruefung.pruefe([], regeln: grenze70, zeitzone: utc, offene: mitPlan, jetzt: mittag))
        == ["TEST-2 offenesRisiko"])
    let ohnePlan = ausAuszug(position, plan: nil)
    #expect(Regelpruefung.offenesRisiko([], offene: ohnePlan, zeitzone: utc, jetzt: mittag) == 0)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: ohnePlan, zeitzone: utc, jetzt: mittag) == 0)
}

/// Dasselbe Ticket auf dem Einstieg geschlossen (Ergebnis 0): kein Betrag aus dem Stop, es gilt der Plan.
@Test func r5F12GeschlossenOhneKursbewegungKontrolle() {
    let t = geschlossen("TEST-2", .sell, kurs: 100, ergebnis: 0, stop: 105).mitGeplantemRisiko(80)
    #expect(t.stopRisiko == nil)
    #expect(kurz(Regelpruefung.pruefe([t], regeln: grenze70, zeitzone: utc)) == ["TEST-2 offenesRisiko"])
}

/// Ohne Stop und ohne Plan zählt das Ticket.
@Test func r5F12TicketOhneStopKontrolle() {
    let offen = ausAuszug(ticket("TEST-2", .sell, kurs: 100, ergebnis: 0, stop: nil), plan: nil)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offen, zeitzone: utc, jetzt: mittag) == 1)
}

// MARK: F8 Offenes Risiko der Ampel im Kalender des Nutzers

/// K1 am 14.10. 12:00 UTC, K2 nur mit Datum 15.10., S1 am 15.10. um 06:00 UTC verkauft K1. Plan 100 je Position.
private func f8Fall() -> (trades: [Trade], offen: [OffenerTrade]) {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100),
        buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("S1", "2026-10-15T06:00:00", .sell, 1, zu: 100)])
    return (bildung.trades.map { $0.mitGeplantemRisiko(100) }, offene(bildung, plan: 100))
}

private let f8Abend = zeit("2026-10-15T20:00:00")

/// Nutzer in UTC−7: K2 steht beim Nutzer ab 07:00 UTC, nach dem Verkauf. Bestand 1, 0, 1: K2 trägt den ganzen Plan
/// von 100, wie K1 vor ihm. Die Prüfung am Einstieg meldet beide Käufe (Grenze 70); die Ampel nennt für K2 dieselben
/// 100. Vorher rechnete sie in UTC mit dem Bestand 1, 2, 1 und zeigte 50.
@Test func r5F8OffenesRisikoDerAmpelWieAmEinstieg() {
    let fall = f8Fall()
    #expect(kurz(Regelpruefung.pruefe(fall.trades, regeln: grenze70, zeitzone: west, offene: fall.offen,
                                      jetzt: f8Abend)) == ["K2 offenesRisiko", "S1 offenesRisiko"])
    #expect(Regelpruefung.offenesRisiko(fall.trades, offene: fall.offen, zeitzone: west, jetzt: f8Abend) == 100)
}

/// In UTC steht K2 vor dem Verkauf, der Bestand ist 1, 2, 1, jedes Stück trägt den halben Plan: Erst K2 reißt die
/// Grenze 70 (50 + 50), und offen bleiben danach 50. Prüfung und Ampel rechnen auch hier gleich.
@Test func r5F8InUTCKontrolle() {
    let fall = f8Fall()
    #expect(kurz(Regelpruefung.pruefe(fall.trades, regeln: grenze70, zeitzone: utc, offene: fall.offen,
                                      jetzt: f8Abend)) == ["K2 offenesRisiko"])
    #expect(Regelpruefung.offenesRisiko(fall.trades, offene: fall.offen, zeitzone: utc, jetzt: f8Abend) == 50)
}

/// Der Schutz von vorher bleibt: Um 03:00 UTC hat der 15.10. beim Nutzer in UTC−7 noch nicht begonnen. Ein Kauf nur
/// mit Datum 15.10. ist trotzdem gebucht und zählt: mit dem Plan, ohne Plan unter „ohne Stop und Risiko“. Am
/// 14.10. (UTC) steht er noch nicht im Journal.
@Test func r5F8KaufNurMitDatumZaehltVorDemTagesbeginnDesNutzersKontrolle() {
    let bildung = Positionsbildung.bilde([buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true)])
    let mitPlan = offene(bildung, plan: 100)
    let frueh = zeit("2026-10-15T03:00:00")
    #expect(Regelpruefung.offenesRisiko([], offene: mitPlan, zeitzone: west, jetzt: frueh) == 100)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offene(bildung), zeitzone: west, jetzt: frueh) == 1)
    #expect(Regelpruefung.offenesRisiko([], offene: mitPlan, zeitzone: west, jetzt: zeit("2026-10-14T23:00:00")) == 0)
}

/// Ebenso der Verkauf nur mit Datum 15.10.: Um 03:00 UTC ist die Position zu, auch wenn der 15.10. beim Nutzer in
/// UTC−7 erst um 07:00 UTC beginnt. Am Abend davor (UTC) war sie offen.
@Test func r5F8VerkaufNurMitDatumSchliesstVorDemTagesbeginnDesNutzersKontrolle() {
    let bildung = Positionsbildung.bilde([buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100),
                                          buchung("S1", "2026-10-15T00:00:00", .sell, 1, zu: 100, nurDatum: true)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    #expect(Regelpruefung.offenesRisiko(trades, offene: [], zeitzone: west, jetzt: zeit("2026-10-15T03:00:00")) == 0)
    #expect(Regelpruefung.offenesRisiko(trades, offene: [], zeitzone: west, jetzt: zeit("2026-10-14T20:00:00")) == 100)
}

/// Östlich von UTC (UTC+5) ändert sich nichts: Ein Datum steht dort wie gespeichert auf 00:00 UTC, und „jetzt“ ist
/// die Zeit selbst. Der Fall von oben gibt dieselben Zahlen wie in UTC.
@Test func r5F8OestlichVonUTCKontrolle() {
    let fall = f8Fall()
    let ost = TimeZone(secondsFromGMT: 5 * 3600)!
    #expect(Regelpruefung.offenesRisiko(fall.trades, offene: fall.offen, zeitzone: ost, jetzt: f8Abend) == 50)
    // Zwischen dem Kauf nur mit Datum und dem Verkauf sind beide Stücke offen.
    #expect(Regelpruefung.offenesRisiko(fall.trades, offene: fall.offen, zeitzone: ost,
                                        jetzt: zeit("2026-10-15T03:00:00")) == 100)
}
