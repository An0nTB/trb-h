import Foundation

/// Eine Position für die Prüfung „offene Positionen“ und „offenes Risiko“: geschlossene Teile (Teilverkäufe) und
/// der offene Rest. Ihr Risiko zu einem Zeitpunkt ist das der Stücke, die dann gekauft und noch nicht verkauft
/// sind (ChatGPT-Gegenprüfung 22.12.2026, Befunde 08 und 09; Nachprüfung 23.12.2026, N2, N5 und N6).
struct Regelposition {
    struct Teil {
        var id: String
        /// Erster Kauf des Teils, bei Tickets und offenen Positionen die Eröffnung.
        var beginn: Date
        var nurDatum: Bool
        /// `nil`: noch offen.
        var schluss: Date?
        /// Risiko aus dem Stop in Kontowährung.
        var ausStop: Decimal?
        /// Geplantes Risiko des Tickets in Kontowährung, wenn kein Risiko aus dem Stop gilt.
        var geplant: Decimal?
        /// Stückzahl in der Zählung des offenen Rests: Ein Split nach dem Verkauf ist eingerechnet
        /// (`Trade.splitfaktor`), sonst mischten sich alte und neue Stücke (N6).
        var menge: Decimal?
        /// Käufe hinter dem Teil; leer heißt: alles zur Eröffnung der Position.
        var lose: [Einstiegslos]
        /// Abstand zum Stop mal Stückzahl je Kauf, in der Reihenfolge von `lose`; `nil` ohne Stop oder ohne den
        /// Einstand je Kauf.
        var stopgewichte: [Decimal]?

        /// - Parameter ohneBetrag: Trade ohne Wechselkurs. Sein Risiko aus dem Stop steht in fremder Währung und
        ///   lässt sich nicht umrechnen; das geplante Risiko steht in Kontowährung und zählt (Befund 11, Tim
        ///   22.12.2026). Ohne geplantes Risiko bleibt der Betrag unbekannt und zählt nicht.
        init(_ t: Trade, ohneBetrag: Bool) {
            let kaeufe = t.lose ?? []
            let stop = ohneBetrag ? nil : t.stopRisiko
            id = t.id
            beginn = kaeufe.map(\.zeit).min().map { min($0, t.openTime) } ?? t.openTime
            nurDatum = t.nurDatum
            schluss = t.closeTime
            menge = t.lots * (t.splitfaktor ?? 1)
            lose = kaeufe
            ausStop = stop
            geplant = stop == nil ? t.geplantesRisiko.flatMap { $0 > 0 ? $0 : nil } : nil
            stopgewichte = t.stopLoss.flatMap { Self.stopgewichte(kaeufe, stop: $0, kauf: t.side == .buy) }
        }

        init(_ o: OffenerTrade) {
            id = o.id
            beginn = o.openTime
            nurDatum = o.nurDatum
            schluss = nil
            menge = o.menge
            // Der offene Teil zählt ab seinem eigenen Kauf: Ein offener Nachkauf erhöht die Position nicht rückwirkend.
            lose = [Einstiegslos(zeit: o.openTime, menge: 1)]
            ausStop = o.risikoAngenommen == true ? nil : o.risiko
            geplant = o.risikoAngenommen == true ? o.risiko : nil
            stopgewichte = nil
        }

        /// Abstand jedes Kaufs zum Stop mal seiner Stückzahl; `nil`, wenn ein Einstand fehlt (Datei vor 0.36.0).
        static func stopgewichte(_ lose: [Einstiegslos], stop: Decimal, kauf: Bool) -> [Decimal]? {
            var gewichte: [Decimal] = []
            for los in lose {
                guard let preis = los.preis else { return nil }
                gewichte.append((kauf ? preis - stop : stop - preis) * los.menge)
            }
            return gewichte.isEmpty ? nil : gewichte
        }

        /// Anteil der Stücke des Teils, die bis `zeit` gekauft waren: 1 ohne Nachkäufe.
        func gekauft(bis zeit: Date) -> Decimal {
            let gesamt = lose.map(\.menge).reduce(0, +)
            guard gesamt > 0 else { return 1 }
            return lose.filter { $0.zeit <= zeit }.map(\.menge).reduce(0, +) / gesamt
        }

        /// Anteil des Risikos aus dem Stop, der bis `zeit` gekauft war. Jeder Kauf trägt den Abstand seines eigenen
        /// Kurses zum Stop: Ein teurerer Nachkauf erhöht das Risiko erst ab seinem Kauf, nicht schon davor (N5).
        /// Ohne Einstand je Kauf nach Stückzahl.
        func stopAnteil(bis zeit: Date) -> Decimal {
            guard let stopgewichte else { return gekauft(bis: zeit) }
            let gesamt = stopgewichte.reduce(0, +)
            guard gesamt > 0 else { return gekauft(bis: zeit) }
            let bisher = zip(lose, stopgewichte).filter { $0.0.zeit <= zeit }.map(\.1).reduce(0, +)
            return max(0, bisher) / gesamt
        }
    }

