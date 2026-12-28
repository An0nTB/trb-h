import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befund E2: Ein späterer Rest verändert die frühere
/// Regelprüfung. Die drei Gegenbeispiele des Berichts (späterer Verkauf, fehlender Einstieg, zu kleines früheres
/// Risiko) und was aus derselben Ursache folgt. Jeder Test erwartet den Wert nach den Vorgaben. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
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

private func offene(_ bildung: Positionsbildung.Ergebnis, geplant: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in geplant })
}

/// Regelprüfung über die Trades und offenen Käufe aus `ausfuehrungen`, Stand 30.09.2026; `plan` als geplantes
/// Risiko je Trade und je offenem Kauf.
private func pruefe(_ ausfuehrungen: [Ausfuehrung], _ regeln: Handelsregeln, plan: Decimal? = nil,
                    splits: [Kapitalmassnahme] = []) -> [Regelverstoss] {
    let bildung = Positionsbildung.bilde(ausfuehrungen, kapitalmassnahmen: splits)
    return Regelpruefung.pruefe(bildung.trades.map { $0.mitGeplantemRisiko(plan) }, regeln: regeln, zeitzone: utc,
                                offene: offene(bildung, geplant: plan), jetzt: zeit("2026-09-30T00:00:00Z"))
}

private func tagesstand(_ ausfuehrungen: [Ausfuehrung], _ regeln: Handelsregeln,
                        am tag: String) -> Regelpruefung.Tagesstand? {
    let bildung = Positionsbildung.bilde(ausfuehrungen)
    return Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                      jetzt: zeit("2026-09-30T00:00:00Z"))
        .first { $0.tag == zeit(tag) }
}

private let ersterSeptember = "2026-09-01T00:00:00Z"

// MARK: A Späterer Verkauf des Rests

/// 1 ETH zu 2.000 gekauft, 0,998 verkauft: 0,002 ETH bleiben, 4 EUR und 0,2 % des größten Bestands. Danach ein Kauf
/// BTC, der offen bleibt.
private func ethMitRestDannBTC() -> [Ausfuehrung] {
    [kauf("KE", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
     verkauf("SE1", "2026-09-01T10:00:00Z", menge: zahl("0.998"), preis: 2000),
     kauf("KB", "2026-09-01T11:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC")]
}

private func restverkauf(_ id: String = "SE2", _ iso: String = "2026-09-20T12:00:00Z",
                         menge: Decimal = Decimal(string: "0.002")!, preis: Decimal = 3000) -> Ausfuehrung {
    verkauf(id, iso, menge: menge, preis: preis)
}

/// Höchstens eine offene Position. ETH ist seit 10:00 zu, um 11:00 ist BTC die einzige offene Position. Der Verkauf
/// des Rests am 20.09. gehört mit +2 EUR zur alten Position, macht sie aber nicht rückwirkend bis zum 20.09. offen.
/// Vorher: zwei offene Positionen um 11:00 und ein Verstoß am BTC-Kauf, sobald der Rest verkauft war.
@Test func r4E2SpaetererVerkaufDesRestsOeffnetDiePositionNichtRueckwirkend() {
    let regeln = Handelsregeln(maxOffenePositionen: 1)
    #expect(Positionsbildung.bilde(ethMitRestDannBTC()).reste.map(\.id) == ["KE"])
    #expect(kurz(pruefe(ethMitRestDannBTC(), regeln)) == [])
    #expect(kurz(pruefe(ethMitRestDannBTC() + [restverkauf()], regeln)) == [])
}

/// Der Verkauf, der die Position unter der Restschwelle schließt, hält fest, welche Stücke als Rest blieben: Kauf,
/// Stückzahl und Einstand. Der spätere Verkauf aus dem Rest trägt das Merkmal `ausRest`. Ergebnis und Position des
/// Restverkaufs bleiben: +2 EUR, dieselbe Position wie der erste Verkauf (V8).
@Test func r4E2SchliessenderVerkaufTraegtDenRestUndDerRestverkaufSeinMerkmal() {
    let trades = Positionsbildung.bilde(ethMitRestDannBTC() + [restverkauf()]).trades
    #expect(trades.map(\.id) == ["SE1", "SE2"])
    // Mit seinem Anteil am gebuchten Betrag des Kaufs (`Einstiegslos.buchungen`, Kern 0.66.0): 0,002 von einem Stück.
    #expect(trades.first?.rest == [Einstiegslos(zeit: zeit("2026-09-01T09:00:00Z"), menge: zahl("0.002"), preis: 2000,
                                                buchungen: zahl("0.002"))])
    #expect(trades.map { $0.rest == nil } == [false, true])
    #expect(trades.map(\.ausRest) == [nil, true])
    #expect(trades.last?.netProfit == 2)
    #expect(Set(trades.map(\.positionsschluessel)).count == 1)
}

