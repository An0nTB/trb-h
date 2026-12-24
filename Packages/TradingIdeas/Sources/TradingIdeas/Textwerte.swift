import Foundation

/// Kurs, der in JSON als Text steht ("18532.5"). Grund: Über `Double` gelesen wird aus 3.133 je nach Plattform
/// 3.132999999999999488. Geschrieben wird immer Text; gelesen werden Text und Zahl.
@propertyWrapper
public struct Kurstext: Sendable, Equatable, Codable {
    public var wrappedValue: Decimal

    public init(wrappedValue: Decimal) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let text = try? c.decode(String.self) {
            guard let wert = Kurstext.lies(text) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Kein Kurs: \(text)")
            }
            wrappedValue = wert
        } else {
            // Zahl statt Text: über die kürzeste Schreibweise des Double ("3.133"), nicht über seine Binärstellen.
            let zahl = try c.decode(Double.self)
            guard zahl.isFinite, let wert = Decimal(string: zahl.description, locale: Kurstext.posix) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Kein Kurs: \(zahl)")
            }
            wrappedValue = wert
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Kurstext.schreibe(wrappedValue))
    }

    static let posix = Locale(identifier: "en_US_POSIX")

    /// Liest genau "18532.5" oder "-0.25": Ziffern, höchstens ein Punkt, Minus nur vorn. Komma, Tausenderzeichen,
    /// Exponent und alles andere ergeben `nil`. So streng, weil `Decimal(string:)` sonst still den Anfang nimmt:
    /// aus "18.532,5" würde 18.532.
    public static func lies(_ text: String) -> Decimal? {
        let sauber = text.trimmingCharacters(in: .whitespaces)
        var vor = 0, nach = 0, punkte = 0
        for (i, z) in sauber.unicodeScalars.enumerated() {
            switch z.value {
            case 48...57: if punkte == 0 { vor += 1 } else { nach += 1 }
            case 46: punkte += 1
            case 45 where i == 0: break
            default: return nil
            }
        }
        guard vor > 0, punkte <= 1, punkte == 0 || nach > 0 else { return nil }
        return Decimal(string: sauber, locale: posix)
    }

    /// Schreibt ohne Nullen am Ende der Nachkommastellen ("1000.5", nie "1000.50"). So hängt der Text nicht davon
    /// ab, wie die Plattform die Zahl intern hält.
    public static func schreibe(_ wert: Decimal) -> String {
        let text = NSDecimalNumber(decimal: wert).description(withLocale: posix)
        guard text.contains(".") else { return text }
        var kurz = Substring(text)
        while kurz.hasSuffix("0") { kurz.removeLast() }
        if kurz.hasSuffix(".") { kurz.removeLast() }
        return String(kurz)
    }
}

/// Wie `Kurstext`, für Felder, die fehlen dürfen.
@propertyWrapper
public struct KurstextOptional: Sendable, Equatable, Codable {
    public var wrappedValue: Decimal?

    public init(wrappedValue: Decimal?) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        wrappedValue = c.decodeNil() ? nil : try Kurstext(from: decoder).wrappedValue
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        if let wert = wrappedValue {
            try c.encode(Kurstext.schreibe(wert))
        } else {
            try c.encodeNil()
        }
    }
}

/// Zeitpunkt, der in JSON als Text nach ISO 8601 steht ("2026-12-28T08:00:00Z"), immer in vollen Sekunden.
/// Grund: So hängt die Datei nicht davon ab, wie ein `JSONDecoder` eingestellt ist, und ein Zeitpunkt ist nach
/// Schreiben und Lesen derselbe. Gelesen wird nur Text mit Zeitzone ("Z" oder "+01:00"); Bruchteile entfallen.
/// Lesen und Schreiben sind hier selbst ausgeschrieben, damit macOS und Linux genau dieselben Texte annehmen.
@propertyWrapper
public struct Zeittext: Sendable, Equatable, Codable {
    private var wert: Date

    public var wrappedValue: Date {
        get { wert }
        set { wert = Zeittext.abgerundet(newValue) }
    }

