import Foundation

/// Eine noch offene Position für die Regelprüfung (E5, E6): aus dem Auszug oder von Hand eingetragen.
public struct OffenerTrade: Sendable, Equatable, Codable {
    /// Kennung wie bei den Trades (Ticket), für Verstöße und `setups`.
    public var id: String
    public var openTime: Date
    public var nurDatum: Bool
    /// Risiko in Kontowährung wie `Trade.risk` (Stop, sonst geplantes Risiko); `nil` zählt beim offenen Risiko nicht.
    public var risiko: Decimal?
    /// Symbol, Richtung und Eröffnung wie `Trade.positionsschluessel`: Der offene Rest nach einem Teilverkauf gehört
    /// zur selben Position wie der verkaufte Teil (Codex-Review 17.10.2026). `nil` zählt als eigene Position.
    public var positionsschluessel: String?
    /// Offene Stückzahl oder Lots. Damit verteilt die Regelprüfung ein geplantes Risiko auf die Teile einer
    /// Position (ChatGPT-Gegenprüfung 22.12.2026, Befund 08). Fehlt in Exporten vor 0.31.0.
    public var menge: Decimal?
    /// `true`, wenn `risiko` das geplante Risiko ist und nicht aus einem Stop stammt. Das geplante Risiko gilt je
    /// Position, nicht je Ticket. Fehlt in Exporten vor 0.31.0; dann zählt `risiko` wie eines aus dem Stop.
    public var risikoAngenommen: Bool?

    public init(id: String, openTime: Date, nurDatum: Bool = false, risiko: Decimal? = nil,
                positionsschluessel: String? = nil, menge: Decimal? = nil, risikoAngenommen: Bool? = nil) {
        self.id = id
        self.openTime = openTime
        self.nurDatum = nurDatum
        self.risiko = risiko
        self.positionsschluessel = positionsschluessel
        self.menge = menge
        self.risikoAngenommen = risikoAngenommen
    }

    /// Offene Positionen eines Kontos für die Regelprüfung, in App und Export gleich (Tim 17.10.2026: auch von Hand
    /// eingetragene): Positionen des letzten Auszugs, die noch nicht geschlossen importiert sind, offene Käufe aus
    /// den Ausführungen und offene Hand-Trades. `risiko` je Ticket ist das Risiko aus dem Stop in Kontowährung,
    /// sonst das wirksame geplante Risiko.
    public static func sammle(auszug: [OpenPosition], kaeufe: [Ausfuehrung],
                              hand: [(ticket: String, trade: ManuellerTrade)], geschlossen: Set<String>,
                              geplant: (String) -> Decimal?) -> [OffenerTrade] {
        // Ticket eines Brokers: Schlüssel mit Einstiegskurs wie beim teilgeschlossenen Ticket (`Trade`).
        let ausAuszug = auszug.filter { !geschlossen.contains($0.ticket) }.map { p in
            let ausStop = stopRisiko(p)
            let schluessel = Trade.positionsschluessel(symbol: p.symbol, side: p.side, openTime: p.openTime,
                                                       einstiegskurs: p.openPrice)
            return OffenerTrade(id: p.ticket, openTime: p.openTime, risiko: ausStop ?? geplant(p.ticket),
                                positionsschluessel: schluessel, menge: p.lots, risikoAngenommen: ausStop == nil)
        }
        // Symbol wie der verkaufte Teil in `Positionsbildung`: Name, sonst Kennung; Käufe sind immer `.buy`.
        let ausKaeufen = kaeufe.map { k in
            OffenerTrade(id: k.id, openTime: k.zeit, nurDatum: k.nurDatum, risiko: geplant(k.id),
                         positionsschluessel: Trade.positionsschluessel(symbol: k.name.isEmpty ? k.kennung : k.name,
                                                                        side: .buy, openTime: k.zeit),
                         menge: k.menge, risikoAngenommen: true)
        }
        let vonHand = hand.map { h in
            let ausStop = stopRisiko(h.trade)
            return OffenerTrade(id: h.ticket, openTime: h.trade.einstieg, risiko: ausStop ?? geplant(h.ticket),
                                menge: h.trade.groesse, risikoAngenommen: ausStop == nil)
        }
        return ausAuszug + ausKaeufen + vonHand
    }

