import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026 (main befe45a), Paket 6: R und Best-Exit nach dem Währungsangleich.
/// G9: Ein Trade in fremder Währung ohne Stop trägt sein geplantes Risiko (Kontowährung) erst nach dem Angleich;
/// Best-Exit las ihn roh und ließ ihn als „ohne Risiko“ aus. GÜ1: Ein Trade ohne Kursbewegung hat Risiko und
/// Kerzen, nur keinen Kursabstand für 1 R; er bekommt einen eigenen Grund. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func dez(_ text: String) -> Decimal { Decimal(string: text)! }

private func kauf(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, stop: Decimal? = nil,
                  waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: "BEISPIEL-\(id)", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu),
          openPrice: von, closePrice: nach, stopLoss: stop, profit: nach - von, waehrung: waehrung)
}

/// Eine Minutenkerze ab Einstieg: Eröffnung und Tief am Einstieg, Hoch und Schluss am Ausstieg.
private func kerze(_ t: Trade) -> Zeitkerze {
    Zeitkerze(beginn: t.openTime, dauer: 60, open: t.openPrice, high: max(t.openPrice, t.closePrice),
              low: min(t.openPrice, t.closePrice), close: t.closePrice)
}

/// 1,25 USD je Euro am 09.12.2026.
private let kurse = Referenzkurse(kurse: [Journaltag(jahr: 2026, monat: 12, tag: 9)!: ["USD": dez("1.25")]])

/// A: 100 auf 105 EUR mit Stop 95, also 1 R. B: 100 auf 112,50 USD ohne Stop. Beide mit dem Kontoplan 5 EUR.
private let a = kauf("A", "2026-12-09T10:00:00", "2026-12-09T10:01:00", von: 100, nach: 105, stop: 95)
    .mitGeplantemRisiko(5)
private let b = kauf("B", "2026-12-09T16:00:00", "2026-12-09T16:01:00", von: 100, nach: dez("112.5"),
                     waehrung: "USD").mitGeplantemRisiko(5)

// MARK: G9 Fremdwährung mit Kontoplan

/// B bringt 12,50 USD, das sind 10 EUR, gegen 5 EUR Plan also 2 R; 1 R entspricht 5 × 12,50 / 10 = 6,25 USD
/// Kursabstand. Zusammen mit A (1 R) wertet Best-Exit zwei Trades mit 3 R aus.
@Test func r6G9FremdwaehrungMitKontoplanGehtInBestExitEin() throws {
    let roh = [a, b]
    let fuerR = Waehrungsangleich(roh, kontowaehrung: "EUR", kurse: kurse).fuerR(roh)
    #expect(fuerR.map(\.id) == ["A", "B"])
    #expect(fuerR[0] == a)
    #expect(fuerR[1].risk == 5)
    #expect(fuerR[1].rMultiple == 2)
    #expect(fuerR[1].risikoAngenommen)
    #expect(BestExit.abstandEinR(fuerR[1]) == dez("6.25"))
    // Roh stünden 12,50 USD gegen 5 EUR: 2,5 R aus zwei Währungen.
    #expect(b.rMultiple == dez("2.5"))

    let auswertung = BestExitAuswertung(trades: fuerR, kerzenJeTrade: ["A": [kerze(a)], "B": [kerze(b)]],
                                        gleicheWaehrung: false)
    #expect(auswertung.anzahl == 2)
    #expect(auswertung.ohneRisiko == 0 && auswertung.ohneAbstand == 0 && auswertung.ohneKerzen == 0)
    #expect(auswertung.summeTatsaechlichR == 3)
    #expect(auswertung.anzahlRisikoAngenommen == 1)
    // Ziel 2 R liegt bei B auf 112,50 und wird in der Kerze erreicht; bei A (Ziel 110) nicht.
    let zwei = try #require(auswertung.stufen.first { $0.ziel == 2 })
    #expect(zwei.zielErreicht == 1 && zwei.ohneEntscheidung == 1 && zwei.summeR == 3)
}

