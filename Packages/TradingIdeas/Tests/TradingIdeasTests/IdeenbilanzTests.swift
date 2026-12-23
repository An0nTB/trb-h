import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Die Ideen und ihre Ergebnisse stehen in Bilanzhilfen.swift.

@Test func bilanzZaehltAusgaengeUndRechnetInRNachKosten() {
    let ideen = (0..<6).map { idee($0) }
    let halb = H.d("0.5")
    let ausgaenge = [ergebnis(ideen[0], r: 2, kosten: halb),          // +10 Punkte: 1,9 R, umgekehrt −2,1 R
                     ergebnis(ideen[1], r: -1, kosten: halb),         // −5 Punkte: −1,1 R, umgekehrt 0,9 R
                     ergebnis(ideen[2], r: H.d("0.05"), kosten: halb), // +0,25 Punkte: −0,05 R, umgekehrt −0,15 R
                     ohneTrade(ideen[3]), ohneTrade(ideen[4], .uebersprungen)]
    let bilanz = Ideenbilanz.berechne(ideen: ideen, aufloesungen: ausgaenge, heute: H.handelstag)
    var erwartet = Ideenbilanz.Gruppe()
    erwartet.ideen = 6
    erwartet.offen = 1
    erwartet.nichtAusgeloest = 1
    erwartet.uebersprungen = 1
    erwartet.ausgeloest = 3
    // Ein Gewinn vor Kosten, der die Kosten nicht deckt, ist kein Treffer.
    erwartet.treffer = 1
    erwartet.summeR = H.d("0.75")
    erwartet.summeRUmgekehrt = H.d("-1.35")
    #expect(bilanz.gesamt == erwartet)
    #expect(bilanz.gesamt.aufgeloest == 5)
    #expect(bilanz.gesamt.anteilAusgeloest == H.d("0.6"))
    #expect(bilanz.gesamt.trefferquote == Decimal(1) / Decimal(3))
    #expect(bilanz.gesamt.erwartungswert == H.d("0.25"))
    #expect(bilanz.gesamt.erwartungswertUmgekehrt == H.d("-0.45"))
    #expect(bilanz.probe == Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 3, erwartungswert: H.d("0.25"),
                                                    konfidenz: .offen))
}

@Test func ergebnisVonGenauNullIstKeinTreffer() {
    // 0,5 Punkte Gewinn, 0,5 Punkte Kosten: null nach Kosten. Das ist kein Gewinn.
    let a = idee(0)
    let bilanz = Ideenbilanz.berechne(ideen: [a], aufloesungen: [ergebnis(a, r: H.d("0.1"), kosten: H.d("0.5"))],
                                      heute: H.handelstag)
    #expect(bilanz.gesamt.ausgeloest == 1)
    #expect(bilanz.gesamt.summeR == 0)
    #expect(bilanz.gesamt.treffer == 0)
    #expect(bilanz.gesamt.trefferquote == 0)
    #expect(bilanz.gesamt.erwartungswert == 0)
}

@Test func leereBilanzHatKeineAnteile() {
    let bilanz = Ideenbilanz.berechne(ideen: [], aufloesungen: [], heute: H.handelstag)
    #expect(bilanz.gesamt == Ideenbilanz.Gruppe())
    #expect(bilanz.gesamt.anteilAusgeloest == nil)
    #expect(bilanz.gesamt.trefferquote == nil)
    #expect(bilanz.gesamt.erwartungswert == nil)
    #expect(bilanz.gesamt.erwartungswertUmgekehrt == nil)
    #expect(bilanz.jeKlasse.isEmpty)
    #expect(bilanz.jeQuelle.isEmpty)
    #expect(bilanz.probe == Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 0, erwartungswert: nil, konfidenz: .offen))
    // Nur nicht ausgelöste Ideen: ein Anteil, aber kein Erwartungswert.
    let ohne = reihe([nil, nil])
    let nurVerfallen = Ideenbilanz.berechne(ideen: ohne.ideen, aufloesungen: ohne.ausgaenge, heute: H.handelstag)
    #expect(nurVerfallen.gesamt.anteilAusgeloest == 0)
    #expect(nurVerfallen.gesamt.erwartungswert == nil)
}

