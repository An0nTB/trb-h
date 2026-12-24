import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E3 bis E7: Regelprüfung am Einstieg.
/// Jeder Test spielt das Gegenbeispiel des Berichts nach und erwartet den Wert nach den Vorgaben. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X",
                  waehrung: String = "EUR", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/\(waehrung)", name: name,
                seite: .buy, menge: menge, preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: waehrung)
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X",
                     waehrung: String = "EUR", nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/\(waehrung)", name: name,
                seite: .sell, menge: menge, preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: waehrung)
}

private func offene(_ bildung: Positionsbildung.Ergebnis, geplant: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in geplant })
}

// MARK: E3 Verluste in Folge: ein Teil mit Kurs, ein Teil ohne

/// EUR-Konto. 2 ETH/USD zu 2.000 USD gekauft am 01.04.2026 um 09:00. Der erste Verkauf am 01.04. um 10:00, der
/// zweite am 08.04. um 10:00; um 11:00 ein Kauf BTC/EUR, der offen bleibt. Ein Kurs (1,25 USD je EUR) liegt nur an
/// `kurstag` vor: Der Verkauf am anderen Tag bleibt ohne Kurs (sieben Tage Abstand, erlaubt sind vier zurück).
private func ethMitKursluecke(erster: Decimal, zweiter: Decimal,
                              kurstag: String) throws -> (angleich: Waehrungsangleich, offene: [OffenerTrade]) {
    let bildung = Positionsbildung.bilde([
        kauf("K1", "2026-04-01T09:00:00Z", menge: 2, preis: 2000, name: "ETH", waehrung: "USD"),
        verkauf("S1", "2026-04-01T10:00:00Z", menge: 1, preis: erster, name: "ETH", waehrung: "USD"),
        verkauf("S2", "2026-04-08T10:00:00Z", menge: 1, preis: zweiter, name: "ETH", waehrung: "USD"),
        kauf("KB", "2026-04-08T11:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC")])
    let kurse = Referenzkurse(kurse: [try #require(Journaltag(kurstag)): ["USD": zahl("1.25")]])
    return (Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: kurse), offene(bildung))
}

private func stoppNachEinemVerlust(_ fall: (angleich: Waehrungsangleich, offene: [OffenerTrade])) -> Set<String> {
    kurz(Regelpruefung.pruefe(fall.angleich, regeln: Handelsregeln(stoppNachVerlusten: 1), zeitzone: utc,
                              offene: fall.offene, jetzt: zeit("2026-04-09T00:00:00Z")))
}

private func verlusteInFolgeAmAchten(_ fall: (angleich: Waehrungsangleich, offene: [OffenerTrade])) -> Int? {
    Regelpruefung.tagesstaende(fall.angleich, regeln: Handelsregeln(stoppNachVerlusten: 1), zeitzone: utc,
                               offene: fall.offene, jetzt: zeit("2026-04-09T00:00:00Z"))
        .first { $0.tag == zeit("2026-04-08T00:00:00Z") }?.verlusteInFolge
}

/// +100 USD mit Kurs (+80 EUR) und −90 USD ohne Kurs sind +10 USD: kein Verlust, kein Stopp vor dem Kauf um 11:00.
/// Vorher addierte die Zählung 80 − 90 = −10 und meldete den Stopp am BTC-Kauf.
@Test func r4E3VerlusteInFolgeMischenKeineWaehrungen() throws {
    let fall = try ethMitKursluecke(erster: 2100, zweiter: 1910, kurstag: "2026-04-01")
    #expect(fall.angleich.ohneKurs.map(\.id) == ["S2"])
    #expect(stoppNachEinemVerlust(fall) == [])
    #expect(verlusteInFolgeAmAchten(fall) == 0)
}

/// Dieselbe Lücke anders herum: Der erste Verkauf (−90 USD) bleibt ohne Kurs, der zweite (+100 USD) hat einen.
/// Vorher: −90 + 80 = −10, ein Verlust.
@Test func r4E3ErsterTeilOhneKursZaehltAuchInKurswaehrung() throws {
    let fall = try ethMitKursluecke(erster: 1910, zweiter: 2100, kurstag: "2026-04-08")
    #expect(fall.angleich.ohneKurs.map(\.id) == ["S1"])
    #expect(stoppNachEinemVerlust(fall) == [])
    #expect(verlusteInFolgeAmAchten(fall) == 0)
}

/// Kontrolle: +100 USD und −190 USD sind −90 USD. Der Verlust bleibt ein Verlust, der Kauf um 11:00 verstößt.
@Test func r4E3VerlustInKurswaehrungBleibtEinVerlust() throws {
    let fall = try ethMitKursluecke(erster: 2100, zweiter: 1810, kurstag: "2026-04-01")
    #expect(stoppNachEinemVerlust(fall) == ["KB stoppNachVerlusten"])
    #expect(verlusteInFolgeAmAchten(fall) == 1)
}

/// Der Angleich merkt sich an einem umgerechneten Trade Kurswährung und Ergebnis davor. Ein zweiter Angleich (in
/// die Anzeigewährung) lässt beide stehen; Trades in Kontowährung und Trades ohne Kurs tragen sie nicht.
@Test func r4E3AngleichBehaeltKurswaehrungUndErgebnis() throws {
    let fall = try ethMitKursluecke(erster: 2100, zweiter: 1910, kurstag: "2026-04-01")
    let s1 = try #require(fall.angleich.trades.first { $0.id == "S1" })
    #expect(s1.waehrung == nil)
    #expect(s1.netProfit == 80)
    #expect(s1.kurswaehrung == "USD")
    #expect(s1.nettoVorAngleich == 100)
    #expect(fall.angleich.ohneKurs.allSatisfy { $0.kurswaehrung == nil && $0.nettoVorAngleich == nil })

    var inEuro = s1
    inEuro.waehrung = "EUR"
    let kurse = Referenzkurse(kurse: [try #require(Journaltag("2026-04-01")): ["CHF": zahl("0.5")]])
    let zweiter = try #require(Waehrungsangleich([inEuro], kontowaehrung: "CHF", kurse: kurse).trades.first)
    #expect(zweiter.netProfit == 40)
    #expect(zweiter.kurswaehrung == "USD")
    #expect(zweiter.nettoVorAngleich == 100)
}

/// Fehlt einem Teil das Ergebnis vor dem Angleich, ist die gemeinsame Währung nicht herzustellen: Die Position
/// zählt mit 0, ein Verlust ist nicht belegt. Positionen ohne solche Mischung zählen wie bisher.
@Test func r4E3OhneGemeinsameWaehrungIstKeinVerlustBelegt() throws {
    let fall = try ethMitKursluecke(erster: 2100, zweiter: 1810, kurstag: "2026-04-01")
    var s1 = try #require(fall.angleich.trades.first { $0.id == "S1" })
    let s2 = try #require(fall.angleich.ohneKurs.first)
    s1.nettoVorAngleich = nil
    let ohne = Regelpruefung.folgeergebnis([s1, s2], ohneBetrag: ["S2"])
    #expect(ohne(s1) == 0)
    #expect(ohne(s2) == 0)
    #expect(Regelpruefung.verlusteInFolge([s1, s2], ergebnis: ohne) == 0)
    // Nur Teile ohne Kurs: eine Währung, die Summe gilt.
    let nurOhneKurs = Regelpruefung.folgeergebnis([s2], ohneBetrag: ["S2"])
    #expect(nurOhneKurs(s2) == -190)
}

/// Zwei Teilschließungen eines Tickets (gleiche Position): die erste umgerechnet aus `kurswaehrung`, die zweite
/// ohne Kurs in `waehrung`.
private func zweiTeile(kurswaehrung: String, waehrung: String, zweiter: Decimal) -> [Trade] {
    var a = Trade(id: "TEIL-A", symbol: "ETH", side: .buy, lots: 1, openTime: zeit("2026-04-01T09:00:00Z"),
                  closeTime: zeit("2026-04-01T10:00:00Z"), openPrice: 2000, closePrice: 2100, profit: 80)
    a.kurswaehrung = kurswaehrung
    a.nettoVorAngleich = 100
    let b = Trade(id: "TEIL-B", symbol: "ETH", side: .buy, lots: 1, openTime: zeit("2026-04-01T09:00:00Z"),
                  closeTime: zeit("2026-04-08T10:00:00Z"), openPrice: 2000, closePrice: 2000 + zweiter,
                  profit: zweiter, waehrung: waehrung)
    return [a, b]
}

/// USDT zählt wie USD (`Referenzkurse.gleichgesetzt`): +100 USD und −90 USDT sind eine Währung und kein Verlust,
/// +100 USD und −190 USDT ein Verlust. Franken neben Dollar sind keine gemeinsame Währung: Die Position zählt 0.
@Test func r4E3GleichgesetzteWaehrungenZaehlenZusammen() {
    let gewinn = zweiTeile(kurswaehrung: "USD", waehrung: "USDT", zweiter: -90)
    let ergebnis = Regelpruefung.folgeergebnis(gewinn, ohneBetrag: ["TEIL-B"])
    #expect(gewinn.map(ergebnis) == [100, -90])
    #expect(Regelpruefung.verlusteInFolge(gewinn, ergebnis: ergebnis) == 0)

    let verlust = zweiTeile(kurswaehrung: "USD", waehrung: "USDT", zweiter: -190)
    #expect(Regelpruefung.verlusteInFolge(
        verlust, ergebnis: Regelpruefung.folgeergebnis(verlust, ohneBetrag: ["TEIL-B"])) == 1)

    let fremd = zweiTeile(kurswaehrung: "USD", waehrung: "CHF", zweiter: -190)
    #expect(fremd.map(Regelpruefung.folgeergebnis(fremd, ohneBetrag: ["TEIL-B"])) == [0, 0])
}

// MARK: E4 Datum und Uhrzeit zur selben Zeit

/// Nutzer in UTC−4, Plan 100, höchstens 70 offenes Risiko. K1 nur mit Datum (zählt ab 04:00Z, dem Tagesbeginn des
/// Nutzers) und K2 um 04:00Z mit Uhrzeit. Das Datum steht zuerst: bei K1 ist ein Stück von zwei gekauft (50), bei
/// K2 beide (100). Nur K2 reißt die Grenze, den Verstoß trägt nur der Verkauf seiner Stücke.
/// Vorher galten beide Käufe als ein Einstieg mit 100, und beide Verkäufe trugen den Verstoß.
@Test func r4E4DatumUndUhrzeitZurSelbenZeitSindZweiEinstiegeBeimRisiko() {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T00:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                          kauf("K2", "2026-10-15T04:00:00Z", menge: 1, preis: 100),
                                          verkauf("S1", "2026-10-15T15:00:00Z", menge: 1, preis: 100),
                                          verkauf("S2", "2026-10-15T16:00:00Z", menge: 1, preis: 100)])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 70), zeitzone: zone))
        == ["S2 offenesRisiko"])
    // Mit Grenze 40 reißt schon der Kauf nur mit Datum (50): Dann tragen beide Verkäufe je ihren Verstoß.
    #expect(kurz(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 40), zeitzone: zone))
        == ["S1 offenesRisiko", "S2 offenesRisiko"])
}