    var teile: [Teil]
    /// Frühester Einstieg ihrer Teile.
    var openTime: Date
    var nurDatum: Bool
    /// Geplantes Risiko der Position: der höchste Betrag ihrer Tickets.
    private var plan: Decimal?
    /// Größter Bestand über die Laufzeit der Position in Stück, wenn jeder Teil eine Stückzahl hat. Ohne Nachkauf
    /// nach einem Verkauf ist das die Summe der Teile.
    private var groessterBestand: Decimal?
    /// Letzter Schluss ihrer Teile; `.distantFuture`, solange einer offen ist.
    private var ende: Date

    /// - Parameter teile: mindestens einer.
    init(_ teile: [Teil]) {
        self.teile = teile
        let erster = teile.min { $0.beginn < $1.beginn }
        openTime = erster?.beginn ?? .distantPast
        nurDatum = erster?.nurDatum ?? false
        plan = teile.compactMap(\.geplant).max()
        groessterBestand = Self.groessterBestand(teile)
        ende = teile.map { $0.schluss ?? .distantFuture }.max() ?? .distantFuture
    }

    /// Bestand der Position Kauf für Kauf und Verkauf für Verkauf, davon der größte; `nil`, wenn einem Teil die
    /// Stückzahl fehlt. Käufe zählen vor Verkäufen derselben Zeit (Buchungen nur mit Datum am selben Tag).
    private static func groessterBestand(_ teile: [Teil]) -> Decimal? {
        var schritte: [(zeit: Date, verkauf: Bool, menge: Decimal)] = []
        for teil in teile {
            guard let menge = teil.menge, menge > 0 else { return nil }
            let gesamt = teil.lose.map(\.menge).reduce(0, +)
            if gesamt > 0 {
                schritte += teil.lose.map { (zeit: $0.zeit, verkauf: false, menge: menge * $0.menge / gesamt) }
            } else {
                schritte.append((zeit: teil.beginn, verkauf: false, menge: menge))
            }
            if let schluss = teil.schluss { schritte.append((zeit: schluss, verkauf: true, menge: -menge)) }
        }
        schritte.sort { ($0.zeit, $0.verkauf ? 1 : 0) < ($1.zeit, $1.verkauf ? 1 : 0) }
        var bestand: Decimal = 0
        var groesster: Decimal = 0
        for schritt in schritte {
            bestand += schritt.menge
            groesster = max(groesster, bestand)
        }
        return groesster > 0 ? groesster : nil
    }

    /// Teile, hinter denen der Kauf zu `zeit` steht: Sie tragen einen Verstoß dieses Einstiegs.
    func ids(mitKauf zeit: Date) -> [String] {
        teile.filter { teil in teil.beginn == zeit || teil.lose.contains { $0.zeit == zeit } }.map(\.id)
    }

    /// Ist nach `zeit` noch ein Teil offen?
    func offen(nach zeit: Date) -> Bool { ende > zeit }

    /// Ist zu `zeit` ein Teil offen, der weder ein Risiko aus dem Stop noch einen Plan trägt? Sein Betrag fehlt
    /// dann in `risiko(bei:)`. Der Plan gilt je Position: Mit ihm trägt jeder Teil seinen Anteil.
    func ohneRisiko(bei zeit: Date) -> Bool {
        guard plan == nil else { return false }
        return teile.contains { $0.beginn <= zeit && ($0.schluss ?? .distantFuture) > zeit && $0.ausStop == nil }
    }

    /// Kaufzeiten nach der Eröffnung, aufsteigend: von verkauften Teilen und vom offenen Rest.
    var nachkaeufe: [Date] {
        Set(teile.flatMap { $0.lose.map(\.zeit) }).filter { $0 > openTime }.sorted()
    }

    /// Risiko der Stücke, die zu `zeit` gekauft und noch offen sind, in Kontowährung. Das geplante Risiko gilt
    /// einmal je Position (der höchste Betrag ihrer Tickets), und zwar für ihren größten Bestand: Jedes offene
    /// Stück ohne Risiko aus dem Stop trägt seinen Anteil daran, auch in Teilen ohne eigenen Plan (N6). Wer nach
    /// einem Teilverkauf wieder aufstockt, steht damit wieder beim vollen Plan und nicht darunter. Ohne Stückzahl
    /// zu gleichen Teilen. Auf acht Stellen gerundet, damit Teilungsreste keine Grenze reißen.
    /// - Parameter eigene: beim eigenen Einstieg zählt auch ein Teil, der zum selben Zeitpunkt schließt
    ///   (Buchungen nur mit Datum: Kauf und Verkauf am selben Tag).
    func risiko(bei zeit: Date, eigene: Bool = false) -> Decimal {
        guard eigene ? ende >= zeit : ende > zeit else { return 0 }
        var summe: Decimal = 0
        for teil in teile where teil.beginn <= zeit {
            let schluss = teil.schluss ?? .distantFuture
            guard eigene ? schluss >= zeit : schluss > zeit else { continue }
            if let ausStop = teil.ausStop {
                summe += ausStop * teil.stopAnteil(bis: zeit)
            } else if let plan {
                let gewicht = groessterBestand.map { teil.menge! / $0 } ?? 1 / Decimal(teile.count)
                summe += plan * gewicht * teil.gekauft(bis: zeit)
            }
        }
        return summe.gerundet(8)
    }
}
