import Foundation

/// Vergleicht Handelstage mit Plan vor dem ersten Trade gegen Tage ohne Plan (Doc 18 F4, B12:
/// Aufzeichnung vor dem Trade gilt als Kern). Tag ist der Kalendertag der Eröffnung in der Zeitzone
/// des Nutzers, wie bei den Handelsregeln. Tage ohne Trades zählen nicht.
/// „Erster Trade“ eines Tages ist der erste Einstieg des ganzen Kontos (`Einstiege`): jeder eigene Kauf mit
/// Uhrzeit an seinem eigenen Tag, auch ein Nachkauf in eine laufende Position, wie bei den Handelsregeln.
public struct Planwirkung: Sendable, Equatable {
    public var tageMitPlan: Int
    public var tageOhnePlan: Int
    public var tradesMitPlan: Int
    public var tradesOhnePlan: Int
    public var nettoMitPlan: Decimal
    public var nettoOhnePlan: Decimal
    /// Handelstage mit Plan, nach Tag sortiert; die App kann sie markieren.
    public var tageMitPlanListe: [Journaltag]
    /// Tage ohne einen Kauf mit Uhrzeit im ganzen Konto (Trade Republic, Scalable; `Einstiege.erster`), deren Plan
    /// erst im Lauf des Tages gespeichert wurde: ob vor dem ersten Trade, ist unbekannt. Sie zählen auf keiner
    /// Seite.
    /// Ein Plan erst nach dem Tag zählt als ohne Plan (Gegencheck K4).
    public var tageUnklar: Int

    /// Mindestzahl Handelstage je Seite, ab der ein Vergleich mehr als Beschreibung ist (Vorschlag).
    public static let mindestTage = 10

    public var nettoJeTagMitPlan: Decimal? { tageMitPlan > 0 ? nettoMitPlan / Decimal(tageMitPlan) : nil }
    public var nettoJeTagOhnePlan: Decimal? { tageOhnePlan > 0 ? nettoOhnePlan / Decimal(tageOhnePlan) : nil }
    public var genugDaten: Bool { tageMitPlan >= Self.mindestTage && tageOhnePlan >= Self.mindestTage }

    /// Die Tage, deren Notiz für `trades` zählt: ihre Eröffnungstage im Kalender des Nutzers. Wer Notizen für einen
    /// Bericht lädt, lädt sie für diese Tage und nicht für den Zeitraum der Schlüsse: Ein Trade, der vor dem
    /// Zeitraum eröffnet und in ihm schließt, galt sonst trotz Plan als „ohne Plan“ (sechste ChatGPT-Prüfung
    /// 27.12.2026, G6).
    public static func tage(fuer trades: [Trade], zeitzone: TimeZone) -> Set<Journaltag> {
        let kalender = Journaltag.gregorianisch(zeitzone)
        return Set(trades.map { Journaltag($0.eroeffnungstag(kalender), zeitzone: zeitzone) })
    }

