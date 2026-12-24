import Foundation
import TradingCore

/// Wichtiger Termin für die Prüfung des Zeitfensters (Doc 74 P8). Der Aufrufer übergibt nur Termine, die als
/// wichtig gelten; welche das sind, entscheidet er (Kalender in Henry).
public struct Ideentermin: Sendable, Equatable, Codable {
    @Zeittext public var zeit: Date
    public var titel: String

    public init(zeit: Date, titel: String) {
        self.zeit = zeit
        self.titel = titel
    }
}

/// Prüft Vorschläge, bevor sie als Handelsidee erscheinen (Doc 74 P8). Nur was hier durchgeht, wird eine
/// `Handelsidee`: Keine Zahl kommt ungeprüft aus dem Modell.
public enum Ideenpruefung {
    /// Schwellen der Prüfung. Richtwerte, nicht belegt (Doc 74 P8), deshalb einstellbar.
    public struct Grenzen: Sendable, Equatable {
        /// Chance zu Risiko am ersten Ziel, mindestens.
        public var minChanceRisiko: Decimal = Decimal(15) / 10
        /// Abstand vom Auslöser zum Stop, höchstens so viele Tagesspannen.
        public var maxStopInTagesspannen: Decimal = 1
        /// Abstand vom Auslöser zum Stop, mindestens so viele Tagesspannen. Nicht aus Doc 74 P8, sondern ein
        /// Richtwert dieses Pakets: Bei einem sehr engen Stop sind die Kosten ein Vielfaches von 1 R, und eine
        /// einzige solche Idee entschiede die Probe.
        public var minStopInTagesspannen: Decimal = Decimal(1) / 50
        /// Abstand jedes Niveaus vom Bezugskurs, höchstens so viele Tagesspannen.
        public var maxAbstandInTagesspannen: Decimal = 2
        public var maxIdeenJeWertUndTag: Int = 2
        /// Begründung und "verfällt, wenn" haben höchstens so viele Zeichen (Doc 74 P5: höchstens drei Sätze).
        /// Richtwert: Die Texte stehen in der Datei und gehen bei jedem Lauf wieder an das Modell.
        public var maxTextlaenge: Int = 500
        /// Spätester Schluss am Handelstag, volle Stunde in `zeitzone` (Doc 74 P3: 22:00 deutscher Zeit).
        public var schlussStunde: Int = 22
        /// Krypto hat keinen Handelsschluss: Verfall so viele Stunden nach der Annahme (Doc 74 Abschnitt 9b).
        public var kryptoStunden: Int = 24
        /// Zone, in der Handelstag und Schluss gelten. Sie hängt am Markt, nicht am Ort des Nutzers.
        public var zeitzone: TimeZone = TimeZone(identifier: "Europe/Berlin")!

        public init() {}
    }

    public enum Niveau: String, Sendable, Equatable {
        case ausloeser, stop, ziel1, ziel2

        var name: String {
            switch self {
            case .ausloeser: "Auslöser"
            case .stop: "Stop"
            case .ziel1: "Ziel 1"
            case .ziel2: "Ziel 2"
            }
        }
    }

    /// Freitext einer Idee, den die Prüfung in der Länge begrenzt.
    public enum Textfeld: String, Sendable, Equatable {
        case begruendung, verfaelltWenn

        var name: String {
            switch self {
            case .begruendung: "Die Begründung"
            case .verfaelltWenn: "Der Text „verfällt, wenn“"
            }
        }
    }

