import Foundation
import TradingCore

/// Wertklasse einer Idee. Doc 02 Nr. 91: alle Märkte, für die Henry Kurse hat oder der Nutzer Niveaus einträgt.
public enum Wertklasse: String, Sendable, Codable, CaseIterable {
    case index, aktie, krypto, devisen, rohstoff, sonstiges
}

public enum Ideenrichtung: String, Sendable, Codable, CaseIterable {
    case long, short

    /// +1 für long, −1 für short.
    public var vorzeichen: Decimal { self == .long ? 1 : -1 }
}

public enum Ideenart: String, Sendable, Codable, CaseIterable {
    case ausbruch, ruecklauf, umkehr, spanne
}

/// Wann aus der Idee ein Trade wird (Doc 74 P5: der Auslöser ist eine Bedingung, kein bloßer Kurs).
/// Die Bedingung beschreibt einen Zustand: Sie ist erfüllt, sobald der Kurs auf der genannten Seite steht.
public enum Ausloesebedingung: String, Sendable, Codable, CaseIterable {
    /// „wenn der Kurs auf X steigt“: erfüllt, sobald der Kurs bei X oder darüber steht.
    case steigtAuf
    /// „wenn der Kurs auf X fällt“: erfüllt, sobald der Kurs bei X oder darunter steht.
    case faelltAuf
}

/// Drei Stufen statt Prozent (Doc 74 P6): Prozentwerte täuschen Genauigkeit vor.
public enum Konfidenz: String, Sendable, Codable, CaseIterable, Comparable {
    case niedrig, mittel, hoch

    private var rang: Int {
        switch self {
        case .niedrig: 0
        case .mittel: 1
        case .hoch: 2
        }
    }

    public static func < (a: Konfidenz, b: Konfidenz) -> Bool { a.rang < b.rang }
}

/// Wann die Idee geschrieben wurde: am Handelstag selbst oder davor (Abendlauf, Doc 02 Nr. 93).
/// Henry leitet das beim Annehmen aus der Uhrzeit ab, das Modell liefert es nicht.
public enum Ideenhorizont: String, Sendable, Codable, CaseIterable {
    case heute, folgetag
}

/// Richtung und Kurse, die Vorschlag und angenommene Idee gemeinsam haben.
public protocol Ideenniveaus {
    var richtung: Ideenrichtung { get }
    var ausloeser: Decimal { get }
    var stop: Decimal { get }
    var ziel1: Decimal { get }
}

extension Ideenniveaus {
    /// Geplantes Risiko je Einheit in Punkten: Abstand vom Auslöser zum Stop, das ist 1 R.
    /// Null oder negativ, wenn der Stop nicht auf der Verlustseite liegt; bei geprüften Ideen immer über null.
    public var risiko: Decimal { (ausloeser - stop) * richtung.vorzeichen }

    /// Abstand vom Auslöser zum ersten Ziel in Punkten; null oder negativ, wenn das Ziel auf der falschen Seite liegt.
    public var chance: Decimal { (ziel1 - ausloeser) * richtung.vorzeichen }

    /// Verhältnis Chance zu Risiko am ersten Ziel; `nil`, wenn der Stop nicht auf der Verlustseite liegt.
    public var chanceRisiko: Decimal? { risiko > 0 ? chance / risiko : nil }
}

/// Was Claude je Idee liefert (Doc 74 P5). Ungeprüft: Erst `Ideenpruefung.pruefe` macht daraus eine `Handelsidee`.
/// Kurse in der Kurswährung des Werts, so wie der Nutzer sie in seiner Plattform sieht.
public struct Ideenvorschlag: Sendable, Equatable, Codable, Ideenniveaus {
    /// Der Wert, geschrieben wie im Marktbild.
    public var symbol: String
    /// Der Handelstag aus dem Marktbild, für den die Idee gilt.
    public var handelstag: Journaltag
    public var richtung: Ideenrichtung
    public var art: Ideenart
    public var bedingung: Ausloesebedingung
    /// Kurs der Bedingung ("Kauf, wenn der Kurs auf X steigt").
    @Kurstext public var ausloeser: Decimal
    /// Zeitfenster, in dem der Auslöser gilt.
    @Zeittext public var gueltigVon: Date
    @Zeittext public var gueltigBis: Date
    @Kurstext public var stop: Decimal
    @Kurstext public var ziel1: Decimal
    @KurstextOptional public var ziel2: Decimal?
    public var begruendung: String
    /// "Die Idee verfällt, wenn …"
    public var verfaelltWenn: String
    public var konfidenz: Konfidenz
    /// Wahr, wenn das Zeitfenster bewusst über einen wichtigen Termin läuft; sonst lehnt die Prüfung das ab.
    public var ueberTermin: Bool
    /// Muss den Pflichtsatz enthalten (`Handelsidee.pflichtsatz`).
    public var hinweis: String

