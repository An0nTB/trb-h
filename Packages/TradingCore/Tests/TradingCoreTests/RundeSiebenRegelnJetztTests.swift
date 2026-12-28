import Foundation
import Testing
@testable import TradingCore

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (Stand 9ca0096), Befunde H6 bis H9: Die Regelprüfung zählt einen Kauf oder
/// Schluss erst, wenn seine Zeit da ist, auch am Verlust, an der Haltedauer, am Monatsverlust und an den offenen
/// Positionen. Jeder Test `r7H<Nr>…` erwartet das Soll und war am Stand 9ca0096 rot; Kontrollen (Name endet auf
/// „Kontrolle“) prüfen den Fall daneben, der schon stimmte. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private let tag = zeit("2026-10-15T00:00:00")
private let mittag = zeit("2026-10-15T12:00:00")
private let nachmittag = zeit("2026-10-15T15:00:00")
/// 15.10. 18:00 in Phoenix; in UTC läuft schon der 16.10.
private let abendInPhoenix = zeit("2026-10-16T01:00:00")
/// 15.10. 22:30 in Phoenix: nach dem Kauf und nach dem Schluss von 22:00 (05:00 UTC).
private let spaetInPhoenix = zeit("2026-10-16T05:30:00")

/// Arten der Verstöße, die die Prüfung zum Zeitpunkt `jetzt` am Trade oder offenen Eintrag `id` meldet.
private func verstossarten(_ trades: [Trade], offene: [OffenerTrade] = [], regeln: Handelsregeln,
                           zone: TimeZone = utc, jetzt: Date, setups: [String: String] = [:],
                           playbook: [Setup] = [], an id: String) -> Set<Regelverstoss.Art> {
    let alle = Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: zone, setups: setups, playbook: playbook,
                                    offene: offene, jetzt: jetzt)
    return Set(alle.filter { $0.trade == id }.map(\.art))
}

/// Stand der Lampen „offene Positionen“ und „offenes Risiko“ zum Zeitpunkt `jetzt`.
private struct Ampelstand {
    /// Zahl der Lampe „offene Positionen“.
    var anzahl: Int
    /// Summe der Lampe „offenes Risiko“.
    var risiko: Decimal
    /// Verstöße, die beide Lampen rot färben: die der Prüfung an einem jetzt offenen Eintrag.
    var arten: Set<Regelverstoss.Art>
    /// Alle Arten, die die Prüfung zu diesem Zeitpunkt überhaupt meldet (Liste des Tages).
    var alleArten: Set<Regelverstoss.Art>
}

/// Bildet den Stand mit denselben Aufrufen des Kerns wie die App (`AppModell.ampelbezug`,
/// `AppModell.offeneVerstoesse`) und die Erweiterung (`offenZumStand`, `offeneVerstoesse`): Anzahl und Kennungen aus
/// `offenJetzt`, die Risikosumme aus `offenesRisiko`, beide aus Trades und offenen Einträgen.
private func ampelstand(_ trades: [Trade], offene: [OffenerTrade], regeln: Handelsregeln, zone: TimeZone,
                        jetzt: Date) -> Ampelstand {
    let jetztOffen = Regelpruefung.offenJetzt(trades, offene: offene, zeitzone: zone, jetzt: jetzt)
    let ids = jetztOffen.kennungen
    let lampenarten: Set<Regelverstoss.Art> = [.offenePositionen, .offenesRisiko, .haltedauer]
    let alle = Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: zone, offene: offene, jetzt: jetzt)
    let anOffenen = alle.filter { ids.contains($0.trade) && lampenarten.contains($0.art) }
    let risiko = Regelpruefung.offenesRisiko(trades, offene: offene, zeitzone: zone, jetzt: jetzt)
    return Ampelstand(anzahl: jetztOffen.positionen, risiko: risiko,
                      arten: Set(anOffenen.map(\.art)), alleArten: Set(alle.map(\.art)))
}

/// Höchstens eine offene Position und höchstens 70 offenes Risiko (H6 und H8).
private let grenzenOffen = Handelsregeln(maxOffenePositionen: 1, maxOffenesRisiko: 70)

// MARK: H6 Anzahl, Risiko und Verstöße zum selben Zeitpunkt

