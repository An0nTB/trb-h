import Foundation

/// Eine Position für die Prüfung „offene Positionen“ und „offenes Risiko“: geschlossene Teile (Teilverkäufe) und
/// der offene Rest. Ihr Risiko zu einem Zeitpunkt ist das der Stücke, die dann gekauft und noch nicht verkauft
/// sind (ChatGPT-Gegenprüfung 22.12.2026, Befunde 08 und 09; Nachprüfung 23.12.2026, N2, N5 und N6).
/// Buchungen nur mit Datum stehen an ihrer Stelle im Kalender des Nutzers (`Trade.imKalender`): Westlich von UTC
/// zählt ein Kauf nur mit Datum ab dem Beginn seines Buchungstags dort, nicht ab 00:00 UTC am Vorabend
/// (ChatGPT-Prüfung 23.12.2026, D9).
struct Regelposition {
    struct Teil {
        var id: String
        /// Erster Kauf des Teils, bei Tickets und offenen Positionen die Eröffnung.
        var beginn: Date
        /// `nil`: noch offen. Ein Schluss nur mit Datum steht am Beginn seines Buchungstags (`Trade.imKalender`): Für
        /// andere Positionen ist der Teil ab dann zu, denn wann er an dem Tag schloss, ist nicht bekannt (im Zweifel
        /// kein Verstoß).
        var schluss: Date?
        /// Bei einem Schluss nur mit Datum das Ende seines Buchungstags (`Trade.tagesende`), sonst `nil`. Bis dahin
        /// ist der Teil für die Einstiege der eigenen Position offen, in derselben Reihenfolge wie beim Bilden der
        /// Positionen (`Ausfuehrung.stelle`): Am selben Tag zählt der Kauf vor dem Verkauf.
        var tagesende: Date?
        /// Risiko aus dem Stop für den ganzen Teil in Kontowährung (Ticket, offene Position, Trade ohne Einstand je
        /// Kauf).
        var ausStop: Decimal?
        /// Geplantes Risiko des Tickets in Kontowährung, auch neben einem Risiko aus dem Stop: Der Plan gilt je
        /// Position und steht den übrigen Stücken zu (ChatGPT-Prüfung 23.12.2026, D6).
        var geplant: Decimal?
        /// Stückzahl in der Zählung des offenen Rests: Ein Split nach dem Verkauf ist eingerechnet
        /// (`Trade.splitfaktor`), sonst mischten sich alte und neue Stücke (N6).
        var menge: Decimal?
        /// Käufe hinter dem Teil mit ihrem Zeitpunkt im Kalender des Nutzers; leer heißt: alles zur Eröffnung der
        /// Position.
        var lose: [Einstiegslos]
        /// Risiko aus dem Stop je Kauf in Kontowährung, in der Reihenfolge von `lose`; `nil` ohne Stop, ohne den
        /// Einstand je Kauf oder ohne Geldwert je Kurspunkt.
        var stoprisiken: [Decimal]?

        /// - Parameter ohneBetrag: Trade ohne Wechselkurs. Sein Risiko aus dem Stop steht in fremder Währung und
        ///   lässt sich nicht umrechnen; das geplante Risiko steht in Kontowährung und zählt (Befund 11, Tim
        ///   22.12.2026). Ohne geplantes Risiko bleibt der Betrag unbekannt und zählt nicht.
        init(_ t: Trade, ohneBetrag: Bool, kalender: Calendar) {
            let kaeufe = (t.lose ?? []).map { kauf in
                var k = kauf
                k.zeit = Trade.imKalender(kauf.zeit, nurDatum: t.ohneUhrzeit(kauf), kalender: kalender)
                return k
            }
            id = t.id
            beginn = kaeufe.map(\.zeit).min() ?? Trade.imKalender(t.openTime, nurDatum: t.nurDatum, kalender: kalender)
            schluss = Trade.imKalender(t.closeTime, nurDatum: t.schlussOhneUhrzeit, kalender: kalender)
            tagesende = Trade.tagesende(t.closeTime, nurDatum: t.schlussOhneUhrzeit, kalender: kalender)
            menge = t.lots * (t.splitfaktor ?? 1)
            lose = kaeufe
            ausStop = ohneBetrag ? nil : t.stopRisiko
            geplant = t.geplantesRisiko.flatMap { $0 > 0 ? $0 : nil }
            stoprisiken = ohneBetrag ? nil : Self.stoprisiken(t)
        }

        init(_ o: OffenerTrade, kalender: Calendar) {
            id = o.id
            beginn = Trade.imKalender(o.openTime, nurDatum: o.nurDatum, kalender: kalender)
            schluss = nil
            tagesende = nil
            menge = o.menge
            // Der offene Teil zählt ab seinem eigenen Kauf: Ein offener Nachkauf erhöht die Position nicht rückwirkend.
            lose = [Einstiegslos(zeit: beginn, menge: 1, automatisch: o.automatisch)]
            ausStop = o.risikoAngenommen == true ? nil : o.risiko
            geplant = o.risikoAngenommen == true ? o.risiko : o.plan.flatMap { $0 > 0 ? $0 : nil }
            stoprisiken = nil
        }