/// Zwei Werte, höchstens eine offene Position, Nutzer in UTC−4. Der Kauf nur mit Datum steht vor dem Kauf mit
/// Uhrzeit zur selben Zeit: Der zweite Einstieg ist der mit Uhrzeit, gleich wie die Kennungen sortieren.
/// Vorher entschied bei gleicher Zeit die Kennung, hier „K1“ vor „K2“, und der Kauf nur mit Datum verstieß.
@Test func r4E4DatumStehtAuchZwischenZweiPositionenZuerst() {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T04:00:00Z", menge: 1, preis: 100, name: "A"),
                                          kauf("K2", "2026-10-15T00:00:00Z", menge: 1, preis: 100, name: "B",
                                               nurDatum: true)])
    let verstoesse = Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: zone,
                                          offene: offene(bildung), jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(verstoesse) == ["K1 offenePositionen"])
}

// MARK: E5 Runden erst an der Summe

/// Vier Werte, Plan 100 je Position. A, B und C: je sechs Stück gekauft und fünf verkauft, ein Stück bleibt offen
/// (100/6). Um 12:00 kommt D mit 100 dazu: 100 + 3 × 100/6 = 150.
private func dreiResteUndD() -> (trades: [Trade], offene: [OffenerTrade]) {
    var ausfuehrungen: [Ausfuehrung] = []
    for (n, name) in ["A", "B", "C"].enumerated() {
        let stunde = String(format: "%02d", 9 + n)
        ausfuehrungen.append(kauf("K\(name)", "2026-10-15T\(stunde):00:00Z", menge: 6, preis: 100, name: name))
        ausfuehrungen.append(verkauf("S\(name)", "2026-10-15T\(stunde):30:00Z", menge: 5, preis: 100, name: name))
    }
    ausfuehrungen.append(kauf("KD", "2026-10-15T12:00:00Z", menge: 1, preis: 100, name: "D"))
    ausfuehrungen.append(verkauf("SD", "2026-10-15T13:00:00Z", menge: 1, preis: 100, name: "D"))
    let bildung = Positionsbildung.bilde(ausfuehrungen)
    return (bildung.trades.map { $0.mitGeplantemRisiko(100) }, offene(bildung, geplant: 100))
}

