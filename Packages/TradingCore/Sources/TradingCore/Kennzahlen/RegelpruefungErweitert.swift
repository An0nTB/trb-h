import Foundation

/// Eine noch offene Position für die Regelprüfung (E5, E6): aus dem Auszug oder von Hand eingetragen.
public struct OffenerTrade: Sendable, Equatable, Codable {
    /// Kennung wie bei den Trades (Ticket), für Verstöße und `setups`.
    public var id: String
    public var openTime: Date
    public var nurDatum: Bool
    /// Risiko in Kontowährung wie `Trade.risk` (Stop, sonst geplantes Risiko); `nil` zählt beim offenen Risiko nicht.
    public var risiko: Decimal?
    /// Symbol, Richtung und Beginn der Position wie `Trade.positionsschluessel`, bei offenen Käufen dazu ihr Bestand
    /// (`Trade.bestandskennung`, H5): Der offene Rest nach einem Teilverkauf gehört zur selben Position wie der
    /// verkaufte Teil (Codex-Review 17.10.2026), ein offener Nachkauf zur Position seines Bestands
    /// (ChatGPT-Nachprüfung 23.12.2026, N2). `nil` zählt als eigene Position.
    public var positionsschluessel: String?
    /// Offene Stückzahl oder Lots. Damit verteilt die Regelprüfung ein geplantes Risiko auf die Teile einer
    /// Position (ChatGPT-Gegenprüfung 22.12.2026, Befund 08). Fehlt in Exporten vor 0.31.0. An einem Kauf, der
    /// über dem Rest einer geschlossenen Position eine neue begann, zählen die Reststücke mit
    /// (`Positionsbildung.OffenerKauf.regelmenge`); in Exporten vor 0.52.0 fehlen sie dort.
    public var menge: Decimal?
    /// `true`, wenn `risiko` das geplante Risiko ist und nicht aus einem Stop stammt. Das geplante Risiko gilt je
    /// Position, nicht je Ticket. Fehlt in Exporten vor 0.31.0; dann zählt `risiko` wie eines aus dem Stop.
    public var risikoAngenommen: Bool?
    /// Geplantes Risiko des Tickets in Kontowährung, wenn `risiko` aus einem Stop stammt. Der Plan gilt je Position:
    /// Er steht auch den schon verkauften Stücken ohne eigenes Risiko zu (ChatGPT-Prüfung 23.12.2026, D6). Er gilt
    /// auch für das Ticket selbst, wenn sein Stop am Einstand oder im Gewinn liegt (`risiko` 0): Die Regelprüfung
    /// nimmt dann den Plan statt 0 (vierte ChatGPT-Prüfung 24.12.2026, E6). Fehlt in Exporten vor 0.40.0 und ohne
    /// Plan.
    public var plan: Decimal?
    /// Offener Kauf ohne eigene Entscheidung: Sparplan-Ausführung oder Gutschrift (`Ausfuehrung.automatisch`). Er
    /// ist kein Einstieg: keine Nummer bei „Trades je Tag“, keine Prüfung an einer Grenze. Als offene Position und
    /// beim offenen Risiko zählt er weiter (Tim 23.12.2026, Doc 02 Nr. 88). `nil` heißt nein; fehlt in Exporten vor
    /// 0.43.0.
    public var automatisch: Bool?

    public init(id: String, openTime: Date, nurDatum: Bool = false, risiko: Decimal? = nil,
                positionsschluessel: String? = nil, menge: Decimal? = nil, risikoAngenommen: Bool? = nil,
                plan: Decimal? = nil, automatisch: Bool? = nil) {
        self.id = id
        self.openTime = openTime
        self.nurDatum = nurDatum
        self.risiko = risiko
        self.positionsschluessel = positionsschluessel
        self.menge = menge
        self.risikoAngenommen = risikoAngenommen
        self.plan = plan
        self.automatisch = automatisch
    }

    /// Position dieses Eintrags für Zählungen: `positionsschluessel`, ohne ihn der Eintrag selbst.
    public var positionskennung: String { positionsschluessel ?? "offen|\(id)" }