/// Kontrolle: Ein Teilverkauf, der mehr als einen Rest lässt, und ein Verkauf, der den Bestand leert, tragen keinen
/// Rest; keiner von beiden ist ein Verkauf aus dem Rest.
@Test func r4E2NurDerVerkaufUnterDerSchwelleTraegtEinenRest() {
    let trades = Positionsbildung.bilde([kauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
                                         verkauf("S1", "2026-09-01T10:00:00Z", menge: zahl("0.5"), preis: 2000),
                                         verkauf("S2", "2026-09-01T11:00:00Z", menge: zahl("0.5"), preis: 2000)]).trades
    #expect(trades.map { $0.rest == nil } == [true, true])
    #expect(trades.map(\.ausRest) == [nil, nil])
}

// MARK: B Fehlender Einstieg

/// 09:00 Kauf 1 ETH, 10:00 Nachkauf 0,002 ETH, 11:00 Verkauf 1 ETH: Der Verkauf braucht den ersten Kauf auf, der
/// Nachkauf bleibt als Rest (4 EUR, 0,2 %).
private func nachkaufBleibtAlsRest() -> [Ausfuehrung] {
    [kauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
     kauf("K2", "2026-09-01T10:00:00Z", menge: zahl("0.002"), preis: 2000),
     verkauf("S1", "2026-09-01T11:00:00Z", menge: 1, preis: 2000)]
}

/// Höchstens ein Trade je Tag. Zum Nachkauf um 10:00 lag eine volle ETH im Depot: Er ist Einstieg 2 und reißt die
/// Grenze (V7), auch wenn er danach als Rest liegen bleibt. Den Verstoß trägt der Verkauf, der die Position schloss.
/// Vorher fehlte der Kauf in den verkauften Losen und in den offenen Käufen, die Prüfung meldete nichts.
@Test func r4E2NachkaufBleibtEinstiegAuchWennErAlsRestLiegenBleibt() {
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    #expect(Positionsbildung.bilde(nachkaufBleibtAlsRest()).reste.map(\.id) == ["K2"])
    let verstoesse = pruefe(nachkaufBleibtAlsRest(), regeln)
    #expect(kurz(verstoesse) == ["S1 tradesJeTag"])
    #expect(verstoesse.map(\.tag) == [zeit(ersterSeptember)])
    #expect(tagesstand(nachkaufBleibtAlsRest(), regeln, am: ersterSeptember)?.trades == 2)
}

/// Wird der Rest später verkauft, bleibt der Einstieg, wo er war: einmal gezählt, der Verstoß am selben Trade.
/// Vorher wanderte er zum Restverkauf (S2), und der Tag hatte erst ab dann zwei Einstiege.
@Test func r4E2RestverkaufZaehltDenNachkaufNichtNocheinmal() {
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let spaeter = nachkaufBleibtAlsRest() + [restverkauf("S2", preis: 2100)]
    #expect(kurz(pruefe(spaeter, regeln)) == ["S1 tradesJeTag"])
    #expect(tagesstand(spaeter, regeln, am: ersterSeptember)?.trades == 2)
    // Der Tag des Restverkaufs hat einen Schluss, aber keinen Einstieg.
    #expect(tagesstand(spaeter, regeln, am: "2026-09-20T00:00:00Z")?.trades == 0)
}

/// Der Nachkauf, der als Rest bleibt, wird auch gegen „offene Positionen“ geprüft (V9). Höchstens eine Position,
/// BTC ist seit dem 30.08. offen: Der Kauf am 31.08. und der Nachkauf am 01.09. verstoßen je an ihrem Tag.
/// Vorher fehlte der Verstoß vom 01.09.
@Test func r4E2NachkaufImRestWirdGegenOffenePositionenGeprueft() {
    let verstoesse = pruefe([kauf("KB", "2026-08-30T09:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC"),
                             kauf("K1", "2026-08-31T09:00:00Z", menge: 1, preis: 2000),
                             kauf("K2", "2026-09-01T10:00:00Z", menge: zahl("0.002"), preis: 2000),
                             verkauf("S1", "2026-09-01T11:00:00Z", menge: 1, preis: 2000)],
                            Handelsregeln(maxOffenePositionen: 1))
    #expect(kurz(verstoesse) == ["S1 offenePositionen"])
    #expect(verstoesse.map(\.tag).sorted() == [zeit("2026-08-31T00:00:00Z"), zeit(ersterSeptember)])
}

