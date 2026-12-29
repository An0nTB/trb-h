import Foundation

/// Eine Position für die Prüfung „offene Positionen“ und „offenes Risiko“: geschlossene Teile (Teilverkäufe) und
/// der offene Rest. Ihr Risiko zu einem Zeitpunkt ist das der Stücke, die dann gekauft und noch nicht verkauft
/// sind (ChatGPT-Gegenprüfung 22.12.2026, Befunde 08 und 09; Nachprüfung 23.12.2026, N2, N5 und N6).
/// Buchungen nur mit Datum stehen an ihrer Stelle im Kalender des Nutzers (`Trade.imKalender`): Westlich von UTC
/// zählt ein Kauf nur mit Datum ab dem Beginn seines Buchungstags dort, nicht ab 00:00 UTC am Vorabend
/// (ChatGPT-Prüfung 23.12.2026, D9).
/// Schließt ein Verkauf die Position unter der Restschwelle, gehören die Stücke, die als Rest blieben, bis zu ihm
/// dazu (`Trade.rest`): mit ihren Käufen, ihrer Stückzahl und ihrem Risiko. Danach sind sie zu, und ein Verkauf nur
/// aus dem Rest ist kein Teil (`Regelpruefung.regelpositionen`). Vorher fehlten sie: Der größte Bestand war zu
/// klein und mit ihm das Risiko der Zeit davor (vierte ChatGPT-Prüfung 24.12.2026, E2).
struct Regelposition {
    /// Stelle eines Kaufs in der Reihenfolge der Käufe: sein Zeitpunkt im Kalender des Nutzers und ob er nur ein
    /// Datum trägt. Zur selben Zeit steht das Datum vor der Uhrzeit, wie bei den Einstiegen eines Tages
    /// (`Regelpruefung.Einstieg.alle`). Westlich von UTC rückt ein Kauf nur mit Datum auf den Tagesbeginn des
    /// Nutzers und kann dort auf einen Kauf mit Uhrzeit treffen: Verglichen nur nach der Zeit, galten beide als ein
    /// Einstieg mit dem Risiko beider Käufe, und beide Verkäufe trugen den Verstoß (vierte ChatGPT-Prüfung
    /// 24.12.2026, E4).
    struct Kaufstelle: Hashable, Comparable {
        var zeit: Date
        var nurDatum: Bool

        /// Ohne `nurDatum` ein Zeitpunkt mit Uhrzeit, auch einer ohne Kauf wie „jetzt“: Was bis dahin gekauft ist,
        /// steht nicht dahinter.
        init(_ zeit: Date, nurDatum: Bool = false) {
            self.zeit = zeit
            self.nurDatum = nurDatum
        }

        static func < (a: Kaufstelle, b: Kaufstelle) -> Bool {
            (a.zeit, a.nurDatum ? 0 : 1) < (b.zeit, b.nurDatum ? 0 : 1)
        }
    }