/// Genau an der Grenze 150 ist kein Verstoß. Vorher rundete jede Position für sich auf 16,66666667, die Summe
/// war 150,00000001 und D verstieß.
@Test func r4E5RisikoGenauAnDerGrenzeIstKeinVerstoss() {
    let fall = dreiResteUndD()
    let jetzt = zeit("2026-10-16T00:00:00Z")
    #expect(kurz(Regelpruefung.pruefe(fall.trades, regeln: Handelsregeln(maxOffenesRisiko: 150), zeitzone: utc,
                                      offene: fall.offene, jetzt: jetzt)) == [])
    // Kontrolle: Einen Cent darunter reißt D die Grenze.
    #expect(kurz(Regelpruefung.pruefe(fall.trades, regeln: Handelsregeln(maxOffenesRisiko: zahl("149.99")),
                                      zeitzone: utc, offene: fall.offene, jetzt: jetzt)) == ["SD offenesRisiko"])
}

/// Die Zahl der Ampel um 12:30 ist dieselbe Summe: 150, nicht 150,00000001.
@Test func r4E5OffenesRisikoDerAmpelIstDieSummeDerPruefung() {
    let fall = dreiResteUndD()
    #expect(Regelpruefung.offenesRisiko(fall.trades, offene: fall.offene, zeitzone: utc,
                                        jetzt: zeit("2026-10-15T12:30:00Z")) == 150)
    // Nach dem Verkauf von D bleiben die drei Reste: 3 × 100/6 = 50.
    #expect(Regelpruefung.offenesRisiko(fall.trades, offene: fall.offene, zeitzone: utc,
                                        jetzt: zeit("2026-10-15T14:00:00Z")) == 50)
}

