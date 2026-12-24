import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Liest und schreibt die Dateien der Handelsideen im Export-Ordner. Die Ideen-Datei schreibt nur die Erweiterung,
/// die Marktbild-Datei nur die App: So überschreibt keiner den anderen.
///
/// Ändern heißt lesen, rechnen, schreiben. Damit zwei Aufrufe dabei nicht denselben alten Stand lesen und einer die
/// Ideen des anderen überschreibt, läuft das unter zwei Sperren: einer im Prozess (mehrere Aufrufe zugleich) und
/// einer auf dem Ordner (`flock`, mehrere Prozesse der Erweiterung, etwa Claude Desktop und Claude Code). Die
/// Ordnersperre legt keine Datei an und endet mit dem Prozess. Kann der Datenträger keine Sperren, gilt nur die
/// im Prozess.
public enum Ideenspeicher {
    public enum Fehler: Error, Equatable, LocalizedError {
        /// Die Datei ist da, lässt sich aber nicht lesen. Sie wird dann nicht überschrieben.
        case unlesbar(datei: String, grund: String)
        /// Ein anderer Aufruf hält die Sperre länger als die Frist.
        case belegt
        case nichtGeschrieben(grund: String)

        public var errorDescription: String? {
            switch self {
            case .unlesbar(let datei, let grund):
                "\(datei) ist nicht lesbar (\(grund))."
            case .belegt:
                "Ein anderer Aufruf schreibt gerade die Handelsideen."
            case .nichtGeschrieben(let grund):
                "Die Handelsideen ließen sich nicht schreiben (\(grund))."
            }
        }
    }

    /// Die Ideen-Datei aus `ordner`; `nil`, wenn es sie nicht gibt.
    public static func ideen(in ordner: URL) throws -> Ideendatei? {
        try lies(ordner, Ideendatei.dateiname, Ideendatei.lies)
    }

    /// Die Marktbild-Datei aus `ordner`; `nil`, wenn es sie nicht gibt.
    public static func marktbild(in ordner: URL) throws -> Marktbilddatei? {
        try lies(ordner, Marktbilddatei.dateiname, Marktbilddatei.lies)
    }

    /// Liest die Ideen-Datei, übergibt sie `aenderung` und schreibt, was `aenderung` als `neu` liefert (`nil`: nichts
    /// schreiben). Geschrieben wird in einem Zug (erst eine Nachbardatei, dann umbenennen): Die App liest nie einen
    /// halben Stand. Ist die vorhandene Datei unlesbar, wirft der Aufruf, bevor `aenderung` läuft.
    public static func aendere<T>(in ordner: URL, frist: TimeInterval = 5,
                                  _ aenderung: (Ideendatei?) throws -> (neu: Ideendatei?, ergebnis: T)) throws -> T {
        try aendere(in: ordner, frist: frist, ordnersperre: true, aenderung)
    }

    /// `ordnersperre: false` nur für Tests, die die Sperre im Prozess allein prüfen.
    static func aendere<T>(in ordner: URL, frist: TimeInterval, ordnersperre: Bool,
                           _ aenderung: (Ideendatei?) throws -> (neu: Ideendatei?, ergebnis: T)) throws -> T {
        prozesssperre.lock()
        defer { prozesssperre.unlock() }
        func arbeit() throws -> T {
            let (neu, ergebnis) = try aenderung(try ideen(in: ordner))
            if let neu {
                do {
                    try neu.daten().write(to: ordner.appending(path: Ideendatei.dateiname), options: .atomic)
                } catch {
                    throw Fehler.nichtGeschrieben(grund: error.localizedDescription)
                }
            }
            return ergebnis
        }
        return ordnersperre ? try mitOrdnersperre(ordner, frist: frist, arbeit) : try arbeit()
    }

    private static let prozesssperre = NSLock()

    /// Hält für die Dauer von `arbeit` eine Sperre auf dem Ordner. Sie gilt gegen jeden anderen Aufruf, der den
    /// Ordner selbst öffnet, im eigenen wie in einem fremden Prozess. Ist sie nach `frist` Sekunden nicht frei,
    /// wirft der Aufruf `Fehler.belegt`. Lässt sich der Ordner nicht öffnen oder kennt der Datenträger keine Sperren,
    /// läuft `arbeit` ohne sie; einen fehlenden Ordner meldet dann das Lesen oder Schreiben.
    static func mitOrdnersperre<T>(_ ordner: URL, frist: TimeInterval, _ arbeit: () throws -> T) throws -> T {
        let griff = open(ordner.path, O_RDONLY)
        guard griff >= 0 else { return try arbeit() }
        defer { close(griff) }
        let ende = Date().addingTimeInterval(frist)
        var gesperrt = false
        while !gesperrt {
            if flock(griff, LOCK_EX | LOCK_NB) == 0 {
                gesperrt = true
            } else {
                let grund = errno
                if grund == EINTR { continue }
                guard grund == EWOULDBLOCK else { break }
                guard Date() < ende else { throw Fehler.belegt }
                usleep(20_000)
            }
        }
        defer { if gesperrt { flock(griff, LOCK_UN) } }
        return try arbeit()
    }

    private static func lies<T>(_ ordner: URL, _ name: String, _ leser: (Data) throws -> T) throws -> T? {
        let datei = ordner.appending(path: name)
        guard FileManager.default.fileExists(atPath: datei.path) else { return nil }
        let daten: Data
        do {
            daten = try Data(contentsOf: datei)
        } catch {
            throw Fehler.unlesbar(datei: name, grund: error.localizedDescription)
        }
        do {
            return try leser(daten)
        } catch let fehler as any LocalizedError where !(fehler is DecodingError) {
            // Eigene Fehler wie "neueres Format" sagen selbst, was los ist.
            throw Fehler.unlesbar(datei: name, grund: fehler.errorDescription ?? "kein gültiger Inhalt")
        } catch {
            throw Fehler.unlesbar(datei: name, grund: "kein gültiger Inhalt")
        }
    }
}
