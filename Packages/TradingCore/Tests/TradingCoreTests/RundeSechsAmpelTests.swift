import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 4 (G3; Tim 27.12.2026, Doc 02 Nr. 108): Offen ist
/// zu einem Zeitpunkt nur, was bis dahin eröffnet hat. Anzahl, Verstöße und Risikosumme der Ampel gelten für
/// denselben Zeitpunkt. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!

/// Zwei offene Hand-Trades in verschiedenen Werten: A um 09:00 mit Risiko 20, B versehentlich um 14:00 mit Risiko
/// 60. Grenzen: eine Position, 70 offenes Risiko.
private let a = OffenerTrade(id: "A", openTime: zeit("2026-10-15T09:00:00"), risiko: 20)
private let b = OffenerTrade(id: "B", openTime: zeit("2026-10-15T14:00:00"), risiko: 60)

/// Um 12:00 zählt A allein: eine Position, Risiko 20. Vorher zählte B schon mit: „2 von 1“.
@Test func r6G3EinstiegInDerZukunftIstNochNichtOffen() {
    let mittag = zeit("2026-10-15T12:00:00")
    let offen: [String] = Regelpruefung.jetztOffen([a, b], zeitzone: utc, jetzt: mittag).map(\.id)
    #expect(offen == ["A"])
    #expect(OffenerTrade.positionen(Regelpruefung.jetztOffen([a, b], zeitzone: utc, jetzt: mittag)) == 1)
    #expect(Regelpruefung.offenesRisiko([], offene: [a, b], zeitzone: utc, jetzt: mittag) == 20)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: [a, b], zeitzone: utc, jetzt: mittag) == 0)
}

/// Ab 14:00 zählt B: zwei Positionen, Risiko 80. Genau um 14:00 ist B schon offen.
@Test func r6G3AbDemEinstiegZaehltDiePosition() {
    for jetzt in [zeit("2026-10-15T14:00:00"), zeit("2026-10-15T15:00:00")] {
        let offen: [String] = Regelpruefung.jetztOffen([a, b], zeitzone: utc, jetzt: jetzt).map(\.id)
        #expect(offen == ["A", "B"])
        #expect(Regelpruefung.offenesRisiko([], offene: [a, b], zeitzone: utc, jetzt: jetzt) == 80)
    }
    #expect(Regelpruefung.jetztOffen([a, b], zeitzone: utc, jetzt: zeit("2026-10-15T08:00:00")).isEmpty)
    #expect(Regelpruefung.jetztOffen([], zeitzone: utc, jetzt: zeit("2026-10-15T08:00:00")).isEmpty)
}

/// Die Prüfung meldet am Einstieg von B erst, wenn seine Zeit da ist (Tim 28.12.2026, Doc 02 Nr. 115): um 12:00
/// nichts, um 15:00 beide Verstöße. Bis zum Paket „Bewertung und Zählung“ meldete sie B schon um 12:00, und nur die
/// Ampel ließ den Verstoß weg.
@Test func r6G3VerstoesseNurAnJetztOffenenPositionen() {
    let regeln = Handelsregeln(maxOffenePositionen: 1, maxOffenesRisiko: 70)
    let mittag = zeit("2026-10-15T12:00:00"), spaeter = zeit("2026-10-15T15:00:00")
    let umZwoelf = Regelpruefung.pruefe([], regeln: regeln, zeitzone: utc, offene: [a, b], jetzt: mittag)
    #expect(umZwoelf.isEmpty)
    let umDrei = Regelpruefung.pruefe([], regeln: regeln, zeitzone: utc, offene: [a, b], jetzt: spaeter)
    let anB: Set<Regelverstoss.Art> = Set(umDrei.filter { $0.trade == "B" }.map(\.art))
    #expect(anB == [.offenePositionen, .offenesRisiko])
    #expect(!umDrei.contains { $0.trade == "A" })
    let dannOffen = Set(Regelpruefung.jetztOffen([a, b], zeitzone: utc, jetzt: spaeter).map(\.id))
    #expect(umDrei.filter { dannOffen.contains($0.trade) }.count == 2)
}

/// Westlich von UTC steht ein Kauf nur mit Datum am Tagesbeginn des Nutzers (07:00 UTC). Wie beim offenen Risiko
/// zählt eine Buchung des Tags, der in UTC läuft, schon vorher: Was gebucht ist, liegt hinter jetzt. Eine Buchung
/// vom Folgetag zählt nicht.
@Test func r6G3KaufNurMitDatumWieBeimOffenenRisiko() {
    let heute = OffenerTrade(id: "H", openTime: zeit("2026-10-15T00:00:00"), nurDatum: true, risiko: 30)
    let morgen = OffenerTrade(id: "M", openTime: zeit("2026-10-16T00:00:00"), nurDatum: true, risiko: 40)
    let jetzt = zeit("2026-10-15T02:00:00")
    let offen: [String] = Regelpruefung.jetztOffen([heute, morgen], zeitzone: phoenix, jetzt: jetzt).map(\.id)
    #expect(offen == ["H"])
    #expect(Regelpruefung.offenesRisiko([], offene: [heute, morgen], zeitzone: phoenix, jetzt: jetzt) == 30)
    let inUTC: [String] = Regelpruefung.jetztOffen([heute, morgen], zeitzone: utc, jetzt: jetzt).map(\.id)
    #expect(inUTC == ["H"])
}

/// Westlich von UTC am Abend (Durchsicht zu Paket 4): Nutzer in UTC−7, es ist 18:00 (01:00 UTC am 16.10.). A ist
/// seit 09:00 offen, B trägt den Einstieg 22:00 desselben Abends (05:00 UTC), H ist ein Kauf nur mit Datum vom
/// 16.10., der in UTC schon läuft. Offen sind A und H mit zusammen 50; B zählt erst ab 22:00. Vorher galt für alle
/// die Stelle der Buchungen mit Datum (Mitternacht des Nutzers), und B zählte schon mit.
@Test func r6G3AbendsWestlichVonUTCZaehltDieUhr() {
    let frueh = OffenerTrade(id: "A", openTime: zeit("2026-10-15T16:00:00"), risiko: 20)
    let abends = OffenerTrade(id: "B", openTime: zeit("2026-10-16T05:00:00"), risiko: 60)
    let gebucht = OffenerTrade(id: "H", openTime: zeit("2026-10-16T00:00:00"), nurDatum: true, risiko: 30)
    let alle = [frueh, abends, gebucht]
    let jetzt = zeit("2026-10-16T01:00:00")
    let offen: [String] = Regelpruefung.jetztOffen(alle, zeitzone: phoenix, jetzt: jetzt).map(\.id)
    #expect(offen == ["A", "H"])
    #expect(Regelpruefung.offenesRisiko([], offene: alle, zeitzone: phoenix, jetzt: jetzt) == 50)
    #expect(Regelpruefung.offeneOhneRisiko([], offene: alle, zeitzone: phoenix, jetzt: jetzt) == 0)
    // Ab 22:00 des Nutzers zählt auch B.
    let nacht = zeit("2026-10-16T05:00:00")
    let dann: [String] = Regelpruefung.jetztOffen(alle, zeitzone: phoenix, jetzt: nacht).map(\.id)
    #expect(dann == ["A", "B", "H"])
    #expect(Regelpruefung.offenesRisiko([], offene: alle, zeitzone: phoenix, jetzt: nacht) == 110)
}