    /// Verlust bis zum Stop einer Auszugsposition in Kontowährung, mit dem Wert je Kurspunkt aus dem Auszug selbst
    /// (`OffeneBewertung`); 0, wenn der Stop schon im Gewinn liegt; `nil` ohne Stop oder ohne Kursbewegung.
    public static func stopRisiko(_ p: OpenPosition) -> Decimal? {
        guard let stop = p.stopLoss, stop > 0, let ergebnis = OffeneBewertung.bewerte(p, kurs: stop).brutto else {
            return nil
        }
        return max(0, -ergebnis)
    }

    /// Risiko eines offenen Hand-Trades: Stop-Kurs vor eingetragenem Risiko wie `ManuellerTrade.stop`.
    public static func stopRisiko(_ t: ManuellerTrade) -> Decimal? {
        if let stop = t.stopKurs { return abs(t.einstiegskurs - stop) * t.groesse }
        guard let risiko = t.risiko, risiko != 0 else { return nil }
        return abs(risiko)
    }
}

extension Regelpruefung {
    /// Verletzt eine Position, offen von `von` bis `bis`, die Haltedauer der Karte? „Gleicher Tag“: Schluss an einem
    /// anderen Kalendertag als die Eröffnung. „Kein Wochenende“: über mehrere Tage und dabei ein Samstag oder
    /// Sonntag; Freitag bis Montag ist damit ein Verstoß, Donnerstag bis Freitag nicht.
    static func verletzt(_ haltedauer: Setup.Haltedauer, von: Date, bis: Date, nurDatum: Bool,
                         kalender: Calendar) -> Bool {
        let beginn = Trade.tagesbeginn(von, nurDatum: nurDatum, kalender: kalender)
        let ende = Trade.tagesbeginn(bis, nurDatum: nurDatum, kalender: kalender)
        guard ende > beginn else { return false }
        switch haltedauer {
        case .gleicherTag:
            return true
        case .keinWochenende:
            var tag = beginn
            for _ in 0..<8 {
                if [1, 7].contains(kalender.component(.weekday, from: tag)) { return true } // Sonntag, Samstag
                guard let naechster = kalender.date(byAdding: .day, value: 1, to: tag), naechster <= ende else {
                    return false
                }
                tag = naechster
            }
            return true
        }
    }

    /// Monatsverlust (E3): Ein Einstieg verstößt, wenn der realisierte Nettoverlust im selben Kalendermonat die
    /// Grenze vorher schon erreicht hatte. Gezählt wird wie beim Tagesverlust nur, was sicher vorher geschlossen
    /// war; der Monat zählt nach dem Schlusstag. Einmal erreicht, gilt die Grenze bis Monatsende, auch wenn ein
    /// späterer Gewinn den Saldo wieder hebt (`tiefststand`). Offene Positionen sind Einstiege wie Trades.
    static func monatsverstoesse(_ einstiege: [Einstieg], trades: [Trade], regeln: Handelsregeln, kalender: Calendar,
                                 ohneBetrag: Set<String>, stand: (Date) -> Decimal?) -> [Regelverstoss] {
        guard regeln.maxMonatsverlust != nil || regeln.maxMonatsverlustProzent != nil else { return [] }
        func monat(_ tag: Date) -> Date { kalender.dateInterval(of: .month, for: tag)!.start }
        let nachSchluss = trades.filter { !ohneBetrag.contains($0.id) }
            .sorted { ($0.closeTime, $0.id) < ($1.closeTime, $1.id) }
        let geschlossenJeMonat = Dictionary(grouping: nachSchluss) { monat($0.schlusstag(kalender)) }
        var verstoesse: [Regelverstoss] = []
        for e in einstiege {
            let tag = e.tag(kalender)
            let beginn = monat(tag)
            guard let max = Handelsregeln.grenze(betrag: regeln.maxMonatsverlust,
                                                 prozent: regeln.maxMonatsverlustProzent, stand: stand(beginn))
            else { continue }
            let vorher = (geschlossenJeMonat[beginn] ?? []).filter {
                $0.sicherGeschlossen(vor: e.openTime, nurDatum: e.nurDatum, id: e.id, kalender: kalender)
            }
            if tiefststand(vorher, kalender: kalender) <= -max {
                verstoesse.append(Regelverstoss(art: .monatsverlust, trade: e.id, tag: tag))
            }
        }
        return verstoesse
    }