        /// Risiko aus dem Stop je Kauf in Kontowährung: Abstand des eigenen Kaufkurses zum Stop mal Stückzahl mal
        /// Geldwert eines Kurspunkts je Stück. Negativ bei einem Kauf jenseits des Stops. `nil`, wenn der Stop, der
        /// Geldwert oder ein Einstand fehlt (Ticket, Datei vor 0.36.0).
        static func stoprisiken(_ t: Trade) -> [Decimal]? {
            guard let stop = t.stopLoss, let punktwert = t.punktwert, t.lots > 0, let lose = t.lose, !lose.isEmpty else {
                return nil
            }
            var risiken: [Decimal] = []
            for los in lose {
                guard let preis = los.preis else { return nil }
                risiken.append((t.side == .buy ? preis - stop : stop - preis) * los.menge * punktwert / t.lots)
            }
            return risiken
        }

        /// Anteil der Stücke des Teils, die bis `zeit` gekauft waren: 1 ohne Nachkäufe.
        func gekauft(bis zeit: Date) -> Decimal {
            let gesamt = lose.map(\.menge).reduce(0, +)
            guard gesamt > 0 else { return 1 }
            return lose.filter { $0.zeit <= zeit }.map(\.menge).reduce(0, +) / gesamt
        }

        /// Risiko aus dem Stop für die Stücke, die bis `zeit` gekauft waren, in Kontowährung. Jeder Kauf trägt den
        /// Abstand seines eigenen Kurses zum Stop: Ein teurerer Nachkauf erhöht das Risiko erst ab seinem Kauf (N5),
        /// und der erste Kauf trägt seines auch dann, wenn der Durchschnitt aller Käufe auf dem Stop liegt
        /// (ChatGPT-Prüfung 23.12.2026, D5). Ohne Einstand je Kauf verteilt sich das Risiko des Teils nach Stückzahl.
        /// `nil`: kein Risiko aus dem Stop, dann gilt der Plan. So auch, wenn die bis dahin gekauften Stücke am Stop
        /// nichts verlören: Der Stop laut Export ist der letzte Stand und lag beim Kauf woanders.
        func stopRisiko(bis zeit: Date) -> Decimal? {
            guard let stoprisiken else { return ausStop.map { $0 * gekauft(bis: zeit) } }
            let bisher = zip(lose, stoprisiken).filter { $0.0.zeit <= zeit }.map(\.1).reduce(0, +)
            return bisher > 0 ? bisher : nil
        }

        /// Stelle des Verkaufs in der Reihenfolge der eigenen Position: Zeitpunkt und Stufe gegenüber einem Kauf zur
        /// selben Zeit (davor −1, danach 1). Nie vor dem letzten eigenen Kauf: Verkauft ist nur, was gekauft war.
        /// Ein Schluss nur mit Datum steht am Ende seines Tags, vor den Käufen des Folgetags. `nil`: noch offen.
        var verkaufsstelle: (zeit: Date, stufe: Int)? {
            guard let schluss else { return nil }
            let letzterKauf = lose.map(\.zeit).max() ?? beginn
            if let tagesende, tagesende > letzterKauf { return (tagesende, -1) }
            return (max(schluss, letzterKauf), 1)
        }

        /// Ist der Teil zu `zeit` gekauft und noch nicht verkauft? Für eine andere Position zählt der Schluss
        /// streng: zur selben Zeit geschlossen heißt nicht mehr offen. Beim Einstieg der eigenen Position zählt auch
        /// ein Teil, der zur selben Zeit oder nur mit Datum am selben Tag schließt.
        func offen(bei zeit: Date, eigene: Bool) -> Bool {
            guard beginn <= zeit else { return false }
            guard eigene else { return (schluss ?? .distantFuture) > zeit }
            guard let verkauf = verkaufsstelle else { return true }
            return verkauf.zeit > zeit || (verkauf.zeit == zeit && verkauf.stufe > 0)
        }
    }

    var teile: [Teil]
    /// Frühester Einstieg ihrer Teile.
    var openTime: Date
    /// Geplantes Risiko der Position: der höchste Betrag ihrer Tickets, auch der Teile mit Stop (D6).
    private var plan: Decimal?
    /// Größter Bestand über die Laufzeit der Position in Stück, wenn jeder Teil eine Stückzahl hat. Ohne Nachkauf
    /// nach einem Verkauf ist das die Summe der Teile.
    private var groessterBestand: Decimal?
    /// Letzter Schluss ihrer Teile; `.distantFuture`, solange einer offen ist.
    private var ende: Date

    /// - Parameter teile: mindestens einer.
    init(_ teile: [Teil]) {
        self.teile = teile
        openTime = teile.map(\.beginn).min() ?? .distantPast
        plan = teile.compactMap(\.geplant).max()
        groessterBestand = Self.groessterBestand(teile)
        ende = teile.map { $0.schluss ?? .distantFuture }.max() ?? .distantFuture
    }

