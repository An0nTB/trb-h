import Foundation
import TradingCore

extension Anfrage {
    /// Stand des Kill-Kriteriums je Setup (E7) für die Kontoart dieses Kontos, aus den Karten der Datei. Die App
    /// zählt über alle Konten derselben Art und alle Zeiträume; Demo und Echtgeld getrennt (E1). Leer ohne Karte mit
    /// „Prüfung nach N Trades“ oder ohne Trades dazu.
    func setuppruefungAbschnitt() -> [String] {
        let art = konto.art
        let staende = export.pruefstaende
            .filter { $0.kontoart == art.rawValue }
            .sorted { (Self.rang($0), $1.setup) > (Self.rang($1), $0.setup) }
        guard !staende.isEmpty else { return [] }
        let welche = art == .demo ? "Demo-Konten" : "Echtgeld-Konten"
        var t = ["\n## Prüfung der Setups (Kill-Kriterium; alle \(welche), alle Zeiträume, gezählt in der App)"]
        // Das Setup heißt wie in den anderen Tabellen der Antwort (`Setupanzeige`): einzeilig, ohne Tabellenzeichen,
        // mit dem Satz zu einer angehängten Nummer.
        let anzeige = setupanzeige
        let namen = staende.map { anzeige.zuText($0.setup) ?? Format.kurz($0.setup, zeichen: 40) }
        t.append(Format.tabelle(["Setup", "Trades", "Prüfung nach", "Erw. R nach Kosten (Trades mit R)", "Stand"],
                                zip(namen, staende).map { [$0] + Self.pruefzeile($1) }))
        if let hinweis = anzeige.hinweis(namen) { t.append(hinweis) }
        // „davon N angenommen“ zählt alle Zeiträume. Die Erklärung steht deshalb hier und nicht nur dort, wo der
        // Zeitraum der Antwort selbst angenommenes R hat.
        if staende.contains(where: { $0.anzahlRAngenommen > 0 }) { t.append(Ausgabe.angenommenSatz) }
        t.append("Regel: Nach N Trades zählt der Erwartungswert in R nach Kosten; ist er nicht positiv, ist das "
            + "Kill-Kriterium erreicht" + (art == .demo ? " und das Setup geht nach der eigenen Regel nicht auf Echtgeld." : "."))
        if staende.contains(where: \.faellig) {
            t.append("Antwort: Fällige Prüfungen im Review mit Anzahl und Erwartungswert in R nennen.")
        }
        return t
    }

    /// Nicht bestanden vor fällig vor offen.
    static func rang(_ s: Setuppruefung) -> Int { s.nichtBestanden ? 2 : s.faellig ? 1 : 0 }

    /// Die Zellen hinter dem Namen des Setups.
    static func pruefzeile(_ s: Setuppruefung) -> [String] {
        let angenommen = s.anzahlRAngenommen > 0 ? ", davon \(s.anzahlRAngenommen) angenommen" : ""
        let stand: String
        if s.nichtBestanden {
            stand = "FÄLLIG, Kill-Kriterium erreicht"
        } else if s.faellig {
            stand = "fällig, bestanden"
        } else {
            stand = "noch \(s.schwelle - s.anzahl) Trades bis zur Prüfung"
        }
        return ["\(s.anzahl)", "\(s.schwelle)", "\(Format.r(s.erwartungswertR)) (\(s.anzahlMitR)\(angenommen))", stand]
    }
}

extension JournalExport {
    /// Prüfstände des Kill-Kriteriums aller Karten, je Setup und Kontoart einmal. Dateien einer App vor 0.34.0
    /// tragen bei zwei Karten, deren Namen sich nur in der Schreibweise unterscheiden, jeden Stand mehrfach
    /// (ChatGPT-Gegenprüfung 22.12.2026, Befund 23); es zählt der erste.
    var pruefstaende: [Setuppruefung] {
        var gesehen: Set<String> = []
        return (playbook ?? []).flatMap { $0.pruefung ?? [] }
            .filter { gesehen.insert(Setup.schluessel($0.setup) + "|" + $0.kontoart).inserted }
    }
}