    struct Teil {
        var id: String
        /// Erster Kauf des Teils, bei Tickets und offenen Positionen die Eröffnung.
        var beginn: Kaufstelle
        /// `nil`: noch offen. Ein Schluss nur mit Datum steht am Beginn seines Buchungstags (`Trade.imKalender`): Für
        /// andere Positionen ist der Teil ab dann zu, denn wann er an dem Tag schloss, ist nicht bekannt (im Zweifel
        /// kein Verstoß).
        var schluss: Date?
        /// Bei einem Schluss nur mit Datum das Ende seines Buchungstags (`Trade.tagesende`), sonst `nil`. Bis dahin
        /// ist der Teil für die Einstiege der eigenen Position offen, in derselben Reihenfolge wie beim Bilden der
        /// Positionen (`Ausfuehrung.stelle`): Am selben Tag zählt der Kauf vor dem Verkauf.
        var tagesende: Date?
        /// Risiko aus dem Stop für den ganzen Teil in Kontowährung (Ticket, offene Position, Trade ohne Einstand je
        /// Kauf). 0: ein Stop, aus dem sich kein Betrag ergibt. `nil`: kein Stop, oder ein Trade ohne Wechselkurs.
        var ausStop: Decimal?
        /// Geplantes Risiko des Tickets in Kontowährung, auch neben einem Risiko aus dem Stop: Der Plan gilt je
        /// Position und steht den übrigen Stücken zu (ChatGPT-Prüfung 23.12.2026, D6).
        var geplant: Decimal?
        /// Stückzahl in der Zählung des offenen Rests: Ein Split nach dem Verkauf ist eingerechnet
        /// (`Trade.splitfaktor`), sonst mischten sich alte und neue Stücke (N6). Mit den Stücken, die nach dem
        /// Verkauf als Rest unter der Restschwelle blieben (`Trade.rest`).
        var menge: Decimal?
        /// Käufe hinter dem Teil mit ihrem Zeitpunkt im Kalender des Nutzers und dem Merkmal „nur Datum“ je Kauf
        /// (`Trade.ohneUhrzeit`); leer heißt: alles zur Eröffnung der Position. Erst die Käufe der verkauften
        /// Stücke, dann die der Stücke im Rest (`Trade.rest`).
        var lose: [Einstiegslos]
        /// Risiko aus dem Stop je Kauf in Kontowährung, in der Reihenfolge von `lose`; `nil` ohne Stop, ohne den
        /// Einstand je Kauf oder ohne Geldwert je Kurspunkt.
        var stoprisiken: [Decimal]?

        /// - Parameter ohneBetrag: Trade ohne Wechselkurs. Sein Risiko aus dem Stop steht in fremder Währung und
        ///   lässt sich nicht umrechnen; das geplante Risiko steht in Kontowährung und zählt (Befund 11, Tim
        ///   22.12.2026). Ohne geplantes Risiko bleibt der Betrag unbekannt und zählt nicht.
        init(_ t: Trade, ohneBetrag: Bool, kalender: Calendar) {
            let eroeffnung = Self.stelle(t.openTime, nurDatum: t.nurDatum, kalender: kalender)
            var kaeufe = ((t.lose ?? []) + (t.rest ?? [])).map { kauf in
                var k = kauf
                k.nurDatum = t.ohneUhrzeit(kauf)
                k.zeit = Trade.imKalender(kauf.zeit, nurDatum: t.ohneUhrzeit(kauf), kalender: kalender)
                return k
            }
            // Stücke im Rest ohne lesbare eigene Käufe (beschädigte Datei): Für die verkauften Stücke steht die
            // Eröffnung, wie bei den Einstiegen (`Trade.kaufzeitenMitRest`). Sonst begänne der Teil erst mit dem
            // Kauf im Rest.
            if (t.lose ?? []).isEmpty, !kaeufe.isEmpty {
                let ersatz = Einstiegslos(zeit: eroeffnung.zeit, menge: t.lots, nurDatum: eroeffnung.nurDatum)
                kaeufe.insert(ersatz, at: 0)
            }
            let stueckeImRest = (t.rest ?? []).map(\.menge).reduce(0, +)
            id = t.id
            beginn = kaeufe.map(Self.stelle).min() ?? eroeffnung
            schluss = Trade.imKalender(t.closeTime, nurDatum: t.schlussOhneUhrzeit, kalender: kalender)
            tagesende = Trade.tagesende(t.closeTime, nurDatum: t.schlussOhneUhrzeit, kalender: kalender)
            menge = (t.lots + stueckeImRest) * (t.splitfaktor ?? 1)
            lose = kaeufe
            // Ohne Einstand je Kauf tragen die Stücke im Rest je Stück dasselbe Risiko wie die verkauften.
            let betragAusStop = t.stopRisiko.map { risiko in
                stueckeImRest > 0 && t.lots > 0 ? risiko * (t.lots + stueckeImRest) / t.lots : risiko
            }
            // Ein Stop ohne Betrag daraus (am Einstand, im Gewinn, ohne Wert je Kurspunkt) ist eine Angabe: 0 wie
            // beim offenen Ticket (`OffenerTrade.stopRisiko`), nicht `nil` wie ohne Stop. Vorher stand ein
            // geschlossen importiertes Ticket mit Stop am Einstand, dessen Schluss erst nach „jetzt“ lag, unter
            // „ohne Stop und Risiko“ (achte ChatGPT-Prüfung 29.12.2026, I8). Für die Summe ändert sich nichts:
            // `stopRisiko(bis:)` lässt 0 fallen, der Plan gilt weiter.
            let stopOhneBetrag: Decimal? = t.stopLoss == nil ? nil : 0
            ausStop = ohneBetrag ? nil : betragAusStop ?? stopOhneBetrag
            geplant = t.geplantesRisiko.flatMap { $0 > 0 ? $0 : nil }
            stoprisiken = ohneBetrag ? nil : Self.stoprisiken(t)
        }

