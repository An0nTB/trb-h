import Foundation
import TradingCore
import TradingQuotes
import TradingRates

/// Kurs und Bewertung einer offenen Position für die Karte „Offene Positionen“: Zuordnung, letzter Kurs und das
/// Ergebnis daraus. Bewertet wird nur mit einem Kurs in der Währung der Position (Tim 27.12.2026, Doc 02 Nr. 109).
/// Lautet der Kurs auf eine andere Währung, rechnet ihn der letzte EZB-Referenzkurs um, und das Ergebnis gilt als
/// Näherung (Tim 28.12.2026, Doc 02 Nr. 112).
struct Kursbewertung {
    var wahl: Zuordnungswahl
    /// Letzter Kurs unter dem Schlüssel der Position; steht auch da, wenn er nicht bewerten darf.
    var eintrag: Kursstand.Eintrag?
    /// Grund, warum der Kurs die Position nicht bewerten darf.
    var sperre: Kurssperre?
    /// Ergebnis zum letzten Kurs; `nil` ohne Kurs und bei einer Sperre.
    var ergebnis: OffeneBewertung.Ergebnis?
    /// Gesetzt, wenn der Kurs auf eine andere Währung lautet als die Position und sich mit dem letzten
    /// EZB-Referenzkurs umrechnen lässt (`Kurssperre.umrechnung`): Das Ergebnis ist dann eine Näherung, eine
    /// Sperre gibt es nicht.
    var umrechnung: Kursumrechnung?
}

extension OffenePosition {
    /// Schlüssel für Kurszuordnung und Kursstand (`Kurszuordner.kursschluessel`): das Symbol; bei einem offenen
    /// Krypto-Kauf, der nicht auf Euro lautet, das Paar mit seiner Währung („BTC/USDT“).
    /// Ein Hand-Trade trägt keine eigene Währung; sein Ergebnis rechnet in Kontowährung. Für ihn wählt deshalb die
    /// Kontowährung das Paar: „BTC“ von Hand auf einem Dollar-Konto sucht unter „BTC/USD“, vorher unter „BTC“ mit
    /// dem Euro-Kurs (Tim 28.12.2026, Doc 02 Nr. 113). Ein Ticket aus einem Auszug bleibt bei seinem Symbol: Sein
    /// Kurs steht in den Einheiten des Symbols, den Wert je Punkt liefert der Auszug.
    var kursschluessel: String { Kurszuordner.kursschluessel(symbol: symbol, waehrung: waehrung ?? handwaehrung) }

    /// Kontowährung eines Hand-Trades, sonst `nil`.
    private var handwaehrung: String? {
        if case .hand = herkunft { return kontowaehrung }
        return nil
    }
}

extension AppModell {
    /// Zuordnung, Kurs und Ergebnis einer offenen Position aus dem laufenden Kursstand, mit den EZB-Kursen des
    /// Modells für einen Kurs in anderer Währung (Doc 02 Nr. 112).
    func kursbewertung(_ p: OffenePosition, jetzt: Date = Date()) -> Kursbewertung {
        kurse.bewertung(p, stand: kurse.stand, referenz: ezb.kurse, jetzt: jetzt)
    }
}

extension Kursdienst {
    /// Zuordnung, Kurs und Ergebnis für eine offene Position aus einem gegebenen Kursstand. Vorher bewertete die
    /// Karte jede Position mit dem Kurs zu ihrem Symbol, ohne die Währung des Kurses mit der der Position zu
    /// vergleichen: Ein offener Kauf „BTC“ gegen USDT stand mit Stück mal Euro-Kurs gegen den Einstand in USDT da,
    /// die Summe mit dem Zeichen der Positionswährung (sechste ChatGPT-Prüfung 27.12.2026, G7).
    /// Verglichen wird der Kurs selbst (Quelle und Symbol, wie die Quelle ihn meldet); solange keiner da ist, die
    /// Zuordnung, damit der Grund schon vor dem ersten Kurs dasteht.
    /// - Parameters:
    ///   - referenz: EZB-Referenzkurse. Mit ihnen wird ein Kurs in anderer Währung in die Währung der Position
    ///     umgerechnet, mit dem letzten Kurs am oder vor `jetzt` (höchstens `Referenzkurse.hoechstensTageZurueck`
    ///     Tage alt). Ohne sie und ohne Kurs für eine der Währungen bleibt die Sperre.
    ///   - jetzt: Zeitpunkt der Bewertung.
    func bewertung(_ p: OffenePosition, stand: Kursstand, referenz: Referenzkurse? = nil,
                   jetzt: Date = Date()) -> Kursbewertung {
        let schluessel = p.kursschluessel
        let wahl = zuordnung(fuer: schluessel)
        let eintrag = stand.kurse[schluessel]
        var sperre: Kurssperre?
        if let kurs = eintrag?.kurs {
            sperre = Kurszuordner.sperre(quelle: kurs.quelle, quellSymbol: kurs.symbol, positionswaehrung: p.waehrung)
        } else {
            sperre = wahl.zuordnung?.sperre(positionswaehrung: p.waehrung)
        }
        let preis = eintrag?.kurs.bewertungskurs(kaufposition: p.seite == .buy)
        var umrechnung: Kursumrechnung?
        // Kurs in anderer Währung: mit dem letzten EZB-Kurs in die Währung der Position, als Näherung. Vorher blieb
        // etwa eine US-Aktie im Euro-Depot mit Kurs in US-Dollar ohne Bewertung (Doc 02 Nr. 112).
        if let referenz, let moeglich = sperre?.umrechnung(preis: preis, referenz: referenz, am: jetzt) {
            umrechnung = moeglich
            sperre = nil
        }
        let bewertungskurs: Decimal? = umrechnung == nil ? preis : umrechnung?.kurs
        var ergebnis: OffeneBewertung.Ergebnis?
        if sperre == nil, let kurs = bewertungskurs {
            ergebnis = p.bewertung(kurs: kurs)
        }
        return Kursbewertung(wahl: wahl, eintrag: eintrag, sperre: sperre, ergebnis: ergebnis, umrechnung: umrechnung)
    }
}

