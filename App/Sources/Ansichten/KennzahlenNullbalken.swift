import SwiftUI

/// Gemeinsame Spanne für die Balken einer Tabelle: vom kleinsten Wert (höchstens null) bis zum größten (mindestens
/// null). Alle Zeilen teilen sich die Spanne; so liegt die Nulllinie in jeder Zeile an derselben Stelle, und die
/// Längen der Balken sind untereinander vergleichbar.
struct Balkenspanne: Equatable {
    /// Kleinster Wert, höchstens null.
    let von: Double
    /// Größter Wert, mindestens null.
    let bis: Double

    /// - Parameter werte: ein Wert je Zeile. Werte ohne Zahl (unendlich, keine Zahl) bleiben außen vor.
    init(_ werte: [Double]) {
        let zahlen = werte.filter { $0.isFinite }
        von = min(0, zahlen.min() ?? 0)
        bis = max(0, zahlen.max() ?? 0)
    }

    /// Stelle der Nulllinie von links als Anteil der Breite, 0 bis 1. Sind alle Werte null, liegt sie in der Mitte.
    var null: Double {
        let breite = bis - von
        guard breite > 0 else { return 0.5 }
        return von < 0 ? -von / breite : 0
    }

    /// Beginn und Länge des Balkens zu `wert` in Punkten: Gewinn von der Nulllinie nach rechts, Verlust nach links.
    /// Ein Wert ungleich null bleibt mit `mindestens` Punkten sichtbar; der Balken ragt nie über den Platz hinaus.
    /// - Parameter platz: Breite der Balkenfläche in Punkten.
    func balken(_ wert: Double, platz: CGFloat, mindestens: CGFloat = 2) -> Balkenlage {
        let nullstelle = max(0, platz) * CGFloat(null)
        let breite = bis - von
        guard platz > 0, breite > 0, wert.isFinite, wert != 0 else { return Balkenlage(beginn: nullstelle, laenge: 0) }
        // So viel Platz liegt auf der Seite des Werts.
        let seite = wert < 0 ? nullstelle : platz - nullstelle
        let laenge = min(seite, max(mindestens, platz * CGFloat(abs(wert) / breite)))
        return Balkenlage(beginn: wert < 0 ? nullstelle - laenge : nullstelle, laenge: laenge)
    }
}

/// Lage eines Balkens in seiner Fläche, in Punkten von links.
struct Balkenlage: Equatable {
    var beginn: CGFloat
    var laenge: CGFloat
}

/// Balken einer Tabellenzeile an der gemeinsamen Nulllinie (`Balkenspanne`): Gewinn nach rechts, Verlust nach
/// links. Er steht in der Zelle des Namens und ist so breit wie dessen Spalte. Name und Balken gehören damit zu
/// einer Zeile und können sich weder versetzen noch überlagern. Vorher setzte ein Diagramm die Namen als
/// Achsbeschriftung: Lange Namen liefen in die Balken, und die Beschriftung saß nicht auf Höhe ihres Balkens
/// (Tim 28.12.2026, Doc 02 Nr. 120).
struct Nullbalken: View {
    let wert: Double
    let spanne: Balkenspanne
    @Environment(\.thema) private var thema

    /// Höhe der Fläche; der Strich der Nulllinie nutzt sie ganz, der Balken ist `dicke` hoch.
    static let hoehe: CGFloat = 10
    static let dicke: CGFloat = 6
    static let strich: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            let breite = geo.size.width
            let lage = spanne.balken(wert, platz: breite)
            let nullstelle = max(0, min(breite - Self.strich, breite * CGFloat(spanne.null) - Self.strich / 2))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(thema.flaeche2)
                    .frame(height: Self.dicke)
                Capsule()
                    .fill(wert < 0 ? thema.verlust : thema.gewinn)
                    .frame(width: lage.laenge, height: Self.dicke)
                    .offset(x: lage.beginn)
                Rectangle()
                    .fill(thema.linie)
                    .frame(width: Self.strich)
                    .offset(x: nullstelle)
            }
        }
        .frame(height: Self.hoehe)
        .accessibilityHidden(true)
    }
}