        init(_ o: OffenerTrade, kalender: Calendar) {
            id = o.id
            beginn = Self.stelle(o.openTime, nurDatum: o.nurDatum, kalender: kalender)
            schluss = nil
            tagesende = nil
            menge = o.menge
            // Der offene Teil zählt ab seinem eigenen Kauf: Ein offener Nachkauf erhöht die Position nicht rückwirkend.
            lose = [Einstiegslos(zeit: beginn.zeit, menge: 1, nurDatum: beginn.nurDatum, automatisch: o.automatisch)]
            ausStop = o.risikoAngenommen == true ? nil : o.risiko
            geplant = o.risikoAngenommen == true ? o.risiko : o.plan.flatMap { $0 > 0 ? $0 : nil }
            stoprisiken = nil
        }

        /// Stelle eines Kaufs aus `lose`.
        static func stelle(_ kauf: Einstiegslos) -> Kaufstelle {
            Kaufstelle(kauf.zeit, nurDatum: kauf.nurDatum == true)
        }

        /// Stelle einer Eröffnung ohne bekannte Käufe (Ticket, Hand-Trade, offene Position). Nur ein Datum trägt
        /// sie, wenn die Zeit wirklich ein Datum ist (`Trade.tagesende`): Ein Hand-Trade ohne Ausstiegszeit trägt
        /// das Merkmal auch und kennt seine Einstiegszeit.
        static func stelle(_ zeit: Date, nurDatum: Bool, kalender: Calendar) -> Kaufstelle {
            Kaufstelle(Trade.imKalender(zeit, nurDatum: nurDatum, kalender: kalender),
                       nurDatum: Trade.tagesende(zeit, nurDatum: nurDatum, kalender: kalender) != nil)
        }

        /// Risiko aus dem Stop je Kauf in Kontowährung: Abstand des eigenen Kaufkurses zum Stop mal Stückzahl mal
        /// Geldwert eines Kurspunkts je Stück. Negativ bei einem Kauf jenseits des Stops. `nil`, wenn der Stop, der
        /// Geldwert oder ein Einstand fehlt (Ticket, Datei vor 0.36.0). Die Stücke im Rest (`Trade.rest`) tragen
        /// den Stop und den Geldwert je Stück des Verkaufs, der die Position schloss: Bis zu ihm lagen sie unter
        /// demselben Stop.
        static func stoprisiken(_ t: Trade) -> [Decimal]? {
            guard let stop = t.stopLoss, let punktwert = t.punktwert, t.lots > 0, let lose = t.lose, !lose.isEmpty else {
                return nil
            }
            var risiken: [Decimal] = []
            for los in lose + (t.rest ?? []) {
                guard let preis = los.preis else { return nil }
                risiken.append((t.side == .buy ? preis - stop : stop - preis) * los.menge * punktwert / t.lots)
            }
            return risiken
        }

        /// Anteil der Stücke des Teils, die bis `stelle` gekauft waren: 1 ohne Nachkäufe.
        func gekauft(bis stelle: Kaufstelle) -> Decimal {
            let gesamt = lose.map(\.menge).reduce(0, +)
            guard gesamt > 0 else { return 1 }
            return lose.filter { Self.stelle($0) <= stelle }.map(\.menge).reduce(0, +) / gesamt
        }