    /// Zahl der Positionen hinter offenen Einträgen, gezählt wie in der Regelprüfung: Einträge mit gleichem
    /// `positionsschluessel` sind eine Position (zwei offene Käufe eines Werts, der Rest nach einem Teilverkauf,
    /// ein offener Nachkauf). `sammle` liefert je offenem Kauf einen Eintrag; wer die Einträge zählt, zählt Käufe:
    /// Ampel und Erweiterung meldeten „2 offen von 1“, wo die Prüfung eine Position sah (ChatGPT-Prüfung
    /// 23.12.2026, D2).
    public static func positionen(_ offene: [OffenerTrade]) -> Int {
        Set(offene.map(\.positionskennung)).count
    }

    /// Offene Positionen eines Kontos für die Regelprüfung, in App und Export gleich (Tim 17.10.2026: auch von Hand
    /// eingetragene): Positionen des letzten Auszugs, die noch nicht geschlossen importiert sind, offene Käufe aus
    /// den Ausführungen (`Positionsbildung.Ergebnis.offeneKaeufe`) und offene Hand-Trades. `risiko` je Ticket ist das
    /// Risiko aus dem Stop in Kontowährung, sonst das wirksame geplante Risiko.
    public static func sammle(auszug: [OpenPosition], kaeufe: [Positionsbildung.OffenerKauf],
                              hand: [(ticket: String, trade: ManuellerTrade)], geschlossen: Set<String>,
                              geplant: (String) -> Decimal?) -> [OffenerTrade] {
        // Ticket eines Brokers: Schlüssel mit Einstiegskurs wie beim teilgeschlossenen Ticket (`Trade`).
        let ausAuszug = auszug.filter { !geschlossen.contains($0.ticket) }.map { p in
            let ausStop = stopRisiko(p)
            let schluessel = Trade.positionsschluessel(symbol: p.symbol, side: p.side, openTime: p.openTime,
                                                       einstiegskurs: p.openPrice)
            let plan = geplant(p.ticket)
            return OffenerTrade(id: p.ticket, openTime: p.openTime, risiko: ausStop ?? plan,
                                positionsschluessel: schluessel, menge: p.lots, risikoAngenommen: ausStop == nil,
                                plan: ausStop == nil ? nil : plan)
        }
        // Schlüssel wie bei den verkauften Teilen der Position (`Positionsbildung`): ihr Symbol, ihr Beginn und ihr
        // Bestand (`Trade.bestandskennung`; siebte ChatGPT-Prüfung 28.12.2026, H5); Käufe sind immer `.buy`.
        // `openTime` bleibt der eigene Kauf: Ein Nachkauf ist ein eigener Einstieg. Die Stückzahl ist die der
        // Regelprüfung, mit den Reststücken, die zu dem Kauf gehören (`OffenerKauf.regelmenge`, F5).
        let ausKaeufen = kaeufe.map { k in
            let schluessel = Trade.positionsschluessel(symbol: k.symbol, side: .buy, openTime: k.positionsbeginn,
                                                       bestand: Positionsbildung.bestandskennung(k.kauf))
            return OffenerTrade(id: k.kauf.id, openTime: k.kauf.zeit, nurDatum: k.kauf.nurDatum,
                                risiko: geplant(k.kauf.id), positionsschluessel: schluessel, menge: k.regelmenge,
                                risikoAngenommen: true, automatisch: k.kauf.automatisch ? true : nil)
        }
        let vonHand = hand.map { h in
            let ausStop = stopRisiko(h.trade)
            let plan = geplant(h.ticket)
            return OffenerTrade(id: h.ticket, openTime: h.trade.einstieg, risiko: ausStop ?? plan,
                                menge: h.trade.groesse, risikoAngenommen: ausStop == nil,
                                plan: ausStop == nil ? nil : plan)
        }
        return ausAuszug + ausKaeufen + vonHand
    }