    /// Warum ein Vorschlag abgelehnt wurde. Gemessene Verhältnisse und Abstände in Tagesspannen haben zwei Stellen.
    public enum Grund: Sendable, Equatable {
        /// Für diesen Wert gibt es kein Marktbild.
        case fremderWert
        case falscherHandelstag(marktbild: Journaltag)
        case handelstagVorbei(heute: Journaltag)
        case pflichtsatzFehlt
        case begruendungFehlt
        case verfallFehlt
        case textZuLang(Textfeld, erlaubt: Int)
        case kursNichtPositiv(Niveau)
        /// Das Zeitfenster endet nicht nach seinem Beginn.
        case zeitfensterVerkehrt
        case zeitfensterVorHandelstag
        case zeitfensterNachSchluss(schluss: Date)
        /// Das Zeitfenster ist bei der Annahme schon abgelaufen.
        case zeitfensterVorbei
        /// Eine Idee für einen späteren Handelstag gilt erst ab dessen Eröffnung (Doc 74 Abschnitt 9b): Bis dahin
        /// darf der Morgenlauf sie ändern, also darf sie vorher nicht laufen.
        case zeitfensterVorEroeffnung(eroeffnung: Date)
        case stopFalscheSeite
        case zielFalscheSeite
        case ziel2NichtHinterZiel1
        case chanceRisikoZuKlein(Decimal)
        /// Das Marktbild hat keine Tagesspanne über null; Abstände lassen sich nicht prüfen.
        case keineTagesspanne
        case stopZuWeit(tagesspannen: Decimal)
        /// Der Stop liegt näher am Auslöser als `mindestabstand` (in Kurspunkten, ungerundet). Das ist die Grenze
        /// von `grenzeInTagesspannen` Tagesspannen, nicht der gemessene Abstand.
        case stopZuNah(mindestabstand: Decimal, grenzeInTagesspannen: Decimal)
        case niveauZuWeit(Niveau, tagesspannen: Decimal)
        /// Die Bedingung ist beim letzten Kurs schon erfüllt; die Idee käme zu einem anderen Kurs zustande als geplant.
        case ausloeserSchonErreicht(letzterKurs: Decimal)
        case terminImFenster(Ideentermin)
        case zuVieleIdeen(erlaubt: Int)
        /// Die folgenden drei vergibt `Ideenablage`, nicht `pruefe`: Der Vorschlag sollte eine Idee ersetzen.
        /// Die genannte Idee gibt es nicht oder nicht mehr.
        case ersetzteIdeeFehlt(kennung: String)
        /// Die genannte Idee steht fest (`Handelsidee.festAb`) und ist nicht mehr zu ändern.
        case ersetzteIdeeStehtFest(kennung: String, seit: Date)
        /// Die genannte Idee gilt für einen anderen Wert oder Handelstag.
        case ersetzteIdeeAndererPlatz(kennung: String)
    }

    public struct Ablehnung: Sendable, Equatable {
        public var vorschlag: Ideenvorschlag
        public var gruende: [Grund]

        public init(vorschlag: Ideenvorschlag, gruende: [Grund]) {
            self.vorschlag = vorschlag
            self.gruende = gruende
        }
    }

    /// Ein Vorschlag, den es als Idee schon gibt, im Bestand oder weiter vorn im selben Aufruf: dieselben Kurse
    /// in einem Zeitfenster, das sich mit ihrem überschneidet. Weicht das Zeitfenster ab, bleibt das der Idee.
    public struct Wiederholung: Sendable, Equatable {
        public var vorschlag: Ideenvorschlag
        /// Kennung der Idee, die der Vorschlag wiederholt.
        public var kennung: String

        public init(vorschlag: Ideenvorschlag, kennung: String) {
            self.vorschlag = vorschlag
            self.kennung = kennung
        }
    }

    public struct Ergebnis: Sendable, Equatable {
        public var angenommen: [Handelsidee]
        public var abgelehnt: [Ablehnung]
        /// Weder angenommen noch abgelehnt: Die Idee gibt es schon, sie bleibt, wie sie ist.
        public var wiederholt: [Wiederholung]

        public init(angenommen: [Handelsidee] = [], abgelehnt: [Ablehnung] = [], wiederholt: [Wiederholung] = []) {
            self.angenommen = angenommen
            self.abgelehnt = abgelehnt
            self.wiederholt = wiederholt
        }
    }

