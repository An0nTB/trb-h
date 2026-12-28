import Foundation
import Testing
@testable import TradingCore

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (main 9ca0096), „Plan vor dem ersten Trade“ im Rechenkern.
/// H2: Der erste Einstieg eines Tages ist der erste eigene Kauf mit Uhrzeit des ganzen Kontos, jeder Kauf an seinem
/// eigenen Tag, auch ein Nachkauf in eine laufende Position (`Planwirkung.Einstiege`).
/// H11 (neue Regel): Ein Kauf nur mit Datum, dessen Verkauf am selben Tag eine Uhrzeit trägt, lag spätestens zu
/// dieser Zeit; ein Plan danach ist sicher kein Plan vor dem ersten Trade.
/// Kontrollen (Name endet auf „Kontrolle“) halten den Fall daneben fest, der schon vorher stimmte. Nur erfundene
/// Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private let tag29 = Journaltag("2026-09-29")!
private let tag30 = Journaltag("2026-09-30")!

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal, wert: String,
                     nurDatum: Bool = false, sparplan: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(wert)", name: wert, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", sparplan: sparplan, produktart: .aktie)
}

private func plan(_ tag: String, um iso: String) -> Tagesnotiz {
    Tagesnotiz(tag: Journaltag(tag)!, plan: "Nur Ausbruch", planErstellt: zeit(iso), erstellt: zeit(iso))
}

/// „Plan vor dem ersten Trade“ im Bericht für Oktober 2026, wie PDF und Erweiterung ihn rechnen: Alle Trades des
/// Kontos gehen hinein, der Bericht nimmt die des Zeitraums und das ganze Konto als Umfeld.
private func planwirkungImOktober(_ trades: [Trade], _ notiz: Tagesnotiz) throws -> Planwirkung {
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    let bericht = Zeitraumbericht(trades: trades, zeitraum: oktober, zeitzone: utc, kontowaehrung: "EUR",
                                  notizen: [notiz])
    return bericht.planwirkung
}

/// Y: Kauf am 30.09. um 09:00 zu 100, Verkauf am 01.10. um 10:00 zu 110 (+10, schließt im Oktober).
private func buchungenY() -> [Ausfuehrung] {
    [buchung("KY1", "2026-09-30T09:00:00", .buy, 1, zu: 100, wert: "Y"),
     buchung("TEST-Y", "2026-10-01T10:00:00", .sell, 1, zu: 110, wert: "Y")]
}

/// X: Kauf am 29.09. um 12:00, eigener Nachkauf am 30.09. um `nachkauf`, Verkauf beider Stücke um `verkauf`.
private func buchungenXMitNachkauf(um nachkauf: String, verkauf: String) -> [Ausfuehrung] {
    [buchung("KX1", "2026-09-29T12:00:00", .buy, 1, zu: 100, wert: "X"),
     buchung("KX2", nachkauf, .buy, 1, zu: 100, wert: "X"),
     buchung("TEST-X", verkauf, .sell, 2, zu: 105, wert: "X")]
}

/// X: Kauf nur mit Datum am `kauftag`, Verkauf desselben Stücks am 30.09. um 08:30.
private func buchungenXOhneUhrzeit(kauftag: String = "2026-09-30T00:00:00", sparplan: Bool = false) -> [Ausfuehrung] {
    [buchung("KX1", kauftag, .buy, 1, zu: 100, wert: "X", nurDatum: true, sparplan: sparplan),
     buchung("TEST-X", "2026-09-30T08:30:00", .sell, 1, zu: 105, wert: "X")]
}

// MARK: H2 Nachkauf vor dem Tagesplan