    /// - Parameter umfeld: weitere Trades des Kontos, die nicht mitzählen (in einem anderen Zeitraum geschlossen,
    ///   ohne Kurs, andere Währung). Sie bestimmen mit, wann der erste Trade eines Tages war: Ein Plan zwischen dem
    ///   ersten Trade des Tages und einem späteren ist kein Plan „vor dem ersten Trade“, auch wenn der erste in
    ///   einem anderen Zeitraum schließt. Ohne `umfeld` gilt der erste der `trades` (Durchsicht zur sechsten
    ///   ChatGPT-Prüfung, 27.12.2026). Wann der erste Einstieg eines Tages war, sagt `Einstiege` über `trades` und
    ///   `umfeld` zusammen; die Ergebnisse bleiben am Eröffnungstag ihres Trades.
    public init(trades: [Trade], notizen: [Tagesnotiz], zeitzone: TimeZone, umfeld: [Trade] = []) {
        var notizJeTag: [Journaltag: Tagesnotiz] = [:]
        for n in notizen { notizJeTag[n.tag] = n }
        var jeTag: [Journaltag: [Trade]] = [:]
        let kalender = Journaltag.gregorianisch(zeitzone)
        for t in trades { jeTag[Journaltag(t.eroeffnungstag(kalender), zeitzone: zeitzone), default: []].append(t) }
        let einstiege = Einstiege(trades + umfeld, zeitzone: zeitzone)

        tageMitPlan = 0
        tageOhnePlan = 0
        tradesMitPlan = 0
        tradesOhnePlan = 0
        nettoMitPlan = 0
        nettoOhnePlan = 0
        tageMitPlanListe = []
        tageUnklar = 0
        for tag in jeTag.keys.sorted() {
            let tagesTrades = jeTag[tag]!
            let netto = tagesTrades.map(\.netProfit).reduce(0, +)
            switch einstiege.urteil(notizJeTag[tag], am: tag) {
            case .mitPlan:
                tageMitPlan += 1
                tradesMitPlan += tagesTrades.count
                nettoMitPlan += netto
                tageMitPlanListe.append(tag)
            case .ohnePlan:
                tageOhnePlan += 1
                tradesOhnePlan += tagesTrades.count
                nettoOhnePlan += netto
            case .unklar:
                tageUnklar += 1
            }
        }
    }
}

extension Planwirkung {
    /// Stand der Plan eines Tages vor dem ersten Einstieg?
    public enum Urteil: Sendable, Equatable {
        case mitPlan
        case ohnePlan
        /// Der Tag hat keinen Einstieg mit Uhrzeit, und der Plan entstand im Lauf des Tages: Er zählt auf keiner
        /// Seite (`Planwirkung.tageUnklar`).
        case unklar
    }

    /// Wann an jedem Tag der erste Einstieg des Kontos war, und daraus das Urteil über den Plan des Tages. Eine
    /// Rechnung für alle, die „Plan vor dem ersten Trade“ nennen: `Planwirkung` (Tagesseite, PDF, `hole_auswertung`)
    /// und die Notizantwort der Erweiterung (`hole_notizen`).
    /// Einstieg ist jeder eigene Kauf an seinem eigenen Tag im Kalender des Nutzers, wie bei den Handelsregeln
    /// (`Regelpruefung.Einstieg.alle`, `Trade.kaufzeitenMitRest`): bei einem Trade aus Ausführungen jede Kaufzeit,
    /// auch ein Nachkauf in eine laufende Position, sonst die Eröffnung. Vorher zählte je Trade nur die Eröffnung:
    /// Ein Nachkauf um 08:00 in eine Position vom Vortag, mit ihr zusammen verkauft, war kein Einstieg seines
    /// Tages, und ein Plan von 08:45 galt als „vor dem ersten Trade“ (siebte ChatGPT-Prüfung 28.12.2026, H2).
    /// Ein Kauf nur mit Datum sagt nichts über die Uhrzeit und bleibt außen vor.
    public struct Einstiege: Sendable, Equatable {
        /// Je Tag der früheste Einstieg mit Uhrzeit. Ein Kauf ohne eigene Entscheidung (Sparplan-Ausführung,
        /// Gutschrift; `Einstiegslos.automatisch`) ist kein Einstieg und steht hier nur an einem Tag, der sonst
        /// keinen Einstieg mit Uhrzeit hat: So behält ein Tag nur mit solchen Käufen sein Urteil wie bisher, und
        /// neben einem eigenen Kauf entscheidet der eigene (siebte ChatGPT-Prüfung 28.12.2026, H2).
        public var erster: [Journaltag: Date]
        /// Je Tag die früheste obere Schranke für einen eigenen Kauf nur mit Datum (`schranken`, H11); leer, wo
        /// kein solcher Kauf am Tag seines Verkaufs mit Uhrzeit liegt.
        public var spaetestens: [Journaltag: Date]
        public var zeitzone: TimeZone