    /// Verlust bis zum Stop einer Auszugsposition in Kontowährung, gerechnet wie beim geschlossenen Ticket
    /// (`Trade.stopRisiko`): Abstand vom Einstieg zum Stop mal Wert je Kurspunkt aus dem Auszug selbst
    /// (`OffeneBewertung.wertJePunkt`), nicht gerundet. Vorher lief der Betrag über das auf Cent gerundete Ergebnis
    /// am Stop: 0,004 wurden zu 0, statt des Stops galt der Plan, und dasselbe Ticket geschlossen behielt 0,004
    /// (fünfte ChatGPT-Prüfung 24.12.2026, F7).
    /// 0 heißt: ein Stop, aber kein Betrag aus ihm. So bei einem Stop am Einstand oder im Gewinn, und so auch, wenn
    /// der Auszug keinen brauchbaren Wert je Kurspunkt hergibt (Kurs noch auf dem Einstieg, Ergebnis 0 oder gegen
    /// die Kursbewegung). Dann gilt der Plan, ohne Plan 0, und das Ticket steht nicht unter „ohne Stop und Risiko“:
    /// Einen Stop hat es. Vorher war das Ergebnis ohne Kursbewegung `nil` wie ohne Stop, auch bei einem Stop am
    /// Einstand (F12); dass es auch für den Stop im Verlust ohne Wert je Kurspunkt gilt, ist eine Festlegung.
    /// `nil` nur ohne Stop.
    public static func stopRisiko(_ p: OpenPosition) -> Decimal? {
        guard let stop = p.stopLoss, stop > 0 else { return nil }
        let abstand = p.side == .buy ? p.openPrice - stop : stop - p.openPrice
        guard abstand > 0, let punktwert = OffeneBewertung.wertJePunkt(p), punktwert > 0 else { return 0 }
        return abstand * punktwert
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
        verletzt(haltedauer, beginn: Trade.tagesbeginn(von, nurDatum: nurDatum, kalender: kalender),
                 ende: Trade.tagesbeginn(bis, nurDatum: nurDatum, kalender: kalender), kalender: kalender)
    }

