import Foundation
import Testing
@testable import TradingCore

/// Achte ChatGPT-Prüfung vom 29.12.2026, Befunde I3 (die Prop-Firm-Prüfung verbuchte einen künftigen Verlust) und
/// I4 (die Disziplin zählte einen ungeprüften Trade als regeltreu). Entscheidung des Auftraggebers: „Zählt erst,
/// wenn die Zeit da ist“ gilt auch hier. Die Prop-Firm-Prüfung rechnet nur mit Trades, deren Schluss bis „jetzt“
/// gekommen ist (`PropFirmPruefung.pruefe` mit `jetzt`), die Disziplin zählt einen Trade erst, wenn sein Einstieg
/// gekommen ist (`Disziplin.init` mit `jetzt`); `Zeitraumbericht` gibt beiden seinen Zeitpunkt. Jeder Test
/// `r8I<Nr>…` war vor der Korrektur rot, die Kontrollen (Name endet auf „Kontrolle“) waren grün und prüfen den Fall
/// daneben. Nur erfundene Daten, Zeiten in UTC.

private func r8Zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let r8UTC = TimeZone(secondsFromGMT: 0)!
private let r8Tag = r8Zeit("2026-10-15T00:00:00")
private let r8Mittag = r8Zeit("2026-10-15T12:00:00")
private let r8Nachmittag = r8Zeit("2026-10-15T15:00:00")
private let r8Abend = r8Zeit("2026-10-15T20:00:00")
/// Oktober 2026 in UTC, der Zeitraum des Berichts wie im Beispiel des Prüfers.
private let r8Oktober = Zeitspanne.monat(mit: r8Mittag, zeitzone: r8UTC)

/// Ein Stück am 15.10.2026 zu 100 gekauft und zu `schluss` verkauft, ohne Kosten, in Euro, ohne Stop und Plan.
private func r8Trade(_ id: String, von: String, bis: String, zu schluss: Decimal) -> Trade {
    Trade(id: id, symbol: "TESTETH", side: .buy, lots: 1, openTime: r8Zeit("2026-10-15T" + von),
          closeTime: r8Zeit("2026-10-15T" + bis), openPrice: 100, closePrice: schluss, profit: schluss - 100,
          waehrung: "EUR")
}

private func r8Bericht(_ trades: [Trade], regeln: Handelsregeln, jetzt: Date) -> Zeitraumbericht {
    Zeitraumbericht(trades: trades, zeitraum: r8Oktober, zeitzone: r8UTC, kontowaehrung: "EUR", regeln: regeln,
                    jetzt: jetzt)
}

// MARK: I3 Prop-Firm-Prüfung und ein Verlust, dessen Schluss noch nicht da ist

/// Kauf 14:00 zu 100, Verkauf 14:30 zu 80: netto −20.
private let r8Verlust = r8Trade("TEST-R8-T", von: "14:00:00", bis: "14:30:00", zu: 80)
/// Firma mit Tageswechsel 00:00 UTC, Start 1.000, höchster Tagesverlust 10: Untergrenze des Tages 990.
private let r8Firma = PropFirmRegeln(name: "Testfirma", startkapital: 1000, zeitzone: "UTC", maxTagesverlust: 10)
/// Eigene Grenze „Risiko je Trade“ 10 und die Regeln der Firma, wie im Beispiel des Prüfers.
private let r8FirmaUndRisiko = Handelsregeln(maxRisikoJeTrade: 10, propFirm: r8Firma)

