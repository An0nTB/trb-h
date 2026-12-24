import Foundation
import TradingCore

/// Stand der Probe, wie die App ihn zuletzt gerechnet hat (`Ideenbilanz.Probeurteil`), für die Erweiterung.
public struct Probemeldung: Sendable, Equatable, Codable {
    public var stand: Ideenbilanz.Probestand
    /// Ausgelöste Ideen, die in die Probe zählen.
    public var ausgeloest: Int
    /// So viele braucht die Probe (`Ideenbilanz.Probe.zielAusgeloest`).
    public var zielAusgeloest: Int
    /// Mittleres Ergebnis dieser Ideen in R nach Kosten, auf vier Stellen; fehlt ohne ausgelöste Idee.
    @KurstextOptional public var erwartungswert: Decimal?

    public init(stand: Ideenbilanz.Probestand, ausgeloest: Int, zielAusgeloest: Int, erwartungswert: Decimal? = nil) {
        self.stand = stand
        self.ausgeloest = ausgeloest
        self.zielAusgeloest = zielAusgeloest
        self.erwartungswert = erwartungswert?.gerundet(4)
    }

    public init(_ urteil: Ideenbilanz.Probeurteil, probe: Ideenbilanz.Probe = Ideenbilanz.Probe()) {
        self.init(stand: urteil.stand, ausgeloest: urteil.ausgeloest, zielAusgeloest: probe.zielAusgeloest,
                  erwartungswert: urteil.erwartungswert)
    }

    /// Falsch, sobald das Kill-Kriterium gegriffen hat (Doc 02 Nr. 95): Dann nimmt Henry keine Ideen mehr an.
    public var nimmtIdeenAn: Bool { stand != .gekippt }

    /// Wahr, solange jede Idee "Probe, noch nicht bewertet" trägt (Doc 74 P10), wie `Probeurteil.nochNichtBewertet`.
    public var nochNichtBewertet: Bool { stand == .laeuft || stand == .nichtAuswertbar }
}

/// Was die App für die Erweiterung bereitlegt (Doc 74 Abschnitt 4): das Marktbild je Wert, die wichtigen Termine und
/// den Stand der Probe. Die App schreibt die Datei neben den Export, die Erweiterung liest sie nur.
///
/// Die App schreibt ein Marktbild aus Kerzen nur, wenn die letzte abgeschlossene Tageskerze der Handelstag davor
/// ist; das kann nur sie prüfen, weil nur sie den Börsenkalender hat. `sicht` fängt hier nur das Grobe ab.
public struct Marktbilddatei: Sendable, Equatable, Codable {
    public static let dateiname = "trading-buddy-marktbild.json"
    public static let aktuellesFormat = 1
    /// Ein letzter Kurs, der älter ist, zählt bei der Prüfung nicht (Richtwert, nicht belegt). Ohne ihn misst die
    /// Prüfung am Vortagesschluss, und "Auslöser schon erreicht" entfällt.
    public static let hoechstesKursalter: TimeInterval = 30 * 60
    /// Liegt der Zeitpunkt des letzten Kurses weiter als so in der Zukunft, stimmt eine Uhr nicht: Er zählt nicht.
    static let spielraumDerUhr: TimeInterval = 5 * 60

    public enum Dateifehler: Error, Equatable, LocalizedError {
        /// Die Datei stammt von einer neueren Fassung; ihr Inhalt wird nicht geraten.
        case neueresFormat(Int)

        public var errorDescription: String? {
            switch self {
            case .neueresFormat(let format):
                "Die Datei mit dem Marktbild hat das Format \(format). Diese Fassung liest bis Format "
                    + "\(Marktbilddatei.aktuellesFormat)."
            }
        }
    }

    public var format: Int
    @Zeittext public var geschrieben: Date
    /// Schalter der Funktion in den Einstellungen der App (Doc 02 Nr. 96).
    public var eingeschaltet: Bool
    /// Je Wert höchstens ein Marktbild; steht ein Wert doppelt da, zählt der erste.
    public var werte: [Marktbild]
    /// Wichtige Termine der Handelstage in `werte`. Welche wichtig sind, entscheidet die App.
    public var termine: [Ideentermin]
    /// Fehlt, solange die App noch keine Bilanz gerechnet hat.
    public var probe: Probemeldung?

    public init(format: Int = Marktbilddatei.aktuellesFormat, geschrieben: Date, eingeschaltet: Bool = true,
                werte: [Marktbild], termine: [Ideentermin] = [], probe: Probemeldung? = nil) {
        self.format = format
        self.geschrieben = geschrieben
        self.eingeschaltet = eingeschaltet
        self.werte = werte
        self.termine = termine
        self.probe = probe
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(Int.self, forKey: .format)
        _geschrieben = try c.decode(Zeittext.self, forKey: .geschrieben)
        eingeschaltet = try c.decode(Bool.self, forKey: .eingeschaltet)
        werte = try c.decode([Marktbild].self, forKey: .werte)
        termine = try c.decodeIfPresent([Ideentermin].self, forKey: .termine) ?? []
        probe = try c.decodeIfPresent(Probemeldung.self, forKey: .probe)
    }

