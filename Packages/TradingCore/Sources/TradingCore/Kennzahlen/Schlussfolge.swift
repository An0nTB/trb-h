import Foundation

/// Reihenfolge der Schlüsse für alles, was Trade für Trade rechnet: Kapitalverlauf, Rückgang vom Hoch, Serien,
/// Disziplin-Kurve und „Größe nach Gewinnserie“. Ein Schluss nur mit Datum steht an seiner Stelle im Kalender des
/// Nutzers (`Trade.imKalender`): östlich von UTC wie gespeichert, westlich davon am Tagesbeginn des Nutzers.
/// Vorher ordneten App und PDF nach der gespeicherten Zeit. Westlich von UTC stand ein Datum damit auf 00:00 UTC,
/// beim Nutzer am Vorabend, und vor einem Schluss mit Uhrzeit, der dort früher lag. Die Erweiterung rückt das Datum
/// beim Lesen auf den Tagesbeginn (`JournalExport.tageslage`) und nannte für dieselben Trades einen anderen
/// größten Rückgang und andere Serien (vierte ChatGPT-Prüfung 24.12.2026, E12).
extension Trade {
    /// Stelle des Schlusses in dieser Reihenfolge, dieselbe wie in der Regelprüfung (`Regelposition.Teil.schluss`).
    /// Sie hängt nicht davon ab, ob das Datum noch auf 00:00 UTC steht oder schon gerückt ist.
    func schlussstelle(_ kalender: Calendar) -> Date {
        Trade.imKalender(closeTime, nurDatum: schlussOhneUhrzeit, kalender: kalender)
    }

    /// War der Schluss bei `jetzt` schon? Dieselbe Regel wie beim Einstieg (`Regelpruefung.gekommen`): mit Uhrzeit
    /// ab seiner Zeit, nur mit Datum mit seinem Tag. Ein Trade mit Schluss in der Zukunft, aus einem Import oder aus
    /// dem Altbestand, ist für den Stand von jetzt noch nicht realisiert (Tim 28.12.2026, Doc 02 Nr. 115).
    func schlussGekommen(bei jetzt: Date, kalender: Calendar) -> Bool {
        Regelpruefung.gekommen(Regelposition.Teil.stelle(closeTime, nurDatum: schlussOhneUhrzeit, kalender: kalender),
                               jetzt: jetzt, kalender: kalender)
    }

    /// Trades nach Schluss, an derselben Stelle nach ID. Ohne Kalender zählt die gespeicherte Schlusszeit.
    static func nachSchluss(_ trades: [Trade], kalender: Calendar?) -> [Trade] {
        guard let kalender else { return trades.sorted { ($0.closeTime, $0.id) < ($1.closeTime, $1.id) } }
        return trades.map { (stelle: $0.schlussstelle(kalender), trade: $0) }
            .sorted { ($0.stelle, $0.trade.id) < ($1.stelle, $1.trade.id) }
            .map(\.trade)
    }

    /// Trades nach Schluss, neueste zuerst: die Reihenfolge von `nachSchluss` von hinten, für Listen wie „Letzte
    /// Trades“ und die Trades hinter einer Auswahl. Die App ordnete dort nach der gespeicherten Schlusszeit:
    /// Westlich von UTC stand ein Schluss nur mit Datum (00:00 UTC) hinter einem Schluss mit Uhrzeit vom Vorabend
    /// des Nutzers, und unter den letzten fünf stand ein anderer Trade als in der Folge des Kerns (sechste
    /// ChatGPT-Prüfung 27.12.2026, G8).
    public static func neuesteZuerst(_ trades: [Trade], zeitzone: TimeZone) -> [Trade] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return nachSchluss(trades, kalender: kalender).reversed()
    }
}