/// Ohne Kurs am Schlusstag gibt es kein R aus zwei Währungen: Der Plan fällt weg, B zählt als ohne Risiko.
@Test func r6G9OhneKursKeinRAusZweiWaehrungen() {
    let roh = [a, b]
    let fuerR = Waehrungsangleich(roh, kontowaehrung: "EUR", kurse: nil).fuerR(roh)
    #expect(fuerR[0] == a)
    #expect(fuerR[1].id == "B")
    #expect(fuerR[1].risk == nil)
    #expect(fuerR[1].waehrung == "USD")
    let auswertung = BestExitAuswertung(trades: fuerR, kerzenJeTrade: ["A": [kerze(a)], "B": [kerze(b)]],
                                        gleicheWaehrung: false)
    #expect(auswertung.anzahl == 1 && auswertung.ohneRisiko == 1 && auswertung.ohneAbstand == 0)
    #expect(auswertung.summeTatsaechlichR == 1)
}

/// Ein Stop in fremder Währung braucht keinen Kurs: R ist dort ein Verhältnis in einer Währung. Der Trade bleibt
/// roh, mit und ohne Kurs, auch wenn daneben ein Plan steht.
@Test func r6G9StopInFremdwaehrungBleibtRoh() throws {
    let c = kauf("C", "2026-12-09T17:00:00", "2026-12-09T17:01:00", von: 100, nach: 110, stop: 95, waehrung: "USD")
        .mitGeplantemRisiko(5)
    #expect(c.rMultiple == 2)
    let mit = Waehrungsangleich([c], kontowaehrung: "EUR", kurse: kurse)
    #expect(mit.umgerechnet == ["C"])
    #expect(mit.fuerR([c]) == [c])
    // Nach dem Angleich wäre es dasselbe R: Ergebnis und Risiko folgen demselben Kurs.
    #expect(mit.trades.first?.rMultiple == 2)
    let ohne = Waehrungsangleich([c], kontowaehrung: "EUR", kurse: nil)
    #expect(ohne.ohneKursIDs == ["C"])
    #expect(ohne.fuerR([c]) == [c])
    let best = try #require(BestExit(trade: c, kerzen: [kerze(c)]))
    #expect(best.tatsaechlichR == 2 && !best.risikoAngenommen)
}

/// Stop auf der Gewinnseite in fremder Währung: kein Risiko aus dem Stop, also gilt der Plan nach dem Angleich.
/// 10 USD sind 8 EUR, gegen 5 EUR Plan 1,6 R.
@Test func r6G9StopImGewinnNimmtDenPlanNachDemAngleich() {
    let d = kauf("D", "2026-12-09T18:00:00", "2026-12-09T18:01:00", von: 100, nach: 110, stop: 102, waehrung: "USD")
        .mitGeplantemRisiko(5)
    #expect(d.stopRisiko == nil)
    let fuerR = Waehrungsangleich([d], kontowaehrung: "EUR", kurse: kurse).fuerR([d])
    #expect(fuerR.first?.rMultiple == dez("1.6"))
    #expect(fuerR.first?.waehrung == nil)
}

/// Kontowährung und Gleichgesetztes: Ein Trade in Kontowährung bleibt, wie er ist; USDT im USD-Konto rechnet
/// auch ohne Kurse mit seinem Plan (Faktor 1). Trades, die der Angleich nicht kennt, bleiben unverändert, die
/// Reihenfolge ist die der Eingabe.
@Test func r6G9KontowaehrungGleichgesetztesUndReihenfolge() {
    let e = kauf("E", "2026-12-09T10:00:00", "2026-12-09T10:01:00", von: 100, nach: 125, waehrung: "USDT")
        .mitGeplantemRisiko(10)
    let f = kauf("F", "2026-12-09T11:00:00", "2026-12-09T11:01:00", von: 100, nach: 120).mitGeplantemRisiko(10)
    let fremd = kauf("G", "2026-12-09T12:00:00", "2026-12-09T12:01:00", von: 100, nach: 130, waehrung: "CHF")
        .mitGeplantemRisiko(10)
    let angleich = Waehrungsangleich([e, f], kontowaehrung: "USD", kurse: nil)
    let fuerR = angleich.fuerR([fremd, f, e])
    #expect(fuerR.map(\.id) == ["G", "F", "E"])
    #expect(fuerR[0] == fremd)
    #expect(fuerR[1] == f)
    #expect(fuerR[1].rMultiple == 2)
    #expect(fuerR[2].rMultiple == dez("2.5"))
    #expect(angleich.fuerR([]).isEmpty)
}

