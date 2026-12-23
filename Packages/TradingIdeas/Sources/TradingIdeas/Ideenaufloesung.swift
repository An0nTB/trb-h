import Foundation
import TradingCore

/// Ausgang einer Handelsidee (Doc 74 Abschnitt 6): ob sie ausgelöst wurde und wie sie endete.
/// 1 R ist das geplante Risiko der Idee, also der Abstand vom Auslöser zum Stop. Kosten in Punkten gehen davon ab.
public struct Ideenaufloesung: Sendable, Equatable, Codable, Identifiable {
    public enum Ausgang: String, Sendable, Codable, CaseIterable {
        /// Die Bedingung wurde im Zeitfenster nicht erfüllt.
        case nichtAusgeloest
        /// Die Bedingung war erst erfüllt, als der Kurs schon am Stop oder am Ziel 1 stand oder dahinter
        /// (Kurslücke). Kein Trade, kein Ergebnis.
        case uebersprungen
        /// Ausgelöst, Ziel 1 vor dem Stop erreicht.
        case ziel
        /// Ausgelöst, Stop erreicht.
        case stop
        /// Ausgelöst, weder Stop noch Ziel 1: zum letzten Kurs vor dem spätesten Schluss beendet.
        case schluss

        public var ausgeloest: Bool { self == .ziel || self == .stop || self == .schluss }
    }

    /// Woher der Ausgang stammt. Die Bilanz weist die drei getrennt aus.
    public enum Quelle: String, Sendable, Codable, CaseIterable {
        /// Zeitkerzen des gehandelten Werts.
        case kerzen
        /// Zeitkerzen eines anderen Werts, auf die Kurse des gehandelten Werts umgerechnet.
        case naeherung
        /// Vom Nutzer eingetragen.
        case hand
    }

    /// Was der Nutzer von Hand wählen kann (Doc 74 Abschnitt 3).
    public enum Handausgang: Sendable, Equatable {
        case nichtAusgeloest
        case stop
        case ziel
        /// Ausgelöst und zu diesem Kurs beendet.
        case schluss(kurs: Decimal)
    }

    public var ideeID: String
    public var ausgang: Ausgang
    public var quelle: Quelle
    public var richtung: Ideenrichtung
    /// Geplantes Risiko der Idee in Punkten (1 R), über null.
    @Kurstext public var risiko: Decimal
    /// Angenommene Kosten des Trades in Punkten (Spanne des Brokers). Ein Wert unter null zählt als null.
    @Kurstext public var kosten: Decimal
    /// Kurs des Einstiegs: der Auslöser, bei einer Kurslücke die Eröffnung der Kerze. Fehlt ohne Auslösung.
    @KurstextOptional public var einstieg: Decimal?
    @KurstextOptional public var ausstieg: Decimal?
    /// Beginn der Kerze, in der die Bedingung erfüllt war. Fehlt ohne Auslösung und bei der Hand-Auflösung.
    @ZeittextOptional public var ausgeloestUm: Date?
    /// Bei Stop, Ziel und "übersprungen" der Beginn der Kerze, in der es geschah; beim Schluss die Zeit des
    /// letzten Kurses; ohne Auslösung das Ende des Zeitfensters; bei der Hand-Auflösung der Zeitpunkt des Eintrags.
    @ZeittextOptional public var beendetUm: Date?

    public var id: String { ideeID }

    public init(ideeID: String, ausgang: Ausgang, quelle: Quelle, richtung: Ideenrichtung, risiko: Decimal,
                kosten: Decimal, einstieg: Decimal? = nil, ausstieg: Decimal? = nil, ausgeloestUm: Date? = nil,
                beendetUm: Date? = nil) {
        self.ideeID = ideeID
        self.ausgang = ausgang
        self.quelle = quelle
        self.richtung = richtung
        self.risiko = risiko
        self.kosten = max(0, kosten)
        self.einstieg = einstieg
        self.ausstieg = ausstieg
        self.ausgeloestUm = ausgeloestUm
        self.beendetUm = beendetUm
    }

