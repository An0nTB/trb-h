import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Helfer für IdeenbilanzTests und IdeenprobeTests.
// Alle Ideen: Long zum Auslöser 1005, Stop 1000, also 1 R = 5 Punkte. Ergebnisse stehen in R vor Kosten.

private let weltzeit = TimeZone(secondsFromGMT: 0)!

/// Kalendertag `nr` Tage nach `ab`. Tag 93 nach dem 28.12.2026 ist der Stichtag 31.03.2027.
func tag(_ nr: Int, ab: Journaltag = H.handelstag) -> Journaltag {
    Journaltag(ab.beginn(in: weltzeit).addingTimeInterval(TimeInterval(nr) * 86_400), zeitzone: weltzeit)
}

/// Idee am Tag `nr` nach `ab`, mit der Kennung dieses Tages.
func idee(_ nr: Int, ab: Journaltag = H.handelstag, konfidenz: Konfidenz = .mittel) -> Handelsidee {
    let handelstag = tag(nr, ab: ab)
    return H.idee(id: "\(handelstag.description)-TESTINDEX-1", handelstag: handelstag, konfidenz: konfidenz)
}

/// Ausgelöste Idee mit dem Ergebnis `r` vor Kosten, Einstieg zum Auslöser.
func ergebnis(_ idee: Handelsidee, r: Decimal, kosten: Decimal = 0,
              quelle: Ideenaufloesung.Quelle = .kerzen) -> Ideenaufloesung {
    let ausstieg = idee.ausloeser + r * idee.risiko * idee.richtung.vorzeichen
    let ausgang: Ideenaufloesung.Ausgang = r >= 2 ? .ziel : (r <= -1 ? .stop : .schluss)
    return Ideenaufloesung(ideeID: idee.id, ausgang: ausgang, quelle: quelle, richtung: idee.richtung,
                           risiko: idee.risiko, kosten: kosten, einstieg: idee.ausloeser, ausstieg: ausstieg)
}

func ohneTrade(_ idee: Handelsidee, _ ausgang: Ideenaufloesung.Ausgang = .nichtAusgeloest,
               quelle: Ideenaufloesung.Quelle = .kerzen) -> Ideenaufloesung {
    Ideenaufloesung(ideeID: idee.id, ausgang: ausgang, quelle: quelle, richtung: idee.richtung, risiko: idee.risiko,
                    kosten: 0)
}

/// Je Tag eine Idee: `werte[i]` ist ihr Ergebnis in R, `nil` heißt nicht ausgelöst.
func reihe(_ werte: [Decimal?], ab: Journaltag = H.handelstag,
           konfidenz: (Int) -> Konfidenz = { _ in .mittel }) -> (ideen: [Handelsidee], ausgaenge: [Ideenaufloesung]) {
    let ideen = werte.indices.map { idee($0, ab: ab, konfidenz: konfidenz($0)) }
    let ausgaenge = zip(ideen, werte).map { idee, r in r.map { ergebnis(idee, r: $0) } ?? ohneTrade(idee) }
    return (ideen, ausgaenge)
}

func urteil(_ reihen: [(ideen: [Handelsidee], ausgaenge: [Ideenaufloesung])], heute: Journaltag,
            probe: Ideenbilanz.Probe = Ideenbilanz.Probe()) -> Ideenbilanz.Probeurteil {
    Ideenbilanz.berechne(ideen: reihen.flatMap(\.ideen), aufloesungen: reihen.flatMap(\.ausgaenge), heute: heute,
                         probe: probe).probe
}

/// `anzahl` Ergebnisse, abwechselnd `gerade` und `ungerade`.
func wechsel(_ anzahl: Int, _ gerade: Decimal, _ ungerade: Decimal) -> [Decimal?] {
    (0..<anzahl).map { $0.isMultiple(of: 2) ? gerade : ungerade }
}
