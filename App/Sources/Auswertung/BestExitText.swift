import Foundation
import TradingCore

/// Sätze und Zählzeilen der Karte „Best-Exit“ (`BestExitKarte`), als Funktionen ohne Ansicht, damit die Tests sie
/// rufen können (siebte ChatGPT-Prüfung 28.12.2026, H17 bis H19).
enum BestExitText {
    /// Wie die beste feste Stufe gegen den tatsächlichen Ausstieg steht.
    enum Vergleich: Equatable {
        /// Keine Stufe mit Trades.
        case ohneStufe
        /// Das beste feste Ziel hätte mehr gebracht.
        case mehr
        /// Das beste feste Ziel käme auf dieselbe Summe wie der tatsächliche Ausstieg.
        case gleich
        /// Jedes feste Ziel hätte weniger gebracht.
        case weniger
    }

    /// Die Stufe mit der höchsten Summe R (`BestExitAuswertung.besteStufe`); `nil` ohne ausgewerteten Trade.
    static func besteStufe(_ ergebnis: BestExitAuswertung) -> BestExitAuswertung.Stufe? {
        guard let beste = ergebnis.besteStufe else { return nil }
        return ergebnis.stufen.first { $0.ziel == beste }
    }

    /// Bei Gleichstand (Differenz 0) hieß es vorher „besser als jedes feste Ziel; das beste wäre … mit“ derselben
    /// Zahl: Der Satz widersprach sich. Berührt keine Kerze Stop oder Ziel, ist jede Stufe gleich dem tatsächlichen
    /// Ergebnis (siebte ChatGPT-Prüfung 28.12.2026, H17).
    static func vergleich(_ ergebnis: BestExitAuswertung) -> Vergleich {
        guard let stufe = besteStufe(ergebnis) else { return .ohneStufe }
        if stufe.differenzR > 0 { return .mehr }
        return stufe.differenzR == 0 ? .gleich : .weniger
    }

    /// Der Satz über der Tabelle.
    static func satz(_ ergebnis: BestExitAuswertung) -> String {
        let tatsaechlich = Format.r(ergebnis.summeTatsaechlichR)
        guard let stufe = besteStufe(ergebnis) else {
            return String(localized: "Tatsächlich: \(tatsaechlich).")
        }
        let ziel = Format.zahl(stufe.ziel, stellen: 1)
        switch vergleich(ergebnis) {
        case .mehr:
            return String(localized: "Ein festes Ziel bei \(ziel) R hätte \(Format.r(stufe.summeR)) gebracht statt \(tatsaechlich), also \(Format.r(stufe.differenzR)) mehr.")
        case .gleich:
            return String(localized: "Kein festes Ziel hätte mehr gebracht als dein tatsächlicher Ausstieg mit \(tatsaechlich); bei \(ziel) R wäre es gleich viel gewesen.")
        case .weniger, .ohneStufe:
            return String(localized: "Dein tatsächlicher Ausstieg mit \(tatsaechlich) war besser als jedes feste Ziel; das beste wäre \(ziel) R mit \(Format.r(stufe.summeR)).")
        }
    }

    /// Hinweis auf Trades, deren R aus dem geplanten Risiko stammt: Stop und 1 R sind dort gedacht, nicht gesetzt.
    /// Die Karte nannte ihre Zahl nicht, die Erweiterung schon (siebte ChatGPT-Prüfung 28.12.2026, H18; Doc 02
    /// Nr. 124). `nil` ohne solche Trades.
    static func angenommen(_ ergebnis: BestExitAuswertung) -> String? {
        let anzahl = ergebnis.anzahlRisikoAngenommen
        guard anzahl > 0 else { return nil }
        return String(localized: "Bei \(anzahl) Trades ist das Risiko angenommen: 1 R ist dort der Kursabstand, der dem geplanten Risiko entspricht, kein echter Stop.")
    }

    /// Zählzeilen der Karte: ausgewertete und ausgelassene Trades je Grund, dazu die Trades mit angenommenem Risiko.
    /// Sie stehen auch da, wenn kein Trade ausgewertet ist; vorher blieb dann nur der Text zu den Voraussetzungen,
    /// auch für einen Trade, der sie erfüllt und nur am Kursabstand scheitert (siebte ChatGPT-Prüfung 28.12.2026,
    /// H19). Leer, solange kein Ergebnis vorliegt und bei einer Auswahl ohne Trades.
    static func zaehlzeilen(_ ergebnis: BestExitAuswertung?) -> [String] {
        guard let ergebnis else { return [] }
        let ausgelassen = ergebnis.ohneRisiko + ergebnis.ohneKerzen + ergebnis.ohneAbstand
        guard ergebnis.anzahl + ausgelassen > 0 else { return [] }
        var zeilen = [String(localized: "\(ergebnis.anzahl) Trades ausgewertet, \(ergebnis.ohneRisiko) ohne Risiko, \(ergebnis.ohneKerzen) ohne Kurse.")]
        if ergebnis.ohneAbstand > 0 {
            zeilen.append(String(localized: "Bei \(ergebnis.ohneAbstand) Trades fehlt der Abstand für 1 R: Ohne Kursbewegung lässt er sich aus dem geplanten Risiko nicht bestimmen."))
        }
        if let hinweis = angenommen(ergebnis) { zeilen.append(hinweis) }
        return zeilen
    }

    /// Ohne ausgewerteten Trade: Steht der Text zu den Voraussetzungen (Risiko, Minutenkurse) samt Knopf zur Seite
    /// „Ausstieg“ da? Nicht, wenn alle Trades nur am Kursabstand scheitern: Dann erfüllen sie beide Voraussetzungen,
    /// und die Seite „Ausstieg“ hilft nicht weiter (siebte ChatGPT-Prüfung 28.12.2026, H19).
    static func zeigtVoraussetzungen(_ ergebnis: BestExitAuswertung?) -> Bool {
        guard let ergebnis else { return true }
        return ergebnis.ohneAbstand == 0 || ergebnis.ohneRisiko + ergebnis.ohneKerzen > 0
    }
}