/// Bericht um 12:00 (PDF und Erweiterung): Weder Einstieg noch Schluss sind gekommen. Saldo 1.000, kein
/// Tagesverlust der Firma, der Trade nicht „mit Verstoß“ und noch nicht in der Disziplin. Vorher bekam
/// `PropFirmPruefung.pruefe` alle Trades, Saldo 1.000 − 20 = 980 < 990: Tagesverlust an T, und die Disziplin zählte
/// T als verletzt, während die eigenen Regeln T noch nicht prüften.
@Test func r8I3KuenftigerVerlustIstNochKeinFirmenverstossImBericht() {
    let bericht = r8Bericht([r8Verlust], regeln: r8FirmaUndRisiko, jetzt: r8Mittag)
    let eigene: [Regelverstoss.Art] = bericht.regelverstoesse.map(\.art)
    #expect(eigene.isEmpty)
    let firma: [PropFirmPruefung.Art] = bericht.propFirmVerstoesse.map(\.art)
    #expect(firma.isEmpty, "um 12:00 gemeldet: \(firma) am Verkauf von 14:30")
    #expect(bericht.disziplin.verletzt == 0, "Disziplin zählt \(bericht.disziplin.verletzt) Trade(s) mit Verstoß")
    #expect(bericht.disziplin.punkte.isEmpty)
    // Kennzahlen kennen den Zeitpunkt nicht (V20): Sie führen den Trade schon.
    #expect(bericht.auswertung.kennzahlen.netto == -20)
}

/// Derselbe Stand, gerechnet wie die Challenge-Karte und der Tagesverlust-Balken der App (`AppModell.propFirmStand`):
/// Um 12:00 steht der Saldo bei 1.000, ohne Verstoß und ohne Handelstag. Vorher kannte die Funktion keinen
/// Zeitpunkt: 980 und ein Tagesverlust, Status „Verstoß“, darunter „Ein gemeldeter Verstoß ist sicher“. Ab dem
/// Schluss (15:00) steht der Verlust da, und ohne Zeitpunkt rechnet die Funktion wie bisher mit allen Trades.
@Test func r8I3ChallengeStandVorDemSchlussWieDieApp() {
    let stand = PropFirmPruefung.pruefe([r8Verlust], regeln: r8Firma, zeitzone: r8UTC, jetzt: r8Mittag)
    #expect(stand.saldo == 1000, "Saldo \(stand.saldo) um 12:00, der Verkauf ist von 14:30")
    let arten: [PropFirmPruefung.Art] = stand.verstoesse.map(\.art)
    #expect(arten.isEmpty, "gemeldet: \(arten)")
    #expect(stand.tage.isEmpty)
    #expect(stand.handelstage == 0)

    let danach = PropFirmPruefung.pruefe([r8Verlust], regeln: r8Firma, zeitzone: r8UTC, jetzt: r8Nachmittag)
    #expect(danach.saldo == 980)
    #expect(danach.verstoesse == [PropFirmPruefung.Verstoss(art: .tagesverlust, trade: "TEST-R8-T", tag: r8Tag)])
    #expect(danach.tage.count == 1)
    #expect(danach == PropFirmPruefung.pruefe([r8Verlust], regeln: r8Firma, zeitzone: r8UTC))
}