/// X: Kauf am 29.09. um 12:00, eigener Nachkauf am 30.09. um 08:00, Verkauf beider Stücke um 08:30. Plan für den
/// 30.09. um 08:45, Y ab 09:00. Der Nachkauf ist ein Einstieg am 30.09.; der erste Einstieg des Kontos an diesem Tag
/// lag damit um 08:00, vor dem Plan. Im Oktober zählt nur Y: 1 Tag ohne Plan, 1 Trade, +10.
/// Vorher: 1 Tag mit Plan, weil für X nur die Eröffnung vom 29.09. zählte.
@Test func r7H2NachkaufVorDemPlanIstDerErsteEinstiegDesTages() throws {
    let buchungenX = buchungenXMitNachkauf(um: "2026-09-30T08:00:00", verkauf: "2026-09-30T08:30:00")
    let trades = Positionsbildung.bilde(buchungenX + buchungenY()).trades
    let ids: [String] = trades.map { $0.id }
    #expect(ids == ["TEST-X", "TEST-Y"])
    // Voraussetzung des Falls: ein Trade X mit Eröffnung am 29.09. und zwei Käufen, der zweite am 30.09. um 08:00.
    let x = try #require(trades.first(where: { $0.id == "TEST-X" }))
    let eroeffnung: Date = x.openTime
    #expect(eroeffnung == zeit("2026-09-29T12:00:00"))
    let kaeufe: [Date] = x.kaufzeiten.map { $0.zeit }
    #expect(kaeufe == [zeit("2026-09-29T12:00:00"), zeit("2026-09-30T08:00:00")])
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 0, "mit Plan: \(w.tageMitPlan) Tage, \(w.tradesMitPlan) Trades")
    #expect(w.tageOhnePlan == 1, "ohne Plan: \(w.tageOhnePlan) Tage")
    #expect(w.tradesOhnePlan == 1)
    #expect(w.nettoOhnePlan == 10)
}

/// Kontrolle: Der Nachkauf wird für sich verkauft (08:20 das Stück vom 29.09., 08:30 das Stück von 08:00). Der
/// zweite Verkauf ist ein Trade mit Eröffnung um 08:00 am 30.09.: Der Tag stand schon vorher unter „ohne Plan“.
@Test func r7H2NachkaufFuerSichVerkauftKontrolle() throws {
    let buchungenX: [Ausfuehrung] = [
        buchung("KX1", "2026-09-29T12:00:00", .buy, 1, zu: 100, wert: "X"),
        buchung("KX2", "2026-09-30T08:00:00", .buy, 1, zu: 100, wert: "X"),
        buchung("TEST-X1", "2026-09-30T08:20:00", .sell, 1, zu: 105, wert: "X"),
        buchung("TEST-X2", "2026-09-30T08:30:00", .sell, 1, zu: 105, wert: "X")]
    let trades = Positionsbildung.bilde(buchungenX + buchungenY()).trades
    let x2 = try #require(trades.first(where: { $0.id == "TEST-X2" }))
    let eroeffnung: Date = x2.openTime
    #expect(eroeffnung == zeit("2026-09-30T08:00:00"))
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 0)
    #expect(w.tageOhnePlan == 1)
    #expect(w.tradesOhnePlan == 1)
    #expect(w.nettoOhnePlan == 10)
}

/// Kontrolle gegen eine zu weite Korrektur: Der Nachkauf liegt um 08:50, nach dem Plan von 08:45. Der Plan stand
/// vor jedem Einstieg des 30.09.: 1 Tag mit Plan, 1 Trade, +10.
@Test func r7H2NachkaufNachDemPlanKontrolle() throws {
    let buchungenX = buchungenXMitNachkauf(um: "2026-09-30T08:50:00", verkauf: "2026-09-30T08:55:00")
    let trades = Positionsbildung.bilde(buchungenX + buchungenY()).trades
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 1)
    #expect(w.tradesMitPlan == 1)
    #expect(w.nettoMitPlan == 10)
    #expect(w.tageOhnePlan == 0)
}

/// Die Kernfunktion für alle, die „Plan vor dem ersten Trade“ nennen: je Tag der früheste Kauf mit Uhrzeit, jeder
/// Kauf an seinem eigenen Tag. X hat seinen Kauf am 29.09. um 12:00 und den Nachkauf am 30.09. um 08:00, Y kauft
/// am 30.09. um 09:00.
@Test func r7H2ErsteEinstiegeStehenJeKaufAmEigenenTag() {
    let buchungenX = buchungenXMitNachkauf(um: "2026-09-30T08:00:00", verkauf: "2026-09-30T08:30:00")
    let trades = Positionsbildung.bilde(buchungenX + buchungenY()).trades
    let einstiege = Planwirkung.Einstiege(trades, zeitzone: utc)
    let erster: [Journaltag: Date] = einstiege.erster
    #expect(erster == [tag29: zeit("2026-09-29T12:00:00"), tag30: zeit("2026-09-30T08:00:00")])
    let spaet = plan("2026-09-30", um: "2026-09-30T08:45:00")
    let frueh = plan("2026-09-30", um: "2026-09-30T07:45:00")
    #expect(einstiege.urteil(spaet, am: tag30) == .ohnePlan)
    #expect(einstiege.urteil(frueh, am: tag30) == .mitPlan)
    #expect(einstiege.urteil(nil, am: tag30) == .ohnePlan)
    // Dieselben Trades doppelt (Trades und Umfeld eines Berichts) ändern nichts.
    let doppelt: [Journaltag: Date] = Planwirkung.Einstiege(trades + trades, zeitzone: utc).erster
    #expect(doppelt == erster)
}