    /// Tiefster Zwischenstand der realisierten Ergebnisse, höchstens 0. Eine Verlustgrenze gilt als erreicht, sobald
    /// der Zwischenstand sie einmal berührt hat; ein späterer Gewinn hebt sie nicht wieder auf (ChatGPT-Gegenprüfung
    /// 22.12.2026, Befund 06). Gerechnet wird Schlusstag für Schlusstag, am Tag in Schlussreihenfolge.
    /// Buchungen nur mit Datum zählen je Schlusstag als ein Schritt, weil ihre Reihenfolge am Tag unbekannt ist. Auch
    /// gegenüber den Trades mit Uhrzeit desselben Tags ist sie unbekannt: Der Schritt steht dann an der Stelle des
    /// Tages, an der der Tiefststand am höchsten bleibt, denn ein Verstoß braucht einen sicheren Beleg.
    /// `nachSchluss` nach Schlusszeit sortiert.
    static func tiefststand(_ nachSchluss: [Trade], kalender: Calendar) -> Decimal {
        var stand: Decimal = 0
        var tief: Decimal = 0
        let jeTag = Dictionary(grouping: nachSchluss) { $0.schlusstag(kalender) }
        for tag in jeTag.keys.sorted() {
            let trades = jeTag[tag]!
            // Zwischenstände des Tages aus den Trades mit Uhrzeit: vor dem ersten und nach jedem.
            var staende = [stand]
            for t in trades where !t.nurDatum { staende.append(staende[staende.count - 1] + t.netProfit) }
            let buchungen = trades.filter(\.nurDatum)
            guard !buchungen.isEmpty else {
                tief = min(tief, staende.min()!)
                stand = staende[staende.count - 1]
                continue
            }
            let schritt = buchungen.map(\.netProfit).reduce(0, +)
            let guenstigstes = staende.indices.map { stelle in
                min(staende[...stelle].min()!, staende[stelle...].min()! + schritt)
            }.max()!
            tief = min(tief, guenstigstes)
            stand = staende[staende.count - 1] + schritt
        }
        return tief
    }

    /// Positionen für die Prüfung der offenen Positionen: Teile mit gleichem `positionsschluessel` sind eine, der
    /// offene Rest einer teils verkauften Position gehört zu ihr. Nach Eröffnung sortiert.
    static func regelpositionen(_ nachEroeffnung: [Trade], offene: [OffenerTrade],
                                ohneBetrag: Set<String>) -> [Regelposition] {
        var positionen: [Regelposition] = []
        var index: [String: Int] = [:]
        for t in nachEroeffnung {
            let teil = Regelposition.Teil(t, ohneBetrag: ohneBetrag.contains(t.id))
            if let i = index[t.positionsschluessel] {
                positionen[i].teile.append(teil)
            } else {
                index[t.positionsschluessel] = positionen.count
                positionen.append(Regelposition(openTime: t.openTime, nurDatum: t.nurDatum, teile: [teil]))
            }
        }
        // Der offene Rest einer teils verkauften Position gehört zu ihr: Sie ist dann noch offen.
        for o in offene {
            if let schluessel = o.positionsschluessel, let i = index[schluessel] {
                positionen[i].teile.append(Regelposition.Teil(o))
                continue
            }
            if let schluessel = o.positionsschluessel { index[schluessel] = positionen.count }
            positionen.append(Regelposition(openTime: o.openTime, nurDatum: o.nurDatum,
                                            teile: [Regelposition.Teil(o)]))
        }
        positionen.sort { ($0.openTime, $0.teile[0].id) < ($1.openTime, $1.teile[0].id) }
        return positionen
    }

    /// Offenes Risiko der jetzt offenen Positionen in Kontowährung, gerechnet wie beim Einstieg: nur die Stücke,
    /// die noch offen sind, das geplante Risiko einmal je Position (`Regelposition.risiko`). Für die Ampel, damit
    /// sie dieselbe Zahl zeigt, an der die Prüfung misst.
    public static func offenesRisiko(_ trades: [Trade], offene: [OffenerTrade], ohneBetrag: Set<String> = [],
                                     jetzt: Date = Date()) -> Decimal {
        let nachEroeffnung = trades.sorted { ($0.openTime, $0.id) < ($1.openTime, $1.id) }
        return regelpositionen(nachEroeffnung, offene: offene, ohneBetrag: ohneBetrag)
            .filter { $0.offen(nach: jetzt) }.map { $0.risiko(bei: jetzt) }.reduce(0, +)
    }