    public init(wrappedValue: Date) { wert = Zeittext.abgerundet(wrappedValue) }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        let text = try c.decode(String.self)
        guard let zeit = Zeittext.lies(text) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Keine Zeit mit Zeitzone: \(text)")
        }
        wert = zeit
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Zeittext.schreibe(wert))
    }

    /// Die volle Sekunde, in der `zeit` liegt.
    public static func abgerundet(_ zeit: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: zeit.timeIntervalSinceReferenceDate.rounded(.down))
    }

    /// Die nächste volle Sekunde, die nicht vor `zeit` liegt.
    public static func aufgerundet(_ zeit: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: zeit.timeIntervalSinceReferenceDate.rounded(.up))
    }

    /// Liest genau "2026-12-28T09:00:00+01:00" oder "…Z", wahlweise mit Sekundenbruchteilen (".750"), die entfallen.
    /// Ohne Zeitzone, mit Leerzeichen statt "T", mit "+0100" oder mit einem Datum, das es nicht gibt: `nil`.
    public static func lies(_ text: String) -> Date? {
        let z = Array(text.trimmingCharacters(in: .whitespaces).unicodeScalars)
        guard let teile = zahlen(z.prefix(19), muster: "dddd-dd-ddTdd:dd:dd"), z.count > 19 else { return nil }
        var i = 19
        if z[i] == "." {
            let start = i + 1
            i = start
            while i < z.count, istZiffer(z[i]) { i += 1 }
            guard i > start else { return nil }
        }
        // Zeitzone: "Z" oder ein Abstand zur Weltzeit wie "+01:00".
        var versatz = 0
        if z.count == i + 6, z[i] == "+" || z[i] == "-", let zone = zahlen(z[(i + 1)...], muster: "dd:dd"),
           zone[0] <= 23, zone[1] <= 59 {
            versatz = (zone[0] * 3600 + zone[1] * 60) * (z[i] == "-" ? -1 : 1)
        } else if z.count != i + 1 || z[i] != "Z" {
            return nil
        }
        let wunsch = DateComponents(year: teile[0], month: teile[1], day: teile[2], hour: teile[3], minute: teile[4],
                                    second: teile[5])
        guard let zeit = weltkalender.date(from: wunsch) else { return nil }
        // Was es nicht gibt (30. Februar, 24 Uhr, Sekunde 60), schöbe der Kalender weiter: Dann geht die Probe nicht auf.
        let k = weltkalender.dateComponents([.year, .month, .day, .hour, .minute, .second], from: zeit)
        guard [k.year, k.month, k.day, k.hour, k.minute, k.second] == teile.map(Optional.some) else { return nil }
        return zeit.addingTimeInterval(TimeInterval(-versatz))
    }

    /// Schreibt in Weltzeit: "2026-12-28T08:00:00Z".
    public static func schreibe(_ zeit: Date) -> String {
        let t = weltkalender.dateComponents([.year, .month, .day, .hour, .minute, .second], from: abgerundet(zeit))
        func stellen(_ wert: Int?, _ breite: Int) -> String {
            let text = String(wert ?? 0)
            return String(repeating: "0", count: max(0, breite - text.count)) + text
        }
        return "\(stellen(t.year, 4))-\(stellen(t.month, 2))-\(stellen(t.day, 2))"
            + "T\(stellen(t.hour, 2)):\(stellen(t.minute, 2)):\(stellen(t.second, 2))Z"
    }

    /// Schreibt in der Ortszeit von `zone` mit ihrem Abstand zur Weltzeit: "2026-12-28T09:00:00+01:00". `lies` nimmt
    /// genau diesen Text wieder an. Für Texte an Menschen und an das Modell; in Dateien steht Weltzeit.
    public static func schreibe(_ zeit: Date, in zone: TimeZone) -> String {
        schreibe(zeit, versatz: zone.secondsFromGMT(for: abgerundet(zeit)))
    }

    /// `versatz`: Abstand der Ortszeit zur Weltzeit in Sekunden, östlich von Greenwich über null.
    static func schreibe(_ zeit: Date, versatz: Int) -> String {
        let ganz = abgerundet(zeit)
        // Ein Abstand mit Sekunden (Ortszeiten vor 1900) oder ab 24 Stunden passt nicht in "+hh:mm": dann Weltzeit.
        guard versatz % 60 == 0, abs(versatz) < 86_400 else { return schreibe(ganz) }
        let ort = schreibe(ganz.addingTimeInterval(TimeInterval(versatz))).dropLast()
        let betrag = abs(versatz)
        func zwei(_ wert: Int) -> String { wert < 10 ? "0\(wert)" : "\(wert)" }
        return ort + (versatz < 0 ? "-" : "+") + zwei(betrag / 3600) + ":" + zwei(betrag % 3600 / 60)
    }

    private static let weltkalender: Calendar = {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = TimeZone(secondsFromGMT: 0)!
        return kalender
    }()

    private static func istZiffer(_ zeichen: Unicode.Scalar) -> Bool { (48...57).contains(zeichen.value) }

    /// Vergleicht `zeichen` mit `muster` ("d" steht für eine Ziffer, alles andere für sich selbst) und liefert die
    /// Zahlen der Ziffernblöcke; `nil`, wenn Länge oder ein Zeichen nicht passt.
    private static func zahlen(_ zeichen: ArraySlice<Unicode.Scalar>, muster: String) -> [Int]? {
        let soll = Array(muster.unicodeScalars)
        guard zeichen.count == soll.count else { return nil }
        var ergebnis: [Int] = []
        var imBlock = false
        for (ist, erwartet) in zip(zeichen, soll) {
            if erwartet == "d" {
                guard istZiffer(ist) else { return nil }
                let ziffer = Int(ist.value) - 48
                if imBlock {
                    ergebnis[ergebnis.count - 1] = ergebnis[ergebnis.count - 1] * 10 + ziffer
                } else {
                    ergebnis.append(ziffer)
                }
                imBlock = true
            } else {
                guard ist == erwartet else { return nil }
                imBlock = false
            }
        }
        return ergebnis
    }
}

