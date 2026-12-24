import Foundation
import TradingCore

/// Was ein Lauf an das Werkzeug `speichere_handelsideen` übergibt: Vorschläge, Absagen ("heute kein Trade") und
/// Streichungen. Jeder Eintrag wird für sich gelesen: Ein unlesbarer kostet nur sich selbst und steht in
/// `lesefehler`, die übrigen gelten.
public struct Ideenauftrag: Sendable, Equatable {
    /// Ein Vorschlag, wahlweise als neue Fassung einer vorhandenen Idee.
    public struct Eintrag: Sendable, Equatable, Decodable {
        public var vorschlag: Ideenvorschlag
        /// Kennung der Idee, die dieser Vorschlag ablöst; fehlt bei einer neuen Idee.
        public var ersetzt: String?

        public init(vorschlag: Ideenvorschlag, ersetzt: String? = nil) {
            self.vorschlag = vorschlag
            self.ersetzt = ersetzt
        }

        private enum Schluessel: String, CodingKey { case ersetzt }

        /// Die Felder des Vorschlags und `ersetzt` stehen im selben Objekt.
        public init(from decoder: any Decoder) throws {
            vorschlag = try Ideenvorschlag(from: decoder)
            let c = try decoder.container(keyedBy: Schluessel.self)
            ersetzt = try c.decodeIfPresent(String.self, forKey: .ersetzt).flatMap(Ideenauftrag.ohneRand)
        }
    }

    /// "Kein Trade" für einen Wert und Handelstag, mit einem Satz Begründung.
    public struct Absage: Sendable, Equatable, Decodable {
        public var symbol: String
        public var handelstag: Journaltag
        public var grund: String

        public init(symbol: String, handelstag: Journaltag, grund: String) {
            self.symbol = symbol
            self.handelstag = handelstag
            self.grund = grund
        }
    }

    /// Eine Idee, die der Lauf streichen will; das geht nur vor `Handelsidee.festAb`.
    public struct Streichung: Sendable, Equatable, Decodable {
        public var kennung: String
        /// Leer, wenn der Lauf keinen Grund nennt.
        public var grund: String

        public init(kennung: String, grund: String = "") {
            self.kennung = kennung
            self.grund = grund
        }

        private enum CodingKeys: String, CodingKey { case kennung, grund }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kennung = try c.decode(String.self, forKey: .kennung)
            grund = try c.decodeIfPresent(String.self, forKey: .grund) ?? ""
        }
    }

    /// Ein Eintrag, der sich nicht lesen ließ.
    public struct Lesefehler: Sendable, Equatable {
        /// Name der Liste: "ideen", "keinTrade" oder "streichen".
        public var liste: String
        /// Stelle in der Liste, ab 1 gezählt; 0, wenn die Liste selbst nicht lesbar war.
        public var nummer: Int
        public var meldung: String

        public init(liste: String, nummer: Int, meldung: String) {
            self.liste = liste
            self.nummer = nummer
            self.meldung = meldung
        }
    }

    public var ideen: [Eintrag]
    public var keinTrade: [Absage]
    public var streichen: [Streichung]
    public var lesefehler: [Lesefehler]
    /// Felder des Auftrags, die es nicht gibt (etwa ein vertippter Listenname), nach Name sortiert.
    public var unbekannteFelder: [String]

    public init(ideen: [Eintrag] = [], keinTrade: [Absage] = [], streichen: [Streichung] = [],
                lesefehler: [Lesefehler] = [], unbekannteFelder: [String] = []) {
        self.ideen = ideen
        self.keinTrade = keinTrade
        self.streichen = streichen
        self.lesefehler = lesefehler
        self.unbekannteFelder = unbekannteFelder
    }

    /// Wahr, wenn der Auftrag nichts enthält, auch keinen unlesbaren Eintrag.
    public var istLeer: Bool { ideen.isEmpty && keinTrade.isEmpty && streichen.isEmpty && lesefehler.isEmpty }

    /// Liest den Auftrag: ein Objekt mit den Listen `ideen`, `keinTrade` und `streichen`, jede darf fehlen.
    /// Wirft nur, wenn `daten` kein JSON-Objekt ist. Eine Liste darf auch als Text mit JSON darin kommen: Manche
    /// Aufrufer verpacken verschachtelte Argumente so.
    public static func lies(_ daten: Data) throws -> Ideenauftrag {
        try JSONDecoder().decode(Gelesen.self, from: daten).auftrag
    }

    static func ohneRand(_ text: String) -> String? {
        let sauber = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return sauber.isEmpty ? nil : sauber
    }
}

// MARK: Lesen