    public init(symbol: String, handelstag: Journaltag, richtung: Ideenrichtung, art: Ideenart,
                bedingung: Ausloesebedingung, ausloeser: Decimal, gueltigVon: Date, gueltigBis: Date, stop: Decimal,
                ziel1: Decimal, ziel2: Decimal? = nil, begruendung: String, verfaelltWenn: String,
                konfidenz: Konfidenz, ueberTermin: Bool = false, hinweis: String = Handelsidee.pflichtsatz) {
        self.symbol = symbol
        self.handelstag = handelstag
        self.richtung = richtung
        self.art = art
        self.bedingung = bedingung
        self.ausloeser = ausloeser
        self.gueltigVon = gueltigVon
        self.gueltigBis = gueltigBis
        self.stop = stop
        self.ziel1 = ziel1
        self.ziel2 = ziel2
        self.begruendung = begruendung
        self.verfaelltWenn = verfaelltWenn
        self.konfidenz = konfidenz
        self.ueberTermin = ueberTermin
        self.hinweis = hinweis
    }

    /// Fehlen `ueberTermin` oder `hinweis`, ist das kein Lesefehler: `ueberTermin` gilt als falsch, und ohne
    /// Hinweis lehnt die Prüfung die Idee mit dem Grund "Pflichtsatz fehlt" ab.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try c.decode(String.self, forKey: .symbol)
        handelstag = try c.decode(Journaltag.self, forKey: .handelstag)
        richtung = try c.decode(Ideenrichtung.self, forKey: .richtung)
        art = try c.decode(Ideenart.self, forKey: .art)
        bedingung = try c.decode(Ausloesebedingung.self, forKey: .bedingung)
        _ausloeser = try c.decode(Kurstext.self, forKey: .ausloeser)
        _gueltigVon = try c.decode(Zeittext.self, forKey: .gueltigVon)
        _gueltigBis = try c.decode(Zeittext.self, forKey: .gueltigBis)
        _stop = try c.decode(Kurstext.self, forKey: .stop)
        _ziel1 = try c.decode(Kurstext.self, forKey: .ziel1)
        _ziel2 = try c.decode(KurstextOptional.self, forKey: .ziel2)
        begruendung = try c.decode(String.self, forKey: .begruendung)
        verfaelltWenn = try c.decode(String.self, forKey: .verfaelltWenn)
        konfidenz = try c.decode(Konfidenz.self, forKey: .konfidenz)
        ueberTermin = try c.decodeIfPresent(Bool.self, forKey: .ueberTermin) ?? false
        hinweis = try c.decodeIfPresent(String.self, forKey: .hinweis) ?? ""
    }
}

/// Eine angenommene Handelsidee im festen Schema (Doc 74 P5). Es gibt sie nur als Ergebnis von
/// `Ideenpruefung.pruefe`: Kennung, Annahmezeit, Horizont, Wertklasse und spätesten Schluss setzt Henry.
public struct Handelsidee: Sendable, Equatable, Codable, Identifiable, Ideenniveaus {
    /// Der Satz, den jede Idee tragen muss (Doc 02 Nr. 62).
    public static let pflichtsatz = "Einschätzungen von Claude sind keine Anlageberatung und können falsch sein."