    /// Ergebnis in Punkten vor Kosten, aus Sicht der Idee. `nil`, wenn sie nicht ausgelöst wurde.
    public var punkte: Decimal? {
        guard ausgang.ausgeloest, risiko > 0, let einstieg, let ausstieg else { return nil }
        return (ausstieg - einstieg) * richtung.vorzeichen
    }

    /// Ergebnis in R vor Kosten.
    public var rVorKosten: Decimal? { punkte.map { $0 / risiko } }

    /// Ergebnis in R nach Kosten: Das zählt in Bilanz und Kill-Kriterium.
    public var rNachKosten: Decimal? { punkte.map { ($0 - max(0, kosten)) / risiko } }

    /// Vergleich "umgekehrte Richtung" in R nach Kosten: das Ergebnis vor Kosten mit umgekehrtem Vorzeichen,
    /// dann die Kosten ab (Doc 74 Abschnitt 9c).
    public var rUmgekehrt: Decimal? { punkte.map { (-$0 - max(0, kosten)) / risiko } }

    // MARK: Aus Kerzen

    /// Löst eine Idee aus Zeitkerzen auf. `nil` heißt: noch nicht entschieden oder aus diesen Kerzen nicht zu
    /// entscheiden; dann bleibt die Hand-Auflösung. Endgültig ist `nil` erst, wenn `kurseAb` den Beginn der Idee
    /// abdeckt und `kurseBis` ihren spätesten Schluss erreicht hat: Dann lässt sich die Idee aus diesen Kerzen
    /// nicht auflösen (keine Kerze im Zeitfenster, oder Kerzen überschneiden sich).
    ///
    /// - `kerzen`: in den Kursen des gehandelten Werts, jede Zeit höchstens einmal (etwa Minutenkerzen einer
    ///   Quelle). Kerzen eines anderen Werts rechnet der Aufrufer vorher um und setzt `naeherung`. Überschneiden
    ///   sich zwei Kerzen (zwei Längen gemischt, eine Kerze doppelt), kommt `nil`: Die Reihenfolge ihrer Kurse
    ///   steht dann nicht fest.
    /// - `kurseAb`: Von diesem Zeitpunkt an liegen die Kerzen lückenlos vor (Beginn des Abrufs, bei Aktien
    ///   frühestens die Eröffnung der Quelle). Liegt er nach dem Beginn der Idee (`Handelsidee.beginn`), kommt
    ///   `nil`: Die Idee kann vorher unbemerkt ausgelöst worden sein.
    /// - `kurseBis`: Bis zu diesem Zeitpunkt sind die Kerzen vollständig (Abruf minus Verzögerung der Quelle).
    ///   Kerzen, die danach enden, zählen nicht. "Nicht ausgelöst" gibt es erst, wenn `kurseBis` das Zeitfenster
    ///   abdeckt, einen Schluss zum letzten Kurs erst, wenn `kurseBis` den spätesten Schluss erreicht.
    ///
    /// Regeln:
    /// 1. Es zählen nur Kerzen, die ganz nach Annahme und Beginn des Zeitfensters liegen. Auslösen kann nur eine
    ///    Kerze, die ganz im Zeitfenster liegt.
    /// 2. Ausgelöst ist die Idee in der ersten Kerze, in der die Bedingung erfüllt ist. Eröffnet die Kerze schon
    ///    auf der erfüllten Seite (Kurslücke), ist der Einstieg ihre Eröffnung, sonst der Auslöser.
    /// 3. Liegt dieser Einstieg am Stop oder dahinter oder am Ziel 1 oder dahinter, ist die Idee übersprungen.
    /// 4. In der Auslöse-Kerze zählt ein berührter Stop immer. Ein berührtes Ziel zählt nur, wenn der Stop
    ///    unberührt ist und das Ziel sicher nach dem Einstieg kam: bei einem Einstieg zur Eröffnung, wenn der
    ///    Kurs durch den Auslöser weiter zum Ziel lief (Kauf bei "steigt auf", Verkauf bei "fällt auf"), oder
    ///    wenn die Kerze am Ziel oder dahinter schließt (der Schluss ist ihr letzter Kurs). Sonst ist die
    ///    Reihenfolge in der Kerze unbekannt, und es gilt die schlechtere Lesart.
    /// 5. Danach je Kerze: Eröffnet sie am Ziel 1 oder dahinter, zählt das Ziel, denn die Eröffnung ist ihr erster
    ///    Kurs. Sonst Stop vor Ziel, wenn sie beide berührt. Der Ausstieg am Stop ist der Stop, bei einer Eröffnung
    ///    dahinter die Eröffnung. Der Ausstieg am Ziel ist Ziel 1, auch bei einer Eröffnung dahinter.
    /// 6. Sonst endet die Idee zum Schlusskurs der letzten Kerze vor dem spätesten Schluss.
    public static func loese(_ idee: Handelsidee, kerzen: [Zeitkerze], kosten: Decimal, kurseAb: Date, kurseBis: Date,
                             naeherung: Bool = false) -> Ideenaufloesung? {
        guard idee.risiko > 0, idee.chance > 0 else { return nil }
        let beginn = idee.beginn
        guard kurseAb <= beginn else { return nil }
        let fensterEnde = min(idee.gueltigBis, idee.schluss)
        let bisher = min(kurseBis, idee.schluss)
        let brauchbar = kerzen
            .filter { $0.dauer > 0 && $0.low <= $0.high && $0.beginn >= beginn && $0.ende <= bisher }
            .sorted { $0.beginn < $1.beginn }
        // Überschneiden sich zwei Kerzen, steht die Reihenfolge ihrer Kurse nicht fest.
        guard zip(brauchbar, brauchbar.dropFirst()).allSatisfy({ $0.ende <= $1.beginn }) else { return nil }
        let imFenster = brauchbar.filter { $0.ende <= fensterEnde }
        var ergebnis = Ideenaufloesung(ideeID: idee.id, ausgang: .nichtAusgeloest,
                                       quelle: naeherung ? .naeherung : .kerzen, richtung: idee.richtung,
                                       risiko: idee.risiko, kosten: kosten)
        guard let (ausloeser, einstieg, zurEroeffnung) = ausloesung(idee, in: imFenster) else {
            guard !imFenster.isEmpty, kurseBis >= fensterEnde else { return nil }
            ergebnis.beendetUm = fensterEnde
            return ergebnis
        }
        let vorzeichen = idee.richtung.vorzeichen
        guard (einstieg - idee.stop) * vorzeichen > 0, (idee.ziel1 - einstieg) * vorzeichen > 0 else {
            ergebnis.ausgang = .uebersprungen
            ergebnis.beendetUm = ausloeser.beginn
            return ergebnis
        }
        ergebnis.einstieg = einstieg
        ergebnis.ausgeloestUm = ausloeser.beginn
        if stopBeruehrt(idee, ausloeser) {
            return ergebnis.beendet(.stop, ausstieg: idee.stop, um: ausloeser.beginn)
        }
        // Das Ziel kam sicher nach dem Einstieg: Der Einstieg war die Eröffnung, der Kurs lief durch den Auslöser
        // weiter zum Ziel (Ausbruch), oder die Kerze schließt am Ziel oder dahinter.
        let ausbruch = (idee.richtung == .long) == (idee.bedingung == .steigtAuf)
        let schlussAmZiel = (ausloeser.close - idee.ziel1) * vorzeichen >= 0
        if zurEroeffnung || ausbruch || schlussAmZiel, zielBeruehrt(idee, ausloeser) {
            return ergebnis.beendet(.ziel, ausstieg: idee.ziel1, um: ausloeser.beginn)
        }
        var letzte = ausloeser
        for kerze in brauchbar where kerze.beginn >= ausloeser.ende {
            if (kerze.open - idee.ziel1) * vorzeichen >= 0 {
                return ergebnis.beendet(.ziel, ausstieg: idee.ziel1, um: kerze.beginn)
            }
            if stopBeruehrt(idee, kerze) {
                let kurs = idee.richtung == .long ? min(idee.stop, kerze.open) : max(idee.stop, kerze.open)
                return ergebnis.beendet(.stop, ausstieg: kurs, um: kerze.beginn)
            }
            if zielBeruehrt(idee, kerze) {
                return ergebnis.beendet(.ziel, ausstieg: idee.ziel1, um: kerze.beginn)
            }
            letzte = kerze
        }
        guard kurseBis >= idee.schluss else { return nil }
        return ergebnis.beendet(.schluss, ausstieg: letzte.close, um: letzte.ende)
    }