private func buchung(_ id: String, _ iso: String, _ seite: Side, wert: String, zu preis: Decimal) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "DE000TEST0" + wert, name: "Testwert " + wert, seite: seite,
                menge: 1, preis: preis, betrag: seite == .buy ? -preis : preis, waehrung: "EUR")
}

/// A um 08:00 gekauft und offen, B um 09:00 gekauft; mit `mitVerkauf` ist B um 14:30 zu 80 verkauft. Geplantes
/// Risiko 40 je Position (Standard des Kontos). Trades und offene Einträge entstehen wie in der App: aus der
/// Positionsbildung über alle importierten Buchungen und `OffenerTrade.sammle` (AppModell.swift:975–981).
private func h6Daten(mitVerkauf: Bool) -> (trades: [Trade], offene: [OffenerTrade]) {
    var buchungen = [buchung("TEST-R7-A-KAUF", "2026-10-15T08:00:00", .buy, wert: "A", zu: 100),
                     buchung("TEST-R7-B-KAUF", "2026-10-15T09:00:00", .buy, wert: "B", zu: 100)]
    if mitVerkauf {
        buchungen.append(buchung("TEST-R7-B-VERKAUF", "2026-10-15T14:30:00", .sell, wert: "B", zu: 80))
    }
    let bildung = Positionsbildung.bilde(buchungen)
    let plan: Decimal = 40
    let trades: [Trade] = bildung.trades.map { $0.mitGeplantemRisiko(plan) }
    let offene: [OffenerTrade] = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [],
                                                    geschlossen: Set(trades.map(\.id)), geplant: { _ in plan })
    return (trades, offene)
}

/// Um 12:00 ist B noch nicht verkauft: zwei Positionen offen, Risiko 40 + 40 = 80, und der Einstieg B hat beide
/// Grenzen gerissen. Soll nach V11: Anzahl, Risikosumme und Verstöße gelten für denselben Zeitpunkt, also 2, 80 und
/// beide Verstöße. Vorher: Die Liste der offenen Einträge kennt B nicht mehr (schon verkauft importiert), die
/// Risikosumme rechnet B noch mit: „1 offen“ und kein Verstoß neben 80.
@Test func r7H6AnzahlRisikoUndVerstoesseZumSelbenZeitpunkt() {
    let daten = h6Daten(mitVerkauf: true)
    let stand = ampelstand(daten.trades, offene: daten.offene, regeln: grenzenOffen, zone: utc, jetzt: mittag)
    #expect(stand.alleArten == [.offenePositionen, .offenesRisiko])
    #expect(stand.risiko == 80)
    #expect(stand.anzahl == 2, "Lampe zählt \(stand.anzahl) offene Position(en) neben Risiko \(stand.risiko)")
    #expect(stand.arten == [.offenePositionen, .offenesRisiko], "Lampen sehen nur \(stand.arten)")
}

/// Kontrolle: Um 15:00 ist B verkauft: eine Position, Risiko 40, keine Lampe rot. Und ohne den Verkauf von B stehen
/// um 12:00 zwei Positionen, 80 und beide Verstöße an B da.
@Test func r7H6NachDemVerkaufUndOhneVerkaufKontrolle() {
    let daten = h6Daten(mitVerkauf: true)
    let danach = ampelstand(daten.trades, offene: daten.offene, regeln: grenzenOffen, zone: utc, jetzt: nachmittag)
    #expect(danach.anzahl == 1)
    #expect(danach.risiko == 40)
    #expect(danach.arten.isEmpty)
    let offen = h6Daten(mitVerkauf: false)
    let ohne = ampelstand(offen.trades, offene: offen.offene, regeln: grenzenOffen, zone: utc, jetzt: mittag)
    #expect(ohne.anzahl == 2)
    #expect(ohne.risiko == 80)
    #expect(ohne.arten == [.offenePositionen, .offenesRisiko])
}

/// Kontrolle: Der Kern kann es mit Trades und offenen Einträgen zusammen. Die Positionen, aus denen er die
/// Risikosumme bildet, sind um 12:00 zwei, und B steht darin unter der Kennung, die auch den Verstoß trägt.
@Test func r7H6KernZaehltMitTradesBeidePositionenKontrolle() {
    let daten = h6Daten(mitVerkauf: true)
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = utc
    let positionen = Regelpruefung.regelpositionen(daten.trades, offene: daten.offene, ohneBetrag: [],
                                                   kalender: kalender)
    let stelle = Regelpruefung.stelleJetzt(mittag, kalender: kalender)
    let offenJetzt = positionen.filter { $0.offen(bei: stelle) }
    let kennungen = Set(offenJetzt.flatMap { $0.teile.map(\.id) })
    #expect(offenJetzt.count == 2)
    #expect(kennungen == ["TEST-R7-A-KAUF", "TEST-R7-B-VERKAUF"])
}