/// „Überhandeln“ zählt dieselben Einstiege wie die Regel (V17): den Nachkauf, der als Rest blieb, und nach dem
/// Verkauf des Rests nicht noch einmal. Vorher zählte der Tag einen Einstieg, bis der Rest verkauft war.
@Test func r4E2UeberhandelnZaehltDenNachkaufImRestWieDieRegel() {
    let vorher = Positionsbildung.bilde(nachkaufBleibtAlsRest()).trades
    #expect(Fehlermuster.tradesJeTag(vorher, zeitzone: utc) == [zeit(ersterSeptember): 2])
    let nachher = Positionsbildung.bilde(nachkaufBleibtAlsRest() + [restverkauf("S2", preis: 2100)]).trades
    #expect(Fehlermuster.tradesJeTag(nachher, zeitzone: utc) == [zeit(ersterSeptember): 2])
    // Zu viel ist der Trade, an dem der Kauf steht: der Verkauf, der die Position schloss, nicht der Restverkauf.
    var schwellen = Fehlermuster.Schwellen()
    schwellen.maxTradesProTag = 1
    let ueberhandelt = Fehlermuster.pruefe(nachher, zeitzone: utc, schwellen: schwellen)
        .first { $0.muster == .ueberhandeln }
    #expect(ueberhandelt?.trades == ["S1"])
}

// MARK: C Zu kleines früheres Risiko

/// Plan 100 je Position, höchstens 149 offenes Risiko. 09:00 Kauf 100 XRP zu 1, 10:00 Verkauf 50, 11:00 Kauf 1 ETH.
/// Um 11:00 sind 50 von höchstens 100 XRP offen: 50 + 100 = 150 über 149. Der Verkauf von 46 XRP um 12:00 lässt
/// 4 XRP als Rest (4 EUR, 4 %); am Risiko von 11:00 ändert das nichts. Vorher rechnete der Kern ohne diese Stücke
/// einen größten Bestand von 96 und 46 offene: 47,91666667 + 100 = 147,91666667, kein Verstoß.
@Test func r4E2StueckeImRestBleibenImFrueherenRisiko() {
    let regeln = Handelsregeln(maxOffenesRisiko: 149)
    #expect(kurz(pruefe(xrpHalbVerkauftDannETH(), regeln, plan: 100)) == ["KE offenesRisiko"])
    let mitRest = xrpHalbVerkauftDannETH() + [verkauf("SX2", "2026-09-01T12:00:00Z", menge: 46, preis: 1, name: "XRP")]
    #expect(Positionsbildung.bilde(mitRest).reste.map(\.menge) == [4])
    #expect(kurz(pruefe(mitRest, regeln, plan: 100)) == ["KE offenesRisiko"])
    // Auch der spätere Verkauf des Rests ändert es nicht.
    let verkauft = mitRest + [verkauf("SX3", "2026-09-10T12:00:00Z", menge: 4, preis: 1, name: "XRP")]
    #expect(kurz(pruefe(verkauft, regeln, plan: 100)) == ["KE offenesRisiko"])
}

private func xrpHalbVerkauftDannETH() -> [Ausfuehrung] {
    [kauf("KX", "2026-09-01T09:00:00Z", menge: 100, preis: 1, name: "XRP"),
     verkauf("SX1", "2026-09-01T10:00:00Z", menge: 50, preis: 1, name: "XRP"),
     kauf("KE", "2026-09-01T11:00:00Z", menge: 1, preis: 2000)]
}

