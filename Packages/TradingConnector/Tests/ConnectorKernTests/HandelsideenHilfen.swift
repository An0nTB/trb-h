import Foundation
import Testing
import TradingCore
import TradingIdeas
@testable import ConnectorKern

/// Erfundene Daten für die Tests der Handelsideen-Werkzeuge (Erweiterung 0.38.0).
/// Handelstag ist Montag, der 28.12.2026. Der Beispielwert TESTINDEX hat den Vortag 1010 / 990 / 1000
/// (Tagesspanne 20) und eröffnet um 09:00 deutscher Zeit. Ohne andere Angabe ist es 08:30.
enum Bsp {
    static let berlin = TimeZone(identifier: "Europe/Berlin")!
    static let handelstag = Journaltag(jahr: 2026, monat: 12, tag: 28)!
    static let pflichtsatz = "Einschätzungen von Claude sind keine Anlageberatung und können falsch sein."
    static let kennung1 = "2026-12-28-TESTINDEX-1"
    static let kennung2 = "2026-12-28-TESTINDEX-2"
    static let kennung3 = "2026-12-28-TESTINDEX-3"

    static func tag(_ tag: Int, monat: Int = 12, jahr: Int = 2026) -> Journaltag {
        Journaltag(jahr: jahr, monat: monat, tag: tag)!
    }

    /// Zeitpunkt in deutscher Zeit, ohne Angabe am 28.12.2026.
    static func zeit(_ stunde: Int, _ minute: Int = 0, _ sekunde: Int = 0, tag: Int = 28) -> Date {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = berlin
        return kalender.date(from: DateComponents(year: 2026, month: 12, day: tag, hour: stunde, minute: minute,
                                                  second: sekunde))!
    }

    /// Text einer Uhrzeit am 28.12.2026, wie die Werkzeuge sie schreiben und lesen.
    static func text(_ stunde: Int, _ minute: Int = 0, _ sekunde: Int = 0, tag: Int = 28) -> String {
        func zwei(_ wert: Int) -> String { wert < 10 ? "0\(wert)" : "\(wert)" }
        return "2026-12-\(zwei(tag))T\(zwei(stunde)):\(zwei(minute)):\(zwei(sekunde))+01:00"
    }

    static func bild(_ symbol: String = "TESTINDEX", klasse: Wertklasse = .index, handelstag: Journaltag = handelstag,
                     eroeffnung: Date? = zeit(9), letzterKurs: Decimal? = nil, letzterKursUm: Date? = nil) -> Marktbild {
        Marktbild(symbol: symbol, klasse: klasse, handelstag: handelstag, quelle: .hand, vortagHoch: 1010,
                  vortagTief: 990, vortagSchluss: 1000, letzterKurs: letzterKurs, letzterKursUm: letzterKursUm,
                  eroeffnung: eroeffnung)
    }

    static func datei(_ werte: [Marktbild]? = nil, termine: [Ideentermin] = [], eingeschaltet: Bool = true,
                      probe: Probemeldung? = nil) -> Marktbilddatei {
        Marktbilddatei(geschrieben: zeit(8), eingeschaltet: eingeschaltet, werte: werte ?? [bild()], termine: termine,
                       probe: probe)
    }

    /// Neuer Ordner mit dieser Marktbild-Datei (`nil`: ohne). Der Aufrufer räumt ihn mit `raeume` weg.
    static func ordner(_ marktbild: Marktbilddatei? = datei()) throws -> URL {
        let ordner = FileManager.default.temporaryDirectory.appending(path: "tb-werkzeug-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        if let marktbild { try lege(marktbild, in: ordner) }
        return ordner
    }

    static func lege(_ marktbild: Marktbilddatei, in ordner: URL) throws {
        try marktbild.daten().write(to: ordner.appending(path: Marktbilddatei.dateiname))
    }

    static func raeume(_ ordner: URL) { try? FileManager.default.removeItem(at: ordner) }

    static func ideenpfad(_ ordner: URL) -> URL { ordner.appending(path: Ideendatei.dateiname) }

    /// Bytes der Ideen-Datei; `nil`, wenn es sie nicht gibt.
    static func ideenbytes(_ ordner: URL) -> Data? { try? Data(contentsOf: ideenpfad(ordner)) }

    /// Die Ideen-Datei, gelesen wie die App sie liest.
    static func ideen(_ ordner: URL) throws -> Ideendatei {
        try Ideendatei.lies(try Data(contentsOf: ideenpfad(ordner)))
    }

    /// Ein Vorschlag als Argument des Werkzeugs: Long-Ausbruch über 1005, Stop 1000, Ziel 1015, 09:00 bis 12:00.
    /// `anders` überschreibt einzelne Felder; `NSNull()` entfernt eines.
    static func idee(_ anders: [String: Any] = [:]) -> [String: Any] {
        var eintrag: [String: Any] = [
            "symbol": "TESTINDEX", "handelstag": "2026-12-28", "richtung": "long", "art": "ausbruch",
            "bedingung": "steigtAuf", "ausloeser": "1005", "gueltigVon": text(9), "gueltigBis": text(12),
            "stop": "1000", "ziel1": "1015", "begruendung": "Ausbruch über das Vortageshoch.",
            "verfaelltWenn": "der Kurs unter 995 fällt", "konfidenz": "mittel", "hinweis": pflichtsatz
        ]
        for (feld, wert) in anders {
            if wert is NSNull { eintrag[feld] = nil } else { eintrag[feld] = wert }
        }
        return eintrag
    }

    /// Zweiter gültiger Plan: Short unter 995, Stop 1000, Ziel 985.
    static var zweite: [String: Any] {
        idee(["richtung": "short", "bedingung": "faelltAuf", "ausloeser": "995", "stop": "1000", "ziel1": "985"])
    }

    static func auftrag(_ felder: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: felder)
    }

    /// `Ideenwerkzeug.speichere` mit fester Uhr.
    static func speichere(_ felder: [String: Any], in ordner: URL, um jetzt: Date = zeit(8, 30)) throws
        -> Ideenwerkzeug.Antwort {
        Ideenwerkzeug.speichere(ordner: ordner.path, auftrag: try auftrag(felder), uhr: { jetzt })
    }

    static func marktbild(in ordner: URL, symbol: String? = nil, um jetzt: Date = zeit(8, 30)) -> Ideenwerkzeug.Antwort {
        Ideenwerkzeug.marktbild(ordner: ordner.path, symbol: symbol, jetzt: jetzt)
    }

    /// Die Zeilen eines Abschnitts (`## Titel`) bis zum nächsten Abschnitt, ohne die Überschrift.
    static func abschnitt(_ titel: String, in text: String) -> [String] {
        let zeilen = text.components(separatedBy: "\n")
        guard let start = zeilen.firstIndex(of: "## \(titel)") else { return [] }
        let rest = zeilen[(start + 1)...]
        let ende = rest.firstIndex { $0.hasPrefix("## ") || $0.hasPrefix("# ") } ?? rest.endIndex
        return rest[..<ende].filter { !$0.isEmpty }
    }

    /// Alle Überschriften der Antwort in ihrer Reihenfolge.
    static func ueberschriften(_ text: String) -> [String] {
        text.components(separatedBy: "\n").filter { $0.hasPrefix("#") }
    }
}