/// Ein Schluss nur mit Datum zählt mit seinem Tag (`Trade.schlussGekommen`): am 15.10. um 12:00 schon, am 14.10. um
/// 23:00 noch nicht. Und ein Trade, der um 09:00 gekauft ist und erst um 14:30 schließt, steht um 12:00 an keinem
/// Handelstag der Firma, auch nicht mit der Regel „ohne Stop“: Die Firma prüft ihn mit seinem Schluss.
@Test func r8I3SchlussNurMitDatumUndRegelnAmTradeZaehlenMitDemSchluss() {
    let datum = Trade(id: "TEST-R8-D", symbol: "TESTETH", side: .buy, lots: 1, openTime: r8Tag, closeTime: r8Tag,
                      openPrice: 100, closePrice: 80, profit: -20, nurDatum: true, waehrung: "EUR")
    let amTag = PropFirmPruefung.pruefe([datum], regeln: r8Firma, zeitzone: r8UTC, jetzt: r8Mittag)
    #expect(amTag.saldo == 980)
    #expect(amTag.verstoesse.count == 1)
    let vortag = PropFirmPruefung.pruefe([datum], regeln: r8Firma, zeitzone: r8UTC, jetzt: r8Zeit("2026-10-14T23:00:00"))
    #expect(vortag.saldo == 1000)
    #expect(vortag.verstoesse.isEmpty)

    let mitStopPflicht = PropFirmRegeln(name: "Testfirma", startkapital: 1000, zeitzone: "UTC", stopPflicht: true)
    let lang = r8Trade("TEST-R8-L", von: "09:00:00", bis: "14:30:00", zu: 101)
    let mittags = PropFirmPruefung.pruefe([lang], regeln: mitStopPflicht, zeitzone: r8UTC, jetzt: r8Mittag)
    #expect(mittags.verstoesse.isEmpty)
    #expect(mittags.handelstage == 0)
    let nachmittags = PropFirmPruefung.pruefe([lang], regeln: mitStopPflicht, zeitzone: r8UTC, jetzt: r8Nachmittag)
    let arten: [PropFirmPruefung.Art] = nachmittags.verstoesse.map(\.art)
    #expect(arten == [.ohneStop])
    #expect(nachmittags.handelstage == 1)
}

/// Kontrolle: Um 15:00 ist der Verlust realisiert. Die Firma meldet den Tagesverlust an T (Saldo 980), die eigene
/// Regel „Risiko je Trade“ den Verlust 20 über 10. Um 12:00 prüfen die eigenen Regeln T noch nicht (kein Einstieg
/// gekommen). Der Filter, den die Prüfung mit `jetzt` anwendet (`Regelpruefung.geschlossenBis`), ergab schon vor
/// der Korrektur von Hand davorgesetzt um 12:00 den Saldo 1.000.
@Test func r8I3NachDemSchlussUndMitSchlussfilterKontrolle() {
    let danach = r8Bericht([r8Verlust], regeln: r8FirmaUndRisiko, jetzt: r8Nachmittag)
    let firma: [PropFirmPruefung.Art] = danach.propFirmVerstoesse.map(\.art)
    #expect(firma == [.tagesverlust])
    #expect(danach.propFirmVerstoesse.first?.trade == "TEST-R8-T")
    #expect(danach.propFirmVerstoesse.first?.tag == r8Tag)
    let eigene: [Regelverstoss.Art] = danach.regelverstoesse.map(\.art)
    #expect(eigene == [.risikoJeTrade])
    #expect(danach.disziplin.verletzt == 1)

    let geprueftMittags = Regelpruefung.mitEinstieg(bis: r8Mittag, [r8Verlust], zeitzone: r8UTC)
    #expect(geprueftMittags.isEmpty)
    let eigeneMittags = Regelpruefung.pruefe([r8Verlust], regeln: r8FirmaUndRisiko, zeitzone: r8UTC, jetzt: r8Mittag)
    #expect(eigeneMittags.isEmpty)

    let bisMittag = Regelpruefung.geschlossenBis(r8Mittag, [r8Verlust], zeitzone: r8UTC)
    let mittags = PropFirmPruefung.pruefe(bisMittag, regeln: r8Firma, zeitzone: r8UTC)
    #expect(mittags.saldo == 1000)
    #expect(mittags.verstoesse.isEmpty)
    let bisNachmittag = Regelpruefung.geschlossenBis(r8Nachmittag, [r8Verlust], zeitzone: r8UTC)
    let nachmittags = PropFirmPruefung.pruefe(bisNachmittag, regeln: r8Firma, zeitzone: r8UTC)
    #expect(nachmittags.saldo == 980)
    #expect(nachmittags.verstoesse.count == 1)
}

// MARK: I4 Disziplin und ein Trade, dessen Einstieg noch nicht da ist