// MARK: H7 Künftiger Verlust und künftige Haltedauer

/// Um 09:00 zu 100 gekauft, um 14:30 zu 80 verkauft: 20 Verlust, kein Stop. Grenze „Risiko je Trade“ 10.
private let verlusttrade = Trade(id: "V", symbol: "TESTV", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                                 closeTime: zeit("2026-10-15T14:30:00"), openPrice: 100, closePrice: 80, profit: -20)
private let risikogrenze = Handelsregeln(maxRisikoJeTrade: 10)

/// Um 12:00 ist der Einstieg da, der Verkauf noch nicht: realisiert 0, kein Risiko aus einem Stop, kein Verstoß.
/// Vorher: Die Prüfung misst den Verlust des künftigen Verkaufs schon am Einstieg und meldet „Risiko je Trade“;
/// die Lampe liest denselben Verlust.
@Test func r7H7KuenftigerVerlustIstNochKeinVerstoss() {
    let trades = [verlusttrade]
    let staende = Regelpruefung.tagesstaende(trades, regeln: risikogrenze, zeitzone: utc, jetzt: mittag)
    let netto = staende.first?.netto
    #expect(netto == 0)
    let umZwoelf = verstossarten(trades, regeln: risikogrenze, jetzt: mittag, an: "V")
    #expect(umZwoelf.isEmpty, "um 12:00 gemeldet: \(umZwoelf)")
    let gemessen = Regelpruefung.jeTradeGeprueft(trades, am: tag, zeitzone: utc, jetzt: mittag)
    let mass = Regelpruefung.Risikomass(gemessen, zeitzone: utc, jetzt: mittag)
    #expect(mass.verlust == nil, "Lampe läse schon den Verlust \(mass.verlust ?? 0)")
}

/// Kontrolle: Um 15:00 ist der Verlust realisiert und der Verstoß richtig. Und ein Risiko aus dem Stop über der
/// Grenze (Stop 85, 15 je Stück) ist schon am Einstieg ein Verstoß, auch wenn der Verkauf erst um 14:30 kommt.
@Test func r7H7VerlustNachDemSchlussUndStopRisikoKontrolle() {
    let trades = [verlusttrade]
    #expect(verstossarten(trades, regeln: risikogrenze, jetzt: nachmittag, an: "V") == [.risikoJeTrade])
    let gemessen = Regelpruefung.jeTradeGeprueft(trades, am: tag, zeitzone: utc, jetzt: nachmittag)
    let mass = Regelpruefung.Risikomass(gemessen, zeitzone: utc, jetzt: nachmittag)
    #expect(mass.verlust == 20)
    var mitStop = Trade(id: "S", symbol: "TESTS", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                        closeTime: zeit("2026-10-15T14:30:00"), openPrice: 100, closePrice: 110, stopLoss: 85,
                        profit: 10)
    mitStop.wertJePunkt = 1
    #expect(verstossarten([mitStop], regeln: risikogrenze, jetzt: mittag, an: "S") == [.risikoJeTrade])
}

private let tageskarte = [Setup(name: "Day", haltedauer: .gleicherTag)]

/// Karte „Day“ mit „gleicher Tag“. Am 15.10. um 09:00 gekauft, der Verkauf steht am 16.10. um 14:30. Am 15.10. um
/// 12:00 ist die Position 0 Kalendertage alt: kein Verstoß. Vorher: Die Prüfung vergleicht Kauftag und künftigen
/// Schlusstag und meldet die Haltedauer schon am Einstiegstag.
@Test func r7H7HaltedauerErstNachDemTageswechsel() {
    let trade = Trade(id: "D", symbol: "TESTD", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                      closeTime: zeit("2026-10-16T14:30:00"), openPrice: 100, closePrice: 110, profit: 10)
    let amEinstiegstag = verstossarten([trade], regeln: Handelsregeln(), jetzt: mittag, setups: ["D": "Day"],
                                       playbook: tageskarte, an: "D")
    #expect(amEinstiegstag.isEmpty, "am Einstiegstag gemeldet: \(amEinstiegstag)")
}