        /// - Parameter trades: das ganze Konto, auch Trades, die in keiner Summe stehen (anderer Zeitraum, ohne
        ///   Kurs, andere Währung); doppelte ändern nichts.
        public init(_ trades: [Trade], zeitzone: TimeZone) {
            self.zeitzone = zeitzone
            let kalender = Journaltag.gregorianisch(zeitzone)
            var eigene: [Journaltag: Date] = [:]
            var automatische: [Journaltag: Date] = [:]
            for t in trades {
                for kauf in t.kaufzeitenMitRest(im: kalender) where !kauf.nurDatum {
                    let tag = Journaltag(kalender.startOfDay(for: kauf.zeit), zeitzone: zeitzone)
                    if kauf.automatisch {
                        automatische[tag] = min(automatische[tag] ?? kauf.zeit, kauf.zeit)
                    } else {
                        eigene[tag] = min(eigene[tag] ?? kauf.zeit, kauf.zeit)
                    }
                }
            }
            erster = eigene.merging(automatische) { eigener, _ in eigener }
            spaetestens = Self.schranken(trades, kalender: kalender)
        }

        /// Neue Regel, zurück auf den Befund H11 (siebte ChatGPT-Prüfung 28.12.2026): Ein Kauf nur mit Datum fällt
        /// sonst aus dem Vergleich, weil seine Uhrzeit unbekannt ist. Trägt sein Verkauf aber eine Uhrzeit und liegt
        /// am Tag des Kaufs, ist die Verkaufszeit eine obere Schranke für die Kaufzeit: Verkauft wird nur, was im
        /// Bestand liegt (`Positionsbildung`). Ein Plan nach dieser Schranke entstand sicher nach dem Kauf, der Tag
        /// ist „ohne Plan“. Ein Plan vor der Schranke sagt nichts: Der Kauf bleibt dann wie bisher außen vor.
        /// Vorher stand der Tag unter „mit Plan“, wenn der Plan zwischen diesem Verkauf und dem nächsten Einstieg
        /// mit Uhrzeit lag. Nur eigene Käufe: Eine Sparplan-Ausführung oder Gutschrift ist kein Einstieg. Und nur
        /// die Käufe der verkauften Stücke (`Trade.kaufzeiten`), nicht die eines Rests (`Trade.rest`): Ein Stück, das
        /// liegen blieb, belegt nicht, dass es vor diesem Verkauf gekauft war.
        /// Die Regel steht nur hier und in der einen Zeile in `urteil`; ohne beides gilt wieder der Stand davor.
        private static func schranken(_ trades: [Trade], kalender: Calendar) -> [Journaltag: Date] {
            var schranken: [Journaltag: Date] = [:]
            for t in trades where !t.schlussOhneUhrzeit {
                let schlusstag = t.schlusstag(kalender)
                for kauf in t.kaufzeiten(im: kalender) where kauf.nurDatum && !kauf.automatisch {
                    guard Trade.tagesbeginn(kauf.zeit, nurDatum: true, kalender: kalender) == schlusstag else { continue }
                    let tag = Journaltag(schlusstag, zeitzone: kalender.timeZone)
                    schranken[tag] = min(schranken[tag] ?? t.closeTime, t.closeTime)
                }
            }
            return schranken
        }

        /// Urteil über den Plan von `tag`; `notiz` ist die Notiz dieses Tages, `nil` ohne Notiz.
        public func urteil(_ notiz: Tagesnotiz?, am tag: Journaltag) -> Urteil {
            // H11: Ein Plan nach der Schranke eines Kaufs nur mit Datum ist sicher kein Plan vor dem ersten Trade.
            if let schranke = spaetestens[tag], notiz?.hatPlan(vor: schranke) != true { return .ohnePlan }
            if let zeit = erster[tag] { return notiz?.hatPlan(vor: zeit) == true ? .mitPlan : .ohnePlan }
            // Ohne Uhrzeit: sicher vor dem ersten Trade ist nur ein Plan von vor Tagesbeginn; die Sekunde des
            // Tagesbeginns zählt wie beim Kauf als „vor“. Ein Plan aus der ersten Sekunde des Folgetags entstand
            // nach dem Tag und ist kein Plan aus seinem Lauf mehr (achte ChatGPT-Prüfung 29.12.2026, I14).
            let beginn = tag.beginn(in: zeitzone)
            let ende = Journaltag.gregorianisch(zeitzone).date(byAdding: .day, value: 1, to: beginn)!
            if notiz?.hatPlan(vor: beginn) == true { return .mitPlan }
            return notiz?.hatPlan(strengVor: ende) == true ? .unklar : .ohnePlan
        }
    }
}