    /// Von Henry vergeben: Handelstag, Wert, laufende Nummer, etwa "2026-12-28-DE40-1".
    public var id: String
    /// Wann Henry die Idee angenommen hat. Kurse davor zählen bei der Auflösung nicht.
    @Zeittext public var angenommen: Date
    /// Der Handelstag, für den die Idee gilt.
    public var handelstag: Journaltag
    public var horizont: Ideenhorizont
    public var symbol: String
    public var klasse: Wertklasse
    public var richtung: Ideenrichtung
    public var art: Ideenart
    public var bedingung: Ausloesebedingung
    /// Kurs der Bedingung ("Kauf, wenn der Kurs auf X steigt").
    @Kurstext public var ausloeser: Decimal
    /// Zeitfenster, in dem der Auslöser gilt.
    @Zeittext public var gueltigVon: Date
    @Zeittext public var gueltigBis: Date
    /// Spätester Ausstieg: 22:00 deutscher Zeit am Handelstag, bei Krypto 24 Stunden nach der Annahme (Doc 74 P3).
    @Zeittext public var schluss: Date
    /// Eröffnung des Handelstags für diesen Wert, wie das Marktbild sie bei der Annahme nannte; fehlt bei Werten ohne
    /// Eröffnung und in Dateien, die davon noch nichts wussten.
    @ZeittextOptional public var eroeffnung: Date?
    @Kurstext public var stop: Decimal
    @Kurstext public var ziel1: Decimal
    @KurstextOptional public var ziel2: Decimal?
    public var begruendung: String
    /// "Die Idee verfällt, wenn …"
    public var verfaelltWenn: String
    public var konfidenz: Konfidenz
    /// Wahr, wenn das Zeitfenster bewusst über einen wichtigen Termin läuft.
    public var ueberTermin: Bool
    public var hinweis: String

    public init(id: String, angenommen: Date, handelstag: Journaltag, horizont: Ideenhorizont = .heute,
                symbol: String, klasse: Wertklasse, richtung: Ideenrichtung, art: Ideenart,
                bedingung: Ausloesebedingung, ausloeser: Decimal, gueltigVon: Date, gueltigBis: Date, schluss: Date,
                eroeffnung: Date? = nil, stop: Decimal, ziel1: Decimal, ziel2: Decimal? = nil, begruendung: String,
                verfaelltWenn: String, konfidenz: Konfidenz, ueberTermin: Bool = false,
                hinweis: String = Handelsidee.pflichtsatz) {
        self.id = id
        self.angenommen = angenommen
        self.handelstag = handelstag
        self.horizont = horizont
        self.symbol = symbol
        self.klasse = klasse
        self.richtung = richtung
        self.art = art
        self.bedingung = bedingung
        self.ausloeser = ausloeser
        self.gueltigVon = gueltigVon
        self.gueltigBis = gueltigBis
        self.schluss = schluss
        self.eroeffnung = eroeffnung
        self.stop = stop
        self.ziel1 = ziel1
        self.ziel2 = ziel2
        self.begruendung = begruendung
        self.verfaelltWenn = verfaelltWenn
        self.konfidenz = konfidenz
        self.ueberTermin = ueberTermin
        self.hinweis = hinweis
    }

    /// Ab hier gilt die Idee: Beginn ihres Zeitfensters, frühestens die Annahme. Kurse davor zählen nicht.
    public var beginn: Date { max(gueltigVon, angenommen) }

    /// Ab hier steht die Idee fest: Sie hat begonnen oder der Markt hat eröffnet, je nachdem, was zuerst eintritt.
    /// Davor darf ein späterer Lauf sie ersetzen oder streichen; gezählt wird die Fassung, die dann stand
    /// (Doc 74 Abschnitt 9b). Eine Idee, die nach der Eröffnung angenommen wird, steht sofort fest.
    public var festAb: Date { eroeffnung.map { min($0, beginn) } ?? beginn }

    /// Wahr, sobald die Idee um `jetzt` feststeht. Gemessen wird in vollen Sekunden, so wie die Zeiten in der Datei
    /// stehen (`Zeittext.aufgerundet`): Eine Idee, die nach der Eröffnung angenommen wird, steht schon in der Sekunde
    /// ihrer Annahme fest, nicht erst mit deren Ende.
    public func stehtFest(um jetzt: Date) -> Bool { Zeittext.aufgerundet(jetzt) >= festAb }
}

