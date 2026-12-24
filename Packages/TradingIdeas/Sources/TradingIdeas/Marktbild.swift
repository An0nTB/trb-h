import Foundation
import TradingCore

/// Woher die Niveaus eines Marktbilds stammen (Doc 02 Nr. 92). Die Handeingabe hat Vorrang.
public enum Niveauquelle: String, Sendable, Codable, CaseIterable {
    /// Vom Nutzer aus seiner Plattform eingetragen.
    case hand
    /// Tageskerzen des gehandelten Werts.
    case kerzen
    /// Tageskerzen eines anderen Werts (Kassaindex, ETF), auf die Kurse des gehandelten Werts umgerechnet.
    case naeherung
}

/// Niveaus, die der Nutzer von Hand einträgt (Doc 74 Abschnitt 3, Weg a).
public struct Handniveaus: Sendable, Equatable, Codable {
    /// Handelstag, für den die Niveaus eingetragen sind; "Vortag" ist der Handelstag davor. Für jeden anderen
    /// Handelstag gelten sie nicht: Sonst überstimmte die Eingabe von gestern die Kerzen von heute.
    public var handelstag: Journaltag
    @Kurstext public var vortagHoch: Decimal
    @Kurstext public var vortagTief: Decimal
    @Kurstext public var vortagSchluss: Decimal
    @KurstextOptional public var nachtHoch: Decimal?
    @KurstextOptional public var nachtTief: Decimal?

    public init(handelstag: Journaltag, vortagHoch: Decimal, vortagTief: Decimal, vortagSchluss: Decimal,
                nachtHoch: Decimal? = nil, nachtTief: Decimal? = nil) {
        self.handelstag = handelstag
        self.vortagHoch = vortagHoch
        self.vortagTief = vortagTief
        self.vortagSchluss = vortagSchluss
        self.nachtHoch = nachtHoch
        self.nachtTief = nachtTief
    }

    /// Hoch nicht unter Tief, Schluss dazwischen, alles über null; die Nacht-Spanne nicht verkehrt herum.
    public var istStimmig: Bool {
        guard vortagTief > 0, vortagHoch >= vortagTief, vortagSchluss >= vortagTief, vortagSchluss <= vortagHoch
        else { return false }
        if let h = nachtHoch, h <= 0 { return false }
        if let t = nachtTief, t <= 0 { return false }
        if let h = nachtHoch, let t = nachtTief, h < t { return false }
        return true
    }
}

/// Klassische Pivot-Niveaus aus Hoch, Tief und Schluss des Vortags.
public struct Pivotniveaus: Sendable, Equatable, Codable {
    @Kurstext public var pivot: Decimal
    @Kurstext public var r1: Decimal
    @Kurstext public var r2: Decimal
    @Kurstext public var s1: Decimal
    @Kurstext public var s2: Decimal

    /// `stellen`: Nachkommastellen, auf die jedes Niveau kaufmännisch gerundet wird; `nil` rundet nicht.
    public init(hoch: Decimal, tief: Decimal, schluss: Decimal, stellen: Int? = nil) {
        let p = (hoch + tief + schluss) / 3
        func rund(_ wert: Decimal) -> Decimal { stellen.map { wert.gerundet($0) } ?? wert }
        pivot = rund(p)
        r1 = rund(2 * p - tief)
        s1 = rund(2 * p - hoch)
        r2 = rund(p + (hoch - tief))
        s2 = rund(p - (hoch - tief))
    }
}

/// Was Henry je Wert und Handelstag selbst rechnet (Doc 74 P4). Keine Zahl darin kommt aus dem Modell.
public struct Marktbild: Sendable, Equatable, Codable {
    public var symbol: String
    public var klasse: Wertklasse
    public var handelstag: Journaltag
    /// Woher Hoch, Tief und Schluss des Vortags stammen.
    public var quelle: Niveauquelle
    /// Gesetzt, wenn Kerzen eines anderen Werts eingeflossen sind; der Text sagt, welche ("SPY statt US500").
    /// Bei `quelle == .hand` betrifft das nur Tagesspanne und Schnitte.
    public var naeherung: String?
    /// Tag der letzten abgeschlossenen Tageskerze, die eingeflossen ist; fehlt ohne Kerzen. Liegt er weit vor dem
    /// Handelstag, sind die Zahlen aus den Kerzen veraltet (`alterDerKerzen`).
    public var kerzenBis: Journaltag?
    @Kurstext public var vortagHoch: Decimal
    @Kurstext public var vortagTief: Decimal
    @Kurstext public var vortagSchluss: Decimal
    @KurstextOptional public var nachtHoch: Decimal?
    @KurstextOptional public var nachtTief: Decimal?
    @KurstextOptional public var letzterKurs: Decimal?
    /// Zeitpunkt des letzten Kurses; fehlt, wenn Henry ihn nicht kennt. Ein alter Kurs zählt bei der Prüfung nicht
    /// (`Marktbilddatei.hoechstesKursalter`).
    @ZeittextOptional public var letzterKursUm: Date?
    /// Eröffnung des Handelstags für diesen Wert, wie Henry sie aus den Börsenzeiten kennt; fehlt bei Werten ohne
    /// Eröffnung (Krypto) und wenn Henry die Börse nicht kennt. Bis dahin darf ein späterer Lauf eine Idee ändern,
    /// und eine Idee für den Folgetag gilt erst ab hier (Doc 74 Abschnitt 9b).
    @ZeittextOptional public var eroeffnung: Date?
    public var pivot: Pivotniveaus
    /// Mittlere wahre Tagesspanne über 14 Tage (einfaches Mittel); fehlt bei weniger als 15 Tageskerzen.
    @KurstextOptional public var atr14: Decimal?
    /// Mittel der letzten 20 und 50 Schlusskurse; fehlt bei zu wenigen Kerzen.
    @KurstextOptional public var schnitt20: Decimal?
    @KurstextOptional public var schnitt50: Decimal?