/// Wie `Zeittext`, für Felder, die fehlen dürfen.
@propertyWrapper
public struct ZeittextOptional: Sendable, Equatable, Codable {
    private var wert: Date?

    public var wrappedValue: Date? {
        get { wert }
        set { wert = newValue.map(Zeittext.abgerundet) }
    }

    public init(wrappedValue: Date?) { wert = wrappedValue.map(Zeittext.abgerundet) }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        wert = c.decodeNil() ? nil : try Zeittext(from: decoder).wrappedValue
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        if let zeit = wert {
            try c.encode(Zeittext.schreibe(zeit))
        } else {
            try c.encodeNil()
        }
    }
}

extension KeyedDecodingContainer {
    /// Ein fehlender Schlüssel ist bei `KurstextOptional` kein Fehler, sondern `nil`.
    public func decode(_ typ: KurstextOptional.Type, forKey key: Key) throws -> KurstextOptional {
        try decodeIfPresent(typ, forKey: key) ?? KurstextOptional(wrappedValue: nil)
    }

    /// Ein fehlender Schlüssel ist bei `ZeittextOptional` kein Fehler, sondern `nil`.
    public func decode(_ typ: ZeittextOptional.Type, forKey key: Key) throws -> ZeittextOptional {
        try decodeIfPresent(typ, forKey: key) ?? ZeittextOptional(wrappedValue: nil)
    }
}

extension KeyedEncodingContainer {
    /// Leere Felder stehen nicht in der Datei.
    public mutating func encode(_ wert: KurstextOptional, forKey key: Key) throws {
        guard wert.wrappedValue != nil else { return }
        try encodeIfPresent(wert, forKey: key)
    }

    /// Leere Felder stehen nicht in der Datei.
    public mutating func encode(_ wert: ZeittextOptional, forKey key: Key) throws {
        guard wert.wrappedValue != nil else { return }
        try encodeIfPresent(wert, forKey: key)
    }
}