    private func beendet(_ ausgang: Ausgang, ausstieg: Decimal, um: Date) -> Ideenaufloesung {
        var kopie = self
        kopie.ausgang = ausgang
        kopie.ausstieg = ausstieg
        kopie.beendetUm = um
        return kopie
    }

    /// Erste Kerze, in der die Bedingung erfüllt ist, mit dem Einstiegskurs und der Angabe, ob der Einstieg ihre
    /// Eröffnung war (dann liegt die ganze Kerze nach dem Einstieg).
    private static func ausloesung(_ idee: Handelsidee, in kerzen: [Zeitkerze]) -> (Zeitkerze, Decimal, Bool)? {
        for kerze in kerzen {
            switch idee.bedingung {
            case .steigtAuf:
                if kerze.open >= idee.ausloeser { return (kerze, kerze.open, true) }
                if kerze.high >= idee.ausloeser { return (kerze, idee.ausloeser, false) }
            case .faelltAuf:
                if kerze.open <= idee.ausloeser { return (kerze, kerze.open, true) }
                if kerze.low <= idee.ausloeser { return (kerze, idee.ausloeser, false) }
            }
        }
        return nil
    }

    private static func stopBeruehrt(_ idee: Handelsidee, _ kerze: Zeitkerze) -> Bool {
        idee.richtung == .long ? kerze.low <= idee.stop : kerze.high >= idee.stop
    }