// MARK: GÜ1 Ohne Kursbewegung

/// A: 100 auf 101 mit Plan 10 (0,1 R, Abstand 10). B: 101 auf 101 mit Plan 10, also ohne Kursbewegung. C: ohne Stop
/// und ohne Plan. Für alle liegen Kerzen vor: 1 ausgewertet, 1 ohne Abstand, 1 ohne Risiko, 0 ohne Kerzen.
@Test func r6GUe1KernZaehltOhneAbstandGetrennt() {
    let x = kauf("X", "2026-10-15T09:00:00", "2026-10-15T09:01:00", von: 100, nach: 101).mitGeplantemRisiko(10)
    let y = kauf("Y", "2026-10-15T09:01:00", "2026-10-15T09:02:00", von: 101, nach: 101).mitGeplantemRisiko(10)
    let z = kauf("Z", "2026-10-15T09:02:00", "2026-10-15T09:03:00", von: 101, nach: 102)
    #expect(BestExit.ausschluss(x) == nil)
    #expect(BestExit.ausschluss(y) == .ohneAbstand)
    #expect(BestExit.ausschluss(z) == .ohneRisiko)
    #expect(y.rMultiple == 0)
    let auswertung = BestExitAuswertung(trades: [x, y, z],
                                        kerzenJeTrade: ["X": [kerze(x)], "Y": [kerze(y)], "Z": [kerze(z)]],
                                        gleicheWaehrung: true)
    #expect(auswertung.anzahl == 1)
    #expect(auswertung.ohneRisiko == 1)
    #expect(auswertung.ohneAbstand == 1)
    #expect(auswertung.ohneKerzen == 0)
    // Ohne Kerze zählt X als ohne Kerzen, Y und Z behalten ihren Grund.
    let ohneKerzen = BestExitAuswertung(trades: [x, y, z], kerzenJeTrade: [:], gleicheWaehrung: true)
    #expect(ohneKerzen.anzahl == 0 && ohneKerzen.ohneKerzen == 1)
    #expect(ohneKerzen.ohneRisiko == 1 && ohneKerzen.ohneAbstand == 1)
}

/// Die Gründe einzeln: Stop auf der Gewinnseite ohne Plan und ein Plan von 0 sind „ohne Risiko“; mit Plan und
/// Kursbewegung ist der Trade auswertbar; mit Plan, Kursbewegung und Kursergebnis 0 fehlt der Abstand.
@Test func r6GUe1GruendeEinzeln() {
    let stopImGewinn = kauf("S", "2026-10-15T09:00:00", "2026-10-15T09:01:00", von: 100, nach: 101, stop: 102)
    #expect(BestExit.ausschluss(stopImGewinn) == .ohneRisiko)
    #expect(BestExit.ausschluss(stopImGewinn.mitGeplantemRisiko(10)) == nil)
    #expect(BestExit.ausschluss(stopImGewinn.mitGeplantemRisiko(0)) == .ohneRisiko)
    var ohneErgebnis = kauf("N", "2026-10-15T09:00:00", "2026-10-15T09:01:00", von: 100, nach: 101)
    ohneErgebnis.profit = 0
    #expect(BestExit.ausschluss(ohneErgebnis.mitGeplantemRisiko(10)) == .ohneAbstand)
    let mitStop = kauf("M", "2026-10-15T09:00:00", "2026-10-15T09:01:00", von: 100, nach: 101, stop: 99)
    #expect(BestExit.ausschluss(mitStop) == nil)
    // Zusammenfassung fertiger Analysen: Der Aufrufer gibt die drei Zähler mit, ohne Angabe sind sie 0.
    let leer = BestExitAuswertung([], gleicheWaehrung: true)
    #expect(leer.ohneRisiko == 0 && leer.ohneAbstand == 0 && leer.ohneKerzen == 0)
    let gezaehlt = BestExitAuswertung([], ohneRisiko: 1, ohneAbstand: 2, ohneKerzen: 3, gleicheWaehrung: true)
    #expect(gezaehlt.ohneRisiko == 1 && gezaehlt.ohneAbstand == 2 && gezaehlt.ohneKerzen == 3)
}