    /// Wie oben mit den Tagen selbst: `beginn` und `ende` sind Tagesbeginne im Kalender des Nutzers. Für einen
    /// geschlossenen Trade der Tag seines frühesten Kaufs (`Trade.ersterKauftag`) und sein Schlusstag.
    static func verletzt(_ haltedauer: Setup.Haltedauer, beginn: Date, ende: Date, kalender: Calendar) -> Bool {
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
    /// späterer Gewinn den Saldo wieder hebt (`tiefststand`). Offene Positionen und Nachkäufe sind Einstiege,
    /// Sparplan-Ausführungen, Gutschriften und Käufe hinter einem Verkauf nur aus dem Rest nicht (`Einstieg.zaehlt`).
    static func monatsverstoesse(_ einstiege: [Einstieg], trades: [Trade], regeln: Handelsregeln, kalender: Calendar,
                                 ohneBetrag: Set<String>, stand: (Date) -> Decimal?) -> [Regelverstoss] {
        guard regeln.maxMonatsverlust != nil || regeln.maxMonatsverlustProzent != nil else { return [] }
        func monat(_ tag: Date) -> Date { kalender.dateInterval(of: .month, for: tag)!.start }
        let nachSchluss = trades.filter { !ohneBetrag.contains($0.id) }
            .sorted { ($0.closeTime, $0.id) < ($1.closeTime, $1.id) }
        let geschlossenJeMonat = Dictionary(grouping: nachSchluss) { monat($0.schlusstag(kalender)) }
        var verstoesse: [Regelverstoss] = []
        for e in einstiege where e.zaehlt {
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
            // Ob der Schluss eine Uhrzeit trägt, sagt `schlussOhneUhrzeit`: Ein Verkauf mit Uhrzeit ist ein eigener
            // Schritt, auch wenn ein Kauf dahinter nur ein Datum hat (ChatGPT-Prüfung 23.12.2026, D7).
            var staende = [stand]
            for t in trades where !t.schlussOhneUhrzeit { staende.append(staende[staende.count - 1] + t.netProfit) }
            let buchungen = trades.filter(\.schlussOhneUhrzeit)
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

    /// Positionen für die Prüfung der offenen Positionen: Teile mit gleichem `positionsschluessel` sind eine. Der
    /// offene Rest einer teils verkauften Position und ein noch offener Nachkauf gehören zu ihr: Sie ist dann noch
    /// offen. Nach Eröffnung sortiert. Zeitpunkte im Kalender `kalender` (`Regelposition`).
    /// Ein Verkauf nur aus dem Rest (`Trade.ausRest`) steht in keiner Position: Seine Stücke stehen am Verkauf, der
    /// die Position schloss (`Trade.rest`), und sind seit ihm zu. Vorher war er ein Teil der Position und hielt sie
    /// rückwirkend offen, bis der Rest verkauft war: Ein Einstieg dazwischen trug nachträglich einen Verstoß (vierte
    /// ChatGPT-Prüfung 24.12.2026, E2).
    /// Die Teile einer Position stehen nach ihrem Beginn im Kalender des Nutzers, an derselben Stelle nach ID; zwei
    /// Positionen mit derselben Eröffnung ordnet die ID ihres ersten Teils. Vorher entschied die gespeicherte
    /// Eröffnung der Trades (`nachEroeffnung`), welcher Teil der erste war. Die Erweiterung rückt ein Datum westlich
    /// von UTC auf den Tagesbeginn des Nutzers: Traf es dort auf einen Kauf mit Uhrzeit, stand bei ihr ein anderer
    /// Teil vorn als in der App, und bei „offene Positionen“ trug eine andere Position den Verstoß (sechste
    /// ChatGPT-Prüfung 27.12.2026, G2).
    /// - Parameters:
    ///   - jetzt: Zeitpunkt für eine Rechnung an `stelleJetzt`: Was mit Uhrzeit danach liegt, steht hinter dieser
    ///     Stelle (`Regelposition.Teil.hinterJetzt`). Ohne Angabe stehen alle Zeiten, wie sie gebucht sind.
    ///   - mitSchluss: Mit `jetzt`: auch ein Schluss mit Uhrzeit nach `jetzt` rückt hinter die Stelle.
    static func regelpositionen(_ nachEroeffnung: [Trade], offene: [OffenerTrade],
                                ohneBetrag: Set<String>, kalender: Calendar, hinter jetzt: Date? = nil,
                                mitSchluss: Bool = true) -> [Regelposition] {
        var teile: [[Regelposition.Teil]] = []
        var index: [String: Int] = [:]
        let stelle = jetzt.map { stelleJetzt($0, kalender: kalender) }
        func nimm(_ gebucht: Regelposition.Teil, _ schluessel: String?) {
            var teil = gebucht
            if let jetzt, let stelle { teil = gebucht.hinterJetzt(jetzt, stelle: stelle, mitSchluss: mitSchluss) }
            if let schluessel, let i = index[schluessel] {
                teile[i].append(teil)
                return
            }
            if let schluessel { index[schluessel] = teile.count }
            teile.append([teil])
        }
        for t in nachEroeffnung where t.ausRest != true {
            nimm(Regelposition.Teil(t, ohneBetrag: ohneBetrag.contains(t.id), kalender: kalender), t.positionsschluessel)
        }
        for o in offene { nimm(Regelposition.Teil(o, kalender: kalender), o.positionsschluessel) }
        return teile.map { Regelposition($0.sorted { ($0.beginn, $0.id) < ($1.beginn, $1.id) }) }
            .sorted { ($0.eroeffnung, $0.teile[0].id) < ($1.eroeffnung, $1.teile[0].id) }
    }

    /// Stelle von „jetzt“ für den Stand der Ampel, in der Reihenfolge, in der die Prüfung am Einstieg Käufe und
    /// Verkäufe sieht (Kalender des Nutzers). Was gebucht ist, liegt hinter jetzt: Westlich von UTC beginnt eine
    /// Buchung nur mit Datum im Kalender des Nutzers erst Stunden nach 00:00 UTC (`Trade.imKalender`) und fehlte
    /// bis dahin im offenen Risiko. „Jetzt“ steht deshalb nie vor der Stelle, an der eine Buchung nur mit Datum
    /// des Tags steht, der in UTC gerade läuft. Östlich von UTC und in UTC ist das die Zeit selbst.
    static func stelleJetzt(_ jetzt: Date, kalender: Calendar) -> Regelposition.Kaufstelle {
        let utcTag = Date(timeIntervalSince1970: (jetzt.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400)
        return Regelposition.Kaufstelle(max(jetzt, Trade.imKalender(utcTag, nurDatum: true, kalender: kalender)))
    }

    /// Die offenen Einträge, deren Einstieg bei `jetzt` schon war, an derselben Stelle wie `offenesRisiko`
    /// (`stelleJetzt`). Ein Eintrag mit Einstieg in der Zukunft ist noch keine offene Position. Ampel und
    /// Erweiterung zählen diese Einträge und nennen nur ihre Verstöße: Anzahl, Verstöße und Risikosumme beschreiben
    /// so denselben Zeitpunkt. Vorher zählte ein Hand-Trade mit Einstieg um 14:00 schon um 12:00 als Position und
    /// färbte mit seinem Verstoß beide Lampen rot, während die Risikosumme ihn nicht enthielt (sechste
    /// ChatGPT-Prüfung 27.12.2026, G3; Tim 27.12.2026, Doc 02 Nr. 108).
    /// Ein Eintrag mit Uhrzeit zählt nach der Uhr, nur eine Buchung mit bloßem Datum nach `stelleJetzt`: Westlich von
    /// UTC liegt diese Stelle abends an der nächsten Mitternacht des Nutzers, und ein Einstieg um 22:00 zählte sonst
    /// schon um 20:00 (Durchsicht zu Paket 4).
    public static func jetztOffen(_ offene: [OffenerTrade], zeitzone: TimeZone, jetzt: Date = Date()) -> [OffenerTrade] {
        let kalender = Tiefenanalyse.kalender(zeitzone)
        return offene.filter { gekommen(Regelposition.Teil($0, kalender: kalender).beginn, jetzt: jetzt, kalender: kalender) }
    }

    /// Die Trades, deren Schluss bei `jetzt` schon war (`Trade.schlussGekommen`). Für die Ampel: Monatsergebnis und
    /// Monatstief rechnen damit bis zum selben Zeitpunkt wie der Tagesstand.
    public static func geschlossenBis(_ jetzt: Date, _ trades: [Trade], zeitzone: TimeZone) -> [Trade] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return trades.filter { $0.schlussGekommen(bei: jetzt, kalender: kalender) }
    }

    /// War ein Kauf oder Schluss an `stelle` bei `jetzt` schon? Mit Uhrzeit entscheidet die Uhr, bei einer Buchung
    /// nur mit Datum `stelleJetzt`. Eine Regel für alles, was „bis jetzt“ zählt: die offenen Positionen der Ampel
    /// (`jetztOffen`), die Einstiege eines Tages in Prüfung und Tagesstand (`Einstieg.gekommen`) und die Schlüsse
    /// im Tagesstand (`Trade.schlussGekommen`).
    static func gekommen(_ stelle: Regelposition.Kaufstelle, jetzt: Date, kalender: Calendar) -> Bool {
        stelle.nurDatum ? stelle <= stelleJetzt(jetzt, kalender: kalender) : stelle.zeit <= jetzt
    }

    /// Offenes Risiko der jetzt offenen Positionen in Kontowährung, gerechnet wie beim Einstieg: nur die Stücke,
    /// die noch offen sind, das geplante Risiko einmal je Position (`Regelposition.risiko`). Für die Ampel, damit
    /// sie dieselbe Zahl zeigt, an der die Prüfung misst.
    /// Die Positionen stehen dafür im Kalender des Nutzers wie in der Prüfung am Einstieg (`offenVerstoesse`).
    /// Vorher standen sie für die Ampel in UTC: Westlich von UTC lag ein Kauf nur mit Datum dort vor einem Verkauf
    /// vom frühen Morgen, in der Prüfung dahinter. Der größte Bestand der Position war ein anderer und mit ihm der
    /// Anteil am Plan: Die Ampel zeigte 50, wo die Prüfung am selben Kauf mit 100 einen Verstoß meldete (fünfte
    /// ChatGPT-Prüfung 24.12.2026, F8).
    /// - Parameter zeitzone: Zeitzone des Nutzers, dieselbe wie in `pruefe`.
    public static func offenesRisiko(_ trades: [Trade], offene: [OffenerTrade], ohneBetrag: Set<String> = [],
                                     zeitzone: TimeZone, jetzt: Date = Date()) -> Decimal {
        let kalender = Tiefenanalyse.kalender(zeitzone)
        let nachEroeffnung = trades.sorted { ($0.openTime, $0.id) < ($1.openTime, $1.id) }
        let stelle = stelleJetzt(jetzt, kalender: kalender)
        return Regelposition.summe(
            regelpositionen(nachEroeffnung, offene: offene, ohneBetrag: ohneBetrag, kalender: kalender, hinter: jetzt)
                .filter { $0.offen(bei: stelle) }.map { $0.risiko(bei: stelle) })
    }

    /// Wie oben über alle Trades eines Währungsangleichs; Trades ohne Kurs zählen mit ihrem geplanten Risiko.
    public static func offenesRisiko(_ angleich: Waehrungsangleich, offene: [OffenerTrade], zeitzone: TimeZone,
                                     jetzt: Date = Date()) -> Decimal {
        offenesRisiko(angleich.trades + angleich.ohneKurs, offene: offene, ohneBetrag: angleich.ohneKursIDs,
                      zeitzone: zeitzone, jetzt: jetzt)
    }

    /// Jetzt offene Positionen, bei denen ein offener Teil weder eine Angabe aus dem Stop noch einen Plan trägt
    /// (`Regelposition.ohneRisiko`): Ihr Betrag fehlt in `offenesRisiko`. Ein Ticket oder Trade mit Stop zählt hier
    /// nie, auch wenn sich aus dem Stop kein Betrag ergibt (`OffenerTrade.stopRisiko`; achte ChatGPT-Prüfung
    /// 29.12.2026, I8). Gezählt werden Positionen wie dort, nicht offene Käufe; ein Plan am verkauften Teil gilt
    /// für den Rest (D2). Im Kalender des Nutzers wie `offenesRisiko`.
    public static func offeneOhneRisiko(_ trades: [Trade], offene: [OffenerTrade], ohneBetrag: Set<String> = [],
                                        zeitzone: TimeZone, jetzt: Date = Date()) -> Int {
        let kalender = Tiefenanalyse.kalender(zeitzone)
        let nachEroeffnung = trades.sorted { ($0.openTime, $0.id) < ($1.openTime, $1.id) }
        let stelle = stelleJetzt(jetzt, kalender: kalender)
        return regelpositionen(nachEroeffnung, offene: offene, ohneBetrag: ohneBetrag, kalender: kalender, hinter: jetzt)
            .filter { $0.ohneRisiko(bei: stelle) }.count
    }

    /// Wie oben über alle Trades eines Währungsangleichs.
    public static func offeneOhneRisiko(_ angleich: Waehrungsangleich, offene: [OffenerTrade], zeitzone: TimeZone,
                                        jetzt: Date = Date()) -> Int {
        offeneOhneRisiko(angleich.trades + angleich.ohneKurs, offene: offene, ohneBetrag: angleich.ohneKursIDs,
                         zeitzone: zeitzone, jetzt: jetzt)
    }

    /// Offene Positionen und offenes Risiko (E6) beim Einstieg: Gezählt werden die Positionen, die vorher eröffnet
    /// wurden und zu diesem Zeitpunkt noch offen waren, dazu die neue. Teilverkäufe und Nachkäufe sind eine Position
    /// (`Positionsbildung`). Ihr Risiko ist das der Stücke, die zum Zeitpunkt gekauft und noch offen sind
    /// (`Regelposition.risiko`); ein Nachkauf ist ein weiterer Einstieg derselben Position, ob schon verkauft oder
    /// noch offen, und wird für sich geprüft, gegen beide Grenzen: Er verstößt auch gegen „offene Positionen“,
    /// wenn neben seiner Position schon so viele offen sind, wie die Grenze erlaubt (ChatGPT-Prüfung 23.12.2026,
    /// D1). Eine Position, die zur selben Zeit eröffnet wird wie der Nachkauf, zählt dabei nicht als schon offen,
    /// weder bei der Zahl noch beim Risiko: Ihre eigene Eröffnung prüft beide zusammen. Zur selben Zeit steht ein
    /// Kauf nur mit Datum vor einem mit Uhrzeit (`Regelposition.Kaufstelle`, E4). Den Verstoß tragen die
    /// Teile, hinter denen der Kauf steht: der Verkauf dieser Stücke und ihr offener Rest, nicht ein Teil, der vor
    /// dem Nachkauf schon verkauft war. Der Tag des Verstoßes ist der Tag des Kaufs im Kalender des Nutzers; eine
    /// Buchung nur mit Datum zählt ab dem Beginn ihres Buchungstags (`Regelposition`, D9).
    /// Eine Sparplan-Ausführung oder Gutschrift ist kein Einstieg und wird an keiner der beiden Grenzen geprüft,
    /// weder als Eröffnung noch als Nachkauf. Ihre Position zählt aber als offen und mit ihrem Risiko, wenn ein
    /// gewöhnlicher Einstieg geprüft wird (Tim 23.12.2026, Doc 02 Nr. 88).
    static func offenVerstoesse(_ nachEroeffnung: [Trade], offene: [OffenerTrade], regeln: Handelsregeln,
                                kalender: Calendar, ohneBetrag: Set<String>, jetzt: Date,
                                stand: (Date) -> Decimal?) -> [Regelverstoss] {
        guard regeln.maxOffenePositionen != nil || regeln.maxOffenesRisiko != nil
                || regeln.maxOffenesRisikoProzent != nil else { return [] }
        // Ein Kauf mit Uhrzeit nach `jetzt` steht hinter der Stelle von jetzt, wie in Anzahl und Risikosumme
        // (`offenJetzt`, `offenesRisiko`). Westlich von UTC reicht diese Stelle abends bis zur nächsten Mitternacht
        // des Nutzers: Ein Kauf um 22:00 stand dort vor einer Buchung nur mit Datum vom laufenden UTC-Tag und galt
        // bei ihr schon um 18:00 als offene Position. Sie trug beide Verstöße neben „1 offen“ und dem Risiko nur
        // einer Position (siebte ChatGPT-Prüfung 28.12.2026, H8). Ein Schluss bleibt, wo er gebucht ist: Das Urteil
        // über einen Einstieg soll nicht kippen, wenn der Schluss daneben kommt.
        let positionen = regelpositionen(nachEroeffnung, offene: offene, ohneBetrag: ohneBetrag, kalender: kalender,
                                         hinter: jetzt, mitSchluss: false)

        let risikoRegel = regeln.maxOffenesRisiko != nil || regeln.maxOffenesRisikoProzent != nil
        func risikogrenze(_ tag: Date) -> Decimal? {
            guard risikoRegel else { return nil }
            return Handelsregeln.grenze(betrag: regeln.maxOffenesRisiko, prozent: regeln.maxOffenesRisikoProzent,
                                        stand: stand(tag))
        }
        var verstoesse: [Regelverstoss] = []
        for (n, p) in positionen.enumerated() {
            // Sortiert nach Eröffnung: Alle davor sind nicht später eröffnet; offen ist, wovon ein gekauftes Stück
            // dann noch nicht verkauft ist (`Regelposition.offen`, E7).
            let offenDabei = positionen[..<n].filter { $0.offen(bei: p.eroeffnung) }
            let tag = kalender.startOfDay(for: p.openTime)
            var treffer: [(art: Regelverstoss.Art, tag: Date, kauf: Regelposition.Kaufstelle)] = []
            let eroeffnet = !p.automatisch(bei: p.eroeffnung)
            if eroeffnet, let max = regeln.maxOffenePositionen, offenDabei.count >= max {
                treffer.append((.offenePositionen, tag, p.eroeffnung))
            }
            if eroeffnet, let max = risikogrenze(tag) {
                let eigenes = p.risiko(bei: p.eroeffnung, eigene: true)
                if Regelposition.summe(offenDabei.map { $0.risiko(bei: p.eroeffnung) } + [eigenes]) > max {
                    treffer.append((.offenesRisiko, tag, p.eroeffnung))
                }
            }
            // Nachkäufe: Die Position ist größer geworden; daneben zählt alles, was dann offen ist.
            for stelle in p.nachkaeufe where !p.automatisch(bei: stelle) {
                let nachkauftag = kalender.startOfDay(for: stelle.zeit)
                let vorher = positionen.enumerated().filter { $0.offset != n && $0.element.eroeffnung < stelle }
                    .map(\.element)
                if let max = regeln.maxOffenePositionen, vorher.filter({ $0.offen(bei: stelle) }).count >= max {
                    treffer.append((.offenePositionen, nachkauftag, stelle))
                }
                guard let max = risikogrenze(nachkauftag) else { continue }
                let risiken = vorher.map { $0.risiko(bei: stelle) } + [p.risiko(bei: stelle, eigene: true)]
                if Regelposition.summe(risiken) > max { treffer.append((.offenesRisiko, nachkauftag, stelle)) }
            }
            // Ein Kauf mit Zeit in der Zukunft ist noch kein Einstieg und meldet nichts (Doc 02 Nr. 115). Er bleibt
            // Teil seiner Position: Bestand und Anteil am Plan rechnen weiter mit ihm.
            for t in treffer where gekommen(t.kauf, jetzt: jetzt, kalender: kalender) {
                verstoesse += p.ids(mitKauf: t.kauf).map { Regelverstoss(art: t.art, trade: $0, tag: t.tag) }
            }
        }
        return verstoesse
    }
}
