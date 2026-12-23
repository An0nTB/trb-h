import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

@Test func aufloesungVonHand() throws {
    let idee = H.idee()
    let um = H.zeit(22, 5)
    let nicht = try #require(Ideenaufloesung.vonHand(idee, .nichtAusgeloest, kosten: 1, um: um))
    #expect(nicht == Ideenaufloesung(ideeID: idee.id, ausgang: .nichtAusgeloest, quelle: .hand, richtung: .long,
                                     risiko: 5, kosten: 1, beendetUm: um))
    let stop = try #require(Ideenaufloesung.vonHand(idee, .stop, kosten: 1, um: um))
    #expect(stop == Ideenaufloesung(ideeID: idee.id, ausgang: .stop, quelle: .hand, richtung: .long, risiko: 5,
                                    kosten: 1, einstieg: 1005, ausstieg: 1000, beendetUm: um))
    #expect(stop.rNachKosten == H.d("-1.2"))
    let ziel = try #require(Ideenaufloesung.vonHand(idee, .ziel, kosten: 1, um: um))
    #expect(ziel.ausgang == .ziel)
    #expect(ziel.rNachKosten == H.d("1.8"))
    let schluss = try #require(Ideenaufloesung.vonHand(idee, .schluss(kurs: 1010), kosten: 0, um: um))
    #expect(schluss.ausgang == .schluss)
    #expect(schluss.ausstieg == 1010)
    #expect(schluss.rVorKosten == 1)
    // Ein Schlusskurs am Stop oder dahinter ist ein Stop, einer am Ziel oder dahinter ein Ziel.
    for (kurs, ausgang, ausstieg) in [(Decimal(1000), Ideenaufloesung.Ausgang.stop, Decimal(1000)), (999, .stop, 1000),
                                      (1015, .ziel, 1015), (1020, .ziel, 1015)] {
        let ergebnis = try #require(Ideenaufloesung.vonHand(idee, .schluss(kurs: kurs), kosten: 0, um: um))
        #expect(ergebnis.ausgang == ausgang)
        #expect(ergebnis.ausstieg == ausstieg)
    }
    #expect(Ideenaufloesung.vonHand(idee, .schluss(kurs: 0), kosten: 0, um: um) == nil)
    // Short: Schluss unter dem Auslöser ist Gewinn.
    let short = H.idee(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    let shortSchluss = try #require(Ideenaufloesung.vonHand(short, .schluss(kurs: 990), kosten: 0, um: um))
    #expect(shortSchluss.ausgang == .schluss)
    #expect(shortSchluss.rVorKosten == 1)
    #expect(try #require(Ideenaufloesung.vonHand(short, .schluss(kurs: 1001), kosten: 0, um: um)).ausgang == .stop)
    #expect(try #require(Ideenaufloesung.vonHand(short, .schluss(kurs: 985), kosten: 0, um: um)).ausgang == .ziel)
}
