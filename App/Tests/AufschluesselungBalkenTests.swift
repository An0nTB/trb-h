import CoreGraphics
import Testing
@testable import Trading_Buddy

/// Karte „Aufschlüsselung“ (Tim 28.12.2026, Doc 02 Nr. 120): Der Balken zum Netto steht in der Zeile seiner Gruppe,
/// an einer Nulllinie, die für alle Zeilen an derselben Stelle liegt. Geprüft wird die Rechnung der Lage
/// (`Balkenspanne`), nicht das Bild. Erfundene Zahlen.
@MainActor @Suite struct AufschluesselungBalkenTests {
    private func nah(_ wert: CGFloat, _ soll: CGFloat) -> Bool { abs(wert - soll) < 0.000_1 }

    /// Gewinne und Verluste: Die Spanne reicht vom größten Verlust bis zum größten Gewinn, die Nulllinie liegt
    /// dazwischen. Gewinn nach rechts, Verlust nach links, beide von derselben Stelle aus.
    @Test func gewinnUndVerlustTeilenSichEineNulllinie() {
        let spanne = Balkenspanne([-50, 100, 20])
        #expect(spanne.von == -50)
        #expect(spanne.bis == 100)
        #expect(nah(CGFloat(spanne.null), 1.0 / 3.0))
        let gewinn = spanne.balken(100, platz: 300)
        #expect(nah(gewinn.beginn, 100))
        #expect(nah(gewinn.laenge, 200))
        let verlust = spanne.balken(-50, platz: 300)
        #expect(nah(verlust.beginn, 0))
        #expect(nah(verlust.laenge, 100))
        let klein = spanne.balken(20, platz: 300)
        #expect(nah(klein.beginn, 100))
        #expect(nah(klein.laenge, 40))
        // Ein halb so großer Verlust endet an der Nulllinie und ist halb so lang.
        let halb = spanne.balken(-25, platz: 300)
        #expect(nah(halb.beginn, 50))
        #expect(nah(halb.laenge, 50))
    }

    /// Nur Gewinne: Die Nulllinie liegt am linken Rand. Nur Verluste: am rechten, die Balken wachsen nach links.
    @Test func nurEineSeite() {
        let gewinne = Balkenspanne([10, 40])
        #expect(gewinne.null == 0)
        let gross = gewinne.balken(40, platz: 200)
        #expect(nah(gross.beginn, 0))
        #expect(nah(gross.laenge, 200))
        let viertel = gewinne.balken(10, platz: 200)
        #expect(nah(viertel.beginn, 0))
        #expect(nah(viertel.laenge, 50))
        let verluste = Balkenspanne([-10, -40])
        #expect(verluste.null == 1)
        let tief = verluste.balken(-40, platz: 200)
        #expect(nah(tief.beginn, 0))
        #expect(nah(tief.laenge, 200))
        let wenig = verluste.balken(-10, platz: 200)
        #expect(nah(wenig.beginn, 150))
        #expect(nah(wenig.laenge, 50))
    }

    /// Null hat keinen Balken, steht aber an der Nulllinie. Sind alle Werte null oder fehlen sie, liegt die Linie
    /// in der Mitte und kein Balken hat eine Länge.
    @Test func nullUndLeereTabelle() {
        let spanne = Balkenspanne([-50, 100, 0])
        let null = spanne.balken(0, platz: 300)
        #expect(nah(null.beginn, 100))
        #expect(null.laenge == 0)
        for werte: [Double] in [[], [0, 0]] {
            let leer = Balkenspanne(werte)
            #expect(leer.null == 0.5)
            #expect(leer.balken(0, platz: 300) == Balkenlage(beginn: 150, laenge: 0))
            #expect(leer.balken(5, platz: 300).laenge == 0)
        }
    }

    /// Ein sehr kleiner Wert neben einem großen bleibt mit zwei Punkten sichtbar, auf seiner Seite der Nulllinie.
    @Test func kleinerWertBleibtSichtbar() {
        let spanne = Balkenspanne([-1, 1000])
        let gewinn = spanne.balken(1, platz: 500)
        #expect(nah(gewinn.laenge, 2))
        let verlust = spanne.balken(-1, platz: 500)
        #expect(verlust.beginn >= 0)
        #expect(verlust.laenge > 0)
        #expect(nah(verlust.beginn + verlust.laenge, 500 * CGFloat(spanne.null)))
    }

    /// Kein Balken ragt über seine Fläche hinaus, auch nicht mit der Mindestlänge am Rand, ohne Platz oder mit
    /// einem Wert außerhalb der Spanne. Werte ohne Zahl zählen bei der Spanne nicht mit.
    @Test func balkenBleibtInSeinerFlaeche() {
        let schief = Balkenspanne([-0.001, 1000])
        let amRand = schief.balken(-0.001, platz: 300)
        #expect(amRand.beginn >= 0)
        #expect(amRand.beginn + amRand.laenge <= 300)
        let ausserhalb = Balkenspanne([-10, 10]).balken(500, platz: 300)
        #expect(nah(ausserhalb.beginn, 150))
        #expect(nah(ausserhalb.laenge, 150))
        let ohnePlatz = Balkenspanne([-10, 10]).balken(10, platz: 0)
        #expect(ohnePlatz == Balkenlage(beginn: 0, laenge: 0))
        let mitUnsinn = Balkenspanne([.nan, .infinity, 5, -2])
        #expect(mitUnsinn.von == -2)
        #expect(mitUnsinn.bis == 5)
        #expect(mitUnsinn.balken(.nan, platz: 300).laenge == 0)
    }
}