@Test func bilanzTeiltNachKlasseWertKonfidenzHorizontUndQuelle() {
    let index = H.idee(id: "2026-12-28-TESTINDEX-1", konfidenz: .hoch)
    let indexZwei = H.idee(id: "2026-12-28-TESTINDEX-2", horizont: .folgetag, konfidenz: .niedrig)
    let aktie = H.idee(id: "2026-12-28-TESTWERT-1", symbol: "TESTWERT", klasse: .aktie, konfidenz: .hoch)
    let krypto = H.idee(id: "2026-12-28-TESTCOIN/EUR-1", symbol: "TESTCOIN/EUR", klasse: .krypto, horizont: .folgetag)
    let ausgaenge = [ergebnis(index, r: 2), ergebnis(indexZwei, r: -1, quelle: .hand),
                     ergebnis(aktie, r: 1, quelle: .naeherung), ohneTrade(krypto, quelle: .hand)]
    let offen = H.idee(id: "2026-12-28-TESTETF-1", symbol: "TESTETF", klasse: .sonstiges)
    let bilanz = Ideenbilanz.berechne(ideen: [index, indexZwei, aktie, krypto, offen], aufloesungen: ausgaenge,
                                      heute: H.handelstag)
    #expect(bilanz.gesamt.ideen == 5)
    #expect(bilanz.gesamt.ausgeloest == 3)
    #expect(bilanz.gesamt.summeR == 2)
    #expect(Set(bilanz.jeKlasse.keys) == [.index, .aktie, .krypto, .sonstiges])
    #expect(bilanz.jeKlasse[.index]?.ideen == 2)
    #expect(bilanz.jeKlasse[.index]?.summeR == 1)
    #expect(bilanz.jeKlasse[.index]?.treffer == 1)
    #expect(bilanz.jeKlasse[.aktie]?.erwartungswert == 1)
    #expect(bilanz.jeKlasse[.krypto]?.nichtAusgeloest == 1)
    #expect(bilanz.jeKlasse[.sonstiges]?.offen == 1)
    #expect(Set(bilanz.jeSymbol.keys) == ["TESTINDEX", "TESTWERT", "TESTCOIN/EUR", "TESTETF"])
    #expect(bilanz.jeSymbol["TESTINDEX"]?.ausgeloest == 2)
    #expect(bilanz.jeSymbol["TESTCOIN/EUR"]?.ausgeloest == 0)
    #expect(bilanz.jeKonfidenz[.hoch]?.summeR == 3)
    #expect(bilanz.jeKonfidenz[.hoch]?.ideen == 2)
    #expect(bilanz.jeKonfidenz[.mittel]?.ideen == 2)
    #expect(bilanz.jeKonfidenz[.mittel]?.ausgeloest == 0)
    #expect(bilanz.jeKonfidenz[.niedrig]?.erwartungswert == -1)
    #expect(bilanz.jeHorizont[.heute]?.ideen == 3)
    #expect(bilanz.jeHorizont[.heute]?.summeR == 3)
    #expect(bilanz.jeHorizont[.folgetag]?.ideen == 2)
    #expect(bilanz.jeHorizont[.folgetag]?.summeR == -1)
    // Nach Quelle stehen nur aufgelöste Ideen: Die offene fehlt.
    #expect(bilanz.jeQuelle.values.map(\.ideen).reduce(0, +) == 4)
    #expect(bilanz.jeQuelle[.kerzen]?.summeR == 2)
    #expect(bilanz.jeQuelle[.naeherung]?.summeR == 1)
    #expect(bilanz.jeQuelle[.hand]?.ideen == 2)
    #expect(bilanz.jeQuelle[.hand]?.ausgeloest == 1)
    #expect(bilanz.jeQuelle[.hand]?.nichtAusgeloest == 1)
    #expect(bilanz.jeQuelle[.hand]?.offen == 0)
}

@Test func jeIdeeZaehltEineAufloesungUndZwarDieLetzte() {
    let a = idee(0)
    let b = idee(1)
    // Erst "nicht ausgelöst", später von Hand als Ziel nachgetragen: Die letzte Auflösung gilt.
    let bilanz = Ideenbilanz.berechne(ideen: [a, b, a],
                                      aufloesungen: [ohneTrade(a), ergebnis(b, r: -1), ergebnis(a, r: 2, quelle: .hand),
                                                     ergebnis(idee(7), r: 50)],
                                      heute: H.handelstag)
    // Die doppelte Idee zählt einmal, die Auflösung ohne Idee gar nicht.
    #expect(bilanz.gesamt.ideen == 2)
    #expect(bilanz.gesamt.nichtAusgeloest == 0)
    #expect(bilanz.gesamt.ausgeloest == 2)
    #expect(bilanz.gesamt.summeR == 1)
    #expect(bilanz.jeQuelle[.hand]?.summeR == 2)
    #expect(bilanz.jeQuelle[.kerzen]?.summeR == -1)
    #expect(bilanz.probe.ausgeloest == 2)
}

@Test func ausgeloesteAufloesungOhneKurseGiltAlsOffen() {
    let a = idee(0)
    let b = idee(1)
    let ohneKurse = Ideenaufloesung(ideeID: a.id, ausgang: .ziel, quelle: .hand, richtung: .long, risiko: 5, kosten: 0)
    let ohneRisiko = Ideenaufloesung(ideeID: b.id, ausgang: .stop, quelle: .kerzen, richtung: .long, risiko: 0,
                                     kosten: 0, einstieg: 1005, ausstieg: 1000)
    #expect(ohneKurse.rNachKosten == nil)
    #expect(ohneRisiko.rNachKosten == nil)
    let bilanz = Ideenbilanz.berechne(ideen: [a, b], aufloesungen: [ohneKurse, ohneRisiko], heute: H.handelstag)
    #expect(bilanz.gesamt.ideen == 2)
    #expect(bilanz.gesamt.offen == 2)
    #expect(bilanz.gesamt.ausgeloest == 0)
    #expect(bilanz.jeQuelle.isEmpty)
    #expect(bilanz.probe.ausgeloest == 0)
}
