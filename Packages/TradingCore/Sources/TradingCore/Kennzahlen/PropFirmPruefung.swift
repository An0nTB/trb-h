import Foundation

/// Prüft abgeschlossene Trades rückwirkend gegen Prop-Firm-Regeln (Doc 18, F10).
/// Grundlage sind nur Schlusssalden: Ein Bruch durch offene Verluste zwischen zwei Trades bleibt unsichtbar.
/// Ein gemeldeter Verstoß ist sicher, ein fehlender bei `nurNaeherung` nicht (Recherche 02.10.2026).
/// Jeder Trade zählt zum Handelstag der Firma, in dem er geschlossen wurde.
public enum PropFirmPruefung {
    public enum Art: String, Codable, Sendable, CaseIterable {
        case tagesverlust, gesamtverlust, haltenUeberTageswechsel, haltenUeberWochenende, lotsJeTrade, ohneStop
    }

    /// Regeln, die die Firma auf Equity prüft, hier aber nur auf realisierten Salden.
    public static let nurNaeherung: Set<Art> = [.tagesverlust, .gesamtverlust]

    public struct Verstoss: Sendable, Equatable {
        public var art: Art
        public var trade: String
        /// Beginn des Handelstags der Firma.
        public var tag: Date
    }

    /// Ein Handelstag der Firma für den Tagesverlust-Balken: wie viel der Tagesgrenze realisiert verbraucht war.
    /// Nur Tage mit geschlossenen Trades; offene Verluste fehlen (siehe `nurNaeherung`).
    public struct Tagesstand: Sendable, Equatable {
        /// Beginn des Handelstags der Firma.
        public var tag: Date
        public var saldoBeginn: Decimal
        public var saldoEnde: Decimal
        /// Tiefster realisierter Saldo des Tages, mindestens `saldoBeginn` eingerechnet.
        public var tiefsterSaldo: Decimal
        /// Saldo, unter dem der Tagesverlust verletzt ist; `nil` ohne Regel.
        public var tagesverlustGrenze: Decimal?
        /// Gesamtverlust-Grenze an diesem Tag (bei nachgezogener Grenze bis Vortag nachgezogen); `nil` ohne Regel.
        public var gesamtverlustGrenze: Decimal?

        /// Realisierter Tagesverlust am tiefsten Punkt, 0 bei keinem Verlust.
        public var verbraucht: Decimal { max(0, saldoBeginn - tiefsterSaldo) }
        /// Anteil der Tagesgrenze, z. B. 0,6 für 60 %; über 1 heißt verletzt. `nil` ohne Regel.
        public var anteilTagesverlust: Decimal? {
            tagesverlustGrenze.flatMap { g in saldoBeginn > g ? verbraucht / (saldoBeginn - g) : nil }
        }
    }

    public struct Ergebnis: Sendable, Equatable {
        public var verstoesse: [Verstoss]
        /// Realisierter Saldo nach dem letzten Trade.
        public var saldo: Decimal
        /// Aktuelle Gesamtverlust-Grenze als Saldo; `nil` ohne Regel.
        public var gesamtverlustGrenze: Decimal?
        /// Schluss des Trades, mit dem das Gewinnziel erreicht wurde: seine Stelle im Kalender des Nutzers, wenn
        /// `pruefe` die Zeitzone bekommt, sonst die gespeicherte Schlusszeit.
        public var gewinnzielErreicht: Date?
        public var handelstage: Int
        /// Bester Tag ÷ Bezug; `nil` ohne Gewinntag oder ohne positiven Bezug.
        public var konsistenzAnteil: Decimal?
        /// Alle Bedingungen gleichzeitig am letzten Stand erfüllt (Saldo über dem Gewinnziel, Mindesttage, Konsistenz)
        /// und kein Verstoß; `nil` ohne Gewinnziel. Ein früher erreichtes, wieder verlorenes Ziel zählt nicht
        /// (Codex 04.10.2026, M2); wann es zuerst erreicht war, steht getrennt in `gewinnzielErreicht`.
        public var bestanden: Bool?
        /// Nur Tage mit geschlossenem Trade, nach Tag. Der letzte Eintrag ist der letzte Tag mit Schluss,
        /// nicht zwingend heute: Für den Tagesverlust-Balken prüft die App, ob `tag` heute ist.
        public var tage: [Tagesstand]
    }