/// Im Kalender des Nutzers: Der Nachkauf um 03:00 UTC liegt in UTC−7 am Vorabend, dem 29.09. Am 30.09. ist dort Y
/// um 16:00 UTC (09:00 Ortszeit) der erste Einstieg.
@Test func r7H2NachkaufStehtAmTagImKalenderDesNutzers() {
    let buchungenX = buchungenXMitNachkauf(um: "2026-09-30T03:00:00", verkauf: "2026-09-30T15:00:00")
    let y = [buchung("KY1", "2026-09-30T16:00:00", .buy, 1, zu: 100, wert: "Y"),
             buchung("TEST-Y", "2026-10-01T17:00:00", .sell, 1, zu: 110, wert: "Y")]
    let trades = Positionsbildung.bilde(buchungenX + y).trades
    let west: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: phoenix).erster
    #expect(west == [tag29: zeit("2026-09-29T12:00:00"), tag30: zeit("2026-09-30T16:00:00")])
    let mitte: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: utc).erster
    #expect(mitte == [tag29: zeit("2026-09-29T12:00:00"), tag30: zeit("2026-09-30T03:00:00")])
}

/// Ein Kauf, dessen Stück nach dem Verkauf als Rest liegen bleibt (`Trade.rest`), ist ein Einstieg seines Tages wie
/// bei den Handelsregeln: Kauf am 29.09. um 12:00, Nachkauf am 30.09. um 08:00 bleibt als Rest, Verkauf um 08:30.
@Test func r7H2KaufImRestIstEinEinstiegSeinesTages() {
    var x = Trade(id: "TEST-X", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-09-29T12:00:00"),
                  closeTime: zeit("2026-09-30T08:30:00"), openPrice: 100, closePrice: 105, profit: 5)
    x.lose = [Einstiegslos(zeit: zeit("2026-09-29T12:00:00"), menge: 1, preis: 100)]
    x.rest = [Einstiegslos(zeit: zeit("2026-09-30T08:00:00"), menge: Decimal(string: "0.001")!, preis: 100)]
    let erster: [Journaltag: Date] = Planwirkung.Einstiege([x], zeitzone: utc).erster
    #expect(erster == [tag29: zeit("2026-09-29T12:00:00"), tag30: zeit("2026-09-30T08:00:00")])
}

/// Kauf nur mit Datum am 30.09., Nachkauf mit Uhrzeit um 11:00, Verkauf beider Stücke am 01.10. Der Kauf nur mit
/// Datum sagt nichts über die Uhrzeit, der Nachkauf ist der erste Einstieg mit Uhrzeit des Tages: Ein Plan von 10:00
/// steht davor, einer von 12:00 danach. Vorher zählte nur die Eröffnung ohne Uhrzeit, und der Tag war „unklar“.
@Test func r7H2NachkaufMitUhrzeitNachKaufNurMitDatum() throws {
    let buchungen: [Ausfuehrung] = [
        buchung("KX1", "2026-09-30T00:00:00", .buy, 1, zu: 100, wert: "X", nurDatum: true),
        buchung("KX2", "2026-09-30T11:00:00", .buy, 1, zu: 100, wert: "X"),
        buchung("TEST-X", "2026-10-01T10:00:00", .sell, 2, zu: 105, wert: "X")]
    let trades = Positionsbildung.bilde(buchungen).trades
    let x = try #require(trades.first)
    let ohneUhrzeit: Bool = x.einstiegOhneUhrzeit(im: Journaltag.gregorianisch(utc))
    #expect(ohneUhrzeit)
    let davor = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T10:00:00"))
    #expect(davor.tageMitPlan == 1)
    #expect(davor.tradesMitPlan == 1)
    #expect(davor.nettoMitPlan == 10)
    #expect(davor.tageUnklar == 0)
    let danach = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T12:00:00"))
    #expect(danach.tageOhnePlan == 1)
    #expect(danach.tageMitPlan == 0)
    #expect(danach.tageUnklar == 0)
}

