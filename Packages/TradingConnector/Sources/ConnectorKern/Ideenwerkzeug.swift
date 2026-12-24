import Foundation
import TradingCore
import TradingIdeas

/// Die beiden Werkzeuge der Handelsideen (Doc 74 Abschnitt 4, Doc 02 Nr. 89).
///
/// `hole_marktbild` liest, was die App im Export-Ordner bereitlegt (`trading-buddy-marktbild.json`), und die Ideen,
/// die schon stehen. `speichere_handelsideen` prüft einen Auftrag gegen dieses Marktbild und schreibt die
/// Ideen-Datei (`trading-buddy-handelsideen.json`); sonst schreibt es nichts. Jede der beiden Dateien hat genau
/// einen Schreiber: das Marktbild die App, die Ideen die Erweiterung.
///
/// Die Regeln selbst liegen im Paket TradingIdeas (`Ideenpruefung`, `Ideenablage`, `Ideenspeicher`); hier stehen nur
/// der Weg zu den Dateien und die Texte (`Ideenausgabe`, `Ideenbericht`). Beide Werkzeuge brauchen die Exportdatei
/// der App nicht.
public enum Ideenwerkzeug {
    public struct Antwort: Sendable, Equatable {
        public var text: String
        /// Wahr, wenn der Aufruf selbst gescheitert ist: kein Ordner, keine oder eine unlesbare Datei, nichts
        /// gespeichert wegen einer Sperre. Ein abgelehnter Vorschlag ist kein Fehler des Aufrufs: Er steht mit
        /// seinen Gründen in der Antwort.
        public var fehler: Bool

        public init(_ text: String, fehler: Bool = false) {
            self.text = text
            self.fehler = fehler
        }
    }

    /// Was ein Aufruf von `speichere` ergeben hat.
    struct Lauf {
        var bericht: Ideenablage.Bericht
        /// Die Marktbild-Datei, gegen die geprüft wurde.
        var marktbild: Marktbilddatei
        /// Zeitpunkt der Annahme.
        var jetzt: Date
    }

    private enum Abbruch: Error {
        case keinMarktbild
    }

    /// Werkzeug `hole_marktbild`. `symbol` beschränkt die Antwort auf einen Wert; Groß- und Kleinschreibung sind
    /// dabei gleich. Eine unlesbare Ideen-Datei hält das Marktbild nicht auf: Die Antwort sagt es nur.
    public static func marktbild(ordner: String?, symbol: String? = nil, jetzt: Date = .now) -> Antwort {
        guard let verzeichnis = verzeichnis(ordner) else { return keinOrdner }
        let datei: Marktbilddatei
        do {
            guard let gelesen = try Ideenspeicher.marktbild(in: verzeichnis) else {
                return Antwort(Ideenausgabe.keinMarktbild(pfad(verzeichnis)), fehler: true)
            }
            datei = gelesen
        } catch {
            return Antwort(Ideenausgabe.marktbildUnlesbar(error), fehler: true)
        }
        guard datei.eingeschaltet else { return Antwort(Ideenausgabe.ausgeschaltet) }
        do {
            let bestand = try Ideenspeicher.ideen(in: verzeichnis)
            return Ideenausgabe.marktbild(datei, bestand: .bekannt(bestand), wunsch: symbol, jetzt: jetzt)
        } catch {
            return Ideenausgabe.marktbild(datei, bestand: .unlesbar(Ideenausgabe.beschreibung(error)), wunsch: symbol,
                                          jetzt: jetzt)
        }
    }

    /// Werkzeug `speichere_handelsideen`. `auftrag`: die Argumente des Aufrufs als JSON-Objekt mit den Listen
    /// `ideen`, `keinTrade` und `streichen`. `uhr` liefert den Zeitpunkt der Annahme; gefragt wird sie erst unter
    /// der Sperre des Speichers, damit zwei Aufrufe, die sich überschneiden, nacheinander zählen.
    ///
    /// Geschrieben wird nur, wenn sich etwas geändert hat. Derselbe Auftrag ein zweites Mal lässt die Datei, wie
    /// sie ist. Eine unlesbare Ideen-Datei wird nie überschrieben.
    public static func speichere(ordner: String?, auftrag daten: Data, uhr: () -> Date = { Date() }) -> Antwort {
        guard let verzeichnis = verzeichnis(ordner) else { return keinOrdner }
        guard let auftrag = try? Ideenauftrag.lies(daten) else {
            return Antwort(Ideenbericht.auftragUnlesbar, fehler: true)
        }
        guard !auftrag.istLeer else { return Antwort(Ideenbericht.leererAuftrag(auftrag), fehler: true) }
        do {
            let lauf = try Ideenspeicher.aendere(in: verzeichnis) { alt -> (neu: Ideendatei?, ergebnis: Lauf) in
                guard let bild = try Ideenspeicher.marktbild(in: verzeichnis) else { throw Abbruch.keinMarktbild }
                let jetzt = uhr()
                let (neu, bericht) = Ideenablage.wende(auftrag, auf: alt, marktbild: bild, jetzt: jetzt,
                                                       grenzen: Ideenausgabe.grenzen)
                return (bericht.geaendert ? neu : nil, Lauf(bericht: bericht, marktbild: bild, jetzt: jetzt))
            }
            if let sperre = lauf.bericht.sperre { return Antwort(Ideenbericht.gesperrt(sperre), fehler: true) }
            return Antwort(Ideenbericht.text(lauf, auftrag: auftrag))
        } catch Abbruch.keinMarktbild {
            return Antwort(Ideenausgabe.keinMarktbild(pfad(verzeichnis)) + " Nichts gespeichert.", fehler: true)
        } catch let fehler as Ideenspeicher.Fehler {
            return Antwort(Ideenbericht.speicherfehler(fehler), fehler: true)
        } catch {
            return Antwort("FEHLER: \(error.localizedDescription) Nichts gespeichert.", fehler: true)
        }
    }

    // MARK: Ordner

    private static var keinOrdner: Antwort { Antwort(Exportdatei.meldung(.keinOrdner) ?? "KEIN ORDNER", fehler: true) }

    private static func verzeichnis(_ ordner: String?) -> URL? {
        guard let ordner, !ordner.isEmpty else { return nil }
        return URL(filePath: ordner, directoryHint: .isDirectory)
    }

    private static func pfad(_ verzeichnis: URL) -> String {
        verzeichnis.appending(path: Marktbilddatei.dateiname).path
    }
}