/// A 09:00 bis 09:30 und B 10:00 bis 10:30 je 100 auf 101, C 14:00 bis 14:30 von 100 auf 150. Grenze: ein Trade am
/// Tag. Das Beispiel aus `RundeSiebenRegelnErweiterungTests`.
private let r8DreiTrades = [r8Trade("TEST-R8-A", von: "09:00:00", bis: "09:30:00", zu: 101),
                            r8Trade("TEST-R8-B", von: "10:00:00", bis: "10:30:00", zu: 101),
                            r8Trade("TEST-R8-C", von: "14:00:00", bis: "14:30:00", zu: 150)]
private let r8EinTradeAmTag = Handelsregeln(maxTradesJeTag: 1)

/// Bericht um 12:00 (PDF, Score der Erweiterung): A und B sind geprüft, B trägt „Trades am Tag“, C ist noch nicht
/// geprüft. Wie der Regelsatz der Erweiterung („1 von 2“, „Ohne Verstoß: 1 Trades, netto 1,00“): regeltreu 1 von 2,
/// also 50 %, netto regeltreu +1. Vorher nahm die Disziplin alle drei Trades des Zeitraums und zählte C als
/// regeltreu: 2 von 3, netto regeltreu 1 + 50 = 51. Kennzahlen und Kapitalverlauf führen C weiter (V20).
@Test func r8I4UngepruefterTradeIstNichtRegeltreuImBericht() {
    let bericht = r8Bericht(r8DreiTrades, regeln: r8EinTradeAmTag, jetzt: r8Mittag)
    let verletzt: [String] = bericht.regelverstoesse.map(\.trade)
    #expect(verletzt == ["TEST-R8-B"])
    let d = bericht.disziplin
    #expect(d.verletzt == 1)
    #expect(d.regeltreu == 1, "regeltreu \(d.regeltreu) von \(d.punkte.count)")
    #expect(d.quote == Decimal(1) / Decimal(2), "Anteil regeltreu \(d.quote ?? -1)")
    #expect(d.nettoRegeltreu == 1, "Netto regeltreu \(d.nettoRegeltreu)")
    let kurve: [String] = d.punkte.map(\.trade)
    #expect(kurve == ["TEST-R8-A", "TEST-R8-B"])
    #expect(bericht.auswertung.kennzahlen.anzahl == 3)
    #expect(bericht.auswertung.kennzahlen.netto == 52)
}

/// Derselbe Stand, gerechnet wie die Disziplin-Karte der App (`AppModell.disziplinkurve`): alle Trades des
/// Zeitraums, die Verstöße der Prüfung von 12:00 und derselbe Zeitpunkt für die Disziplin. 1 regeltreu, 1 mit
/// Verstoß, netto regeltreu +1. Vorher nahm `Disziplin.init` keinen Zeitpunkt: 2 regeltreu (A und C), netto 51.
/// Ohne Zeitpunkt zählt sie weiter alle übergebenen Trades.
@Test func r8I4DisziplinKarteVorDemEinstiegWieDieApp() {
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = r8UTC
    let verstoesse = Regelpruefung.pruefe(r8DreiTrades, regeln: r8EinTradeAmTag, zeitzone: r8UTC, jetzt: r8Mittag)
    let d = Disziplin(trades: r8DreiTrades, verstoesse: verstoesse, kalender: kalender, jetzt: r8Mittag)
    #expect(d.verletzt == 1)
    #expect(d.regeltreu == 1, "regeltreu \(d.regeltreu) von \(d.punkte.count)")
    #expect(d.nettoRegeltreu == 1, "Netto regeltreu \(d.nettoRegeltreu)")
    #expect(d.quote == Decimal(1) / Decimal(2))

    let ohneZeitpunkt = Disziplin(trades: r8DreiTrades, verstoesse: verstoesse, kalender: kalender)
    #expect(ohneZeitpunkt.regeltreu == 2)
    #expect(ohneZeitpunkt.nettoRegeltreu == 51)
}