/// Ein Split, während der Rest liegt, ändert das frühere Risiko nicht: Verkaufte Stücke und Stücke im Rest zählen
/// danach beide in neuen Stücken (`Trade.splitfaktor`). 1:2 am 05.09.: Um 11:00 waren 100 von höchstens 200 neuen
/// Stücken offen, wieder 50 + 100 = 150 über 149. Ebenso, wenn die 8 neuen Stücke des Rests danach verkauft sind.
@Test func r4E2SplitWaehrendDerRestLiegtAendertDasFruehereRisikoNicht() {
    let split = Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit("2026-09-05T00:00:00Z"), art: .split, vorgang: "SPLIT",
                                 kennung: "KENNUNG-XRP/EUR", menge: 4)
    let mitRest = xrpHalbVerkauftDannETH() + [verkauf("SX2", "2026-09-01T12:00:00Z", menge: 46, preis: 1, name: "XRP")]
    let bildung = Positionsbildung.bilde(mitRest, kapitalmassnahmen: [split])
    #expect(bildung.trades.map(\.splitfaktor) == [2, 2])
    #expect(bildung.trades.last?.rest?.map(\.menge) == [4])
    #expect(bildung.reste.map(\.menge) == [8])
    let regeln = Handelsregeln(maxOffenesRisiko: 149)
    #expect(kurz(pruefe(mitRest, regeln, plan: 100, splits: [split])) == ["KE offenesRisiko"])
    let verkauft = mitRest + [verkauf("SX3", "2026-09-10T12:00:00Z", menge: 8, preis: zahl("0.5"), name: "XRP")]
    #expect(Positionsbildung.bilde(verkauft, kapitalmassnahmen: [split]).trades.map(\.ausRest) == [nil, nil, true])
    #expect(kurz(pruefe(verkauft, regeln, plan: 100, splits: [split])) == ["KE offenesRisiko"])
}

/// Risiko aus dem Stop: Die Stücke im Rest tragen bis zum Schluss der Position den Abstand ihres Kaufkurses zum
/// Stop des Verkaufs, der sie schloss. 100 X zu 10, Stop 9: 100 EUR, solange alle 100 Stück liegen. Um 09:30 kommt
/// Y mit Plan 50 dazu: 150 über der Grenze 149,9. Der Verkauf von 99,6 X um 10:00 lässt 0,4 X als Rest (4 EUR,
/// 0,4 %). Vorher zählten nur die 99,6 verkauften Stücke: 99,6 + 50 = 149,6, kein Verstoß.
@Test func r4E2StueckeImRestTragenIhrRisikoAusDemStop() {
    let bildung = fastAllesVerkauftNebenY()
    #expect(bildung.reste.map(\.menge) == [zahl("0.4")])
    let mitStop = bildung.trades.map { trade in
        var t = trade
        t.stopLoss = 9
        return t
    }
    #expect(kurz(pruefeNebenY(mitStop, bildung)) == ["KY offenesRisiko"])
}

/// Fehlt der Einstand je Kauf, verteilt sich das Risiko aus dem Stop nach Stückzahl. Die Stücke im Rest tragen dann
/// je Stück dasselbe wie die verkauften: 99,6 EUR für 99,6 Stück sind 100 EUR für alle 100, wieder 150 über 149,9.
@Test func r4E2StueckeImRestTragenOhneEinstandDasRisikoJeStueck() {
    let bildung = fastAllesVerkauftNebenY()
    let ohneEinstand = bildung.trades.map { trade in
        var t = trade
        t.stopLoss = 9
        t.lose = trade.lose?.map { Einstiegslos(zeit: $0.zeit, menge: $0.menge) }
        t.rest = trade.rest?.map { Einstiegslos(zeit: $0.zeit, menge: $0.menge) }
        return t
    }
    #expect(ohneEinstand.first?.stopRisiko == zahl("99.6"))
    #expect(kurz(pruefeNebenY(ohneEinstand, bildung)) == ["KY offenesRisiko"])
}

/// 100 X zu 10 gekauft, daneben Y, dann 99,6 X verkauft: 0,4 X bleiben als Rest.
private func fastAllesVerkauftNebenY() -> Positionsbildung.Ergebnis {
    Positionsbildung.bilde([kauf("KX", "2026-09-01T09:00:00Z", menge: 100, preis: 10, name: "X"),
                            kauf("KY", "2026-09-01T09:30:00Z", menge: 1, preis: 500, name: "Y"),
                            verkauf("SX", "2026-09-01T10:00:00Z", menge: zahl("99.6"), preis: 10, name: "X")])
}

/// Höchstens 149,9 offenes Risiko; der offene Kauf Y trägt Plan 50.
private func pruefeNebenY(_ trades: [Trade], _ bildung: Positionsbildung.Ergebnis) -> [Regelverstoss] {
    Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: zahl("149.9")), zeitzone: utc,
                         offene: offene(bildung, geplant: 50), jetzt: zeit("2026-09-30T00:00:00Z"))
}