/// Z: Sparplan-Ausführung am 30.09. um 07:30, Verkauf am 01.10. um 11:00 (+5).
private func buchungenSparplanZ() -> [Ausfuehrung] {
    [buchung("KZ1", "2026-09-30T07:30:00", .buy, 1, zu: 100, wert: "Z", sparplan: true),
     buchung("TEST-Z", "2026-10-01T11:00:00", .sell, 1, zu: 105, wert: "Z")]
}

/// Eine Sparplan-Ausführung ist kein Einstieg (wie bei den Handelsregeln): Sie eröffnet Z am 30.09. um 07:30, der
/// erste eigene Kauf des Tages ist Y um 09:00. Der Plan von 08:45 stand vor dem ersten Einstieg: 1 Tag mit Plan,
/// 2 Trades, 15. Vorher galt die Ausführung von 07:30 als erster Trade, und der Tag stand unter „ohne Plan“.
@Test func r7H2SparplanAusfuehrungIstNichtDerErsteEinstieg() throws {
    let trades = Positionsbildung.bilde(buchungenSparplanZ() + buchungenY()).trades
    let z = try #require(trades.first(where: { $0.id == "TEST-Z" }))
    let automatisch: [Bool] = z.kaufzeiten.map { $0.automatisch }
    #expect(automatisch == [true])
    let erster: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: utc).erster
    #expect(erster == [tag30: zeit("2026-09-30T09:00:00")])
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 1)
    #expect(w.tradesMitPlan == 2)
    #expect(w.nettoMitPlan == 15)
    #expect(w.tageOhnePlan == 0)
}

/// Kontrolle: Ein Tag nur mit der Sparplan-Ausführung behält sein Urteil. Ohne eigenen Kauf entscheidet weiter ihre
/// Uhrzeit: Plan von 08:45 nach 07:30 ist „ohne Plan“, Plan von 07:00 „mit Plan“.
@Test func r7H2TagNurMitSparplanKontrolle() throws {
    let trades = Positionsbildung.bilde(buchungenSparplanZ()).trades
    let spaet = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(spaet.tageOhnePlan == 1)
    #expect(spaet.nettoOhnePlan == 5)
    #expect(spaet.tageMitPlan == 0)
    let frueh = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T07:00:00"))
    #expect(frueh.tageMitPlan == 1)
    #expect(frueh.nettoMitPlan == 5)
    #expect(frueh.tageUnklar == 0)
}

// MARK: H11 Einstieg ohne Uhrzeit, Verkauf mit Uhrzeit vor dem Plan

/// X: Kauf nur mit Datum am 30.09., Verkauf desselben Stücks am 30.09. um 08:30. Plan um 08:45, Y ab 09:00. Der Kauf
/// von X lag spätestens um 08:30, also vor dem Plan: 0 Tage mit Plan, 1 Tag ohne, 1 Trade, +10.
/// Vorher: 1 Tag mit Plan, weil ein Einstieg ohne Uhrzeit übergangen wurde und Y um 09:00 als erster galt.
@Test func r7H11VerkaufVorDemPlanBelegtFruehenEinstieg() throws {
    let trades = Positionsbildung.bilde(buchungenXOhneUhrzeit() + buchungenY()).trades
    // Voraussetzung des Falls: Der Einstieg von X trägt nur ein Datum, sein Schluss eine Uhrzeit.
    let x = try #require(trades.first(where: { $0.id == "TEST-X" }))
    let ohneUhrzeit: Bool = x.einstiegOhneUhrzeit(im: Journaltag.gregorianisch(utc))
    #expect(ohneUhrzeit)
    let schlussOhne: Bool = x.schlussOhneUhrzeit
    #expect(!schlussOhne)
    let schluss: Date = x.closeTime
    #expect(schluss == zeit("2026-09-30T08:30:00"))
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 0, "mit Plan: \(w.tageMitPlan) Tage, \(w.tradesMitPlan) Trades")
    #expect(w.tageOhnePlan == 1, "ohne Plan: \(w.tageOhnePlan) Tage")
    #expect(w.tradesOhnePlan == 1)
    #expect(w.nettoOhnePlan == 10)
}

