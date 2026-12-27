import Foundation

/// Merkmal, nach dem die Kennzahlen aufgeteilt werden (R5, Kapitel 08 Abschnitt 8).
/// Heißt nicht `Dimension`, weil Foundation diesen Namen schon für Maßeinheiten belegt.
public enum Aufteilung: String, Sendable, CaseIterable {
    case symbol
    case richtung
    /// ISO-Wochentag der Eröffnung, 1 = Montag.
    case wochentag
    /// Stunde der Eröffnung, 0 bis 23.
    case stunde
    /// Wievielter Trade des Tages (nach Eröffnung).
    case tradeNummerAmTag
    /// Ergebnis des Trades, der davor schloss: Reihenfolge wie im Kapitalverlauf (`Trade.nachSchluss`), ein Schluss
    /// nur mit Datum also an seiner Stelle im Kalender des Nutzers (E12).
    case nachVorherigem
    case haltedauer

    /// Kennt die Aufteilung den Platzhalter `Gruppe.ohneUhrzeit`? Nur dort ist der Schlüssel „ohneUhrzeit“ keine
    /// echte Gruppe; ein Symbol, das wörtlich so heißt, bleibt eines.
    public var hatZeitplatzhalter: Bool {
        switch self {
        case .stunde, .tradeNummerAmTag, .haltedauer: true
        case .symbol, .richtung, .wochentag, .nachVorherigem: false
        }
    }
}

/// Klassen der Haltedauer, grob nach Handelsstil.
public enum Haltedauerklasse: String, Sendable, CaseIterable {
    case unter5Minuten
    case unter1Stunde
    case unter1Tag
    case ueber1Tag

    public init(_ dauer: TimeInterval) {
        switch dauer {
        case ..<300: self = .unter5Minuten
        case ..<3600: self = .unter1Stunde
        case ..<86400: self = .unter1Tag
        default: self = .ueber1Tag
        }
    }
}

public struct Gruppe: Sendable, Equatable {
    /// Schlüssel als Text: Symbol, „buy“/„sell“, Wochentag „1“–„7“, Stunde „0“–„23“,
    /// Trade-Nummer, „nachGewinn“/„nachVerlust“/„nachBreakeven“/„erster“ oder Haltedauerklasse.
    /// Ohne Uhrzeit stehen Trades bei Stunde, Haltedauer und Trade-Nummer unter `ohneUhrzeit`. Bei Stunde und
    /// Trade-Nummer entscheidet der Kauf zur Eröffnung (`Trade.einstiegOhneUhrzeit`), bei der Haltedauer der ganze
    /// Trade (`Trade.nurDatum`): Ein Hand-Trade ohne Ausstiegszeit hat eine Stunde, aber keine Haltedauer.
    public var schluessel: String

    public static let ohneUhrzeit = "ohneUhrzeit"
    public var kennzahlen: Kennzahlen
}

