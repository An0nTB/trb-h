import Foundation
import Testing
@testable import TradingCore

/// Sparplan-Ausführungen und Gutschriften sind keine Einstiege (Doc 02 Nr. 88, 23.12.2026): Regelprüfung,
/// Tagesstände und Fehlermuster. Erfundene Buchungen. Die Tests rufen nur, was der Rechenkern schon vorher anbot,
/// und liefen als Gegenprobe auch auf dem Stand davor.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal = 1, preis: Decimal = 50, name: String,
                  sparplan: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .buy, menge: menge,
                preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR", sparplan: sparplan)
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal = 1, preis: Decimal = 50, name: String) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .sell, menge: menge,
                preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func offene(_ bildung: Positionsbildung.Ergebnis, geplant: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in geplant })
}

// MARK: Trades je Tag und Tagesstand

@Test func nr88SparplanKaeufeSindKeineEinstiege() {
    // Sieben Sparplan-Ausführungen an einem Tag, Grenze drei Trades je Tag: vorher Verstöße bei Kauf 4 bis 7.
    let kaeufe = (1...7).map { kauf("SP\($0)", "2026-09-01T0\($0):00:00Z", name: "Fonds \($0)", sparplan: true) }
    let offen = offene(Positionsbildung.bilde(kaeufe))
    let jetzt = zeit("2026-09-01T12:00:00Z")
    let regeln = Handelsregeln(maxTradesJeTag: 3)
    #expect(kurz(Regelpruefung.pruefe([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt)) == [])
    // Kein Einstieg, also kein Handelstag.
    #expect(Regelpruefung.tagesstaende([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt).isEmpty)
    // Im Bestand bleiben sie: sieben offene Positionen.
    #expect(OffenerTrade.positionen(offen) == 7)
}

@Test func nr88EigeneKaeufeZaehlenNebenSparplaenen() {
    // Grenze zwei. Drei Sparplan-Ausführungen am Morgen, danach drei eigene Käufe: Erst der dritte eigene ist zu viel.
    let bildung = Positionsbildung.bilde([
        kauf("P1", "2026-09-01T08:00:00Z", name: "A", sparplan: true),
        kauf("P2", "2026-09-01T08:10:00Z", name: "B", sparplan: true),
        kauf("P3", "2026-09-01T08:20:00Z", name: "C", sparplan: true),
        kauf("M1", "2026-09-01T10:00:00Z", name: "D"),
        kauf("M2", "2026-09-01T11:00:00Z", name: "E"),
        kauf("M3", "2026-09-01T12:00:00Z", name: "F")])
    let offen = offene(bildung)
    let jetzt = zeit("2026-09-01T13:00:00Z")
    let regeln = Handelsregeln(maxTradesJeTag: 2)
    #expect(kurz(Regelpruefung.pruefe([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt))
            == ["M3 tradesJeTag"])
    let staende = Regelpruefung.tagesstaende([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt)
    #expect(staende.map(\.trades) == [3])
    #expect(staende.map(\.verstoesse) == [1])
}

@Test func nr88TagNurMitSparplanIstKeinHandelstag() {
    // 1.9.: ein eigener Trade. 2.9.: nur eine Sparplan-Ausführung. Der letzte Handelstag bleibt der 1.9.
    let bildung = Positionsbildung.bilde([
        kauf("KM", "2026-09-01T09:00:00Z", name: "M"),
        verkauf("SM", "2026-09-01T15:00:00Z", name: "M"),
        kauf("KP", "2026-09-02T09:00:00Z", name: "P", sparplan: true)])
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: Handelsregeln(maxTradesJeTag: 3), zeitzone: utc,
                                             offene: offene(bildung), jetzt: zeit("2026-09-02T12:00:00Z"))
    #expect(staende.map(\.tag) == [zeit("2026-09-01T00:00:00Z")])
    #expect(staende.last?.trades == 1)
}