/// Eine Idee, die gestrichen oder durch eine neue Fassung ersetzt wurde, bevor sie feststand. Sie zählt in keiner
/// Bilanz und belegt keinen der Plätze je Wert und Tag; ihre Kennung bleibt vergeben.
public struct GestricheneIdee: Sendable, Equatable, Codable {
    public var idee: Handelsidee
    @Zeittext public var gestrichenUm: Date
    /// Begründung des Laufs, der gestrichen hat; leer, wenn er keine nannte.
    public var grund: String
    /// Kennung der Idee, die an ihre Stelle trat; fehlt bei einer bloßen Streichung.
    public var ersetztDurch: String?

    public init(idee: Handelsidee, gestrichenUm: Date, grund: String, ersetztDurch: String? = nil) {
        self.idee = idee
        self.gestrichenUm = gestrichenUm
        self.grund = grund
        self.ersetztDurch = ersetztDurch
    }
}

/// "Heute kein Trade" für einen Wert (Doc 74 P7): ein gültiges Ergebnis eines Laufs, mit einem Satz Begründung.
public struct KeinTrade: Sendable, Equatable, Codable {
    public var handelstag: Journaltag
    public var symbol: String
    public var grund: String
    @Zeittext public var vermerkt: Date

    public init(handelstag: Journaltag, symbol: String, grund: String, vermerkt: Date) {
        self.handelstag = handelstag
        self.symbol = symbol
        self.grund = grund
        self.vermerkt = vermerkt
    }
}

/// Die Datei, die die Erweiterung neben den Export schreibt und die Henry liest (Doc 02 Nr. 89).
/// Sie enthält nur Ideen, die `Ideenpruefung.pruefe` angenommen hat. Nur die Erweiterung schreibt sie
/// (`Ideenspeicher`); die App liest. So hat jede Datei im Export-Ordner genau einen Schreiber.
public struct Ideendatei: Sendable, Equatable, Codable {
    public static let dateiname = "trading-buddy-handelsideen.json"
    public static let aktuellesFormat = 1

    public enum Dateifehler: Error, Equatable, LocalizedError {
        /// Die Datei stammt von einer neueren Fassung; ihr Inhalt wird nicht geraten.
        case neueresFormat(Int)

        public var errorDescription: String? {
            switch self {
            case .neueresFormat(let format):
                "Die Datei mit den Handelsideen hat das Format \(format). Diese Fassung liest bis Format "
                    + "\(Ideendatei.aktuellesFormat)."
            }
        }
    }

    public var format: Int
    @Zeittext public var geschrieben: Date
    /// Die Ideen, die stehen. Nichts wird je entfernt außer durch Streichen oder Ersetzen vor `Handelsidee.festAb`.
    public var ideen: [Handelsidee]
    public var keinTrade: [KeinTrade]
    /// Gestrichene und ersetzte Ideen. Fehlt in Dateien, die davon noch nichts wussten.
    public var gestrichen: [GestricheneIdee]

    public init(format: Int = Ideendatei.aktuellesFormat, geschrieben: Date, ideen: [Handelsidee],
                keinTrade: [KeinTrade] = [], gestrichen: [GestricheneIdee] = []) {
        self.format = format
        self.geschrieben = geschrieben
        self.ideen = ideen
        self.keinTrade = keinTrade
        self.gestrichen = gestrichen
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(Int.self, forKey: .format)
        _geschrieben = try c.decode(Zeittext.self, forKey: .geschrieben)
        ideen = try c.decode([Handelsidee].self, forKey: .ideen)
        keinTrade = try c.decodeIfPresent([KeinTrade].self, forKey: .keinTrade) ?? []
        gestrichen = try c.decodeIfPresent([GestricheneIdee].self, forKey: .gestrichen) ?? []
    }

    /// Jede Kennung, die es in dieser Datei je gab: die der stehenden und die der gestrichenen Ideen.
    public var vergebeneKennungen: Set<String> { Set(ideen.map(\.id)).union(gestrichen.map(\.idee.id)) }

    private struct Kopf: Decodable { var format: Int }

    /// Liest die Datei. Ein neueres Format ergibt `Dateifehler.neueresFormat`, kein halbes Ergebnis.
    public static func lies(_ daten: Data) throws -> Ideendatei {
        let format = try JSONDecoder().decode(Kopf.self, from: daten).format
        guard format <= aktuellesFormat else { throw Dateifehler.neueresFormat(format) }
        return try JSONDecoder().decode(Ideendatei.self, from: daten)
    }

    public func daten() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }
}