    /// - Parameter zeitzone: Zeitzone des Nutzers. Mit ihr steht ein Schluss oder eine Eröffnung nur mit Datum an
    ///   ihrer Stelle im Kalender des Nutzers (`Trade.schlussstelle`), bevor der Handelstag der Firma bestimmt wird:
    ///   westlich von UTC am Tagesbeginn des Nutzers, gleich ob das Datum noch auf 00:00 UTC steht (App) oder schon
    ///   dorthin gerückt ist (Erweiterung). Sonst zählten beide denselben Verkauf an verschiedenen Stellen des Tages,
    ///   und der Tagesverlust stand an einem anderen Trade. Ohne Angabe gelten die gespeicherten Zeiten.
    public static func pruefe(_ trades: [Trade], regeln r: PropFirmRegeln, zeitzone: TimeZone? = nil) -> Ergebnis {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = TimeZone(identifier: r.zeitzone) ?? TimeZone(secondsFromGMT: 0)!
        let nutzer = zeitzone.map { Tiefenanalyse.kalender($0) }
        func schluss(_ t: Trade) -> Date { nutzer.map { t.schlussstelle($0) } ?? t.closeTime }
        // Eröffnung ist der früheste Kauf im Kalender des Nutzers, nicht der erste nach der gespeicherten Zeit:
        // Westlich von UTC rückt ein Kauf nur mit Datum (00:00 UTC) auf den Tagesbeginn des Nutzers, und ein Kauf
        // mit Uhrzeit kann dann davor liegen. Vorher galt die gerückte Zeit des Datums, und ein Stück, das über
        // den Tageswechsel der Firma lief, blieb ohne Meldung (fünfte ChatGPT-Prüfung 24.12.2026, F10).
        func eroeffnung(_ t: Trade) -> Date {
            guard let nutzer else { return t.openTime }
            return t.kaufzeiten(im: nutzer)
                .map { Trade.imKalender($0.zeit, nurDatum: $0.nurDatum, kalender: nutzer) }.min() ?? t.openTime
        }
        func beginn(_ kalendertag: Date) -> Date {
            kalender.date(bySettingHour: r.tageswechselMinuten / 60, minute: r.tageswechselMinuten % 60, second: 0,
                          of: kalendertag)!
        }
        func tag(_ zeit: Date) -> Date {
            let heute = kalender.startOfDay(for: zeit)
            return zeit >= beginn(heute) ? beginn(heute) : beginn(kalender.date(byAdding: .day, value: -1, to: heute)!)
        }

        var verstoesse: [Verstoss] = []
        for t in trades {
            let schlusstag = tag(schluss(t))
            func melde(_ art: Art) { verstoesse.append(Verstoss(art: art, trade: t.id, tag: schlusstag)) }
            if r.keinHaltenUeberTageswechsel, tag(eroeffnung(t)) != schlusstag { melde(.haltenUeberTageswechsel) }
            if r.keinHaltenUeberWochenende, ueberSamstag(von: eroeffnung(t), bis: schluss(t), kalender) {
                melde(.haltenUeberWochenende)
            }
            if let max = r.maxLotsJeTrade, t.lots > max { melde(.lotsJeTrade) }
            if r.stopPflicht, t.stopLoss == nil { melde(.ohneStop) }
        }

        // Salden nach Schlusszeit: Tagesverlust ab Saldo zu Tagesbeginn, Gesamtgrenze ab höchstem Tagesend-Saldo.
        var saldo = r.startkapital, hoch = r.startkapital, tagesbeginn = r.startkapital
        var aktuellerTag: Date?
        var gesamtVerletzt = false
        var tagesnetto: [Date: Decimal] = [:]
        var zielErreicht: Date?
        var staende: [Tagesstand] = []
        func grenze() -> Decimal? {
            guard let max = r.maxGesamtverlust else { return nil }
            guard r.gesamtverlustart == .nachgezogenTagesende else { return r.startkapital - max }
            return r.einfrierenBeiSaldo.map { min(hoch - max, $0) } ?? hoch - max
        }
        for t in Trade.nachSchluss(trades, kalender: nutzer) {
            let d = tag(schluss(t))
            if d != aktuellerTag {
                if aktuellerTag != nil { hoch = max(hoch, saldo) }
                tagesbeginn = saldo
                aktuellerTag = d
                staende.append(Tagesstand(tag: d, saldoBeginn: saldo, saldoEnde: saldo, tiefsterSaldo: saldo,
                                       tagesverlustGrenze: r.maxTagesverlust.map { saldo - $0 },
                                       gesamtverlustGrenze: grenze()))
            }
            saldo += t.netProfit
            staende[staende.count - 1].saldoEnde = saldo
            staende[staende.count - 1].tiefsterSaldo = min(staende[staende.count - 1].tiefsterSaldo, saldo)
            tagesnetto[d, default: 0] += t.netProfit
            if let max = r.maxTagesverlust, saldo < tagesbeginn - max,
               !verstoesse.contains(where: { $0.art == .tagesverlust && $0.tag == d }) {
                verstoesse.append(Verstoss(art: .tagesverlust, trade: t.id, tag: d))
            }
            if !gesamtVerletzt, let g = grenze(), saldo < g {
                verstoesse.append(Verstoss(art: .gesamtverlust, trade: t.id, tag: d))
                gesamtVerletzt = true
            }
            if zielErreicht == nil, let ziel = r.gewinnziel, saldo >= r.startkapital + ziel {
                zielErreicht = schluss(t)
            }
        }
        hoch = max(hoch, saldo)

        let tage: Int
        switch r.handelstagzaehlung {
        case .eroeffnung: tage = Set(trades.map { tag(eroeffnung($0)) }).count
        case .ergebnis: tage = tagesnetto.values.filter { $0 != 0 }.count
        case .gewinntag: tage = tagesnetto.values.filter { netto in r.mindestTagesgewinn.map { netto >= $0 } ?? (netto > 0) }.count
        }
        let gewinntage = tagesnetto.values.filter { $0 > 0 }
        let bezug = r.konsistenzbezug == .nettogewinn ? saldo - r.startkapital : gewinntage.reduce(0, +)
        let anteil: Decimal? = gewinntage.max().flatMap { bezug > 0 ? $0 / bezug : nil }

        let reihenfolge = Art.allCases
        verstoesse.sort {
            ($0.tag, $0.trade, reihenfolge.firstIndex(of: $0.art)!) < ($1.tag, $1.trade, reihenfolge.firstIndex(of: $1.art)!)
        }
        var bestanden: Bool?
        if r.gewinnziel != nil {
            let tageOK = r.mindestHandelstage.map { tage >= $0 } ?? true
            let konsistenzOK = r.konsistenzMaxAnteil.map { m in anteil.map { $0 <= m } ?? true } ?? true
            let zielJetzt = r.gewinnziel.map { saldo >= r.startkapital + $0 } ?? false
            bestanden = verstoesse.isEmpty && zielJetzt && tageOK && konsistenzOK
        }
        return Ergebnis(verstoesse: verstoesse, saldo: saldo, gesamtverlustGrenze: grenze(),
                        gewinnzielErreicht: zielErreicht, handelstage: tage, konsistenzAnteil: anteil,
                        bestanden: bestanden, tage: staende)
    }

