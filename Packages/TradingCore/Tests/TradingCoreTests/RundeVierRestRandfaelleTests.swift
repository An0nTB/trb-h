import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befund E2, Randfälle zum Rest einer Position: Gutschrift
/// und Kauf nur mit Datum im Rest, Verlustgrenzen am Nachkauf, der Restverkauf für sich. Die drei Gegenbeispiele
/// des Berichts stehen in `RundeVierRestTests`. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private let stand = ISO8601DateFormatter().date(from: "2026-09-30T00:00:00Z")!
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "ETH",
                  nurDatum: Bool = false, ertrag: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/EUR", name: name, seite: .buy,
                menge: menge, preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR", ertrag: ertrag)
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "ETH") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-\(name)/EUR", name: name, seite: .sell, menge: menge,
                preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func offene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

private func pruefe(_ ausfuehrungen: [Ausfuehrung], _ regeln: Handelsregeln) -> [Regelverstoss] {
    let bildung = Positionsbildung.bilde(ausfuehrungen)
    return Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung), jetzt: stand)
}

private let ersterSeptember = "2026-09-01T00:00:00Z"

// MARK: Verlustgrenzen am Nachkauf, der als Rest bleibt

/// Tagesverlust 100, Monatsverlust 100, Stopp nach einem Verlust. 09:00 Kauf 1 ETH, 09:30 schließt BTC mit 200 EUR
/// Verlust, 10:00 Nachkauf 0,002 ETH, 11:00 Verkauf 1 ETH: Der Nachkauf bleibt als Rest (4 EUR, 0,2 %).
private func nachkaufNachVerlust() -> [Ausfuehrung] {
    [kauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
     kauf("KB", "2026-09-01T09:10:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC"),
     verkauf("SB", "2026-09-01T09:30:00Z", menge: zahl("0.01"), preis: 40000, name: "BTC"),
     kauf("K2", "2026-09-01T10:00:00Z", menge: zahl("0.002"), preis: 2000),
     verkauf("S1", "2026-09-01T11:00:00Z", menge: 1, preis: 2000)]
}

/// Der Nachkauf um 10:00 kam, als alle drei Grenzen erreicht waren (V7): Er verstößt gegen jede, und den Verstoß
/// trägt der Verkauf, der die Position schloss. Der spätere Verkauf des Rests ändert nichts und trägt selbst
/// keinen. Vorher meldete die Prüfung nichts, bis der Rest verkauft war, und dann am Restverkauf.
@Test func r4E2NachkaufImRestWirdAnDenVerlustgrenzenGeprueft() {
    let regeln = Handelsregeln(maxTagesverlust: 100, stoppNachVerlusten: 1, maxMonatsverlust: 100)
    let erwartet: Set<String> = ["S1 tagesverlust", "S1 stoppNachVerlusten", "S1 monatsverlust"]
    #expect(Positionsbildung.bilde(nachkaufNachVerlust()).reste.map(\.id) == ["K2"])
    #expect(kurz(pruefe(nachkaufNachVerlust(), regeln)) == erwartet)
    let spaeter = nachkaufNachVerlust() + [verkauf("S2", "2026-09-20T12:00:00Z", menge: zahl("0.002"), preis: 2100)]
    #expect(Positionsbildung.bilde(spaeter).trades.map(\.ausRest) == [nil, nil, true])
    #expect(kurz(pruefe(spaeter, regeln)) == erwartet)
}

// MARK: Der Restverkauf für sich

/// 1 ETH gekauft, 0,998 verkauft, daneben ein BTC-Kauf, am 20.09. der Rest verkauft.
private func restVerkauftNebenBTC() -> Positionsbildung.Ergebnis {
    Positionsbildung.bilde([kauf("KE", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
                            verkauf("SE1", "2026-09-01T10:00:00Z", menge: zahl("0.998"), preis: 2000),
                            kauf("KB", "2026-09-01T11:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC"),
                            verkauf("SE2", "2026-09-20T12:00:00Z", menge: zahl("0.002"), preis: 3000)])
}

/// Was je Trade gilt, bleibt am Restverkauf: Seine Markierung im Journal ist ein Verstoß an seinem Trade, am Tag
/// seines Kaufs wie bei jedem Trade. An den Grenzen wird er nicht geprüft.
@Test func r4E2RestverkaufBehaeltWasJeTradeGilt() {
    let bildung = restVerkauftNebenBTC()
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                          manuell: ["SE2"], offene: offene(bildung), jetzt: stand)
    #expect(kurz(verstoesse) == ["SE2 manuell"])
    #expect(verstoesse.map(\.tag) == [zeit(ersterSeptember)])
}