extension Kennzahlen {
    /// Kennzahlen je Gruppe, sortiert nach Schlüssel (Zahlen numerisch).
    /// - Parameter zeitzone: Zeitzone für Wochentag, Stunde und Tagesgrenze, in der Regel die des Nutzers.
    public static func aufschluesseln(_ trades: [Trade], nach dimension: Aufteilung,
                                      zeitzone: TimeZone) -> [Gruppe] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return gruppen(trades, schluessel: schluesselJeTrade(trades, dimension: dimension, kalender: kalender))
    }

    /// Trade-Nummer am Tag (`Aufteilung.tradeNummerAmTag`) mit einer Sammelgruppe: Ab der Nummer `sammelnAb` stehen
    /// alle Trades unter dem Schlüssel dieser Nummer, bei 8 also der achte und jeder spätere unter „8“. Die Trades
    /// ohne Uhrzeit des Einstiegs bleiben unter `Gruppe.ohneUhrzeit`.
    ///
    /// Für Ansichten, die späte Trades zusammenfassen. Die Zuordnung kommt von hier, damit keine Ansicht sie
    /// nachrechnet: Die Karte der App zählte die Nummer selbst und je Trade statt je Eröffnung. Ein Kauf, in zwei
    /// Teilen verkauft, stand dort unter Nummer 1 und 2, in der Erweiterung beide unter 1 (fünfte ChatGPT-Prüfung
    /// 24.12.2026, FÜ1).
    public static func tradeNummernAmTag(_ trades: [Trade], zeitzone: TimeZone, sammelnAb: Int) -> [Gruppe] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        let schluessel = schluesselJeTrade(trades, dimension: .tradeNummerAmTag, kalender: kalender).map { einzeln in
            Int(einzeln).map { String(min($0, sammelnAb)) } ?? einzeln
        }
        return gruppen(trades, schluessel: schluessel)
    }

    /// Kennzahlen je Schlüssel; `schluessel` trägt einen Eintrag je Trade, in der Reihenfolge von `trades`.
    private static func gruppen(_ trades: [Trade], schluessel: [String]) -> [Gruppe] {
        Dictionary(grouping: trades.indices) { schluessel[$0] }
            .map { Gruppe(schluessel: $0.key, kennzahlen: Kennzahlen(trades: $0.value.map { trades[$0] })) }
            .sorted { a, b in
                if let x = Int(a.schluessel), let y = Int(b.schluessel) { return x < y }
                return a.schluessel < b.schluessel
            }
    }

    private static func schluesselJeTrade(_ trades: [Trade], dimension: Aufteilung,
                                          kalender: Calendar) -> [String] {
        switch dimension {
        case .symbol:
            return trades.map(\.symbol)
        case .richtung:
            return trades.map(\.richtung.rawValue)
        case .wochentag:
            // Calendar zählt Sonntag als 1; umgerechnet auf ISO mit Montag = 1.
            // Eröffnungstag statt Rohzeit: Buchungen nur mit Datum fielen westlich von UTC auf den Vortag (M3).
            return trades.map { String((kalender.component(.weekday, from: $0.eroeffnungstag(kalender)) + 5) % 7 + 1) }
        case .stunde:
            return trades.map {
                $0.einstiegOhneUhrzeit(im: kalender) ? Gruppe.ohneUhrzeit
                    : String(kalender.component(.hour, from: $0.openTime))
            }
        case .haltedauer:
            return trades.map { $0.nurDatum ? Gruppe.ohneUhrzeit : Haltedauerklasse($0.holdingTime).rawValue }
        case .tradeNummerAmTag:
            var ergebnis = Array(repeating: "", count: trades.count)
            var eroeffnungen: [Date: [String]] = [:]
            for i in trades.indices.sorted(by: { (trades[$0].openTime, trades[$0].id) < (trades[$1].openTime, trades[$1].id) }) {
                // Ohne Uhrzeit ist die Reihenfolge am Tag unbekannt; solche Trades zählen nicht mit.
                guard !trades[i].einstiegOhneUhrzeit(im: kalender) else { ergebnis[i] = Gruppe.ohneUhrzeit; continue }
                // Teilverkäufe einer Position tragen dieselbe Nummer.
                let tag = kalender.startOfDay(for: trades[i].openTime)
                let schluessel = trades[i].einstiegsschluessel
                if !eroeffnungen[tag, default: []].contains(schluessel) { eroeffnungen[tag, default: []].append(schluessel) }
                ergebnis[i] = String(eroeffnungen[tag]!.firstIndex(of: schluessel)! + 1)
            }
            return ergebnis
        case .nachVorherigem:
            var ergebnis = Array(repeating: "", count: trades.count)
            var vorher: Trade.Outcome?
            // Nach der gespeicherten Zeit stand ein Datum westlich von UTC vor einem Schluss vom Vorabend: App und
            // PDF nannten andere Gruppen als die Erweiterung, die das Datum beim Lesen rückt.
            let stellen = trades.map { $0.schlussstelle(kalender) }
            for i in trades.indices.sorted(by: { (stellen[$0], trades[$0].id) < (stellen[$1], trades[$1].id) }) {
                switch vorher {
                case nil: ergebnis[i] = "erster"
                case .win: ergebnis[i] = "nachGewinn"
                case .loss: ergebnis[i] = "nachVerlust"
                case .breakeven: ergebnis[i] = "nachBreakeven"
                }
                vorher = trades[i].outcome
            }
            return ergebnis
        }
    }
}