    private static func zielBeruehrt(_ idee: Handelsidee, _ kerze: Zeitkerze) -> Bool {
        idee.richtung == .long ? kerze.high >= idee.ziel1 : kerze.low <= idee.ziel1
    }

    // MARK: Von Hand

    /// Auflösung mit einem Klick, wo es keine Kerzen gibt. Der Einstieg gilt als zum Auslöser erfolgt.
    /// Ein Schlusskurs am Stop oder dahinter zählt als Stop, einer am Ziel 1 oder dahinter als Ziel:
    /// Dann wurde das Niveau vorher erreicht. `nil` bei einer ungeprüften Idee oder einem Kurs nicht über null.
    public static func vonHand(_ idee: Handelsidee, _ wahl: Handausgang, kosten: Decimal,
                               um: Date) -> Ideenaufloesung? {
        guard idee.risiko > 0, idee.chance > 0 else { return nil }
        var ergebnis = Ideenaufloesung(ideeID: idee.id, ausgang: .nichtAusgeloest, quelle: .hand,
                                       richtung: idee.richtung, risiko: idee.risiko, kosten: kosten, beendetUm: um)
        let vorzeichen = idee.richtung.vorzeichen
        switch wahl {
        case .nichtAusgeloest:
            return ergebnis
        case .stop:
            ergebnis.ausgang = .stop
            ergebnis.ausstieg = idee.stop
        case .ziel:
            ergebnis.ausgang = .ziel
            ergebnis.ausstieg = idee.ziel1
        case .schluss(let kurs):
            guard kurs > 0 else { return nil }
            if (kurs - idee.stop) * vorzeichen <= 0 {
                ergebnis.ausgang = .stop
                ergebnis.ausstieg = idee.stop
            } else if (idee.ziel1 - kurs) * vorzeichen <= 0 {
                ergebnis.ausgang = .ziel
                ergebnis.ausstieg = idee.ziel1
            } else {
                ergebnis.ausgang = .schluss
                ergebnis.ausstieg = kurs
            }
        }
        ergebnis.einstieg = idee.ausloeser
        return ergebnis
    }
}