/// Der Restverkauf ist kein Einstieg, auch für sich allein geprüft (ohne den Verkauf, der die Position schloss):
/// Sein Tag des Kaufs hat keinen Einstieg, nur sein Schlusstag einen Stand mit 0 Trades. Höchstens 0 Trades je Tag
/// wäre an jedem Einstieg ein Verstoß.
@Test func r4E2RestverkaufAlleinIstKeinEinstieg() {
    let nurRestverkauf = restVerkauftNebenBTC().trades.filter { $0.ausRest == true }
    #expect(nurRestverkauf.map(\.id) == ["SE2"])
    let regeln = Handelsregeln(maxTradesJeTag: 0, maxOffenePositionen: 0)
    #expect(Regelpruefung.pruefe(nurRestverkauf, regeln: regeln, zeitzone: utc, jetzt: stand).isEmpty)
    let staende = Regelpruefung.tagesstaende(nurRestverkauf, regeln: regeln, zeitzone: utc, jetzt: stand)
    #expect(staende.map(\.tag) == [zeit("2026-09-20T00:00:00Z")])
    #expect(staende.map(\.trades) == [0])
    #expect(Fehlermuster.tradesJeTag(nurRestverkauf, zeitzone: utc).isEmpty)
}

// MARK: Gutschrift und Kauf nur mit Datum im Rest

/// Eine Gutschrift in die laufende Position, die beim Schluss als Rest bleibt, steht im Rest mit ihrem Merkmal: kein
/// Einstieg (Doc 02 Nr. 88). Höchstens ein Trade je Tag: kein Verstoß, der Tag zählt einen Einstieg und einen Kauf
/// ohne Einstieg.
@Test func r4E2GutschriftImRestBleibtKeinEinstieg() {
    let ausfuehrungen = [kauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
                         kauf("G1", "2026-09-01T10:00:00Z", menge: zahl("0.002"), preis: 2000, ertrag: true),
                         verkauf("S1", "2026-09-01T11:00:00Z", menge: 1, preis: 2000)]
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let bildung = Positionsbildung.bilde(ausfuehrungen)
    #expect(bildung.trades.first?.rest
        == [Einstiegslos(zeit: zeit("2026-09-01T10:00:00Z"), menge: zahl("0.002"), preis: 2000, automatisch: true)])
    #expect(kurz(pruefe(ausfuehrungen, regeln)) == [])
    let tag = Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc, jetzt: stand)
        .first { $0.tag == zeit(ersterSeptember) }
    #expect(tag?.trades == 1)
    #expect(tag?.ohneEinstieg == 1)
}

/// Ein Kauf nur mit Datum bleibt als Rest hinter einem Verkauf, dessen eigener Kauf und Schluss eine Uhrzeit haben:
/// Der Trade trägt kein „nur Datum“, der Kauf im Rest hält es fest. Nutzer in UTC−4, höchstens ein Trade je Tag:
/// Der Kauf vom 16.10. zählt am 16.10. und nicht, als 00:00 UTC gelesen, am Abend des 15.10. neben dem ersten Kauf.
@Test func r4E2KaufNurMitDatumImRestBehaeltSeinenTag() {
    let zone = TimeZone(secondsFromGMT: -4 * 3600)!
    let bildung = Positionsbildung.bilde([
        kauf("K1", "2026-10-15T09:00:00Z", menge: 1, preis: 2000),
        kauf("K2", "2026-10-16T00:00:00Z", menge: zahl("0.002"), preis: 2000, nurDatum: true),
        verkauf("S1", "2026-10-16T15:00:00Z", menge: 1, preis: 2000)])
    #expect(bildung.trades.map(\.nurDatum) == [false])
    #expect(bildung.trades.first?.rest == [Einstiegslos(zeit: zeit("2026-10-16T00:00:00Z"), menge: zahl("0.002"),
                                                        preis: 2000, nurDatum: true)])
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: zone)) == [])
    #expect(Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: zone).map(\.trades) == [1, 1])
}