@Test func nr88SetupGrenzeZaehltSparplaeneNicht() {
    // Karte „Plan“: höchstens ein Trade je Tag. Eine Sparplan-Ausführung und ein eigener Kauf tragen das Setup.
    let bildung = Positionsbildung.bilde([
        kauf("KP", "2026-09-01T09:00:00Z", name: "P", sparplan: true),
        kauf("KM", "2026-09-01T10:00:00Z", name: "M")])
    let karte = Setup(name: "Plan", maxTradesJeTag: 1)
    let setups = ["KP": "Plan", "KM": "Plan"]
    let jetzt = zeit("2026-09-01T12:00:00Z")
    let verstoesse = Regelpruefung.pruefe([], regeln: Handelsregeln(), zeitzone: utc, setups: setups,
                                          playbook: [karte], offene: offene(bildung), jetzt: jetzt)
    #expect(kurz(verstoesse) == [])
    let staende = Regelpruefung.tagesstaende([], regeln: Handelsregeln(), zeitzone: utc, setups: setups,
                                             playbook: [karte], offene: offene(bildung), jetzt: jetzt)
    #expect(staende.first?.tradesJeSetup == [Setup.schluessel("Plan"): 1])
}

// MARK: Verlustgrenzen

@Test func nr88SparplanNachVerlustVerletztKeineVerlustgrenze() {
    // Um 10:00 ist ein Verlust von 60 realisiert. Der Sparplan um 11:00 ist kein Einstieg, der eigene Kauf um 12:00
    // schon: Er reißt Tagesverlust, „Stopp nach Verlusten“ und Monatsverlust.
    let bildung = Positionsbildung.bilde([
        kauf("KV", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "V"),
        verkauf("SV", "2026-09-01T10:00:00Z", menge: 10, preis: 94, name: "V"),
        kauf("KP", "2026-09-01T11:00:00Z", name: "P", sparplan: true),
        kauf("KM", "2026-09-01T12:00:00Z", name: "M")])
    let regeln = Handelsregeln(maxTagesverlust: 50, stoppNachVerlusten: 1, maxMonatsverlust: 50)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                          jetzt: zeit("2026-09-01T13:00:00Z"))
    #expect(kurz(verstoesse) == ["KM tagesverlust", "KM stoppNachVerlusten", "KM monatsverlust"])
}

// MARK: Offene Positionen und offenes Risiko

@Test func nr88SparplanWirdNichtAnDerPositionsgrenzeGeprueft() {
    // Grenze eine offene Position. Eigener Kauf A, Sparplan B, eigener Kauf C, Sparplan-Nachkauf in A; alles offen.
    let bildung = Positionsbildung.bilde([
        kauf("KA", "2026-09-01T09:00:00Z", name: "A"),
        kauf("KB", "2026-09-01T10:00:00Z", name: "B", sparplan: true),
        kauf("KC", "2026-09-01T11:00:00Z", name: "C"),
        kauf("KA2", "2026-09-01T12:00:00Z", name: "A", sparplan: true)])
    let offen = offene(bildung)
    let verstoesse = Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                          offene: offen, jetzt: zeit("2026-09-01T13:00:00Z"))
    // B und der Nachkauf in A sind keine Einstiege. C ist einer: Neben ihm sind A und B offen, auch die
    // Sparplan-Position zählt als offen.
    #expect(kurz(verstoesse) == ["KC offenePositionen"])
    #expect(OffenerTrade.positionen(offen) == 3)
}

@Test func nr88EigenerNachkaufInEineSparplanPositionBleibtEinEinstieg() {
    // Die Position X beginnt mit einem Sparplan. Y ist ein eigener Kauf, dann ein eigener Nachkauf in X.
    let bildung = Positionsbildung.bilde([
        kauf("KX", "2026-09-01T09:00:00Z", name: "X", sparplan: true),
        kauf("KY", "2026-09-01T10:00:00Z", name: "Y"),
        kauf("KX2", "2026-09-01T11:00:00Z", name: "X")])
    let jetzt = zeit("2026-09-01T13:00:00Z")
    #expect(kurz(Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: utc,
                                      offene: offene(bildung), jetzt: jetzt))
            == ["KY offenePositionen", "KX2 offenePositionen"])
    // Bei „Trades je Tag“ ist Y der erste Einstieg, der Nachkauf der zweite.
    #expect(kurz(Regelpruefung.pruefe([], regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: utc,
                                      offene: offene(bildung), jetzt: jetzt)) == ["KX2 tradesJeTag"])
}

