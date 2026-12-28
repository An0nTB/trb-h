import CoreGraphics
import Foundation
import Testing
@testable import Trading_Buddy

/// Balken der Auswertung (Tim 28.12.2026, Doc 02 Nr. 121): Der Balken steht unter dem Namen seiner Gruppe und folgt
/// der gewählten Kennzahl, Netto oder Ø R. Geprüft wird, welche Zahl in den Balken geht (`Balkenmass.zahl`) und wo
/// er damit liegt (`Balkenspanne`), nicht das Bild. Erfundene Zahlen.
@MainActor @Suite struct ErgebnisBalkenTests {
    private func nah(_ wert: CGFloat, _ soll: CGFloat) -> Bool { abs(wert - soll) < 0.000_1 }

    private func gruppe(_ name: String, netto: Decimal, r: Decimal?) -> Balkenwert {
        Balkenwert(id: name, name: name, netto: netto, anzahl: 3, durchschnittR: r, tradeIDs: [])
    }

    /// Eine Gruppe im Geld im Plus und in R im Minus, die andere umgekehrt: Mit dem Umschalter wechselt jeder Balken
    /// die Seite. Vor dem Umbau zeichnete das Diagramm den Wert; jetzt muss dieselbe Zahl in die Spanne gehen.
    @Test func balkenFolgtDerGewaehltenKennzahl() {
        let a = gruppe("A", netto: 100, r: Decimal(string: "-0.5"))
        let b = gruppe("B", netto: -40, r: 1)

        let geld = Balkenspanne([a, b].map { Balkenmass.netto.zahl($0) })
        #expect(geld.von == -40)
        #expect(geld.bis == 100)
        let geldA = geld.balken(Balkenmass.netto.zahl(a), platz: 280)
        #expect(nah(geldA.beginn, 80))
        #expect(nah(geldA.laenge, 200))
        let geldB = geld.balken(Balkenmass.netto.zahl(b), platz: 280)
        #expect(nah(geldB.beginn, 0))
        #expect(nah(geldB.laenge, 80))

        let inR = Balkenspanne([a, b].map { Balkenmass.r.zahl($0) })
        #expect(inR.von == -0.5)
        #expect(inR.bis == 1)
        let rA = inR.balken(Balkenmass.r.zahl(a), platz: 300)
        #expect(nah(rA.beginn, 0))
        #expect(nah(rA.laenge, 100))
        let rB = inR.balken(Balkenmass.r.zahl(b), platz: 300)
        #expect(nah(rB.beginn, 100))
        #expect(nah(rB.laenge, 200))
    }

    /// Eine Gruppe ohne R-Wert (kein Trade mit geplantem Risiko) bekommt bei Ø R keinen Balken, auch wenn sie im Geld
    /// im Plus steht. Bei Netto hat sie ihren Balken.
    @Test func ohneRWertKeinBalken() {
        let ohne = gruppe("ohne", netto: 50, r: nil)
        let mit = gruppe("mit", netto: 20, r: Decimal(string: "0.5"))

        #expect(Balkenmass.r.zahl(ohne) == 0)
        let inR = Balkenspanne([ohne, mit].map { Balkenmass.r.zahl($0) })
        #expect(inR.von == 0)
        #expect(inR.bis == 0.5)
        let rOhne = inR.balken(Balkenmass.r.zahl(ohne), platz: 200)
        #expect(rOhne.laenge == 0)
        let rMit = inR.balken(Balkenmass.r.zahl(mit), platz: 200)
        #expect(nah(rMit.laenge, 200))

        #expect(Balkenmass.netto.zahl(ohne) == 50)
        let geld = Balkenspanne([ohne, mit].map { Balkenmass.netto.zahl($0) })
        let geldOhne = geld.balken(Balkenmass.netto.zahl(ohne), platz: 200)
        #expect(nah(geldOhne.laenge, 200))
        let geldMit = geld.balken(Balkenmass.netto.zahl(mit), platz: 200)
        #expect(nah(geldMit.laenge, 80))
    }

    /// Hat keine Gruppe einen R-Wert, gibt es keine Spanne: kein Balken, keine Teilung durch null, die Nulllinie
    /// steht in der Mitte.
    @Test func keineGruppeMitRWert() {
        let gruppen = [gruppe("eins", netto: 30, r: nil), gruppe("zwei", netto: -10, r: nil)]
        let inR = Balkenspanne(gruppen.map { Balkenmass.r.zahl($0) })
        #expect(inR.von == 0)
        #expect(inR.bis == 0)
        #expect(inR.null == 0.5)
        for eintrag in gruppen {
            let lage = inR.balken(Balkenmass.r.zahl(eintrag), platz: 240)
            #expect(lage.laenge == 0)
            #expect(nah(lage.beginn, 120))
        }
    }
}
