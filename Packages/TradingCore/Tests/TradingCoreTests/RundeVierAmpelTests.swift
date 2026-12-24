import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E1 und E8: was die Regel-Ampel der App aus dem
/// Rechenkern bekommt. Die Lampen selbst prüfen die App-Tests. Erfundene Trades, Zeiten in UTC, Nutzer in Berlin.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
private let berlin = TimeZone(identifier: "Europe/Berlin")!

private func buchung(_ id: String, _ iso: String, _ seite: Side, menge: Decimal, preis: Decimal, name: String,
                     sparplan: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-\(name)", name: name, seite: seite, menge: menge,
                preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR", sparplan: sparplan)
}

private func offene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

// MARK: E1 Mehr Positionen offen als erlaubt, aber kein Einstieg hat die Grenze gerissen

/// 15.10.2026, Grenze eine offene Position. Zwei Sparplan-Ausführungen um 08:00 Berliner Zeit: zwei Positionen,
/// kein Einstieg, also nichts zu prüfen. Der Bestand liegt über der Grenze, einen Verstoß gibt es nicht. Die Lampe
/// der App zeigte dafür „Verstoß“; sie nimmt jetzt nur noch, was der Kern meldet.
@Test func r4E1ZweiSparplanPositionenUeberDerGrenzeSindKeinVerstoss() {
    let bildung = Positionsbildung.bilde([
        buchung("PA", "2026-10-15T06:00:00Z", .buy, menge: 1, preis: 50, name: "A", sparplan: true),
        buchung("PB", "2026-10-15T06:00:00Z", .buy, menge: 1, preis: 50, name: "B", sparplan: true)])
    let positionen = offene(bildung)
    #expect(OffenerTrade.positionen(positionen) == 2)
    #expect(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: berlin,
                                 offene: positionen, jetzt: zeit("2026-10-15T12:00:00Z")).isEmpty)
}

/// Dasselbe mit einem eigenen Kauf um 07:00 und einer Sparplan-Ausführung um 08:00: Der eigene Einstieg ist die
/// erste Position (1 von 1), der Sparplan-Kauf wird nicht geprüft. Zwei offen, kein Verstoß.
@Test func r4E1SparplanNachEigenemKaufIstKeinVerstoss() {
    let bildung = Positionsbildung.bilde([
        buchung("KA", "2026-10-15T05:00:00Z", .buy, menge: 1, preis: 50, name: "A"),
        buchung("PB", "2026-10-15T06:00:00Z", .buy, menge: 1, preis: 50, name: "B", sparplan: true)])
    let positionen = offene(bildung)
    #expect(OffenerTrade.positionen(positionen) == 2)
    #expect(Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: berlin,
                                 offene: positionen, jetzt: zeit("2026-10-15T12:00:00Z")).isEmpty)
    // Umgekehrt bleibt es ein Verstoß: Der eigene Kauf nach dem Sparplan-Kauf ist die zweite Position.
    let umgekehrt = Positionsbildung.bilde([
        buchung("PB", "2026-10-15T05:00:00Z", .buy, menge: 1, preis: 50, name: "B", sparplan: true),
        buchung("KA", "2026-10-15T06:00:00Z", .buy, menge: 1, preis: 50, name: "A")])
    let verstoesse = Regelpruefung.pruefe(umgekehrt.trades, regeln: Handelsregeln(maxOffenePositionen: 1),
                                          zeitzone: berlin, offene: offene(umgekehrt),
                                          jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(verstoesse.map(\.trade) == ["KA"])
    #expect(verstoesse.map(\.art) == [.offenePositionen])
}

// MARK: E8 Ein Tagesstand nur wegen eines Verstoßes an einem Sparplan-Kauf ist kein Handelstag