// MARK: E6 Offenes Ticket mit Stop am Einstand

/// Offenes Kaufticket: 1 Lot zu 100, Kurs 110 und +10 Ergebnis, also 1 je Kurspunkt.
private func offenesTicket(stop: Decimal?, plan: Decimal?) -> [OffenerTrade] {
    let ticket = OpenPosition(ticket: "T1", rohzeile: [], side: .buy, lots: 1, symbol: "X",
                              openTime: zeit("2026-10-15T09:00:00Z"), openPrice: 100, stopLoss: stop,
                              currentPrice: 110, commission: 0, swap: 0, profit: 10)
    return OffenerTrade.sammle(auszug: [ticket], kaeufe: [], hand: [], geschlossen: [], geplant: { _ in plan })
}

/// Stop auf den Einstand nachgezogen, Plan 100, höchstens 70 offenes Risiko. Der Stop von heute sagt nichts über
/// das Risiko beim Einstieg: Es gilt der Plan, der Einstieg verstößt. Vorher zählte das offene Ticket mit 0.
@Test func r4E6StopAmEinstandFaelltBeimEinstiegAufDenPlanZurueck() {
    let offen = offenesTicket(stop: 100, plan: 100)
    let jetzt = zeit("2026-10-15T12:00:00Z")
    #expect(kurz(Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenesRisiko: 70), zeitzone: utc, offene: offen,
                                      jetzt: jetzt)) == ["T1 offenesRisiko"])
    // Die Zahl der Ampel ist dieselbe: der Plan.
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: jetzt) == 100)
    // Auch ein Stop im Gewinn (105) ist kein Risiko aus dem Stop.
    #expect(Regelpruefung.offenesRisiko([], offene: offenesTicket(stop: 105, plan: 100), zeitzone: utc, jetzt: jetzt) == 100)
}

/// Kontrolle: Dasselbe Ticket geschlossen trug schon vorher den Plan. Das Urteil hängt nicht mehr am Schließen.
@Test func r4E6GeschlossenesTicketMitStopAmEinstandNimmtDenPlan() {
    let trade = Trade(id: "T1", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00Z"),
                      closeTime: zeit("2026-10-15T13:00:00Z"), openPrice: 100, closePrice: 110, stopLoss: 100,
                      profit: 10).mitGeplantemRisiko(100)
    #expect(kurz(Regelpruefung.pruefe([trade], regeln: Handelsregeln(maxOffenesRisiko: 70), zeitzone: utc))
        == ["T1 offenesRisiko"])
}