    /// Prüft die Vorschläge in ihrer Reihenfolge.
    ///
    /// - `bestand`: die schon angenommenen Ideen. Sie zählen bei "höchstens zwei je Wert und Tag" mit, und ein
    ///   Vorschlag, der einer von ihnen gleicht, wird nicht noch einmal angenommen (`wiederholt`).
    /// - `vergebeneKennungen`: Kennungen, die es schon gab und die nicht mehr im Bestand stehen (gestrichene Ideen).
    ///   Sie werden nicht neu vergeben, sonst hinge eine alte Auflösung an einer neuen Idee. Beide ohne Vorgabe,
    ///   damit kein Aufrufer sie vergisst.
    /// - `marktbilder`: nach Wert, so geschrieben wie im Vorschlag.
    /// - `termine`: nur wichtige.
    /// - `jetzt`: Zeitpunkt der Annahme; er entscheidet über Horizont und Verfall.
    ///
    /// Abgelehnte Vorschläge nennen alle Gründe, nicht nur den ersten; "zu viele Ideen" steht nur da, wenn sonst
    /// nichts gegen den Vorschlag spricht. Ein abgelehnter Vorschlag belegt keinen der Plätze.
    public static func pruefe(_ vorschlaege: [Ideenvorschlag], bestand: [Handelsidee],
                              vergebeneKennungen: Set<String>, marktbilder: [String: Marktbild],
                              termine: [Ideentermin] = [], jetzt: Date, grenzen: Grenzen = Grenzen()) -> Ergebnis {
        let angenommenUm = Zeittext.aufgerundet(jetzt)
        let heute = Journaltag(jetzt, zeitzone: grenzen.zeitzone)
        var belegt: [Platz: Int] = [:]
        for idee in bestand { belegt[Platz(symbol: idee.symbol, tag: idee.handelstag), default: 0] += 1 }
        var kennungen = vergebeneKennungen.union(bestand.map(\.id))
        var vorhanden = bestand
        var ergebnis = Ergebnis()
        for roh in vorschlaege {
            var v = roh
            v.symbol = roh.symbol.trimmingCharacters(in: .whitespacesAndNewlines)
            if let schon = vorhanden.first(where: { gleicht(v, $0) }) {
                ergebnis.wiederholt.append(Wiederholung(vorschlag: roh, kennung: schon.id))
                continue
            }
            guard let bild = marktbilder[v.symbol] else {
                ergebnis.abgelehnt.append(Ablehnung(vorschlag: roh, gruende: [.fremderWert] + formale(v, grenzen)))
                continue
            }
            let schluss = spaetesterSchluss(handelstag: v.handelstag, klasse: bild.klasse, angenommen: angenommenUm,
                                            grenzen: grenzen)
            var gruende = formale(v, grenzen)
            gruende += zeitliche(v, bild: bild, heute: heute, angenommenUm: angenommenUm, schluss: schluss,
                                 grenzen: grenzen)
            gruende += kursliche(v, bild: bild, grenzen: grenzen)
            // Das Fenster zählt erst ab der Annahme: Ein Termin davor ist vorbei.
            let fensterBeginn = max(v.gueltigVon, angenommenUm)
            if !v.ueberTermin, let termin = termine.sorted(by: { $0.zeit < $1.zeit })
                .first(where: { $0.zeit >= fensterBeginn && $0.zeit <= v.gueltigBis }) {
                gruende.append(.terminImFenster(termin))
            }
            let platz = Platz(symbol: v.symbol, tag: v.handelstag)
            if gruende.isEmpty, belegt[platz, default: 0] >= grenzen.maxIdeenJeWertUndTag {
                gruende.append(.zuVieleIdeen(erlaubt: grenzen.maxIdeenJeWertUndTag))
            }
            guard gruende.isEmpty else {
                ergebnis.abgelehnt.append(Ablehnung(vorschlag: roh, gruende: gruende))
                continue
            }
            var nummer = 1
            while kennungen.contains("\(v.handelstag)-\(v.symbol)-\(nummer)") { nummer += 1 }
            let kennung = "\(v.handelstag)-\(v.symbol)-\(nummer)"
            kennungen.insert(kennung)
            belegt[platz, default: 0] += 1
            let idee = Handelsidee(
                id: kennung, angenommen: angenommenUm, handelstag: v.handelstag,
                horizont: heute < v.handelstag ? .folgetag : .heute, symbol: v.symbol, klasse: bild.klasse,
                richtung: v.richtung, art: v.art, bedingung: v.bedingung, ausloeser: v.ausloeser,
                gueltigVon: v.gueltigVon, gueltigBis: v.gueltigBis, schluss: schluss, eroeffnung: bild.eroeffnung,
                stop: v.stop, ziel1: v.ziel1, ziel2: v.ziel2,
                begruendung: v.begruendung.trimmingCharacters(in: .whitespacesAndNewlines),
                verfaelltWenn: v.verfaelltWenn.trimmingCharacters(in: .whitespacesAndNewlines),
                konfidenz: v.konfidenz, ueberTermin: v.ueberTermin, hinweis: Handelsidee.pflichtsatz)
            vorhanden.append(idee)
            ergebnis.angenommen.append(idee)
        }
        return ergebnis
    }