@Test func nr88SparplanWirdNichtAmOffenenRisikoGeprueft() {
    // Offenes Risiko höchstens 100, je Position 60 geplant. Sparplan P, eigener Kauf M, Sparplan Q.
    let bildung = Positionsbildung.bilde([
        kauf("KP", "2026-09-01T09:00:00Z", name: "P", sparplan: true),
        kauf("KM", "2026-09-01T10:00:00Z", name: "M"),
        kauf("KQ", "2026-09-01T11:00:00Z", name: "Q", sparplan: true)])
    let offen = offene(bildung, geplant: 60)
    let jetzt = zeit("2026-09-01T12:00:00Z")
    let verstoesse = Regelpruefung.pruefe([], regeln: Handelsregeln(maxOffenesRisiko: 100), zeitzone: utc,
                                          offene: offen, jetzt: jetzt)
    // M ist ein Einstieg: 60 der Sparplan-Position plus die eigenen 60 liegen über 100. Q kommt später und ist keiner.
    #expect(kurz(verstoesse) == ["KM offenesRisiko"])
    // Die Ampel zeigt weiter das Risiko aller offenen Positionen.
    #expect(Regelpruefung.offenesRisiko([], offene: offen, zeitzone: utc, jetzt: jetzt) == 180)
}

// MARK: Was je Trade gilt, bleibt

@Test func nr88WasJeTradeGiltBleibtAmSparplanTrade() {
    // Sparplan-Kauf, tags darauf mit 200 Verlust verkauft; im Journal „nicht regeltreu“; Karte „am selben Tag
    // schließen“ mit höchstens einem Trade je Tag.
    let bildung = Positionsbildung.bilde([
        kauf("KP", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "P", sparplan: true),
        verkauf("SP", "2026-09-02T09:00:00Z", menge: 10, preis: 80, name: "P")])
    let regeln = Handelsregeln(maxTradesJeTag: 1, maxRisikoJeTrade: 100)
    let karte = Setup(name: "Plan", maxTradesJeTag: 1, haltedauer: .gleicherTag)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc, manuell: ["SP"],
                                          setups: ["SP": "Plan"], playbook: [karte])
    #expect(kurz(verstoesse) == ["SP risikoJeTrade", "SP manuell", "SP haltedauer"])
    // Der Tag des Kaufs trägt die Verstöße und hat darum einen Tagesstand, aber keinen Trade.
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc, manuell: ["SP"],
                                             setups: ["SP": "Plan"], playbook: [karte])
    #expect(staende.map(\.tag) == [zeit("2026-09-01T00:00:00Z"), zeit("2026-09-02T00:00:00Z")])
    #expect(staende.map(\.trades) == [0, 0])
    #expect(staende.map(\.verstoesse) == [1, 0])
    #expect(staende.first?.tradesJeSetup == [:])
}

// MARK: Fehlermuster

@Test func nr88UeberhandelnZaehltSparplaeneNicht() {
    var schwellen = Fehlermuster.Schwellen()
    schwellen.maxTradesProTag = 2
    func tag(eigene: Int) -> [Trade] {
        var buchungen = (1...3).map { kauf("P\($0)", "2026-09-01T08:\($0)0:00Z", name: "Plan \($0)", sparplan: true) }
        buchungen += (1...3).map { verkauf("SP\($0)", "2026-09-01T16:\($0)0:00Z", name: "Plan \($0)") }
        buchungen += (1...eigene).map { kauf("M\($0)", "2026-09-01T1\($0):00:00Z", name: "Aktie \($0)") }
        buchungen += (1...eigene).map { verkauf("SM\($0)", "2026-09-01T17:\($0)0:00Z", name: "Aktie \($0)") }
        return Positionsbildung.bilde(buchungen).trades
    }
    // Zwei eigene Trades neben drei Sparplan-Ausführungen: Die Grenze zwei hält. Vorher zählten fünf Einstiege.
    let zwei = tag(eigene: 2)
    #expect(Fehlermuster.tradesJeTag(zwei, zeitzone: utc) == [zeit("2026-09-01T00:00:00Z"): 2])
    #expect(!Fehlermuster.pruefe(zwei, zeitzone: utc, schwellen: schwellen).contains { $0.muster == .ueberhandeln })
    // Der dritte eigene ist zu viel, und nur er.
    let drei = Fehlermuster.pruefe(tag(eigene: 3), zeitzone: utc, schwellen: schwellen)
    #expect(drei.first { $0.muster == .ueberhandeln }?.trades == ["SM3"])
}