/// Kontrolle: Am 16.10. um 08:00 ist dieselbe Position über Nacht gehalten, der Verstoß stimmt, auch vor dem
/// Verkauf. Ein Trade, der am selben Tag um 14:30 schließt, bleibt um 12:00 ohne Verstoß.
@Test func r7H7HaltedauerKontrolle() {
    let ueberNacht = Trade(id: "D", symbol: "TESTD", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                           closeTime: zeit("2026-10-16T14:30:00"), openPrice: 100, closePrice: 110, profit: 10)
    let amFolgetag = verstossarten([ueberNacht], regeln: Handelsregeln(), jetzt: zeit("2026-10-16T08:00:00"),
                                   setups: ["D": "Day"], playbook: tageskarte, an: "D")
    #expect(amFolgetag == [.haltedauer])
    let selberTag = Trade(id: "E", symbol: "TESTE", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                          closeTime: zeit("2026-10-15T14:30:00"), openPrice: 100, closePrice: 110, profit: 10)
    let umZwoelf = verstossarten([selberTag], regeln: Handelsregeln(), jetzt: mittag, setups: ["E": "Day"],
                                 playbook: tageskarte, an: "E")
    #expect(umZwoelf.isEmpty)
}

// MARK: H8 Künftiger Kauf mit Uhrzeit vor einer Buchung nur mit Datum

/// X nur mit Datum 16.10. (00:00 UTC), B mit Uhrzeit am 16.10. um 05:00 UTC (in Phoenix 15.10. 22:00). Beide offen,
/// geplantes Risiko je 40.
private let h8Offene = [
    OffenerTrade(id: "X", openTime: zeit("2026-10-16T00:00:00"), nurDatum: true, risiko: 40, menge: 1,
                 risikoAngenommen: true),
    OffenerTrade(id: "B", openTime: zeit("2026-10-16T05:00:00"), risiko: 40, menge: 1, risikoAngenommen: true)]

/// Phoenix, 15.10. 18:00 (16.10. 01:00 UTC): X zählt (sein Tag läuft in UTC, V6), B kommt erst um 22:00. Soll: eine
/// Position, Risiko 40, kein Verstoß. Vorher: Die Prüfung am Einstieg stellt B (05:00 UTC) vor X (Tagesbeginn des
/// Nutzers, 07:00 UTC) und zählt B bei X schon als offen: beide Verstöße an X, obwohl Anzahl und Summe 1 und 40 sind.
@Test func r7H8KuenftigerKaufZaehltNochNichtAlsAnderePosition() {
    let stand = ampelstand([], offene: h8Offene, regeln: grenzenOffen, zone: phoenix, jetzt: abendInPhoenix)
    #expect(stand.anzahl == 1)
    #expect(stand.risiko == 40)
    #expect(stand.arten.isEmpty, "an X gemeldet: \(stand.arten)")
}

/// Kontrolle: Dieselben Einträge für einen Nutzer in UTC zur selben Zeit: X steht vor B, kein Verstoß. Und in
/// Phoenix um 22:30, wenn B da ist: zwei Positionen, 80, beide Verstöße an X (B liegt im Kalender des Nutzers am
/// Vorabend, X ist der spätere Einstieg).
@Test func r7H8InUTCUndNachDemKaufKontrolle() {
    let inUTC = ampelstand([], offene: h8Offene, regeln: grenzenOffen, zone: utc, jetzt: abendInPhoenix)
    #expect(inUTC.anzahl == 1)
    #expect(inUTC.risiko == 40)
    #expect(inUTC.arten.isEmpty)
    let danach = ampelstand([], offene: h8Offene, regeln: grenzenOffen, zone: phoenix, jetzt: spaetInPhoenix)
    #expect(danach.anzahl == 2)
    #expect(danach.risiko == 80)
    #expect(danach.arten == [.offenePositionen, .offenesRisiko])
    let anX = verstossarten([], offene: h8Offene, regeln: grenzenOffen, zone: phoenix, jetzt: spaetInPhoenix, an: "X")
    #expect(anX == [.offenePositionen, .offenesRisiko])
}

// MARK: H9 Künftiger Verlust löst den Monatsverstoß an einer Datumsbuchung aus