/// Kontrollen: Ein Stop unter dem Einstand (95) bleibt das Risiko (5) und geht dem Plan vor. Ohne Plan trägt das
/// Ticket mit Stop am Einstand 0 und steht nicht unter „ohne Stop und Risiko“: Einen Stop hat es.
@Test func r4E6EchtesStopRisikoGehtVorUndOhnePlanBleibtEsBeiNull() {
    let jetzt = zeit("2026-10-15T12:00:00Z")
    #expect(Regelpruefung.offenesRisiko([], offene: offenesTicket(stop: 95, plan: 100), zeitzone: utc, jetzt: jetzt) == 5)
    let ohnePlan = offenesTicket(stop: 100, plan: nil)
    #expect(Regelpruefung.offenesRisiko([], offene: ohnePlan, zeitzone: utc, jetzt: jetzt) == 0)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: ohnePlan, zeitzone: utc, jetzt: jetzt) == 0)
    // Ganz ohne Stop und ohne Plan fehlt der Betrag, und das wird gezählt.
    #expect(Regelpruefung.offeneOhneRisiko([], offene: offenesTicket(stop: nil, plan: nil), zeitzone: utc, jetzt: jetzt) == 1)
}

// MARK: E7 Position mit Lücke zwischen ihren Teilen

/// Höchstens eine offene Position. A am 14.10. gekauft, am 15.10. nur mit Datum verkauft; am 15.10. um 10:00 B,
/// um 11:00 wieder A, beide bleiben offen. Für B gilt das erste Stück A seit 00:00 als verkauft, das zweite kommt
/// erst um 11:00: Um 10:00 ist nur B offen. Um 11:00 steht der Kauf in A neben B: der eine Verstoß.
/// Vorher galt A wegen des offenen zweiten Stücks schon um 10:00 als offen, und auch B verstieß.
@Test func r4E7VerkaufterTeilNurMitDatumHaeltDiePositionFuerAndereNichtOffen() {
    let bildung = Positionsbildung.bilde([kauf("KA1", "2026-10-14T09:00:00Z", menge: 1, preis: 100, name: "A"),
                                          verkauf("SA", "2026-10-15T00:00:00Z", menge: 1, preis: 100, name: "A",
                                                  nurDatum: true),
                                          kauf("KB", "2026-10-15T10:00:00Z", menge: 1, preis: 100, name: "B"),
                                          kauf("KA2", "2026-10-15T11:00:00Z", menge: 1, preis: 100, name: "A")])
    #expect(bildung.trades.map(\.id) == ["SA"])
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                          offene: offene(bildung), jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(verstoesse) == ["KA2 offenePositionen"])
}

/// Kontrolle: Ist das erste Stück A um 10:00 noch nicht verkauft (Verkauf um 10:30 mit Uhrzeit), steht B neben A
/// und verstößt; der neue Kauf in A um 11:00 steht neben B und verstößt auch.
@Test func r4E7OffenerTeilZaehltWeiterFuerAndere() {
    let bildung = Positionsbildung.bilde([kauf("KA1", "2026-10-14T09:00:00Z", menge: 1, preis: 100, name: "A"),
                                          kauf("KB", "2026-10-15T10:00:00Z", menge: 1, preis: 100, name: "B"),
                                          verkauf("SA", "2026-10-15T10:30:00Z", menge: 1, preis: 100, name: "A"),
                                          kauf("KA2", "2026-10-15T11:00:00Z", menge: 1, preis: 100, name: "A")])
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                          offene: offene(bildung), jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(verstoesse) == ["KB offenePositionen", "KA2 offenePositionen"])
}

/// Das offene Risiko sieht dieselbe Lücke: Um 10:00 trägt A nichts, um 11:00 den Plan des neuen Stücks.
@Test func r4E7RisikoUndZahlSehenDieselbeLuecke() {
    let bildung = Positionsbildung.bilde([kauf("KA1", "2026-10-14T09:00:00Z", menge: 1, preis: 100, name: "A"),
                                          verkauf("SA", "2026-10-15T00:00:00Z", menge: 1, preis: 100, name: "A",
                                                  nurDatum: true),
                                          kauf("KB", "2026-10-15T10:00:00Z", menge: 1, preis: 100, name: "B"),
                                          kauf("KA2", "2026-10-15T11:00:00Z", menge: 1, preis: 100, name: "A")])
    let trades = bildung.trades.map { $0.mitGeplantemRisiko(100) }
    let offen = offene(bildung, geplant: 100)
    // Grenze 150: Um 10:00 steht B allein (100), um 11:00 kommt A dazu (200).
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 150), zeitzone: utc,
                                          offene: offen, jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(verstoesse) == ["KA2 offenesRisiko"])
}
