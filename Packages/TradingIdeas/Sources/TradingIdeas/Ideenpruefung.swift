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

    /// Warum ein Vorschlag abgelehnt wurde. Gemessene Verhältnisse und Abstände in Tagesspannen haben zwei Stellen.
    public enum Grund: Sendable, Equatable {
        /// Für diesen Wert gibt es kein Marktbild.
        case fremderWert
        case falscherHandelstag(marktbild: Journaltag)
        case handelstagVorbei(heute: Journaltag)
        case pflichtsatzFehlt
        case begruendungFehlt
        case verfallFehlt
        case kursNichtPositiv(Niveau)
        /// Das Zeitfenster endet nicht nach seinem Beginn.
        case zeitfensterVerkehrt
        case zeitfensterVorHandelstag
        case zeitfensterNachSchluss(schluss: Date)
        /// Das Zeitfenster ist bei der Annahme schon abgelaufen.
        case zeitfensterVorbei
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
                ergebnis.abgelehnt.append(Ablehnung(vorschlag: roh, gruende: [.fremderWert] + formale(v)))
                continue
            }
            let schluss = spaetesterSchluss(handelstag: v.handelstag, klasse: bild.klasse, angenommen: angenommenUm,
                                            grenzen: grenzen)
            var gruende = formale(v)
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
                gueltigVon: v.gueltigVon, gueltigBis: v.gueltigBis, schluss: schluss, stop: v.stop, ziel1: v.ziel1,
                ziel2: v.ziel2, begruendung: v.begruendung.trimmingCharacters(in: .whitespacesAndNewlines),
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
    private static func gleicht(_ v: Ideenvorschlag, _ idee: Handelsidee) -> Bool {
        v.symbol == idee.symbol && v.handelstag == idee.handelstag && v.richtung == idee.richtung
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

    /// Pflichtsatz und Texte.
    private static func formale(_ v: Ideenvorschlag) -> [Grund] {
        var gruende: [Grund] = []
        if !v.hinweis.contains(Handelsidee.pflichtsatz) { gruende.append(.pflichtsatzFehlt) }
        if v.begruendung.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { gruende.append(.begruendungFehlt) }
        if v.verfaelltWenn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { gruende.append(.verfallFehlt) }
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

    private static func abstaende(_ v: Ideenvorschlag, niveaus: [(niveau: Niveau, kurs: Decimal)], bild: Marktbild,
                                  grenzen: Grenzen) -> [Grund] {
        let spanne = bild.tagesspanne
        guard spanne > 0 else { return [.keineTagesspanne] }
        var gruende: [Grund] = []
        if v.risiko > grenzen.maxStopInTagesspannen * spanne {
            gruende.append(.stopZuWeit(tagesspannen: zweiStellen(v.risiko / spanne, .up)))
        }
        let mindestabstand = grenzen.minStopInTagesspannen * spanne
        if v.risiko > 0, v.risiko < mindestabstand {
            gruende.append(.stopZuNah(mindestabstand: mindestabstand,
                                      grenzeInTagesspannen: grenzen.minStopInTagesspannen))
        }
        for (niveau, kurs) in niveaus {
            let abstand = abs(kurs - bild.bezugskurs)
            if abstand > grenzen.maxAbstandInTagesspannen * spanne {
                gruende.append(.niveauZuWeit(niveau, tagesspannen: zweiStellen(abstand / spanne, .up)))
            }
        }
        return gruende
    }
}

extension Ideenpruefung.Grund {
    /// Der Grund als Satz, für die Antwort an Claude und für Protokolle.
    public var text: String {
        switch self {
        case .fremderWert:
            "Für diesen Wert gibt es kein Marktbild."
        case .falscherHandelstag(let marktbild):
            "Das Marktbild gilt für den Handelstag \(marktbild), die Idee nennt einen anderen."
        case .handelstagVorbei(let heute):
            "Der Handelstag der Idee liegt vor heute (\(heute))."
        case .pflichtsatzFehlt:
            "Der Pflichtsatz fehlt: „\(Handelsidee.pflichtsatz)“"
        case .begruendungFehlt:
            "Die Begründung fehlt."
        case .verfallFehlt:
            "Es fehlt, wann die Idee verfällt."
        case .kursNichtPositiv(let niveau):
            "\(niveau.name) muss über null liegen."
        case .zeitfensterVerkehrt:
            "Das Zeitfenster endet nicht nach seinem Beginn."
        case .zeitfensterVorHandelstag:
            "Das Zeitfenster beginnt vor dem Handelstag."
        case .zeitfensterNachSchluss(let schluss):
            "Das Zeitfenster endet nach dem spätesten Schluss (\(Zeittext.schreibe(schluss)))."
        case .zeitfensterVorbei:
            "Das Zeitfenster ist schon abgelaufen."
        case .stopFalscheSeite:
            "Der Stop liegt nicht auf der Verlustseite des Auslösers."
        case .zielFalscheSeite:
            "Ziel 1 liegt nicht auf der Gewinnseite des Auslösers."
        case .ziel2NichtHinterZiel1:
            "Ziel 2 liegt nicht hinter Ziel 1."
        case .chanceRisikoZuKlein(let verhaeltnis):
            "Chance zu Risiko ist \(Kurstext.schreibe(verhaeltnis)) und damit zu klein."
        case .keineTagesspanne:
            "Das Marktbild hat keine Tagesspanne; Abstände lassen sich nicht prüfen."
        case .stopZuWeit(let spannen):
            "Der Stop liegt \(Kurstext.schreibe(spannen)) Tagesspannen vom Auslöser entfernt, das ist zu weit."
        case .stopZuNah(let mindestabstand, let spannen):
            "Der Stop liegt zu nah am Auslöser: Der Abstand muss mindestens \(Kurstext.schreibe(mindestabstand)) "
                + "betragen (\(Kurstext.schreibe(spannen)) Tagesspannen)."
        case .niveauZuWeit(let niveau, let spannen):
            "\(niveau.name) liegt \(Kurstext.schreibe(spannen)) Tagesspannen vom Bezugskurs entfernt "
                + "(letzter Kurs, sonst Vortagesschluss), das ist zu weit."
        case .ausloeserSchonErreicht(let letzterKurs):
            "Der Auslöser ist beim letzten Kurs (\(Kurstext.schreibe(letzterKurs))) schon erreicht."
        case .terminImFenster(let termin):
            "Im Zeitfenster liegt ein wichtiger Termin (\(termin.titel), \(Zeittext.schreibe(termin.zeit))), "
                + "die Idee kennzeichnet das nicht."
        case .zuVieleIdeen(let erlaubt):
            "Für diesen Wert und Tag gibt es schon \(erlaubt) Ideen."
        }
    }
}