private struct Feldname: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// Liest ein beliebiges JSON-Stück, ohne etwas daraus zu nehmen: So kommt eine Liste an einem unlesbaren Eintrag vorbei.
private struct Uebergangen: Decodable {
    init(from decoder: any Decoder) throws {}
}

/// Eine Liste, in der jeder Eintrag für sich gelesen wird.
private struct Einzelliste<T: Decodable>: Decodable {
    var eintraege: [T] = []
    var fehler: [(nummer: Int, meldung: String)] = []

    init(from decoder: any Decoder) throws {
        var liste = try decoder.unkeyedContainer()
        while !liste.isAtEnd {
            let stelle = liste.currentIndex
            do {
                eintraege.append(try liste.decode(T.self))
            } catch {
                fehler.append((stelle + 1, Lesemeldung.text(error)))
                // Nach einem Fehler steht die Liste noch auf demselben Eintrag: einmal ungelesen weiter.
                if liste.currentIndex == stelle { _ = try? liste.decode(Uebergangen.self) }
                if liste.currentIndex == stelle { break }
            }
        }
    }
}

private struct Gelesen: Decodable {
    var auftrag = Ideenauftrag()

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Feldname.self)
        auftrag.ideen = Self.liste(c, "ideen", &auftrag.lesefehler)
        auftrag.keinTrade = Self.liste(c, "keinTrade", &auftrag.lesefehler)
        auftrag.streichen = Self.liste(c, "streichen", &auftrag.lesefehler)
        let bekannt: Set<String> = ["ideen", "keinTrade", "streichen"]
        auftrag.unbekannteFelder = c.allKeys.map(\.stringValue).filter { !bekannt.contains($0) }.sorted()
    }

    private static func liste<T: Decodable>(_ c: KeyedDecodingContainer<Feldname>, _ name: String,
                                            _ fehler: inout [Ideenauftrag.Lesefehler]) -> [T] {
        let key = Feldname(name)
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return [] }
        var gelesen = try? c.decode(Einzelliste<T>.self, forKey: key)
        if gelesen == nil, let text = try? c.decode(String.self, forKey: key), let innen = text.data(using: .utf8) {
            gelesen = try? JSONDecoder().decode(Einzelliste<T>.self, from: innen)
        }
        guard let gelesen else {
            fehler.append(.init(liste: name, nummer: 0, meldung: "„\(name)“ ist keine Liste."))
            return []
        }
        fehler += gelesen.fehler.map { .init(liste: name, nummer: $0.nummer, meldung: $0.meldung) }
        return gelesen.eintraege
    }
}

/// Macht aus einem Lesefehler einen Satz, den das Modell beheben kann: welches Feld, was fehlt.
enum Lesemeldung {
    /// Felder mit festen Werten und was dort stehen darf.
    static let festeWerte: [String: [String]] = [
        "richtung": Ideenrichtung.allCases.map(\.rawValue),
        "art": Ideenart.allCases.map(\.rawValue),
        "bedingung": Ausloesebedingung.allCases.map(\.rawValue),
        "konfidenz": Konfidenz.allCases.map(\.rawValue),
    ]

    static func text(_ fehler: any Error) -> String {
        guard let lesefehler = fehler as? DecodingError else { return "Der Eintrag ist nicht lesbar." }
        switch lesefehler {
        case .keyNotFound(let key, _):
            return "Das Feld „\(key.stringValue)“ fehlt."
        case .valueNotFound(_, let kontext):
            return feld(kontext).map { "Das Feld „\($0)“ ist leer." } ?? "Der Eintrag ist leer."
        case .typeMismatch(_, let kontext):
            guard let name = feld(kontext) else { return "Der Eintrag ist kein Objekt mit Feldern." }
            return erlaubt(name) ?? "Das Feld „\(name)“ hat nicht die erwartete Form."
        case .dataCorrupted(let kontext):
            guard let name = feld(kontext) else { return "Der Eintrag ist nicht lesbar." }
            return erlaubt(name) ?? "Das Feld „\(name)“ ist nicht lesbar. \(kontext.debugDescription)"
        @unknown default:
            return "Der Eintrag ist nicht lesbar."
        }
    }

    /// Name des Feldes, an dem das Lesen scheiterte; `nil`, wenn es der Eintrag selbst war.
    private static func feld(_ kontext: DecodingError.Context) -> String? {
        guard let letzter = kontext.codingPath.last, letzter.intValue == nil else { return nil }
        return letzter.stringValue
    }

    private static func erlaubt(_ name: String) -> String? {
        festeWerte[name].map { "Das Feld „\(name)“ kennt nur: \($0.joined(separator: ", "))." }
    }
}