/// Y am 15.10. um 16:00 UTC zu 100 gekauft, am 16.10. um 05:00 UTC (in Phoenix 15.10. 22:00) zu 80 verkauft.
private let h9Verlust = Trade(id: "Y", symbol: "TESTY", side: .buy, lots: 1, openTime: zeit("2026-10-15T16:00:00"),
                              closeTime: zeit("2026-10-16T05:00:00"), openPrice: 100, closePrice: 80, profit: -20)
/// X nur mit Datum 16.10., offen.
private let h9Offene = [OffenerTrade(id: "X", openTime: zeit("2026-10-16T00:00:00"), nurDatum: true)]
private let monatsgrenze = Handelsregeln(maxMonatsverlust: 10)

/// Phoenix, 15.10. 18:00: X zählt (V6), Y schließt erst um 22:00. Bisher realisiert 0, kein Monatsverstoß. Befund:
/// Die Prüfung des Monatsverlusts bekommt alle Schlüsse; der Verkauf von Y liegt im Kalender des Nutzers am 15.10.,
/// also vor dem Buchungstag von X, und gilt als sicher davor geschlossen: −20 ≤ −10, Verstoß an X.
@Test func r7H9KuenftigerVerlustLoestKeinenMonatsverstossAus() {
    let trades = [h9Verlust]
    let bisJetzt = Regelpruefung.geschlossenBis(abendInPhoenix, trades, zeitzone: phoenix)
    #expect(bisJetzt.isEmpty)
    let anX = verstossarten(trades, offene: h9Offene, regeln: monatsgrenze, zone: phoenix, jetzt: abendInPhoenix,
                            an: "X")
    #expect(anX.isEmpty, "an X gemeldet: \(anX)")
}

/// Kontrolle: Um 22:30 in Phoenix ist der Verlust realisiert und lag am Vortag von X: Monatsverstoß an X. Für einen
/// Nutzer in UTC fällt der Verkauf auf den Buchungstag von X selbst und gilt nie als sicher davor: kein Verstoß.
@Test func r7H9NachDemSchlussUndInUTCKontrolle() {
    let trades = [h9Verlust]
    let danach = verstossarten(trades, offene: h9Offene, regeln: monatsgrenze, zone: phoenix, jetzt: spaetInPhoenix,
                               an: "X")
    #expect(danach == [.monatsverlust])
    let inUTC = verstossarten(trades, offene: h9Offene, regeln: monatsgrenze, zone: utc, jetzt: abendInPhoenix,
                              an: "X")
    #expect(inUTC.isEmpty)
}

// MARK: Dieselben Fälle mit einem schon geschlossen importierten Trade

/// X nur mit Datum 16.10., offen, geplantes Risiko 40.
private let nurX = [OffenerTrade(id: "X", openTime: zeit("2026-10-16T00:00:00"), nurDatum: true, risiko: 40, menge: 1,
                                 risikoAngenommen: true)]

/// Ein Trade mit geplantem Risiko 40 zwischen zwei Zeiten in UTC.
private func geplanterTrade(_ id: String, auf: String, zu: String) -> Trade {
    Trade(id: id, symbol: "TEST" + id, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 100,
          closePrice: 101, profit: 1).mitGeplantemRisiko(40)
}

/// Wie H8, aber B ist ein Trade, der schon geschlossen importiert ist: Kauf am 16.10. um 05:00 UTC (in Phoenix
/// 15.10. 22:00), Verkauf am 16.10. um 20:00 UTC. Um 18:00 in Phoenix ist B noch nicht gekauft: eine Position,
/// Risiko 40, kein Verstoß an X. Vorher rückten nur offene Einträge hinter „jetzt“; der Trade zählte schon mit.
@Test func r7H8KuenftigerKaufEinesGeschlossenenTradesZaehltNochNicht() {
    let b = geplanterTrade("B", auf: "2026-10-16T05:00:00", zu: "2026-10-16T20:00:00")
    let stand = ampelstand([b], offene: nurX, regeln: grenzenOffen, zone: phoenix, jetzt: abendInPhoenix)
    #expect(stand.anzahl == 1)
    #expect(stand.risiko == 40)
    #expect(stand.arten.isEmpty, "an X gemeldet: \(stand.arten)")
    #expect(stand.alleArten.isEmpty)
}