    /// Bestand der Position Kauf für Kauf und Verkauf für Verkauf, davon der größte; `nil`, wenn einem Teil die
    /// Stückzahl fehlt. Käufe zählen vor Verkäufen derselben Zeit, ein Verkauf nur mit Datum nach den Käufen seines
    /// Tags (`Teil.verkaufsstelle`).
    private static func groessterBestand(_ teile: [Teil]) -> Decimal? {
        var schritte: [(zeit: Date, stufe: Int, menge: Decimal)] = []
        for teil in teile {
            guard let menge = teil.menge, menge > 0 else { return nil }
            let gesamt = teil.lose.map(\.menge).reduce(0, +)
            if gesamt > 0 {
                schritte += teil.lose.map { (zeit: $0.zeit, stufe: 0, menge: menge * $0.menge / gesamt) }
            } else {
                schritte.append((zeit: teil.beginn, stufe: 0, menge: menge))
            }
            if let verkauf = teil.verkaufsstelle { schritte.append((zeit: verkauf.zeit, stufe: verkauf.stufe, menge: -menge)) }
        }
        schritte.sort { ($0.zeit, $0.stufe) < ($1.zeit, $1.stufe) }
        var bestand: Decimal = 0
        var groesster: Decimal = 0
        for schritt in schritte {
            bestand += schritt.menge
            groesster = max(groesster, bestand)
        }
        return groesster > 0 ? groesster : nil
    }

    /// Teile, hinter denen der Kauf zu `zeit` steht: Sie tragen einen Verstoß dieses Einstiegs. Ein Teil, der zu
    /// dieser Zeit nur eine Sparplan-Ausführung oder Gutschrift hat, trägt ihn nicht.
    func ids(mitKauf zeit: Date) -> [String] {
        teile.filter { teil in
            teil.lose.isEmpty ? teil.beginn == zeit : teil.lose.contains { $0.zeit == zeit && $0.automatisch != true }
        }.map(\.id)
    }

    /// Ist der Kauf der Position zu `zeit` kein Einstieg, weil er ohne eigene Entscheidung kam (Sparplan-Ausführung,
    /// Gutschrift; `Einstiegslos.automatisch`)? Nur wenn jeder Kauf zu dieser Zeit so einer ist: Steht ein
    /// gewöhnlicher Kauf daneben, wird geprüft. Tickets und Hand-Trades ohne bekannte Käufe sind immer Einstiege.
    func automatisch(bei zeit: Date) -> Bool {
        var gefunden = false
        for teil in teile {
            guard !teil.lose.isEmpty else {
                if teil.beginn == zeit { return false }
                continue
            }
            for kauf in teil.lose where kauf.zeit == zeit {
                guard kauf.automatisch == true else { return false }
                gefunden = true
            }
        }
        return gefunden
    }

    /// Ist nach `zeit` noch ein Teil offen?
    func offen(nach zeit: Date) -> Bool { ende > zeit }

    /// Ist zu `zeit` ein Teil offen, der weder ein Risiko aus dem Stop noch einen Plan trägt? Sein Betrag fehlt
    /// dann in `risiko(bei:)`. Der Plan gilt je Position: Mit ihm trägt jeder Teil seinen Anteil.
    func ohneRisiko(bei zeit: Date) -> Bool {
        guard plan == nil else { return false }
        return teile.contains { $0.offen(bei: zeit, eigene: false) && $0.stopRisiko(bis: zeit) == nil }
    }

    /// Kaufzeiten nach der Eröffnung, aufsteigend: von verkauften Teilen und vom offenen Rest.
    var nachkaeufe: [Date] {
        Set(teile.flatMap { $0.lose.map(\.zeit) }).filter { $0 > openTime }.sorted()
    }

    /// Risiko der Stücke, die zu `zeit` gekauft und noch offen sind, in Kontowährung. Das Risiko aus dem Stop geht
    /// je Teil vor (`Teil.stopRisiko`). Das geplante Risiko gilt einmal je Position (der höchste Betrag ihrer
    /// Tickets), und zwar für ihren größten Bestand: Jedes offene Stück ohne Risiko aus dem Stop trägt seinen Anteil
    /// daran, auch in Teilen ohne eigenen Plan (N6). Wer nach einem Teilverkauf wieder aufstockt, steht damit wieder
    /// beim vollen Plan und nicht darunter. Ohne Stückzahl zu gleichen Teilen. Auf acht Stellen gerundet, damit
    /// Teilungsreste keine Grenze reißen.
    /// - Parameter eigene: beim eigenen Einstieg zählt auch ein Teil, der zum selben Zeitpunkt oder nur mit Datum
    ///   am selben Tag schließt (`Teil.offen`).
    func risiko(bei zeit: Date, eigene: Bool = false) -> Decimal {
        var summe: Decimal = 0
        for teil in teile where teil.offen(bei: zeit, eigene: eigene) {
            if let ausStop = teil.stopRisiko(bis: zeit) {
                summe += ausStop
            } else if let plan {
                let gewicht = groessterBestand.map { teil.menge! / $0 } ?? 1 / Decimal(teile.count)
                summe += plan * gewicht * teil.gekauft(bis: zeit)
            }
        }
        return summe.gerundet(8)
    }
}