@Test func nr88SparplanIstKeinRevancheTrade() {
    func betroffen(sparplan: Bool) -> [String]? {
        let trades = Positionsbildung.bilde([
            kauf("KN", "2026-08-31T09:00:00Z", menge: 10, preis: 100, name: "N"),
            verkauf("SN", "2026-08-31T10:00:00Z", menge: 10, preis: 101, name: "N"),
            kauf("KL", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "L"),
            verkauf("SL", "2026-09-01T09:30:00Z", menge: 10, preis: 95, name: "L"),
            kauf("KP", "2026-09-01T09:40:00Z", menge: 30, preis: 100, name: "P", sparplan: sparplan),
            verkauf("SP", "2026-09-01T15:00:00Z", menge: 30, preis: 101, name: "P")]).trades
        return Fehlermuster.pruefe(trades, zeitzone: utc).first { $0.muster == .revancheTrade }?.trades
    }
    // Zehn Minuten nach einem Verlust, dreimal so groß wie üblich: als eigener Kauf Revanche, als Sparplan nicht.
    #expect(betroffen(sparplan: false) == ["SP"])
    #expect(betroffen(sparplan: true) == nil)
}

@Test func nr88SparplanIstKeinVerbilligen() {
    func betroffen(sparplan: Bool) -> [String]? {
        let trades = Positionsbildung.bilde([
            kauf("K1", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "X"),
            kauf("K2", "2026-09-01T10:00:00Z", menge: 10, preis: 90, name: "X", sparplan: sparplan),
            verkauf("S1", "2026-09-01T12:00:00Z", menge: 10, preis: 95, name: "X"),
            verkauf("S2", "2026-09-01T13:00:00Z", menge: 10, preis: 95, name: "X")]).trades
        return Fehlermuster.pruefe(trades, zeitzone: utc).first { $0.muster == .verbilligen }?.trades
    }
    // Der zweite Kauf liegt unter dem ersten, während der noch offen ist: als eigener Kauf Verbilligen.
    #expect(betroffen(sparplan: false) == ["S2"])
    #expect(betroffen(sparplan: true) == nil)
}

// MARK: Rest unter der Restschwelle

@Test func nr88RestDenEinSparplanAufstocktIstKeinEinstieg() {
    // 1.9.: 100 Stück gekauft, 99 verkauft. Der Rest von 1 liegt unter der Restschwelle, die Position ist zu.
    // 2.9.: Eine Sparplan-Ausführung über 50 Stück hebt den Bestand wieder über die Schwelle. Der Rest trägt ab da
    // ihre Zeit und zählt wie sie: kein Einstieg. Am selben Tag zwei eigene Trades bei Grenze zwei.
    let bildung = Positionsbildung.bilde([
        kauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1, name: "R"),
        verkauf("S1", "2026-09-01T10:00:00Z", menge: 99, preis: 1, name: "R"),
        kauf("KP", "2026-09-02T09:00:00Z", menge: 50, preis: 1, name: "R", sparplan: true),
        kauf("KY", "2026-09-02T10:00:00Z", name: "Y"),
        verkauf("SY", "2026-09-02T10:30:00Z", name: "Y"),
        kauf("KZ", "2026-09-02T11:00:00Z", name: "Z"),
        verkauf("SZ", "2026-09-02T11:30:00Z", name: "Z"),
        verkauf("S2", "2026-09-03T09:00:00Z", menge: 51, preis: 1, name: "R")])
    #expect(bildung.offeneKaeufe.isEmpty)
    #expect(bildung.trades.map(\.id) == ["S1", "SY", "SZ", "S2"])
    let regeln = Handelsregeln(maxTradesJeTag: 2)
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc)) == [])
    #expect(Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc).map(\.trades) == [1, 2, 0])
}