    private struct Kopf: Decodable { var format: Int }

    /// Liest die Datei. Ein neueres Format ergibt `Dateifehler.neueresFormat`, kein halbes Ergebnis.
    public static func lies(_ daten: Data) throws -> Marktbilddatei {
        let format = try JSONDecoder().decode(Kopf.self, from: daten).format
        guard format <= aktuellesFormat else { throw Dateifehler.neueresFormat(format) }
        return try JSONDecoder().decode(Marktbilddatei.self, from: daten)
    }

    public func daten() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    // MARK: Was davon jetzt gilt

    /// Warum ein Marktbild der Datei jetzt nicht zählt.
    public enum Mangel: Sendable, Equatable {
        /// Der Handelstag des Marktbilds liegt vor heute: Die App hat die Datei seither nicht neu geschrieben.
        case handelstagVorbei(heute: Journaltag)
        /// Die Niveaus stammen aus Kerzen, und die letzte Kerze liegt so viele Kalendertage vor dem Handelstag
        /// (`nil`: Die Datei nennt keinen Tag). Erlaubt sind 1 bis `hoechstesKerzenalter`.
        case kerzenVeraltet(tage: Int?)
        /// Derselbe Wert steht schon weiter vorn in der Datei.
        case doppelt
    }

    public struct Befund: Sendable, Equatable {
        public var symbol: String
        public var handelstag: Journaltag
        public var mangel: Mangel
    }

    /// Die Datei, wie sie zu einem Zeitpunkt gilt.
    public struct Sicht: Sendable, Equatable {
        /// Marktbilder, mit denen sich jetzt Ideen prüfen lassen, in der Reihenfolge der Datei. Ein zu alter
        /// letzter Kurs ist entfernt.
        public var brauchbar: [Marktbild]
        /// Marktbilder, die jetzt nicht zählen, mit dem Grund.
        public var maengel: [Befund]
        /// Werte, deren letzter Kurs zu alt war oder keinen Zeitpunkt hatte.
        public var kursVerworfen: [String]

        /// Nach Wert, für `Ideenpruefung.pruefe`.
        public var marktbilder: [String: Marktbild] {
            Dictionary(brauchbar.map { ($0.symbol, $0) }, uniquingKeysWith: { erster, _ in erster })
        }
    }

    /// So viele Kalendertage darf die letzte Kerze vor dem Handelstag liegen (Richtwerte). Sonst 5: nach einem
    /// Wochenende sind es 3, nach Ostern 5. Krypto handelt jeden Tag: 2, weil die Tageskerze der Quelle in
    /// Weltzeit schließt und kurz nach Mitternacht deutscher Zeit noch läuft.
    public static func hoechstesKerzenalter(_ klasse: Wertklasse) -> Int { klasse == .krypto ? 2 : 5 }

    /// Sortiert aus, was um `jetzt` nicht mehr gilt. `zeitzone` ist die Zone der Handelstage.
    public func sicht(jetzt: Date,
                      zeitzone: TimeZone = Ideenpruefung.Grenzen().zeitzone) -> Sicht {
        let heute = Journaltag(jetzt, zeitzone: zeitzone)
        var sicht = Sicht(brauchbar: [], maengel: [], kursVerworfen: [])
        var gesehen: Set<String> = []
        for roh in werte {
            var bild = roh
            bild.symbol = roh.symbol.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bild.symbol.isEmpty else { continue }
            guard gesehen.insert(bild.symbol).inserted else {
                sicht.maengel.append(Befund(symbol: bild.symbol, handelstag: bild.handelstag, mangel: .doppelt))
                continue
            }
            if let mangel = Self.mangel(bild, heute: heute) {
                sicht.maengel.append(Befund(symbol: bild.symbol, handelstag: bild.handelstag, mangel: mangel))
                continue
            }
            if bild.letzterKurs != nil, !Self.kursIstFrisch(bild.letzterKursUm, jetzt: jetzt) {
                bild.letzterKurs = nil
                bild.letzterKursUm = nil
                sicht.kursVerworfen.append(bild.symbol)
            }
            sicht.brauchbar.append(bild)
        }
        return sicht
    }

    private static func mangel(_ bild: Marktbild, heute: Journaltag) -> Mangel? {
        if bild.handelstag < heute { return .handelstagVorbei(heute: heute) }
        guard bild.quelle != .hand else { return nil }
        guard let alter = bild.alterDerKerzen, alter >= 1, alter <= hoechstesKerzenalter(bild.klasse) else {
            return .kerzenVeraltet(tage: bild.alterDerKerzen)
        }
        return nil
    }

    private static func kursIstFrisch(_ um: Date?, jetzt: Date) -> Bool {
        guard let um else { return false }
        let alter = jetzt.timeIntervalSince(um)
        return alter <= hoechstesKursalter && alter >= -spielraumDerUhr
    }
}