/// Die Genauigkeit steht am Kauf im Rest nur, wo die Regel ohne Angabe nicht stimmt, wie bei den verkauften Stücken
/// (`Trade.ohneUhrzeit`). Hinter einem Trade nur mit Datum: ein Kauf nur mit Datum ohne Angabe, ein Kauf mit Uhrzeit
/// genau um Mitternacht UTC mit der Angabe „hat eine Uhrzeit“. Sonst läse die Regel ihn als Datum.
@Test func r4E2KaufImRestTraegtDieGenauigkeitWieImVerkauftenTeil() {
    let nurDatum = Positionsbildung.bilde([
        kauf("K1", "2026-10-15T00:00:00Z", menge: 1, preis: 2000, nurDatum: true),
        verkauf("S1", "2026-10-15T15:00:00Z", menge: zahl("0.998"), preis: 2000)]).trades
    let mitternacht = zeit("2026-10-15T00:00:00Z")
    // Seit Kern 0.66.0 trägt jeder Teil seinen Anteil am gebuchten Betrag des Kaufs (`Einstiegslos.buchungen`).
    #expect(nurDatum.first?.lose == [Einstiegslos(zeit: mitternacht, menge: zahl("0.998"), preis: 2000,
                                                  buchungen: zahl("0.998"))])
    #expect(nurDatum.first?.rest == [Einstiegslos(zeit: mitternacht, menge: zahl("0.002"), preis: 2000,
                                                  buchungen: zahl("0.002"))])
    let umMitternacht = Positionsbildung.bilde([
        kauf("K1", "2026-10-15T00:00:00Z", menge: 1, preis: 2000, nurDatum: true),
        kauf("K2", "2026-10-16T00:00:00Z", menge: zahl("0.002"), preis: 2000),
        verkauf("S1", "2026-10-16T15:00:00Z", menge: 1, preis: 2000)]).trades
    #expect(umMitternacht.map(\.nurDatum) == [true])
    #expect(umMitternacht.first?.rest == [Einstiegslos(zeit: zeit("2026-10-16T00:00:00Z"), menge: zahl("0.002"),
                                                       preis: 2000, nurDatum: false)])
    #expect(umMitternacht.first.map { $0.kaufzeitenMitRest(im: nil).map(\.nurDatum) } == [true, false])
}

// MARK: Datei mit unlesbaren Käufen

/// Höchstens eine offene Position. 09:00 Kauf 1 ETH, 09:30 Kauf BTC (bleibt offen), 10:00 Nachkauf 0,002 ETH, 11:00
/// Verkauf 1 ETH: Der Nachkauf bleibt als Rest. BTC kam zur offenen ETH-Position dazu, und der Nachkauf traf auf
/// die offene BTC-Position: zwei Verstöße. Sind die Käufe hinter dem Verkauf in der Datei unlesbar (`lose` leer),
/// bleibt die Eröffnung des Trades stehen und die Käufe im Rest kommen dazu, bei der Position wie bei den
/// Einstiegen (`Trade.kaufzeitenMitRest`). Vorher begann die Position dann erst mit dem Kauf im Rest um 10:00, und
/// der Verstoß an BTC fehlte (Gegenprüfung vor dem PR).
@Test func r4E2RestOhneLesbareKaeufeBehaeltDieEroeffnung() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
                                          kauf("KB", "2026-09-01T09:30:00Z", menge: zahl("0.01"), preis: 60000,
                                               name: "BTC"),
                                          kauf("K2", "2026-09-01T10:00:00Z", menge: zahl("0.002"), preis: 2000),
                                          verkauf("S1", "2026-09-01T11:00:00Z", menge: 1, preis: 2000)])
    func urteil(_ trades: [Trade]) -> Set<String> {
        kurz(Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                  offene: offene(bildung), jetzt: stand))
    }
    #expect(urteil(bildung.trades) == ["KB offenePositionen", "S1 offenePositionen"])
    var beschaedigt = bildung.trades
    beschaedigt[0].lose = []
    #expect(beschaedigt.map { $0.rest?.count } == [1])
    #expect(urteil(beschaedigt) == ["KB offenePositionen", "S1 offenePositionen"])
}
