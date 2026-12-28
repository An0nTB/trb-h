import Foundation
import TradingCore
import TradingQuotes

/// Kurs und Bewertung einer offenen Position für die Karte „Offene Positionen“: Zuordnung, letzter Kurs und das
/// Ergebnis daraus. Bewertet wird nur mit einem Kurs in der Währung der Position (Tim 27.12.2026, Doc 02 Nr. 109).
struct Kursbewertung {
    var wahl: Zuordnungswahl
    /// Letzter Kurs unter dem Schlüssel der Position; steht auch da, wenn er nicht bewerten darf.
    var eintrag: Kursstand.Eintrag?
    /// Grund, warum der Kurs die Position nicht bewerten darf.
    var sperre: Kurssperre?
    /// Ergebnis zum letzten Kurs; `nil` ohne Kurs und bei einer Sperre.
    var ergebnis: OffeneBewertung.Ergebnis?
}

extension OffenePosition {
    /// Schlüssel für Kurszuordnung und Kursstand (`Kurszuordner.kursschluessel`): das Symbol; bei einem offenen
    /// Krypto-Kauf, der nicht auf Euro lautet, das Paar mit seiner Währung („BTC/USDT“).
    var kursschluessel: String { Kurszuordner.kursschluessel(symbol: symbol, waehrung: waehrung) }
}

extension Kursdienst {
    /// Zuordnung, Kurs und Ergebnis für eine offene Position aus dem laufenden Kursstand.
    func bewertung(_ p: OffenePosition) -> Kursbewertung { bewertung(p, stand: stand) }

    /// Wie oben aus einem gegebenen Kursstand. Vorher bewertete die Karte jede Position mit dem Kurs zu ihrem
    /// Symbol, ohne die Währung des Kurses mit der der Position zu vergleichen: Ein offener Kauf „BTC“ gegen USDT
    /// stand mit Stück mal Euro-Kurs gegen den Einstand in USDT da, die Summe mit dem Zeichen der Positionswährung
    /// (sechste ChatGPT-Prüfung 27.12.2026, G7).
    /// Verglichen wird der Kurs selbst (Quelle und Symbol, wie die Quelle ihn meldet); solange keiner da ist, die
    /// Zuordnung, damit der Grund schon vor dem ersten Kurs dasteht.
    func bewertung(_ p: OffenePosition, stand: Kursstand) -> Kursbewertung {
        let schluessel = p.kursschluessel
        let wahl = zuordnung(fuer: schluessel)
        let eintrag = stand.kurse[schluessel]
        let sperre: Kurssperre?
        if let kurs = eintrag?.kurs {
            sperre = Kurszuordner.sperre(quelle: kurs.quelle, quellSymbol: kurs.symbol, positionswaehrung: p.waehrung)
        } else {
            sperre = wahl.zuordnung?.sperre(positionswaehrung: p.waehrung)
        }
        var ergebnis: OffeneBewertung.Ergebnis?
        if sperre == nil, let kurs = eintrag?.kurs.bewertungskurs(kaufposition: p.seite == .buy) {
            ergebnis = p.bewertung(kurs: kurs)
        }
        return Kursbewertung(wahl: wahl, eintrag: eintrag, sperre: sperre, ergebnis: ergebnis)
    }
}

enum Kurssperrtext {
    /// Hinweis in der Zeile der Position.
    static func text(_ sperre: Kurssperre) -> String {
        switch sperre {
        case .andereWaehrung(let kurs, let position):
            String(localized: "Kurs in \(kurs), Position in \(position): keine Bewertung")
        case .waehrungUnbekannt(let position):
            String(localized: "Währung des Kurses unbekannt, Position in \(position): keine Bewertung")
        }
    }
}