    /// Wie oben über alle Trades eines Währungsangleichs; Trades ohne Kurs zählen mit ihrem geplanten Risiko.
    public static func offenesRisiko(_ angleich: Waehrungsangleich, offene: [OffenerTrade],
                                     jetzt: Date = Date()) -> Decimal {
        offenesRisiko(angleich.trades + angleich.ohneKurs, offene: offene, ohneBetrag: angleich.ohneKursIDs, jetzt: jetzt)
    }

    /// Offene Positionen und offenes Risiko (E6) beim Einstieg: Gezählt werden die Positionen, die vorher eröffnet
    /// wurden und zu diesem Zeitpunkt noch offen waren, dazu die neue. Teilverkäufe sind eine Position. Ihr
    /// Risiko ist das der Stücke, die zum Zeitpunkt noch offen sind (`Regelposition.risiko`); ein Nachkauf ist ein
    /// weiterer Einstieg derselben Position. Alle Teile einer Position bekommen den Verstoß.
    static func offenVerstoesse(_ nachEroeffnung: [Trade], offene: [OffenerTrade], regeln: Handelsregeln,
                                kalender: Calendar, ohneBetrag: Set<String>,
                                stand: (Date) -> Decimal?) -> [Regelverstoss] {
        guard regeln.maxOffenePositionen != nil || regeln.maxOffenesRisiko != nil
                || regeln.maxOffenesRisikoProzent != nil else { return [] }
        let positionen = regelpositionen(nachEroeffnung, offene: offene, ohneBetrag: ohneBetrag)

        let risikoRegel = regeln.maxOffenesRisiko != nil || regeln.maxOffenesRisikoProzent != nil
        func risikogrenze(_ tag: Date) -> Decimal? {
            guard risikoRegel else { return nil }
            return Handelsregeln.grenze(betrag: regeln.maxOffenesRisiko, prozent: regeln.maxOffenesRisikoProzent,
                                        stand: stand(tag))
        }
        var verstoesse: [Regelverstoss] = []
        for (n, p) in positionen.enumerated() {
            // Sortiert nach Eröffnung: Alle davor sind nicht später eröffnet; offen ist, wer erst danach schloss.
            let offenDabei = positionen[..<n].filter { $0.offen(nach: p.openTime) }
            let tag = Trade.tagesbeginn(p.openTime, nurDatum: p.nurDatum, kalender: kalender)
            var arten: [(art: Regelverstoss.Art, tag: Date)] = []
            if let max = regeln.maxOffenePositionen, offenDabei.count >= max { arten.append((.offenePositionen, tag)) }
            if let max = risikogrenze(tag) {
                let andere = offenDabei.map { $0.risiko(bei: p.openTime) }
                if andere.reduce(p.risiko(bei: p.openTime, eigene: true), +) > max { arten.append((.offenesRisiko, tag)) }
            }
            // Nachkäufe: Die Position ist größer geworden; daneben zählt alles, was dann offen ist.
            for zeit in risikoRegel ? p.nachkaeufe : [] where !arten.contains(where: { $0.art == .offenesRisiko }) {
                let nachkauftag = Trade.tagesbeginn(zeit, nurDatum: p.nurDatum, kalender: kalender)
                guard let max = risikogrenze(nachkauftag) else { continue }
                let andere = positionen.enumerated().filter { $0.offset != n && $0.element.openTime <= zeit }
                    .map { $0.element.risiko(bei: zeit) }
                if andere.reduce(p.risiko(bei: zeit, eigene: true), +) > max {
                    arten.append((.offenesRisiko, nachkauftag))
                }
            }
            for a in arten { verstoesse += p.ids.map { Regelverstoss(art: a.art, trade: $0, tag: a.tag) } }
        }
        return verstoesse
    }
}

