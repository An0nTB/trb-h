import Foundation

/// Vergleicht Handelstage mit Plan vor dem ersten Trade gegen Tage ohne Plan (Doc 18 F4, B12:
/// Aufzeichnung vor dem Trade gilt als Kern). Tag ist der Kalendertag der Eröffnung in der Zeitzone
/// des Nutzers, wie bei den Handelsregeln. Tage ohne Trades zählen nicht.
public struct Planwirkung: Sendable, Equatable {
    public var tageMitPlan: Int
    public var tageOhnePlan: Int
    public var tradesMitPlan: Int
    public var tradesOhnePlan: Int
    public var nettoMitPlan: Decimal
    public var nettoOhnePlan: Decimal
    /// Handelstage mit Plan, nach Tag sortiert; die App kann sie markieren.
    public var tageMitPlanListe: [Journaltag]
    /// Tage nur mit Trades ohne Uhrzeit des Einstiegs (Trade Republic, Scalable; `Trade.einstiegOhneUhrzeit`),
    /// deren Plan erst im Lauf des Tages gespeichert wurde: ob vor dem ersten Trade, ist unbekannt. Sie zählen auf
    /// keiner Seite.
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
    ///   ChatGPT-Prüfung, 27.12.2026).
    public init(trades: [Trade], notizen: [Tagesnotiz], zeitzone: TimeZone, umfeld: [Trade] = []) {
        var notizJeTag: [Journaltag: Tagesnotiz] = [:]
        for n in notizen { notizJeTag[n.tag] = n }
        var jeTag: [Journaltag: [Trade]] = [:]
        let kalender = Journaltag.gregorianisch(zeitzone)
        for t in trades { jeTag[Journaltag(t.eroeffnungstag(kalender), zeitzone: zeitzone), default: []].append(t) }
        var ersterEinstieg: [Journaltag: Date] = [:]
        for t in trades + umfeld where !t.einstiegOhneUhrzeit(im: kalender) {
            let tag = Journaltag(t.eroeffnungstag(kalender), zeitzone: zeitzone)
            ersterEinstieg[tag] = min(ersterEinstieg[tag] ?? t.openTime, t.openTime)
        }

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
            let mitPlan: Bool
            if let erster = ersterEinstieg[tag] {
                mitPlan = notizJeTag[tag]?.hatPlan(vor: erster) == true
            } else {
                // Ohne Uhrzeit: sicher vor dem ersten Trade ist nur ein Plan von vor Tagesbeginn.
                let beginn = tag.beginn(in: zeitzone)
                let ende = Journaltag.gregorianisch(zeitzone).date(byAdding: .day, value: 1, to: beginn)!
                let notiz = notizJeTag[tag]
                if notiz?.hatPlan(vor: beginn) == true {
                    mitPlan = true
                } else if notiz?.hatPlan(vor: ende) == true {
                    tageUnklar += 1
                    continue
                } else {
                    mitPlan = false
                }
            }
            if mitPlan {
                tageMitPlan += 1
                tradesMitPlan += tagesTrades.count
                nettoMitPlan += netto
                tageMitPlanListe.append(tag)
            } else {
                tageOhnePlan += 1
                tradesOhnePlan += tagesTrades.count
                nettoOhnePlan += netto
            }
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
