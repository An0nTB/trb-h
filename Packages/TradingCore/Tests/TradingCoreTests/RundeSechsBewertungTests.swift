import Foundation
import Testing
@testable import TradingCore

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 5 (Vermutung zu B2): Die laufende Bewertung eines Tickets nimmt
/// nur einen positiven Wert je Kurspunkt aus dem Auszug. Nur erfundene Daten.

private func d(_ text: String) -> Decimal { Decimal(string: text)! }

private func offen(_ seite: Side, einstieg: String, aktuell: String, profit: String, stop: String? = nil) -> OpenPosition {
    OpenPosition(ticket: "TEST-1", rohzeile: [], side: seite, lots: 1, symbol: "testindex",
                 openTime: Date(timeIntervalSince1970: 0), openPrice: d(einstieg), stopLoss: stop.map(d),
                 currentPrice: d(aktuell), commission: d("-1"), swap: 0, profit: d(profit))
}

/// Kauf, Kurs 10 über dem Einstieg, Ergebnis laut Auszug −20: Der Auszug widerspricht sich. Vorher ergab das −2
/// je Punkt, und ein Kurs von 120 stand mit −40 da. Jetzt gibt es keinen Wert je Punkt und kein Ergebnis.
@Test func r6B2ErgebnisGegenDieKursbewegungBewertetNicht() {
    let kauf = OffeneBewertung.bewerte(offen(.buy, einstieg: "100", aktuell: "110", profit: "-20"), kurs: 120)
    #expect(kauf.wertJePunkt == nil)
    #expect(kauf.brutto == nil)
    #expect(kauf.netto == nil)
    #expect(kauf.unsicher == false)
    #expect(kauf.kosten == -1)
    // Verkauf, Kurs gestiegen, Ergebnis positiv: ebenso.
    let verkauf = OffeneBewertung.bewerte(offen(.sell, einstieg: "100", aktuell: "110", profit: "20"), kurs: 90)
    #expect(verkauf.wertJePunkt == nil)
    #expect(verkauf.netto == nil)
}

/// Kurs bewegt, Ergebnis 0 (etwa auf Cent gerundet): Vorher 0 je Punkt und zu jedem Kurs ein Ergebnis von 0.
@Test func r6B2ErgebnisNullBewertetNicht() {
    let e = OffeneBewertung.bewerte(offen(.buy, einstieg: "100", aktuell: "110", profit: "0"), kurs: 150)
    #expect(e.wertJePunkt == nil)
    #expect(e.brutto == nil)
    #expect(e.unsicher == false)
}

/// Kontrolle: Ein Verlust im Auszug bei gefallenem Kurs ist ein positiver Wert je Punkt und bewertet wie bisher.
/// 100 → 90 bei −20: 2 je Punkt. Kurs 105: +10, mit Kosten 9.
@Test func r6B2VerlustMitDerKursbewegungBewertetWeiter() {
    let e = OffeneBewertung.bewerte(offen(.buy, einstieg: "100", aktuell: "90", profit: "-20"), kurs: 105)
    #expect(e.wertJePunkt == 2)
    #expect(e.brutto == 10)
    #expect(e.netto == 9)
    let verkauf = OffeneBewertung.bewerte(offen(.sell, einstieg: "100", aktuell: "90", profit: "20"), kurs: 95)
    #expect(verkauf.wertJePunkt == 2)
    #expect(verkauf.brutto == 10)
}

/// Kontrolle: Das Risiko bis zum Stop nimmt denselben Wert je Punkt und war schon vorher 0 ohne brauchbaren Wert.
@Test func r6B2StopRisikoWieBisher() {
    #expect(OffenerTrade.stopRisiko(offen(.buy, einstieg: "100", aktuell: "110", profit: "-20", stop: "95")) == 0)
    #expect(OffenerTrade.stopRisiko(offen(.buy, einstieg: "100", aktuell: "90", profit: "-20", stop: "95")) == 10)
}