/// Ein Trade, der um 09:00 gekauft ist und erst um 14:30 schließt: Sein Einstieg ist um 12:00 gekommen, er zählt
/// in der Disziplin wie im Regelsatz der Erweiterung (`Regelpruefung.mitEinstieg`), regeltreu und mit seinem
/// Ergebnis. Die Firma prüft ihn erst mit dem Schluss.
@Test func r8I4TradeMitGekommenemEinstiegZaehltVorDemSchluss() {
    let lang = r8Trade("TEST-R8-L", von: "09:00:00", bis: "14:30:00", zu: 80)
    let bericht = r8Bericht([lang], regeln: Handelsregeln(maxTradesJeTag: 1, propFirm: r8Firma), jetzt: r8Mittag)
    #expect(bericht.regelverstoesse.isEmpty)
    #expect(bericht.propFirmVerstoesse.isEmpty)
    #expect(bericht.disziplin.regeltreu == 1)
    #expect(bericht.disziplin.verletzt == 0)
    #expect(bericht.disziplin.nettoRegeltreu == -20)
    let danach = r8Bericht([lang], regeln: Handelsregeln(maxTradesJeTag: 1, propFirm: r8Firma), jetzt: r8Nachmittag)
    let firma: [PropFirmPruefung.Art] = danach.propFirmVerstoesse.map(\.art)
    #expect(firma == [.tagesverlust])
    #expect(danach.disziplin.regeltreu == 0)
    #expect(danach.disziplin.verletzt == 1)
}

/// Kontrolle: Um 20:00 sind alle drei Einstiege gekommen: B und C tragen den Verstoß, regeltreu ist nur A (1 von 3,
/// netto +1; mit Verstoß netto 1 + 50 = 51). Ohne C stimmte der Bericht von 12:00 schon vorher: 1 von 2, netto +1.
/// Die geprüfte Menge ist `Regelpruefung.mitEinstieg`, der Nenner des Regelsatzes der Erweiterung: Um 12:00 sind es
/// A und B; die Disziplin nur über sie ergibt dieselben Zahlen.
@Test func r8I4NachDemEinstiegUndOhneZukunftKontrolle() {
    let abends = r8Bericht(r8DreiTrades, regeln: r8EinTradeAmTag, jetzt: r8Abend)
    let verletzt: Set<String> = Set(abends.regelverstoesse.map(\.trade))
    #expect(verletzt == ["TEST-R8-B", "TEST-R8-C"])
    #expect(abends.disziplin.regeltreu == 1)
    #expect(abends.disziplin.verletzt == 2)
    #expect(abends.disziplin.quote == Decimal(1) / Decimal(3))
    #expect(abends.disziplin.nettoRegeltreu == 1)
    #expect(abends.disziplin.nettoVerletzt == 51)

    let ohneC = r8Bericht(Array(r8DreiTrades.prefix(2)), regeln: r8EinTradeAmTag, jetzt: r8Mittag)
    #expect(ohneC.disziplin.regeltreu == 1)
    #expect(ohneC.disziplin.verletzt == 1)
    #expect(ohneC.disziplin.quote == Decimal(1) / Decimal(2))
    #expect(ohneC.disziplin.nettoRegeltreu == 1)

    let geprueft = Regelpruefung.mitEinstieg(bis: r8Mittag, r8DreiTrades, zeitzone: r8UTC)
    let kennungen: [String] = geprueft.map(\.id)
    #expect(kennungen == ["TEST-R8-A", "TEST-R8-B"])
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = r8UTC
    let verstoesse = Regelpruefung.pruefe(r8DreiTrades, regeln: r8EinTradeAmTag, zeitzone: r8UTC, jetzt: r8Mittag)
    let nurGepruefte = Disziplin(trades: geprueft, verstoesse: verstoesse, kalender: kalender)
    #expect(nurGepruefte.regeltreu == 1)
    #expect(nurGepruefte.verletzt == 1)
    #expect(nurGepruefte.nettoRegeltreu == 1)
}
