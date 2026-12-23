import Foundation
import TradingCore

/// Bilanz der Handelsideen (Doc 74 Abschnitt 6) mit dem Urteil der Probe (Doc 02 Nr. 95).
/// Ergebnisse in R nach Kosten. Von Hand aufgelöste Ideen und Näherungen zählen mit und stehen in `jeQuelle` getrennt.
public struct Ideenbilanz: Sendable, Equatable {
    /// Zahlen einer Gruppe von Ideen.
    public struct Gruppe: Sendable, Equatable {
        /// Alle angenommenen Ideen der Gruppe.
        public var ideen = 0
        /// Noch ohne Auflösung.
        public var offen = 0
        public var nichtAusgeloest = 0
        /// Durch eine Kurslücke übersprungen; zählt wie nicht ausgelöst.
        public var uebersprungen = 0
        public var ausgeloest = 0
        /// Ausgelöste Ideen mit einem Ergebnis über null nach Kosten.
        public var treffer = 0
        /// Summe der Ergebnisse in R nach Kosten.
        public var summeR: Decimal = 0
        /// Dieselben Ideen mit umgekehrter Richtung, in R nach Kosten.
        public var summeRUmgekehrt: Decimal = 0

        public init() {}

        public var aufgeloest: Int { nichtAusgeloest + uebersprungen + ausgeloest }

        /// Anteil der aufgelösten Ideen, die ausgelöst wurden; `nil` ohne aufgelöste Idee.
        public var anteilAusgeloest: Decimal? { aufgeloest > 0 ? Decimal(ausgeloest) / Decimal(aufgeloest) : nil }

        /// Anteil der ausgelösten Ideen mit Gewinn nach Kosten; `nil` ohne ausgelöste Idee.
        public var trefferquote: Decimal? { ausgeloest > 0 ? Decimal(treffer) / Decimal(ausgeloest) : nil }

        /// Mittleres Ergebnis je ausgelöster Idee in R nach Kosten; `nil` ohne ausgelöste Idee.
        public var erwartungswert: Decimal? { ausgeloest > 0 ? summeR / Decimal(ausgeloest) : nil }

        /// Derselbe Wert für die umgekehrte Richtung, als Vergleich.
        public var erwartungswertUmgekehrt: Decimal? { ausgeloest > 0 ? summeRUmgekehrt / Decimal(ausgeloest) : nil }
    }

    /// Regeln der Probe (Doc 02 Nr. 95). Die Zahlen sind entschieden; `mindestJeStufe` und `fristOffen` sind
    /// Richtwerte dieses Pakets.
    public struct Probe: Sendable, Equatable {
        /// Die Probe endet mit so vielen ausgelösten, aufgelösten Ideen.
        public var zielAusgeloest = 50
        /// Oder am Stichtag: Ideen mit einem späteren Handelstag gehören nicht mehr zur Probe.
        public var stichtag = Journaltag(jahr: 2027, monat: 3, tag: 31)!
        /// Mit weniger ausgelösten Ideen ist die Probe am Stichtag nicht auswertbar.
        public var mindestAusgeloest = 30
        /// "Hoch" gegen "niedrig" wird nur verglichen, wenn jede der beiden Stufen so viele ausgelöste Ideen hat.
        public var mindestJeStufe = 5
        /// Eine offene Idee, die noch in die Stichprobe fallen kann, hält das Urteil auf, aber höchstens so viele
        /// Kalendertage nach ihrem Handelstag. Danach zählt sie nicht mehr mit, bis sie aufgelöst ist. Ohne die
        /// Frist bliebe die Probe mit einer nie aufgelösten Idee für immer stehen.
        public var fristOffen = 7

        public init() {}
    }

    public enum Probestand: String, Sendable, CaseIterable {
        /// Weder Zahl noch Stichtag erreicht, oder das Urteil wartet noch auf offene Ideen (`wartetAuf`).
        case laeuft
        /// Erwartungswert nach Kosten über null.
        case bestanden
        /// Erwartungswert nach Kosten bei null oder darunter: keine Einstiege mehr, nur noch das Marktbild.
        case gekippt
        /// Am Stichtag zu wenige ausgelöste Ideen; der Nutzer entscheidet neu.
        case nichtAuswertbar
    }

    /// Ob "hoch" besser war als "niedrig" (Doc 02 Nr. 95).
    public enum Konfidenzurteil: String, Sendable, CaseIterable {
        /// Die Probe läuft noch oder ist nicht auswertbar.
        case offen
        case belegt
        /// "Hoch" war nicht besser als "niedrig": Die Anzeige der Konfidenz entfällt.
        case widerlegt
        /// Eine der beiden Stufen hat zu wenige ausgelöste Ideen.
        case nichtPruefbar
    }