    /// Maß für "wie weit läuft der Wert an einem Tag": ATR, sonst die Spanne des Vortags.
    public var tagesspanne: Decimal { atr14 ?? (vortagHoch - vortagTief) }

    /// Kurslücke: letzter Kurs gegen den Vortagesschluss; `nil` ohne letzten Kurs.
    public var luecke: Decimal? { letzterKurs.map { $0 - vortagSchluss } }

    /// Kurs, an dem die Prüfung Abstände misst: letzter Kurs, sonst der Vortagesschluss.
    public var bezugskurs: Decimal { letzterKurs ?? vortagSchluss }

    /// Kalendertage zwischen der letzten eingeflossenen Kerze und dem Handelstag; `nil` ohne Kerzen.
    /// Nach einem Wochenende 3, nach Ostern 5. Mehr heißt: Die Kerzen sind alt.
    public var alterDerKerzen: Int? { kerzenBis.map { $0.tage(bis: handelstag) } }

    /// Hand-Schluss und Kerzen-Schluss dürfen höchstens um diesen Anteil auseinanderliegen (Richtwert, nicht belegt).
    /// Darüber stehen die Kerzen nicht in den Kursen des Werts (etwa ETF statt Index) oder sind stark veraltet.
    static let groessteAbweichungZurHand = Decimal(2) / 10

    /// Baut das Marktbild für `handelstag`. Tageskerzen ab `handelstag` und laufende Kerzen zählen nicht, ebenso
    /// wenig unbrauchbare (Tief oder Schluss nicht über null, Hoch unter Tief). Je Tag zählt eine Kerze, bei
    /// doppelten die letzte der Liste. Eine Nacht-Spanne mit Hoch unter Tief und ein letzter Kurs nicht über null
    /// bleiben weg.
    ///
    /// Die Kerzen müssen in den Kursen des gehandelten Werts stehen. Stammen sie von einem anderen Wert, rechnet
    /// der Aufrufer sie vorher um und nennt in `naeherung`, was sie sind.
    /// `hand` hat Vorrang vor den Kerzen, wenn die Werte stimmig und für diesen Handelstag eingetragen sind;
    /// Tagesspanne und Schnitte kommen auch dann aus den Kerzen, außer ihr letzter Schluss weicht um mehr als ein
    /// Fünftel vom Hand-Schluss ab. Die Nacht-Spanne kommt als Paar aus einer Quelle: aus der Handeingabe, sobald
    /// sie dort einen Wert hat, sonst aus `nacht`. `letzterKursUm` gilt nur zusammen mit einem letzten Kurs.
    /// Errechnete Werte (Pivot, Tagesspanne, Schnitte) sind gerundet: zwei Nachkommastellen mehr als Hoch, Tief und
    /// Schluss des Vortags, höchstens zehn. Sonst stünde ein Drittel mit 38 Stellen im Marktbild.
    /// `nil`, wenn es weder stimmige Handniveaus noch eine abgeschlossene Tageskerze gibt.
    public static func berechne(symbol: String, klasse: Wertklasse, handelstag: Journaltag, tageskerzen: [Kerze],
                                naeherung: String? = nil, hand: Handniveaus? = nil,
                                nacht: (hoch: Decimal, tief: Decimal)? = nil,
                                letzterKurs: Decimal? = nil, letzterKursUm: Date? = nil,
                                eroeffnung: Date? = nil) -> Marktbild? {
        var jeTag: [Journaltag: Kerze] = [:]
        for kerze in tageskerzen where kerze.tag < handelstag && !kerze.laufend && istBrauchbar(kerze) {
            jeTag[kerze.tag] = kerze
        }
        var kerzen = jeTag.values.sorted { $0.tag < $1.tag }
        let nachtSpanne = nacht.flatMap { $0.tief > 0 && $0.hoch >= $0.tief ? $0 : nil }
        let handGueltig = hand.flatMap { $0.handelstag == handelstag && $0.istStimmig ? $0 : nil }
        let hoch: Decimal, tief: Decimal, schluss: Decimal
        let quelle: Niveauquelle
        if let h = handGueltig {
            (hoch, tief, schluss, quelle) = (h.vortagHoch, h.vortagTief, h.vortagSchluss, .hand)
            if let letzte = kerzen.last, abs(letzte.close - schluss) > schluss * groessteAbweichungZurHand {
                kerzen = []
            }
        } else if let k = kerzen.last {
            (hoch, tief, schluss, quelle) = (k.high, k.low, k.close, naeherung == nil ? .kerzen : .naeherung)
        } else {
            return nil
        }
        var nachtHoch = nachtSpanne?.hoch
        var nachtTief = nachtSpanne?.tief
        if let h = handGueltig, h.nachtHoch != nil || h.nachtTief != nil {
            (nachtHoch, nachtTief) = (h.nachtHoch, h.nachtTief)
        }
        let stellen = min(10, max(nachkommastellen(hoch), nachkommastellen(tief), nachkommastellen(schluss)) + 2)
        let letzter = letzterKurs.flatMap { $0 > 0 ? $0 : nil }
        return Marktbild(symbol: symbol, klasse: klasse, handelstag: handelstag, quelle: quelle,
                         naeherung: kerzen.isEmpty ? nil : naeherung, kerzenBis: kerzen.last?.tag, vortagHoch: hoch,
                         vortagTief: tief, vortagSchluss: schluss, nachtHoch: nachtHoch, nachtTief: nachtTief,
                         letzterKurs: letzter, letzterKursUm: letzter == nil ? nil : letzterKursUm,
                         eroeffnung: eroeffnung,
                         pivot: Pivotniveaus(hoch: hoch, tief: tief, schluss: schluss, stellen: stellen),
                         atr14: atr(kerzen, tage: 14)?.gerundet(stellen),
                         schnitt20: schnitt(kerzen, tage: 20)?.gerundet(stellen),
                         schnitt50: schnitt(kerzen, tage: 50)?.gerundet(stellen))
    }