    /// Derselbe Plan: Wert, Handelstag, Richtung, Bedingung, Auslöser, Stop und Ziel 1 stimmen überein, und die
    /// Zeitfenster überschneiden sich. Zwei solche Ideen zählten denselben Trade doppelt, denn dieselbe Kerze
    /// löste beide aus. Fenster, die nur aneinanderstoßen, überschneiden sich nicht: Das ist ein zweiter Versuch.
    /// Ein verkehrtes oder leeres Zeitfenster überschneidet sich mit nichts: Der Vorschlag läuft durch die Prüfung
    /// und wird dort abgelehnt, statt als Wiederholung bestätigt zu werden.
    /// Texte, Art, Konfidenz, Ziel 2 und die Kennzeichnung "über Termin" entscheiden darüber nicht.
    /// Krypto handelt durch: Ein Fenster in der Nacht passt zum Handelstag davor und zu dem danach. Dort zählt der
    /// Handelstag deshalb nicht, sonst stünde derselbe Plan nach Mitternacht ein zweites Mal da.
    private static func gleicht(_ v: Ideenvorschlag, _ idee: Handelsidee) -> Bool {
        v.symbol == idee.symbol && (v.handelstag == idee.handelstag || idee.klasse == .krypto)
            && v.richtung == idee.richtung
            && v.bedingung == idee.bedingung && v.ausloeser == idee.ausloeser && v.stop == idee.stop
            && v.ziel1 == idee.ziel1 && v.gueltigVon < v.gueltigBis
            && v.gueltigVon < idee.gueltigBis && idee.gueltigVon < v.gueltigBis
    }

    /// Spätester Ausstieg einer Idee: die Schluss-Stunde am Handelstag, bei Krypto eine Frist ab der Annahme.
    public static func spaetesterSchluss(handelstag: Journaltag, klasse: Wertklasse, angenommen: Date,
                                         grenzen: Grenzen = Grenzen()) -> Date {
        if klasse == .krypto {
            return angenommen.addingTimeInterval(TimeInterval(grenzen.kryptoStunden) * 3600)
        }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = grenzen.zeitzone
        let teile = DateComponents(year: handelstag.jahr, month: handelstag.monat, day: handelstag.tag,
                                   hour: grenzen.schlussStunde)
        return kalender.date(from: teile)
            ?? handelstag.beginn(in: grenzen.zeitzone).addingTimeInterval(TimeInterval(grenzen.schlussStunde) * 3600)
    }

    private struct Platz: Hashable {
        var symbol: String
        var tag: Journaltag
    }