    public struct Probeurteil: Sendable, Equatable {
        public var stand: Probestand
        /// Ausgelöste Ideen, die in die Probe zählen (höchstens `Probe.zielAusgeloest`).
        public var ausgeloest: Int
        /// Mittleres Ergebnis dieser Ideen in R nach Kosten; `nil` ohne ausgelöste Idee.
        public var erwartungswert: Decimal?
        public var konfidenz: Konfidenzurteil
        /// Zahl oder Stichtag sind erreicht, aber so viele offene Ideen können die Stichprobe noch ändern. Null,
        /// solange die Probe aus anderem Grund läuft, und sobald sie entschieden ist.
        public var wartetAuf: Int

        public init(stand: Probestand, ausgeloest: Int, erwartungswert: Decimal?, konfidenz: Konfidenzurteil,
                    wartetAuf: Int = 0) {
            self.stand = stand
            self.ausgeloest = ausgeloest
            self.erwartungswert = erwartungswert
            self.konfidenz = konfidenz
            self.wartetAuf = wartetAuf
        }

        /// Falsch, sobald das Kill-Kriterium gegriffen hat: Der Reiter zeigt dann nur noch das Marktbild.
        public var zeigtEinstiege: Bool { stand != .gekippt }

        /// Falsch, wenn "hoch" nicht besser war als "niedrig".
        public var zeigtKonfidenz: Bool { konfidenz != .widerlegt }

        /// Wahr, solange jede Idee "Probe, noch nicht bewertet" trägt (Doc 74 P10).
        public var nochNichtBewertet: Bool { stand == .laeuft || stand == .nichtAuswertbar }
    }

    public var gesamt: Gruppe
    public var jeKlasse: [Wertklasse: Gruppe]
    public var jeSymbol: [String: Gruppe]
    public var jeKonfidenz: [Konfidenz: Gruppe]
    public var jeHorizont: [Ideenhorizont: Gruppe]
    /// Nur aufgelöste Ideen, nach der Herkunft ihres Ausgangs.
    public var jeQuelle: [Ideenaufloesung.Quelle: Gruppe]
    public var probe: Probeurteil

    /// Rechnet die Bilanz. Je Idee zählt eine Auflösung; gibt es mehrere, die letzte der Liste. Auflösungen ohne
    /// Idee zählen nicht, eine Idee mit doppelter Kennung nur einmal. `heute` ist der Kalendertag, an dem gerechnet
    /// wird, in der Zone der Handelstage (für den Stichtag der Probe und die Frist offener Ideen).
    public static func berechne(ideen: [Handelsidee], aufloesungen: [Ideenaufloesung], heute: Journaltag,
                                probe: Probe = Probe()) -> Ideenbilanz {
        var ausgang: [String: Ideenaufloesung] = [:]
        for aufloesung in aufloesungen { ausgang[aufloesung.ideeID] = aufloesung }
        var gesehen: Set<String> = []
        var bilanz = Ideenbilanz(gesamt: Gruppe(), jeKlasse: [:], jeSymbol: [:], jeKonfidenz: [:], jeHorizont: [:],
                                 jeQuelle: [:], probe: Probeurteil(stand: .laeuft, ausgeloest: 0, erwartungswert: nil,
                                                                   konfidenz: .offen))
        var gezaehlt: [(idee: Handelsidee, r: Decimal)] = []
        var offene: [Handelsidee] = []
        for idee in ideen where gesehen.insert(idee.id).inserted {
            // Ein Ausgang "ausgelöst" ohne rechenbares Ergebnis ist keine Auflösung.
            let aufloesung = ausgang[idee.id].flatMap { $0.ausgang.ausgeloest && $0.rNachKosten == nil ? nil : $0 }
            bilanz.gesamt.zaehle(aufloesung)
            bilanz.jeKlasse[idee.klasse, default: Gruppe()].zaehle(aufloesung)
            bilanz.jeSymbol[idee.symbol, default: Gruppe()].zaehle(aufloesung)
            bilanz.jeKonfidenz[idee.konfidenz, default: Gruppe()].zaehle(aufloesung)
            bilanz.jeHorizont[idee.horizont, default: Gruppe()].zaehle(aufloesung)
            if let aufloesung {
                bilanz.jeQuelle[aufloesung.quelle, default: Gruppe()].zaehle(aufloesung)
                if let r = aufloesung.rNachKosten { gezaehlt.append((idee, r)) }
            } else {
                offene.append(idee)
            }
        }
        bilanz.probe = urteil(gezaehlt, offene: offene, heute: heute, probe: probe)
        return bilanz
    }