/// Eine Position für die Prüfung „offene Positionen“ und „offenes Risiko“: geschlossene Teile (Teilverkäufe) und
/// der offene Rest. Ihr Risiko zu einem Zeitpunkt ist das der Stücke, die dann gekauft und noch nicht verkauft
/// sind (ChatGPT-Gegenprüfung 22.12.2026, Befunde 08 und 09).
struct Regelposition {
    struct Teil {
        var id: String
        /// `nil`: noch offen.
        var schluss: Date?
        /// Risiko aus dem Stop in Kontowährung.
        var ausStop: Decimal?
        /// Geplantes Risiko des Tickets in Kontowährung, wenn kein Risiko aus dem Stop gilt.
        var geplant: Decimal?
        var menge: Decimal?
        /// Käufe hinter dem Teil; leer heißt: alles zur Eröffnung der Position.
        var lose: [Einstiegslos]

        /// - Parameter ohneBetrag: Trade ohne Wechselkurs. Sein Risiko aus dem Stop steht in fremder Währung und
        ///   lässt sich nicht umrechnen; das geplante Risiko steht in Kontowährung und zählt (Befund 11, Tim
        ///   22.12.2026). Ohne geplantes Risiko bleibt der Betrag unbekannt und zählt nicht.
        init(_ t: Trade, ohneBetrag: Bool) {
            id = t.id
            schluss = t.closeTime
            menge = t.lots
            lose = t.lose ?? []
            let plan = t.geplantesRisiko.flatMap { $0 > 0 ? $0 : nil }
            ausStop = ohneBetrag ? nil : t.stopRisiko
            geplant = ausStop == nil ? plan : nil
        }

        init(_ o: OffenerTrade) {
            id = o.id
            schluss = nil
            menge = o.menge
            lose = []
            ausStop = o.risikoAngenommen == true ? nil : o.risiko
            geplant = o.risikoAngenommen == true ? o.risiko : nil
        }

        /// Anteil des Teils, der bis `zeit` gekauft war: 1 ohne Nachkäufe.
        func gekauft(bis zeit: Date) -> Decimal {
            let gesamt = lose.map(\.menge).reduce(0, +)
            guard gesamt > 0 else { return 1 }
            return lose.filter { $0.zeit <= zeit }.map(\.menge).reduce(0, +) / gesamt
        }
    }

    var openTime: Date
    var nurDatum: Bool
    var teile: [Teil]

    var ids: [String] { teile.map(\.id) }

    /// Ist nach `zeit` noch ein Teil offen?
    func offen(nach zeit: Date) -> Bool { teile.contains { ($0.schluss ?? .distantFuture) > zeit } }

    /// Kaufzeiten nach der Eröffnung, aufsteigend.
    var nachkaeufe: [Date] {
        Set(teile.flatMap { $0.lose.map(\.zeit) }).filter { $0 > openTime }.sorted()
    }

    /// Risiko der Stücke, die zu `zeit` gekauft und noch offen sind, in Kontowährung. Das geplante Risiko gilt
    /// einmal je Position (der höchste Betrag ihrer Tickets) und verteilt sich nach Stückzahl auf die Teile; ohne
    /// Stückzahl zu gleichen Teilen. Auf acht Stellen gerundet, damit Teilungsreste keine Grenze reißen.
    /// - Parameter eigene: beim eigenen Einstieg zählt auch ein Teil, der zum selben Zeitpunkt schließt
    ///   (Buchungen nur mit Datum: Kauf und Verkauf am selben Tag).
    func risiko(bei zeit: Date, eigene: Bool = false) -> Decimal {
        let geplant = teile.compactMap(\.geplant).max()
        let mengen = teile.compactMap { teil in teil.menge.flatMap { $0 > 0 ? $0 : nil } }
        let gesamt = mengen.count == teile.count ? mengen.reduce(0, +) : nil
        var summe: Decimal = 0
        for teil in teile {
            let schluss = teil.schluss ?? .distantFuture
            guard eigene ? schluss >= zeit : schluss > zeit else { continue }
            if let ausStop = teil.ausStop {
                summe += ausStop * teil.gekauft(bis: zeit)
            } else if teil.geplant != nil, let geplant {
                let gewicht = gesamt.map { teil.menge! / $0 } ?? 1 / Decimal(teile.count)
                summe += geplant * gewicht * teil.gekauft(bis: zeit)
            }
        }
        return summe.gerundet(8)
    }
}