/// Kontrolle: Um 22:30 in Phoenix ist B gekauft und noch offen: zwei Positionen, 80, beide Verstöße an X.
@Test func r7H8GeschlossenerTradeNachSeinemKaufKontrolle() {
    let b = geplanterTrade("B", auf: "2026-10-16T05:00:00", zu: "2026-10-16T20:00:00")
    let stand = ampelstand([b], offene: nurX, regeln: grenzenOffen, zone: phoenix, jetzt: spaetInPhoenix)
    #expect(stand.anzahl == 2)
    #expect(stand.risiko == 80)
    #expect(stand.arten == [.offenePositionen, .offenesRisiko])
}

/// T am 15.10. um 16:00 UTC gekauft, Verkauf am 16.10. um 05:00 UTC (in Phoenix 15.10. 22:00). Um 18:00 in Phoenix
/// ist T noch offen und X gebucht: zwei Positionen, Risiko 80. Ein Verstoß steht an X nicht: Der Verkauf liegt vor
/// der Stelle von X, und das Urteil über einen Einstieg soll nicht kippen, wenn der Schluss daneben kommt. Um 22:30
/// ist T zu: eine Position, 40, weiter kein Verstoß.
@Test func r7H6KuenftigerSchlussHaeltDiePositionOffenOhneVerstossNebenan() {
    let t = geplanterTrade("T", auf: "2026-10-15T16:00:00", zu: "2026-10-16T05:00:00")
    let vorher = ampelstand([t], offene: nurX, regeln: grenzenOffen, zone: phoenix, jetzt: abendInPhoenix)
    #expect(vorher.anzahl == 2)
    #expect(vorher.risiko == 80)
    #expect(vorher.alleArten.isEmpty, "gemeldet: \(vorher.alleArten)")
    let danach = ampelstand([t], offene: nurX, regeln: grenzenOffen, zone: phoenix, jetzt: spaetInPhoenix)
    #expect(danach.anzahl == 1)
    #expect(danach.risiko == 40)
    #expect(danach.alleArten.isEmpty)
}

/// Die Kennungen von `offenJetzt` sind die der offenen Teile: der offene Eintrag und der Trade, dessen Schluss noch
/// nicht da ist; ein schon geschlossener Teil derselben Position gehört nicht dazu.
@Test func r7H6KennungenSindDieOffenenTeile() {
    let daten = h6Daten(mitVerkauf: true)
    let umZwoelf = Regelpruefung.offenJetzt(daten.trades, offene: daten.offene, zeitzone: utc, jetzt: mittag)
    #expect(umZwoelf.positionen == 2)
    #expect(umZwoelf.kennungen == ["TEST-R7-A-KAUF", "TEST-R7-B-VERKAUF"])
    let umDrei = Regelpruefung.offenJetzt(daten.trades, offene: daten.offene, zeitzone: utc, jetzt: nachmittag)
    #expect(umDrei.positionen == 1)
    #expect(umDrei.kennungen == ["TEST-R7-A-KAUF"])
    let vorAllem = Regelpruefung.offenJetzt(daten.trades, offene: daten.offene, zeitzone: utc,
                                            jetzt: zeit("2026-10-15T07:00:00"))
    #expect(vorAllem.positionen == 0)
    #expect(vorAllem.kennungen.isEmpty)
}

// MARK: H10 Trades mit gekommenem Einstieg

/// A 09:00 bis 09:30, B 14:00 bis 14:30. Um 12:00 ist nur von A ein Einstieg da, um 14:00 von beiden.
@Test func r7H10TradesMitGekommenemEinstieg() {
    let a = geplanterTrade("A", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00")
    let b = geplanterTrade("B", auf: "2026-10-15T14:00:00", zu: "2026-10-15T14:30:00")
    let umZwoelf = Regelpruefung.mitEinstieg(bis: mittag, [a, b], zeitzone: utc).map(\.id)
    #expect(umZwoelf == ["A"])
    let umZwei = Regelpruefung.mitEinstieg(bis: zeit("2026-10-15T14:00:00"), [a, b], zeitzone: utc).map(\.id)
    #expect(umZwei == ["A", "B"])
    #expect(Regelpruefung.mitEinstieg(bis: zeit("2026-10-15T08:00:00"), [a, b], zeitzone: utc).isEmpty)
}