    /// Urteil der Probe über die ausgelösten Ideen bis zum Stichtag, in der Folge Handelstag, Beginn der Idee
    /// (Zeitfenster, frühestens die Annahme), Kennung. Es zählen die ersten `zielAusgeloest`; spätere ändern das
    /// Urteil nicht mehr. Der Beginn zählt statt des Zeitfensters allein, damit eine später angenommene Idee mit
    /// einem schon laufenden Fenster nicht vor eine Idee rückt, die schon gewertet ist.
    ///
    /// Ein Urteil gibt es erst, wenn keine offene Idee die Stichprobe mehr ändern kann: Sonst kippte die Probe am
    /// Nachmittag und bestünde am Abend, sobald eine früher begonnene Idee ihr Ziel erreicht. Ist die Stichprobe
    /// voll, wartet das Urteil auf offene Ideen, die in der Folge vor ihrer letzten stehen; nach dem Stichtag auf
    /// alle offenen bis zum Stichtag. Länger als `fristOffen` Tage hält keine Idee das Urteil auf.
    static func urteil(_ ausgeloest: [(idee: Handelsidee, r: Decimal)], offene: [Handelsidee], heute: Journaltag,
                       probe: Probe) -> Probeurteil {
        let stichprobe = ausgeloest
            .filter { $0.idee.handelstag <= probe.stichtag }
            .sorted { folge($0.idee) < folge($1.idee) }
            .prefix(max(0, probe.zielAusgeloest))
        let erwartung = mittel(stichprobe.map(\.r))
        var wartend = offene.filter {
            $0.handelstag <= probe.stichtag && $0.handelstag.tage(bis: heute) <= probe.fristOffen
        }
        let voll = stichprobe.count >= probe.zielAusgeloest
        if voll {
            // In eine volle Stichprobe rückt nur noch, wer in der Folge vor ihrer letzten Idee steht.
            wartend = stichprobe.last.map { letzte in wartend.filter { folge($0) < folge(letzte.idee) } } ?? []
        }
        guard voll || heute > probe.stichtag else {
            return Probeurteil(stand: .laeuft, ausgeloest: stichprobe.count, erwartungswert: erwartung, konfidenz: .offen)
        }
        guard wartend.isEmpty else {
            return Probeurteil(stand: .laeuft, ausgeloest: stichprobe.count, erwartungswert: erwartung, konfidenz: .offen,
                               wartetAuf: wartend.count)
        }
        guard stichprobe.count >= probe.mindestAusgeloest, let erwartung else {
            return Probeurteil(stand: .nichtAuswertbar, ausgeloest: stichprobe.count, erwartungswert: erwartung,
                               konfidenz: .offen)
        }
        let hoch = stichprobe.filter { $0.idee.konfidenz == .hoch }.map(\.r)
        let niedrig = stichprobe.filter { $0.idee.konfidenz == .niedrig }.map(\.r)
        var konfidenz = Konfidenzurteil.nichtPruefbar
        if hoch.count >= probe.mindestJeStufe, niedrig.count >= probe.mindestJeStufe,
           let mittelHoch = mittel(hoch), let mittelNiedrig = mittel(niedrig) {
            konfidenz = ohneRechenrest(mittelHoch) > ohneRechenrest(mittelNiedrig) ? .belegt : .widerlegt
        }
        return Probeurteil(stand: ohneRechenrest(erwartung) > 0 ? .bestanden : .gekippt,
                           ausgeloest: stichprobe.count, erwartungswert: erwartung, konfidenz: konfidenz)
    }

    private static func folge(_ idee: Handelsidee) -> (Journaltag, Date, String) {
        (idee.handelstag, idee.beginn, idee.id)
    }

    /// Ein Mittelwert für den Vergleich mit einer Grenze, auf zwölf Stellen: Eine Division lässt in der letzten
    /// Stelle einen Rest (zwei Drittel minus zweimal ein Drittel ist als Decimal nicht null), und an ihm soll kein
    /// Urteil hängen.
    private static func ohneRechenrest(_ wert: Decimal) -> Decimal { wert.gerundet(12) }

    private static func mittel(_ werte: [Decimal]) -> Decimal? {
        werte.isEmpty ? nil : werte.reduce(Decimal(0), +) / Decimal(werte.count)
    }
}

extension Ideenbilanz.Gruppe {
    /// Zählt eine Idee mit ihrer Auflösung (`nil`: noch offen).
    fileprivate mutating func zaehle(_ aufloesung: Ideenaufloesung?) {
        ideen += 1
        guard let aufloesung else {
            offen += 1
            return
        }
        switch aufloesung.ausgang {
        case .nichtAusgeloest:
            nichtAusgeloest += 1
        case .uebersprungen:
            uebersprungen += 1
        case .ziel, .stop, .schluss:
            guard let r = aufloesung.rNachKosten, let umgekehrt = aufloesung.rUmgekehrt else {
                offen += 1
                return
            }
            ausgeloest += 1
            if r > 0 { treffer += 1 }
            summeR += r
            summeRUmgekehrt += umgekehrt
        }
    }
}