    /// Pflichtsatz und Texte. Die Länge zählt ohne Leerraum am Rand, so wie der Text in der Idee steht.
    private static func formale(_ v: Ideenvorschlag, _ grenzen: Grenzen) -> [Grund] {
        var gruende: [Grund] = []
        if !v.hinweis.contains(Handelsidee.pflichtsatz) { gruende.append(.pflichtsatzFehlt) }
        let begruendung = v.begruendung.trimmingCharacters(in: .whitespacesAndNewlines)
        let verfall = v.verfaelltWenn.trimmingCharacters(in: .whitespacesAndNewlines)
        if begruendung.isEmpty { gruende.append(.begruendungFehlt) }
        if verfall.isEmpty { gruende.append(.verfallFehlt) }
        if begruendung.count > grenzen.maxTextlaenge {
            gruende.append(.textZuLang(.begruendung, erlaubt: grenzen.maxTextlaenge))
        }
        if verfall.count > grenzen.maxTextlaenge {
            gruende.append(.textZuLang(.verfaelltWenn, erlaubt: grenzen.maxTextlaenge))
        }
        return gruende
    }

    /// Handelstag und Zeitfenster.
    private static func zeitliche(_ v: Ideenvorschlag, bild: Marktbild, heute: Journaltag, angenommenUm: Date,
                                  schluss: Date, grenzen: Grenzen) -> [Grund] {
        var gruende: [Grund] = []
        if v.handelstag != bild.handelstag { gruende.append(.falscherHandelstag(marktbild: bild.handelstag)) }
        if v.handelstag < heute { gruende.append(.handelstagVorbei(heute: heute)) }
        guard v.gueltigVon < v.gueltigBis else { return gruende + [.zeitfensterVerkehrt] }
        if v.gueltigVon < v.handelstag.beginn(in: grenzen.zeitzone) { gruende.append(.zeitfensterVorHandelstag) }
        if v.gueltigBis > schluss { gruende.append(.zeitfensterNachSchluss(schluss: schluss)) }
        if v.gueltigBis <= angenommenUm { gruende.append(.zeitfensterVorbei) }
        if heute < v.handelstag, let eroeffnung = bild.eroeffnung, v.gueltigVon < eroeffnung {
            gruende.append(.zeitfensterVorEroeffnung(eroeffnung: eroeffnung))
        }
        return gruende
    }

    /// Kurse: Vorzeichen, Seiten, Chance zu Risiko, Abstände in Tagesspannen, Auslöser gegen den letzten Kurs.
    private static func kursliche(_ v: Ideenvorschlag, bild: Marktbild, grenzen: Grenzen) -> [Grund] {
        var niveaus: [(niveau: Niveau, kurs: Decimal)] = [(.ausloeser, v.ausloeser), (.stop, v.stop), (.ziel1, v.ziel1)]
        if let ziel2 = v.ziel2 { niveaus.append((.ziel2, ziel2)) }
        let nichtPositiv = niveaus.filter { $0.kurs <= 0 }
        guard nichtPositiv.isEmpty else { return nichtPositiv.map { .kursNichtPositiv($0.niveau) } }
        var gruende: [Grund] = []
        if v.risiko <= 0 { gruende.append(.stopFalscheSeite) }
        if v.chance <= 0 { gruende.append(.zielFalscheSeite) }
        if let ziel2 = v.ziel2, (ziel2 - v.ziel1) * v.richtung.vorzeichen <= 0 { gruende.append(.ziel2NichtHinterZiel1) }
        // Verglichen wird ohne Division, damit die Grenze selbst nie an einem Rechenrest hängt.
        if v.chance > 0, v.chance < grenzen.minChanceRisiko * v.risiko, let verhaeltnis = v.chanceRisiko {
            gruende.append(.chanceRisikoZuKlein(zweiStellen(verhaeltnis, .down)))
        }
        gruende += abstaende(v, niveaus: niveaus, bild: bild, grenzen: grenzen)
        if let letzter = bild.letzterKurs {
            let erreicht = v.bedingung == .steigtAuf ? v.ausloeser <= letzter : v.ausloeser >= letzter
            if erreicht { gruende.append(.ausloeserSchonErreicht(letzterKurs: letzter)) }
        }
        return gruende
    }