enum Kurssperrtext {
    /// Hinweis in der Zeile der Position.
    static func text(_ sperre: Kurssperre) -> String {
        switch sperre {
        case .andereWaehrung(let kurs, let position):
            // Mit einem EZB-Kurs für beide Währungen wäre umgerechnet worden (Doc 02 Nr. 112).
            String(localized:
                "Kurs in \(kurs), Position in \(position): kein EZB-Kurs zum Umrechnen, keine Bewertung")
        case .waehrungUnbekannt(let position):
            String(localized: "Währung des Kurses unbekannt, Position in \(position): keine Bewertung")
        }
    }
}

/// Texte der Karte „Offene Positionen“ für eine Position, die einen Kurs hat, aber keinen Wert je Kurspunkt: ein
/// Ticket, dessen Auszugskurs auf dem Einstieg steht oder dessen Auszugsergebnis 0 ist, und ein Schein von Hand.
/// Vorher stand dort das Ergebnis des Auszugs neben dem neuen Kurs, ohne ein Wort, und die Fußzeile nannte als
/// Grund der fehlenden Summe die Währung (siebte ChatGPT-Prüfung 28.12.2026, H16). Als Funktionen ohne Ansicht,
/// damit die Tests sie rufen können.
enum Kurszeilentext {
    /// Warum die Summe der offenen Positionen fehlt.
    enum Summenluecke: Equatable {
        /// Die Summe steht da, oder es gibt noch kein einziges Ergebnis: kein Hinweis.
        case keine
        /// Einer Position fehlt der Kurs, er darf nicht bewerten, oder die Ergebnisse lauten auf mehrere Währungen.
        case kurs
        /// Jede Position hat einen Kurs in ihrer Währung, aber nicht jede einen Wert je Kurspunkt.
        case wertJePunkt
    }

    /// Hat die Position einen Kurs, der bewerten darf, aber keinen Wert je Kurspunkt? Dann gibt es ein Ergebnis
    /// ohne Betrag (`OffeneBewertung.Ergebnis.netto == nil`).
    static func ohneWertJePunkt(_ lage: Kursbewertung) -> Bool {
        guard let ergebnis = lage.ergebnis else { return false }
        return ergebnis.netto == nil
    }

    /// Zusatz im Untertitel der Zeile; leer, wenn die Position bewertet ist oder keinen Kurs hat.
    /// - Parameter lautAuszug: Rechts in der Zeile steht dann das Ergebnis des Auszugs (Ticket aus MetaTrader).
    static func zusatzOhneWert(_ lage: Kursbewertung, lautAuszug: Bool) -> [String] {
        guard ohneWertJePunkt(lage) else { return [] }
        let grund = String(localized: "ohne Wert je Kurspunkt keine Bewertung")
        return lautAuszug ? [grund, String(localized: "Ergebnis laut Auszug")] : [grund]
    }

    static func summenluecke(_ lagen: [Kursbewertung], kontowaehrung: String) -> Summenluecke {
        let ergebnisse = lagen.compactMap(\.ergebnis)
        guard !ergebnisse.isEmpty else { return .keine }
        let waehrungen = Set(ergebnisse.map { $0.waehrung ?? kontowaehrung })
        if ergebnisse.count < lagen.count || waehrungen.count > 1 { return .kurs }
        return ergebnisse.contains { $0.netto == nil } ? .wertJePunkt : .keine
    }

    /// Hinweis der Fußzeile statt der Summe; `nil`, wenn die Summe dasteht oder noch kein Ergebnis da ist.
    static func summenhinweis(_ lagen: [Kursbewertung], kontowaehrung: String) -> String? {
        switch summenluecke(lagen, kontowaehrung: kontowaehrung) {
        case .keine:
            return nil
        case .kurs:
            return String(localized: "Summe unvollständig: nicht jede Position hat einen Kurs in derselben Währung.")
        case .wertJePunkt:
            return String(localized: "Summe unvollständig: nicht jede Position hat einen Wert je Kurspunkt.")
        }
    }
}