    /// Die Prüfung zum Stand von `jetzt`: nur mit Trades, deren Schluss bis dahin gekommen ist
    /// (`Regelpruefung.geschlossenBis`, dieselbe Regel wie in `Regelpruefung.pruefe`). Ein Trade mit Schluss in der
    /// Zukunft, aus einem Import mit verschobener Serverzeit, ist noch nicht realisiert: Er steht in keinem Saldo,
    /// an keinem Handelstag und trägt noch keinen Verstoß. Challenge-Karte und Tagesverlust-Balken der App, das PDF
    /// und die Firmenzeile der Erweiterung fragen so, mit demselben Zeitpunkt wie ihre Regelprüfung. Vorher
    /// rechneten sie mit allen importierten Trades: Ein Verkauf von 14:30 mit 20 Verlust stand schon um 12:00 als
    /// Tagesverlust mit dem Zusatz „sicher“ da, während die eigenen Regeln den Trade noch nicht prüften (achte
    /// ChatGPT-Prüfung 29.12.2026, I3). Ohne Trades mit Schluss nach `jetzt` dasselbe Ergebnis wie ohne Zeitpunkt.
    /// - Parameter zeitzone: Zeitzone des Nutzers, wie oben; ein Schluss nur mit Datum zählt mit seinem Tag dort.
    public static func pruefe(_ trades: [Trade], regeln: PropFirmRegeln, zeitzone: TimeZone, jetzt: Date) -> Ergebnis {
        pruefe(Regelpruefung.geschlossenBis(jetzt, trades, zeitzone: zeitzone), regeln: regeln, zeitzone: zeitzone)
    }

    /// Liegt ein Samstag 00:00 Ortszeit der Firma zwischen Eröffnung und Schluss?
    static func ueberSamstag(von: Date, bis: Date, _ kalender: Calendar) -> Bool {
        var tag = kalender.startOfDay(for: von)
        for _ in 0..<400 {
            tag = kalender.date(byAdding: .day, value: 1, to: tag)!
            if tag >= bis { return false }
            if kalender.component(.weekday, from: tag) == 7 { return true }
        }
        return true
    }
}