/// Höchstes Risiko je Trade 100. 15.10.2026: eigener Kauf A um 10:00, Verkauf um 15:00 mit +10. 16.10.: Sparplan-Kauf
/// P 10 × 100 um 08:00, verkauft am 02.11. um 11:00 zu 80: −200, also ein Verstoß am Trade aus dem Sparplan-Kauf,
/// mit dem Tag des Kaufs.
private func sparplanMitVerlust(mitEigenemTrade: Bool = true) -> [Regelpruefung.Tagesstand] {
    var buchungen = [buchung("KP", "2026-10-16T06:00:00Z", .buy, menge: 10, preis: 100, name: "P", sparplan: true),
                     buchung("SP", "2026-11-02T10:00:00Z", .sell, menge: 10, preis: 80, name: "P")]
    if mitEigenemTrade {
        buchungen += [buchung("KA", "2026-10-15T08:00:00Z", .buy, menge: 1, preis: 100, name: "A"),
                      buchung("SA", "2026-10-15T13:00:00Z", .sell, menge: 1, preis: 110, name: "A")]
    }
    return Regelpruefung.tagesstaende(Positionsbildung.bilde(buchungen).trades,
                                      regeln: Handelsregeln(maxRisikoJeTrade: 100), zeitzone: berlin,
                                      jetzt: zeit("2026-11-03T00:00:00Z"))
}

private let fuenfzehnter = zeit("2026-10-14T22:00:00Z")
private let sechzehnter = zeit("2026-10-15T22:00:00Z")
private let zweiterNovember = zeit("2026-11-01T23:00:00Z")
private func imOktober(_ stand: Regelpruefung.Tagesstand) -> Bool { stand.tag < zeit("2026-10-31T23:00:00Z") }

@Test func r4E8TagesstandNurAusSparplanVerstossIstKeinHandelstag() {
    let staende = sparplanMitVerlust()
    #expect(staende.map(\.tag) == [fuenfzehnter, sechzehnter, zweiterNovember])
    // Der 16.10. hat 0 Trades und 1 Verstoß; ihn gibt es nur, damit der Verstoß einen Tag hat.
    #expect(staende.map(\.trades) == [1, 0, 0])
    #expect(staende.map(\.verstoesse) == [0, 1, 0])
    #expect(staende.map(\.ohneEinstieg) == [0, 1, 0])
    // Handelstage sind der 15.10. (eigener Einstieg und Schluss) und der 02.11. (Schluss), nicht der 16.10.
    #expect(staende.map(\.handelstag) == [true, false, true])
    #expect(staende.map(\.netto) == [10, 0, -200])
}

@Test func r4E8LetzterHandelstagUeberspringtDenSparplanTag() {
    let staende = sparplanMitVerlust()
    // Im Oktober ist der letzte Handelstag der 15.10.: 1 Trade, +10, kein Verstoß. Vorher nahm die Ampel den 16.10.
    let oktober = Regelpruefung.letzterHandelstag(staende, wo: imOktober)
    #expect(oktober?.tag == fuenfzehnter)
    #expect(oktober?.trades == 1)
    #expect(oktober?.netto == 10)
    #expect(oktober?.verstoesse == 0)
    // Ohne Einschränkung ist es der Tag des Verkaufs: Ein Schluss macht den Tag zum Handelstag.
    #expect(Regelpruefung.letzterHandelstag(staende)?.tag == zweiterNovember)
}

@Test func r4E8MonatNurMitSparplanVerstossHatKeinenHandelstag() {
    let staende = sparplanMitVerlust(mitEigenemTrade: false)
    #expect(staende.map(\.tag) == [sechzehnter, zweiterNovember])
    #expect(Regelpruefung.letzterHandelstag(staende, wo: imOktober) == nil)
    #expect(Regelpruefung.letzterHandelstag(staende)?.tag == zweiterNovember)
    #expect(Regelpruefung.letzterHandelstag([]) == nil)
}

/// Eine offene Position allein macht ihren Eröffnungstag zum Handelstag, wie bisher.
@Test func r4E8OffenePositionAlleinIstHandelstag() {
    let bildung = Positionsbildung.bilde([buchung("KA", "2026-10-15T08:00:00Z", .buy, menge: 1, preis: 100, name: "A")])
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: Handelsregeln(maxTradesJeTag: 3), zeitzone: berlin,
                                             offene: offene(bildung), jetzt: zeit("2026-10-16T00:00:00Z"))
    #expect(staende.map(\.tag) == [fuenfzehnter])
    #expect(staende.map(\.handelstag) == [true])
    #expect(Regelpruefung.letzterHandelstag(staende)?.trades == 1)
}