    /// Zwei Stellen für die Meldung, zur erlaubten Seite hin gerundet: Ein zu kleines Verhältnis erscheint nie als
    /// die Grenze selbst, ein zu weiter Abstand auch nicht.
    private static func zweiStellen(_ wert: Decimal, _ art: NSDecimalNumber.RoundingMode) -> Decimal {
        var eingang = wert
        var ergebnis = Decimal()
        NSDecimalRound(&ergebnis, &eingang, 2, art)
        return ergebnis
    }

    /// Was die Prüfung einem Vorschlag für ein Marktbild an Abständen lässt, in Kurspunkten statt in Tagesspannen.
    /// Für die Antwort an Claude: So rechnet das Modell die Tagesspanne nicht selbst um.
    public struct Spielraum: Sendable, Equatable {
        /// Abstand vom Auslöser zum Stop, mindestens und höchstens.
        public var kleinsterStop: Decimal
        public var groessterStop: Decimal
        /// Jedes Niveau (Auslöser, Stop, Ziele) liegt zwischen diesen Kursen, beide eingeschlossen. Das tiefste kann
        /// unter null liegen; dass Kurse über null liegen müssen, gilt daneben.
        public var tiefstesNiveau: Decimal
        public var hoechstesNiveau: Decimal

        public init(kleinsterStop: Decimal, groessterStop: Decimal, tiefstesNiveau: Decimal,
                    hoechstesNiveau: Decimal) {
            self.kleinsterStop = kleinsterStop
            self.groessterStop = groessterStop
            self.tiefstesNiveau = tiefstesNiveau
            self.hoechstesNiveau = hoechstesNiveau
        }
    }

    /// Der Spielraum für `bild`; `nil`, wenn es keine Tagesspanne über null hat (dann lehnt die Prüfung alles ab).
    /// Die Prüfung misst an genau diesen Zahlen.
    public static func spielraum(_ bild: Marktbild, grenzen: Grenzen = Grenzen()) -> Spielraum? {
        let spanne = bild.tagesspanne
        guard spanne > 0 else { return nil }
        let weite = grenzen.maxAbstandInTagesspannen * spanne
        return Spielraum(kleinsterStop: grenzen.minStopInTagesspannen * spanne,
                         groessterStop: grenzen.maxStopInTagesspannen * spanne,
                         tiefstesNiveau: bild.bezugskurs - weite, hoechstesNiveau: bild.bezugskurs + weite)
    }

    private static func abstaende(_ v: Ideenvorschlag, niveaus: [(niveau: Niveau, kurs: Decimal)], bild: Marktbild,
                                  grenzen: Grenzen) -> [Grund] {
        guard let raum = spielraum(bild, grenzen: grenzen) else { return [.keineTagesspanne] }
        let spanne = bild.tagesspanne
        var gruende: [Grund] = []
        if v.risiko > raum.groessterStop {
            gruende.append(.stopZuWeit(tagesspannen: zweiStellen(v.risiko / spanne, .up)))
        }
        if v.risiko > 0, v.risiko < raum.kleinsterStop {
            gruende.append(.stopZuNah(mindestabstand: raum.kleinsterStop,
                                      grenzeInTagesspannen: grenzen.minStopInTagesspannen))
        }
        for (niveau, kurs) in niveaus where kurs < raum.tiefstesNiveau || kurs > raum.hoechstesNiveau {
            let abstand = abs(kurs - bild.bezugskurs)
            gruende.append(.niveauZuWeit(niveau, tagesspannen: zweiStellen(abstand / spanne, .up)))
        }
        return gruende
    }
}