        /// Risiko aus dem Stop für die Stücke, die bis `stelle` gekauft waren, in Kontowährung. Jeder Kauf trägt
        /// den Abstand seines eigenen Kurses zum Stop: Ein teurerer Nachkauf erhöht das Risiko erst ab seinem Kauf
        /// (N5), und der erste Kauf trägt seines auch dann, wenn der Durchschnitt aller Käufe auf dem Stop liegt
        /// (ChatGPT-Prüfung 23.12.2026, D5). Ohne Einstand je Kauf verteilt sich das Risiko des Teils nach Stückzahl.
        /// `nil`: kein Risiko aus dem Stop, dann gilt der Plan. So auch, wenn die bis dahin gekauften Stücke am Stop
        /// nichts verlören: Der Stop laut Export ist der letzte Stand und lag beim Kauf woanders. Das gilt ebenso
        /// für ein offenes Ticket mit Stop am Einstand oder im Gewinn (Risiko 0): Vorher zählte es mit 0 und dasselbe
        /// Ticket geschlossen mit dem Plan, das Urteil kippte mit dem Schließen (vierte ChatGPT-Prüfung 24.12.2026,
        /// E6; Tim 24.12.2026).
        func stopRisiko(bis stelle: Kaufstelle) -> Decimal? {
            guard let stoprisiken else { return ausStop.flatMap { $0 > 0 ? $0 * gekauft(bis: stelle) : nil } }
            let bisher = zip(lose, stoprisiken).filter { Self.stelle($0.0) <= stelle }.map(\.1).reduce(0, +)
            return bisher > 0 ? bisher : nil
        }

        /// Fehlt dem Teil jede Angabe aus dem Stop? Ein Stop am Einstand oder im Gewinn ist eine Angabe (Risiko 0),
        /// ebenso ein Stop, zu dem sich kein Betrag ergibt (`OffenerTrade.stopRisiko`, F12): Ohne Plan trägt der
        /// Teil 0 und steht nicht unter „ohne Stop und Risiko“, denn einen Stop hat er. Das gilt für jeden Trade mit
        /// Stop, offen wie geschlossen, Ticket wie Trade aus Ausführungen. Vorher fragte ein Trade mit Einstand je
        /// Kauf nach dem Betrag bis zur Stelle: Mit einem im Journal nachgetragenen Stop am Einstand galt er als
        /// stopplos (achte ChatGPT-Prüfung 29.12.2026, I8). Ohne Wechselkurs bleibt `ausStop` leer: Der Betrag in
        /// fremder Währung ist unbekannt, nicht 0.
        var ohneStop: Bool { ausStop == nil }

        /// Hat den Teil ein Kauf ohne eigene Entscheidung eröffnet: Steht an seinem Beginn nur eine
        /// Sparplan-Ausführung oder Gutschrift (`Einstiegslos.automatisch`)? Dann hängt an dieser Eröffnung kein
        /// Fehlermuster, das die Eröffnung beurteilt (Revanche; Doc 02 Nr. 88). „Verbilligen“ beurteilt seit Kern
        /// 0.66.0 jeden eigenen Kauf (`eigeneKaeufe`), auch den hinter einer solchen Eröffnung. Steht ein gewöhnlicher
        /// Kauf an derselben Stelle, zählt der. Tickets, Hand-Trades und offene Positionen aus Tickets: nie.
        /// Der Beginn ist der erste Kauf im Kalender des Nutzers (`beginn`), derselbe, dessen Zeit die Muster
        /// messen. Vorher entschied der Kauf zur gespeicherten Eröffnung: Westlich von UTC konnte das ein anderer
        /// sein, und eine Revanche hing an der Uhrzeit einer Sparplan-Ausführung.
        var automatischEroeffnet: Bool {
            let zumBeginn = lose.filter { Self.stelle($0) == beginn }
            return !zumBeginn.isEmpty && zumBeginn.allSatisfy { $0.automatisch == true }
        }