/// Kontrolle: Der Kauf von X trägt das Datum 29.09., verkauft wird am 30.09. um 08:30. Am 30.09. gab es von X
/// keinen Einstieg; der Verkauf vor dem Plan belegt nichts. Der Plan von 08:45 stand vor Y: 1 Tag mit Plan, +10.
@Test func r7H11KaufAmVortagKontrolle() throws {
    let buchungenX = buchungenXOhneUhrzeit(kauftag: "2026-09-29T00:00:00")
    let trades = Positionsbildung.bilde(buchungenX + buchungenY()).trades
    let schranken: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: utc).spaetestens
    #expect(schranken.isEmpty)
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 1)
    #expect(w.tradesMitPlan == 1)
    #expect(w.nettoMitPlan == 10)
    #expect(w.tageOhnePlan == 0)
}

/// Kontrolle: derselbe Tag wie im Befund, der Plan stand aber schon am Vorabend (29.09. 20:00). Er liegt vor jedem
/// Einstieg des 30.09., auch vor dem ohne Uhrzeit: 1 Tag mit Plan, +10.
@Test func r7H11PlanVomVorabendKontrolle() throws {
    let trades = Positionsbildung.bilde(buchungenXOhneUhrzeit() + buchungenY()).trades
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-29T20:00:00"))
    #expect(w.tageMitPlan == 1)
    #expect(w.tradesMitPlan == 1)
    #expect(w.nettoMitPlan == 10)
    #expect(w.tageOhnePlan == 0)
}

/// Ein Plan vor der Schranke sagt nichts: Mit dem Plan von 08:15 (vor dem Verkauf um 08:30) bleibt der Kauf ohne
/// Uhrzeit wie bisher außen vor, Y um 09:00 ist der erste Einstieg mit Uhrzeit: 1 Tag mit Plan, +10. Ein Plan genau
/// zur Zeit des Verkaufs liegt nicht nach der Schranke.
@Test func r7H11PlanVorDerSchrankeSagtNichtsKontrolle() throws {
    let trades = Positionsbildung.bilde(buchungenXOhneUhrzeit() + buchungenY()).trades
    let schranken: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: utc).spaetestens
    #expect(schranken == [tag30: zeit("2026-09-30T08:30:00")])
    let davor = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:15:00"))
    #expect(davor.tageMitPlan == 1)
    #expect(davor.nettoMitPlan == 10)
    #expect(davor.tageOhnePlan == 0)
    let genau = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:30:00"))
    #expect(genau.tageMitPlan == 1)
    #expect(genau.tageOhnePlan == 0)
}

/// Ein Tag nur mit dem Kauf ohne Uhrzeit und seinem Verkauf um 08:30. Plan von 08:45: sicher nach dem Kauf, „ohne
/// Plan“ (vorher „unklar“). Plan von 08:15: im Lauf des Tages vor der Schranke, weiter „unklar“. Plan vom Vorabend:
/// „mit Plan“. Ohne Plan: „ohne Plan“.
@Test func r7H11TagNurMitKaufOhneUhrzeit() {
    let trades = Positionsbildung.bilde(buchungenXOhneUhrzeit()).trades
    func zahlen(_ notizen: [Tagesnotiz]) -> [Int] {
        let w = Planwirkung(trades: trades, notizen: notizen, zeitzone: utc)
        return [w.tageMitPlan, w.tageOhnePlan, w.tageUnklar]
    }
    #expect(zahlen([plan("2026-09-30", um: "2026-09-30T08:45:00")]) == [0, 1, 0])
    #expect(zahlen([plan("2026-09-30", um: "2026-09-30T08:15:00")]) == [0, 0, 1])
    #expect(zahlen([plan("2026-09-30", um: "2026-09-29T20:00:00")]) == [1, 0, 0])
    #expect(zahlen([]) == [0, 1, 0])
}

/// Die Schranke gilt auch aus dem Umfeld: X schließt im September und steht in keiner Summe des Oktobers, sein
/// Verkauf um 08:30 begrenzt trotzdem den ersten Einstieg des 30.09. für Y.
@Test func r7H11SchrankeKommtAuchAusDemUmfeld() {
    let x = Positionsbildung.bilde(buchungenXOhneUhrzeit()).trades
    let y = Positionsbildung.bilde(buchungenY()).trades
    let notiz = plan("2026-09-30", um: "2026-09-30T08:45:00")
    let mit = Planwirkung(trades: y, notizen: [notiz], zeitzone: utc, umfeld: x)
    #expect(mit.tageOhnePlan == 1)
    #expect(mit.tradesOhnePlan == 1)
    #expect(mit.tageMitPlan == 0)
    let ohne = Planwirkung(trades: y, notizen: [notiz], zeitzone: utc)
    #expect(ohne.tageMitPlan == 1)
    #expect(ohne.tageOhnePlan == 0)
}