    public init(symbol: String, klasse: Wertklasse, handelstag: Journaltag, quelle: Niveauquelle,
                naeherung: String? = nil, kerzenBis: Journaltag? = nil, vortagHoch: Decimal, vortagTief: Decimal,
                vortagSchluss: Decimal, nachtHoch: Decimal? = nil, nachtTief: Decimal? = nil,
                letzterKurs: Decimal? = nil, letzterKursUm: Date? = nil, eroeffnung: Date? = nil,
                pivot: Pivotniveaus? = nil, atr14: Decimal? = nil, schnitt20: Decimal? = nil,
                schnitt50: Decimal? = nil) {
        self.symbol = symbol
        self.klasse = klasse
        self.handelstag = handelstag
        self.quelle = quelle
        self.naeherung = naeherung
        self.kerzenBis = kerzenBis
        self.vortagHoch = vortagHoch
        self.vortagTief = vortagTief
        self.vortagSchluss = vortagSchluss
        self.nachtHoch = nachtHoch
        self.nachtTief = nachtTief
        self.letzterKurs = letzterKurs
        self.letzterKursUm = letzterKursUm
        self.eroeffnung = eroeffnung
        self.pivot = pivot ?? Pivotniveaus(hoch: vortagHoch, tief: vortagTief, schluss: vortagSchluss)
        self.atr14 = atr14
        self.schnitt20 = schnitt20
        self.schnitt50 = schnitt50
    }

    /// Nachkommastellen eines Kurses, so wie er in der Datei stünde ("1010.25" hat zwei).
    static func nachkommastellen(_ wert: Decimal) -> Int {
        let text = Kurstext.schreibe(wert)
        guard let punkt = text.firstIndex(of: ".") else { return 0 }
        return text.distance(from: punkt, to: text.endIndex) - 1
    }

    private static func istBrauchbar(_ kerze: Kerze) -> Bool {
        kerze.low > 0 && kerze.high >= kerze.low && kerze.close > 0
    }

    /// Einfaches Mittel der wahren Spanne der letzten `tage` Kerzen. Wahre Spanne: das Größte aus Hoch minus
    /// Tief, Hoch minus Vortagesschluss und Vortagesschluss minus Tief. Braucht `tage + 1` Kerzen.
    static func atr(_ kerzen: [Kerze], tage: Int) -> Decimal? {
        guard tage > 0, kerzen.count >= tage + 1 else { return nil }
        let teil = Array(kerzen.suffix(tage + 1))
        var summe: Decimal = 0
        for i in 1..<teil.count {
            let vor = teil[i - 1].close
            let k = teil[i]
            summe += max(k.high - k.low, max(abs(k.high - vor), abs(vor - k.low)))
        }
        return summe / Decimal(tage)
    }

    static func schnitt(_ kerzen: [Kerze], tage: Int) -> Decimal? {
        guard tage > 0, kerzen.count >= tage else { return nil }
        return kerzen.suffix(tage).reduce(Decimal(0)) { $0 + $1.close } / Decimal(tage)
    }
}

extension Journaltag {
    /// Kalendertage von diesem Tag bis `spaeter`; negativ, wenn `spaeter` davor liegt.
    func tage(bis spaeter: Journaltag) -> Int {
        let weltzeit = TimeZone(secondsFromGMT: 0)!
        return Int((spaeter.beginn(in: weltzeit).timeIntervalSince(beginn(in: weltzeit)) / 86_400).rounded())
    }
}