        /// Stellen der Käufe aus eigener Entscheidung in ihrer Reihenfolge: jede Stelle mit einem gewöhnlichen Kauf,
        /// auch neben einer Sparplan-Ausführung oder Gutschrift (`Einstiegslos.automatisch`), wie bei
        /// `automatischEroeffnet`. Die Käufe der Stücke im Rest zählen mit. Ohne bekannte Käufe (Ticket, Hand-Trade)
        /// die Eröffnung. An diesen Käufen hängt „Verbilligen“ (Doc 02 Nr. 106).
        var eigeneKaeufe: [Kaufstelle] {
            guard !lose.isEmpty else { return [beginn] }
            return Set(lose.filter { $0.automatisch != true }.map(Self.stelle)).sorted()
        }

        /// Stelle des Verkaufs in der Reihenfolge der eigenen Position: Zeitpunkt und Stufe gegenüber einem Kauf zur
        /// selben Zeit (davor −1, danach 1). Nie vor dem letzten eigenen Kauf: Verkauft ist nur, was gekauft war.
        /// Ein Schluss nur mit Datum steht am Ende seines Tags, vor den Käufen des Folgetags. `nil`: noch offen.
        var verkaufsstelle: (zeit: Date, stufe: Int)? {
            guard let schluss else { return nil }
            let letzterKauf = lose.map(\.zeit).max() ?? beginn.zeit
            if let tagesende, tagesende > letzterKauf { return (tagesende, -1) }
            return (max(schluss, letzterKauf), 1)
        }

        /// Ist der Teil an `stelle` gekauft und noch nicht verkauft? Für eine andere Position zählt der Schluss
        /// streng: zur selben Zeit geschlossen heißt nicht mehr offen. Beim Einstieg der eigenen Position zählt auch
        /// ein Teil, der zur selben Zeit oder nur mit Datum am selben Tag schließt.
        func offen(bei stelle: Kaufstelle, eigene: Bool) -> Bool {
            guard beginn <= stelle else { return false }
            let zeit = stelle.zeit
            guard eigene else { return (schluss ?? .distantFuture) > zeit }
            guard let verkauf = verkaufsstelle else { return true }
            return verkauf.zeit > zeit || (verkauf.zeit == zeit && verkauf.stufe > 0)
        }
    }

    var teile: [Teil]
    /// Frühester Einstieg ihrer Teile.
    var eroeffnung: Kaufstelle
    var openTime: Date { eroeffnung.zeit }
    /// Geplantes Risiko der Position: der höchste Betrag ihrer Tickets, auch der Teile mit Stop (D6).
    private var plan: Decimal?
    /// Größter Bestand über die Laufzeit der Position in Stück, wenn jeder Teil eine Stückzahl hat. Ohne Nachkauf
    /// nach einem Verkauf ist das die Summe der Teile.
    private var groessterBestand: Decimal?