/// Verpasste Trades je Grund. `regelSperre` heißt „gewollt verpasst“ und zählt nicht zum entgangenen
/// Ergebnis, weil die eigene Regel richtig gegriffen hat.
public struct VerpassteAuswertung: Sendable, Equatable {
    public struct JeGrund: Sendable, Equatable {
        public var grund: VerpassterTrade.Grund
        public var anzahl: Int
        /// Davon mit geschätztem Ergebnis in R.
        public var mitSchaetzung: Int
        public var summeR: Decimal
    }

    public var anzahl: Int
    public var gewollt: Int
    /// Summe der Schätzungen in R ohne gewollt verpasste.
    public var entgangenR: Decimal
    /// Nur Gründe, die vorkommen; nach Anzahl absteigend, bei Gleichstand in der Reihenfolge der Gründe.
    public var jeGrund: [JeGrund]
    /// Anzahl je Setup; verpasste Trades ohne Setup fehlen hier. Je `Setup.schluessel` ein Eintrag: „Pullback“ und
    /// „pullback “ zählen zusammen. Er heißt wie das Setup im Konto (`namen`), sonst wie die erste Schreibweise
    /// dieser Liste (`Setupnamen`).
    public var jeSetup: [String: Int]

    /// - Parameter namen: die Setup-Namen des Kontos aus allen Journaleinträgen und den Karten (`Setupnamen`), damit
    ///   ein Setup hier heißt wie in Gruppen und Auswertungen: wie die geltende Karte, sonst wie die erste
    ///   Schreibweise im Journal. Ohne sie nahm jede Auswertung die Schreibweise ihres Ausschnitts: Mit der Karte
    ///   „Day“ stand im März „day“ und im April „DAY“, je nachdem, wie es am verpassten Trade eingetragen war
    ///   (vierte ChatGPT-Prüfung 24.12.2026, E18). Ein Setup, das nur an verpassten Trades steht (keine Karte, kein
    ///   Journaleintrag), heißt weiter wie die erste Schreibweise von `verpasst`.
    public init(_ verpasst: [VerpassterTrade], namen: Setupnamen? = nil) {
        anzahl = verpasst.count
        gewollt = verpasst.filter { $0.grund == .regelSperre }.count
        entgangenR = verpasst.filter { $0.grund != .regelSperre }.compactMap(\.ergebnisR).reduce(0, +)
        var gruppen: [JeGrund] = []
        for grund in VerpassterTrade.Grund.allCases {
            let teil = verpasst.filter { $0.grund == grund }
            guard !teil.isEmpty else { continue }
            let schaetzungen = teil.compactMap(\.ergebnisR)
            gruppen.append(JeGrund(grund: grund, anzahl: teil.count, mitSchaetzung: schaetzungen.count,
                                   summeR: schaetzungen.reduce(0, +)))
        }
        // Stabile Sortierung: Reihenfolge der Gründe bleibt bei gleicher Anzahl erhalten.
        jeGrund = gruppen.enumerated()
            .sorted { ($1.element.anzahl, $0.offset) < ($0.element.anzahl, $1.offset) }
            .map(\.element)
        let eigene = Setupnamen(journal: verpasst.compactMap(\.setup))
        var setups: [String: Int] = [:]
        for v in verpasst {
            guard let eigen = eigene.name(v.setup) else { continue }
            let name = namen?.jeSchluessel[Setup.schluessel(eigen)] ?? eigen
            setups[name, default: 0] += 1
        }
        jeSetup = setups
    }
}