// MARK: Was nach dem Schluss mit dem Rest geschieht

/// Vier Einstiege und ein Verlust am 01.09.: Kauf 1 ETH, Nachkauf 0,002 ETH, Verkauf 1 ETH mit 10 EUR Verlust (der
/// Nachkauf bleibt als Rest), danach ein Kauf BTC, der offen bleibt.
private func tagMitRest() -> [Ausfuehrung] {
    [kauf("K1", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
     kauf("K2", "2026-09-01T09:30:00Z", menge: zahl("0.002"), preis: 2000),
     verkauf("S1", "2026-09-01T10:00:00Z", menge: 1, preis: 1990),
     kauf("KB", "2026-09-01T11:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC")]
}

/// Was mit dem Rest später geschieht, ändert kein Urteil über den Tag, an dem die Position schloss: weder sein
/// Verkauf (ganz oder in zwei Teilen) noch eine kleine Gutschrift auf den Rest noch ein neuer Kauf, der eine neue
/// Position beginnt. Regeln: höchstens zwei Trades je Tag, Stopp nach einem Verlust, höchstens eine offene
/// Position. Am 01.09. ist der BTC-Kauf Einstieg 3 nach einem Verlust; ETH ist dann zu.
@Test func r4E2SpaeteresMitDemRestAendertKeinFrueheresUrteil() throws {
    let regeln = Handelsregeln(maxTradesJeTag: 2, stoppNachVerlusten: 1, maxOffenePositionen: 1)
    func urteil(_ spaeter: [Ausfuehrung]) -> Set<String> {
        kurz(pruefe(tagMitRest() + spaeter, regeln).filter { $0.tag == zeit(ersterSeptember) })
    }
    let fortsetzungen: [String: [Ausfuehrung]] = [
        "Rest verkauft": [restverkauf()],
        "Rest in zwei Teilen verkauft": [restverkauf("S2a", "2026-09-05T12:00:00Z", menge: zahl("0.001"), preis: 2100),
                                         restverkauf("S2b", "2026-09-06T12:00:00Z", menge: zahl("0.001"), preis: 2100)],
        "Gutschrift auf den Rest, dann verkauft": [
            kauf("G1", "2026-09-03T08:00:00Z", menge: zahl("0.0001"), preis: 2000, ertrag: true),
            restverkauf(menge: zahl("0.0021"), preis: 2100)],
        "Neue Position, ganz verkauft": [kauf("K3", "2026-09-05T10:00:00Z", menge: 1, preis: 2000),
                                         verkauf("S3", "2026-09-06T10:00:00Z", menge: zahl("1.002"), preis: 2100)],
        "Neue Position, noch offen": [kauf("K3", "2026-09-05T10:00:00Z", menge: 1, preis: 2000)]
    ]
    #expect(urteil([]) == ["KB tradesJeTag", "KB stoppNachVerlusten"])
    let stand = try #require(tagesstand(tagMitRest(), regeln, am: ersterSeptember))
    #expect(stand.trades == 3)
    #expect(stand.netto == -10)
    for (name, spaeter) in fortsetzungen {
        #expect(urteil(spaeter) == ["KB tradesJeTag", "KB stoppNachVerlusten"], "\(name)")
        #expect(tagesstand(tagMitRest() + spaeter, regeln, am: ersterSeptember) == stand, "\(name)")
    }
}

/// Eine kleine Gutschrift auf den Rest gehört nicht zur geschlossenen Position und ist kein Einstieg (V8): Sie steht
/// nicht im Rest des schließenden Verkaufs, und ihr Tag hat keinen Tagesstand.
@Test func r4E2GutschriftAufDenRestGehoertNichtZurGeschlossenenPosition() {
    let gutschrift = kauf("G1", "2026-09-03T08:00:00Z", menge: zahl("0.0001"), preis: 2000, ertrag: true)
    let ausfuehrungen = tagMitRest() + [gutschrift]
    let bildung = Positionsbildung.bilde(ausfuehrungen)
    #expect(bildung.trades.first?.rest?.map(\.menge) == [zahl("0.002")])
    #expect(bildung.reste.map(\.menge).reduce(0, +) == zahl("0.0021"))
    #expect(tagesstand(ausfuehrungen, Handelsregeln(maxTradesJeTag: 2), am: "2026-09-03T00:00:00Z") == nil)
}

/// Ein Kauf, der den Bestand wieder über die Schwelle hebt, beginnt eine neue Position (V8). Ihr Verkauf ist kein
/// Verkauf aus dem Rest, auch wenn er die Stücke des Rests mit aufbraucht; der Rest des ersten Schlusses bleibt
/// stehen, wie er war.
@Test func r4E2NeuePositionNachDemRestIstKeinRestverkauf() {
    let trades = Positionsbildung.bilde(tagMitRest() + [kauf("K3", "2026-09-05T10:00:00Z", menge: 1, preis: 2000),
                                                        verkauf("S3", "2026-09-06T10:00:00Z", menge: zahl("1.002"),
                                                                preis: 2100)]).trades
    #expect(trades.map(\.id) == ["S1", "S3"])
    #expect(trades.map(\.ausRest) == [nil, nil])
    #expect(trades.first?.rest?.map(\.zeit) == [zeit("2026-09-01T09:30:00Z")])
    #expect(trades.last?.rest == nil)
    #expect(Set(trades.map(\.positionsschluessel)).count == 2)
}

// MARK: Haltedauer

/// Haltedauer „gleicher Tag“: Der Rest zählt bei den Regeln nicht als offen (V8). Sein Verkauf 19 Tage später ist
/// deshalb kein Verstoß, auch wenn sein Journaleintrag das Setup trägt; die Position selbst schloss am selben Tag.
/// Vorher trug der Restverkauf den Verstoß, das Urteil kam erst mit dem Verkauf des Rests. Kontrolle: Eine Position
/// über Nacht (S3) bleibt ein Verstoß.
@Test func r4E2RestverkaufVerletztDieHaltedauerNicht() {
    let bildung = Positionsbildung.bilde([
        kauf("KE", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
        verkauf("SE1", "2026-09-01T10:00:00Z", menge: zahl("0.998"), preis: 2000),
        restverkauf(),
        kauf("K3", "2026-09-02T09:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC"),
        verkauf("S3", "2026-09-03T09:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC")])
    let setups = ["SE1": "Tagestrade", "SE2": "Tagestrade", "S3": "Tagestrade"]
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(), zeitzone: utc, setups: setups,
                                          playbook: [Setup(name: "Tagestrade", haltedauer: .gleicherTag)],
                                          jetzt: zeit("2026-09-30T00:00:00Z"))
    #expect(kurz(verstoesse) == ["S3 haltedauer"])
}

// MARK: Export

/// Die Exportdatei trägt den Rest am schließenden Verkauf und das Merkmal am Restverkauf, sonst nichts Neues: Ein
/// gewöhnlicher Trade bleibt, wie er war. Eine Datei ohne die beiden Felder bleibt lesbar; dort zählt jede Stelle
/// wie bisher.
@Test func r4E2ExportTraegtRestUndMerkmalNurWoSieGebrauchtWerden() throws {
    let trades = Positionsbildung.bilde([
        kauf("KE", "2026-09-01T09:00:00Z", menge: 1, preis: 2000),
        verkauf("SE1", "2026-09-01T10:00:00Z", menge: zahl("0.998"), preis: 2000),
        restverkauf(),
        kauf("K3", "2026-09-02T09:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC"),
        verkauf("S3", "2026-09-02T10:00:00Z", menge: zahl("0.01"), preis: 60000, name: "BTC")]).trades
    #expect(trades.map(\.id) == ["SE1", "S3", "SE2"])
    let daten = try JSONEncoder().encode(trades)
    #expect(try JSONDecoder().decode([Trade].self, from: daten) == trades)
    let roh = try #require(try JSONSerialization.jsonObject(with: daten) as? [[String: Any]])
    #expect(roh.map { $0["rest"] != nil } == [true, false, false])
    #expect(roh.map { $0["ausRest"] as? Bool } == [nil, nil, true])
    // Datei einer App vor diesem Stand: ohne die Felder.
    let alt = roh.map { $0.filter { $0.key != "rest" && $0.key != "ausRest" } }
    let gelesen = try JSONDecoder().decode([Trade].self, from: JSONSerialization.data(withJSONObject: alt))
    #expect(gelesen.map { $0.rest == nil } == [true, true, true])
    #expect(gelesen.map(\.ausRest) == [nil, nil, nil])
}