/// Kontrolle: Trägt auch der Verkauf nur ein Datum, gibt es keine Schranke; der Tag bleibt beim Einstieg von Y.
@Test func r7H11VerkaufNurMitDatumGibtKeineSchrankeKontrolle() throws {
    let buchungenX: [Ausfuehrung] = [
        buchung("KX1", "2026-09-30T00:00:00", .buy, 1, zu: 100, wert: "X", nurDatum: true),
        buchung("TEST-X", "2026-09-30T00:00:00", .sell, 1, zu: 105, wert: "X", nurDatum: true)]
    let trades = Positionsbildung.bilde(buchungenX + buchungenY()).trades
    let ids: [String] = trades.map { $0.id }.sorted()
    #expect(ids == ["TEST-X", "TEST-Y"])
    let schranken: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: utc).spaetestens
    #expect(schranken.isEmpty)
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 1)
    #expect(w.tageOhnePlan == 0)
}

/// Kontrolle: Eine Sparplan-Ausführung nur mit Datum ist kein Einstieg; ihr Verkauf um 08:30 ergibt keine Schranke.
@Test func r7H11SparplanKaufGibtKeineSchrankeKontrolle() throws {
    let trades = Positionsbildung.bilde(buchungenXOhneUhrzeit(sparplan: true) + buchungenY()).trades
    let schranken: [Journaltag: Date] = Planwirkung.Einstiege(trades, zeitzone: utc).spaetestens
    #expect(schranken.isEmpty)
    let w = try planwirkungImOktober(trades, plan("2026-09-30", um: "2026-09-30T08:45:00"))
    #expect(w.tageMitPlan == 1)
    #expect(w.tageOhnePlan == 0)
}

/// Kontrolle: Ein Stück, das nach dem Verkauf als Rest liegen bleibt, belegt nicht, dass es vor dem Verkauf gekauft
/// war. Kauf am 29.09. um 12:00 verkauft um 08:30; der Kauf nur mit Datum vom 30.09. steht im Rest: keine Schranke.
@Test func r7H11KaufImRestGibtKeineSchrankeKontrolle() {
    var x = Trade(id: "TEST-X", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-09-29T12:00:00"),
                  closeTime: zeit("2026-09-30T08:30:00"), openPrice: 100, closePrice: 105, profit: 5)
    x.lose = [Einstiegslos(zeit: zeit("2026-09-29T12:00:00"), menge: 1, preis: 100)]
    x.rest = [Einstiegslos(zeit: zeit("2026-09-30T00:00:00"), menge: Decimal(string: "0.001")!, preis: 100,
                           nurDatum: true)]
    let schranken: [Journaltag: Date] = Planwirkung.Einstiege([x], zeitzone: utc).spaetestens
    #expect(schranken.isEmpty)
}

/// Westlich von UTC: Der Kauf nur mit Datum vom 30.09. zählt am 30.09. des Nutzers. Ein Verkauf um 16:00 UTC (09:00
/// in UTC−7) liegt an diesem Tag und ist die Schranke; ein Verkauf um 05:00 UTC liegt dort am Vorabend und ist keine.
@Test func r7H11SchrankeImKalenderDesNutzers() {
    func schranken(verkauf: String) -> [Journaltag: Date] {
        let buchungen = [buchung("KX1", "2026-09-30T00:00:00", .buy, 1, zu: 100, wert: "X", nurDatum: true),
                         buchung("TEST-X", verkauf, .sell, 1, zu: 105, wert: "X")]
        return Planwirkung.Einstiege(Positionsbildung.bilde(buchungen).trades, zeitzone: phoenix).spaetestens
    }
    #expect(schranken(verkauf: "2026-09-30T16:00:00") == [tag30: zeit("2026-09-30T16:00:00")])
    #expect(schranken(verkauf: "2026-09-30T05:00:00").isEmpty)
}