    /// - Parameter teile: mindestens einer.
    init(_ teile: [Teil]) {
        self.teile = teile
        eroeffnung = teile.map(\.beginn).min() ?? Kaufstelle(.distantPast)
        plan = teile.compactMap(\.geplant).max()
        groessterBestand = Self.groessterBestand(teile)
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
                schritte.append((zeit: teil.beginn.zeit, stufe: 0, menge: menge))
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

    /// Teile, hinter denen der Kauf an `stelle` steht: Sie tragen einen Verstoß dieses Einstiegs. Ein Teil, der
    /// dort nur eine Sparplan-Ausführung oder Gutschrift hat, trägt ihn nicht.
    func ids(mitKauf stelle: Kaufstelle) -> [String] {
        teile.filter { teil in
            guard !teil.lose.isEmpty else { return teil.beginn == stelle }
            return teil.lose.contains { Teil.stelle($0) == stelle && $0.automatisch != true }
        }.map(\.id)
    }

    /// Ist der Kauf der Position an `stelle` kein Einstieg, weil er ohne eigene Entscheidung kam
    /// (Sparplan-Ausführung, Gutschrift; `Einstiegslos.automatisch`)? Nur wenn jeder Kauf an dieser Stelle so einer
    /// ist: Steht ein gewöhnlicher Kauf daneben, wird geprüft. Tickets und Hand-Trades ohne bekannte Käufe sind
    /// immer Einstiege.
    func automatisch(bei stelle: Kaufstelle) -> Bool {
        var gefunden = false
        for teil in teile {
            guard !teil.lose.isEmpty else {
                if teil.beginn == stelle { return false }
                continue
            }
            for kauf in teil.lose where Teil.stelle(kauf) == stelle {
                guard kauf.automatisch == true else { return false }
                gefunden = true
            }
        }
        return gefunden
    }

    /// Ist an `stelle` ein schon gekaufter Teil noch offen? Für andere Positionen gefragt, mit derselben Sicht wie
    /// beim offenen Risiko (`Teil.offen`). Vorher galt die Position als offen bis zum letzten Schluss ihrer Teile:
    /// War ein Stück verkauft und das nächste noch nicht gekauft, zählte sie in der Lücke trotzdem als offen, und
    /// ein Einstieg daneben trug einen Verstoß „offene Positionen“ (vierte ChatGPT-Prüfung 24.12.2026, E7).
    func offen(bei stelle: Kaufstelle) -> Bool {
        teile.contains { $0.offen(bei: stelle, eigene: false) }
    }

    /// Ist an `stelle` ein Teil offen, der weder eine Angabe aus dem Stop noch einen Plan trägt (`Teil.ohneStop`)?
    /// Sein Betrag fehlt dann in `risiko(bei:)`. Der Plan gilt je Position: Mit ihm trägt jeder Teil seinen Anteil.
    func ohneRisiko(bei stelle: Kaufstelle) -> Bool {
        guard plan == nil else { return false }
        return teile.contains { $0.offen(bei: stelle, eigene: false) && $0.ohneStop }
    }

    /// Käufe nach der Eröffnung in ihrer Reihenfolge: von verkauften Teilen und vom offenen Rest. Ein Kauf mit
    /// Uhrzeit zur selben Zeit wie ein Kauf nur mit Datum ist ein eigener Nachkauf (E4).
    var nachkaeufe: [Kaufstelle] {
        Set(teile.flatMap { $0.lose.map(Teil.stelle) }).filter { $0 > eroeffnung }.sorted()
    }

    /// Risiko der Stücke, die an `stelle` gekauft und noch offen sind, in Kontowährung. Das Risiko aus dem Stop
    /// geht je Teil vor (`Teil.stopRisiko`). Das geplante Risiko gilt einmal je Position (der höchste Betrag ihrer
    /// Tickets), und zwar für ihren größten Bestand: Jedes offene Stück ohne Risiko aus dem Stop trägt seinen Anteil
    /// daran, auch in Teilen ohne eigenen Plan (N6). Wer nach einem Teilverkauf wieder aufstockt, steht damit wieder
    /// beim vollen Plan und nicht darunter. Ohne Stückzahl zu gleichen Teilen.
    /// Nicht gerundet: Gerundet wird einmal die Summe über alle Positionen (`Regelposition.summe`). Vorher rundete
    /// jede Position für sich auf; drei Anteile von 100/6 neben 100 ergaben 150,00000001 und rissen die Grenze 150
    /// (vierte ChatGPT-Prüfung 24.12.2026, E5).
    /// - Parameter eigene: beim eigenen Einstieg zählt auch ein Teil, der zum selben Zeitpunkt oder nur mit Datum
    ///   am selben Tag schließt (`Teil.offen`).
    func risiko(bei stelle: Kaufstelle, eigene: Bool = false) -> Decimal {
        var summe: Decimal = 0
        for teil in teile where teil.offen(bei: stelle, eigene: eigene) {
            if let ausStop = teil.stopRisiko(bis: stelle) {
                summe += ausStop
            } else if let plan {
                let gewicht = groessterBestand.map { teil.menge! / $0 } ?? 1 / Decimal(teile.count)
                summe += plan * gewicht * teil.gekauft(bis: stelle)
            }
        }
        return summe
    }

    /// Summe der Risiken mehrerer Positionen für den Vergleich mit einer Grenze und für die Anzeige: auf acht
    /// Stellen gerundet, damit Teilungsreste (100/6) keine Grenze reißen.
    static func summe(_ risiken: [Decimal]) -> Decimal { risiken.reduce(0, +).gerundet(8) }
}
