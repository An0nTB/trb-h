import Foundation

extension Fehlermuster {
    /// Prüft alle Regeln und liefert nur die Muster mit Treffern.
    /// - Parameters:
    ///   - geloeschteOrders: Anzahl gelöschter Pending Orders im selben Zeitraum.
    ///   - zeitzone: Zeitzone des Nutzers: Tagesgrenze für „Trades pro Tag“ und Kalender, in dem eine Buchung nur
    ///     mit Datum neben einer mit Uhrzeit steht (`Einstiege`, `Trade.nachSchluss`).
    ///   - schwellen: Bei „Überhandeln“ steht in `Befund.wert` die Grenze (siehe `ueberhandelnGrenze`).
    ///   - umfeld: alle Trades des Kontos, auch die ohne Wechselkurs und außerhalb von Zeitraum und Filter. Aus
    ///     ihnen kommt, was vor oder neben einem geprüften Trade geschah: die Nummer seines Einstiegs am Tag
    ///     (Überhandeln), der Verlust kurz davor (Revanche), der noch offene Bestand (Verbilligen) und die
    ///     Gewinne in Folge davor (Größe nach Gewinnserie). Gemeldet werden nur geprüfte Trades, und „üblich“
    ///     (Median von Größe, Risiko und Einstiegen je Tag) bleibt das Maß der geprüften Trades, bei Größe und
    ///     Risiko ohne die Verkäufe nur aus dem Rest. Ohne Angabe sind die geprüften Trades ihr eigenes Umfeld
    ///     (ChatGPT-Prüfung 23.12.2026, D12).
    ///   - kontowaehrung: Währung der Trades ohne eigene Angabe (von Hand eingetragen, Ticket). „Verbilligen“
    ///     vergleicht Kurse nur in einer Währung; ohne Angabe passt ein solcher Trade nur zu seinesgleichen (E11).
    public static func pruefe(_ trades: [Trade], geloeschteOrders: Int = 0, zeitzone: TimeZone,
                              schwellen s: Schwellen = Schwellen(), umfeld: [Trade]? = nil,
                              kontowaehrung: String? = nil) -> [Befund] {
        let konto = mitGeprueften(umfeld, trades)
        let n = trades.count
        var befunde: [Befund?] = []
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone

        // Sparplan-Ausführungen und Gutschriften sind keine Einstiege (Tim 23.12.2026, Doc 02 Nr. 88): Ein Trade,
        // den eine solche eröffnet hat, ist keine Revanche, und ihr Kauf zählt weder beim Überhandeln noch als
        // Verbilligen. Was den Trade als Ganzes betrifft (ohne Stop, Stop nicht eingehalten, Haltedauer), bleibt.
        // Dasselbe gilt für einen Verkauf nur aus dem Rest (`Einstiege.eigene`, `Einstiege.mitEigenemKauf`).
        let einstiege = Einstiege(trades, konto: konto, kontowaehrung: kontowaehrung, kalender: kalender)
        let nachEroeffnung = einstiege.nachEroeffnung

        // Revanche: kurz nach einem Verlust eröffnet, größer als üblich (`groessenmass`).
        // Minutenabstände brauchen Uhrzeiten: am Schluss des Verlusts und am Kauf danach (`Einstiege.revanche`).
        // „Üblich“ ohne die Verkäufe nur aus dem Rest: Ihre Größe ist die eines Rests, nicht die eines Einstiegs.
        let ueblich = Dictionary(grouping: trades.filter { $0.ausRest != true }) { misstEinsatz($0) }
            .compactMapValues { gruppe in median(gruppe.map { groessenmass($0) }) }
        let mitUhrzeit = nachEroeffnung.filter { !$0.nurDatum }
        befunde.append(befund(.revancheTrade, einstiege.revanche(s, ueblich: ueblich),
                              stichprobe: einstiege.mitUhrzeit.count))

        // Überhandeln: nur die Einstiege über dem üblichen Maß des Tages, nicht der ganze Tag (Tim 05.10.2026).
        // Gezählt wird wie bei der Regel „Höchstens Trades je Tag“: jeder Kauf am Tag des Kaufs, auch ein Nachkauf
        // in eine laufende Position (Tim 23.12.2026, Doc 02 Nr. 83). Teilverkäufe desselben Kaufs zählen einmal:
        // alle Teile tragen seine laufende Nummer. Zu viel ist der Trade, in dem der Kauf steckt.
        // Die Nummer zählt über alle Trades des Kontos (`umfeld`), wie die Regel: Ein Einstieg davor zählt auch
        // dann, wenn sein Trade ohne Kurs ist oder in einem anderen Zeitraum schloss (D12).
        let zaehlung = Tageszaehlung(trades, konto: konto, kalender: kalender)
        if let grenze = ueberhandelnGrenze(jeTag: zaehlung.jeTag, schwellen: s) {
            let betroffen = nachEroeffnung.filter { (zaehlung.hoechsteNummer[$0.id] ?? 0) > grenze }
            befunde.append(befund(.ueberhandeln, betroffen, stichprobe: zaehlung.jeTag.count, wert: Decimal(grenze)))
        }

        // Stop nicht eingehalten: Verlust deutlich über 1 R. Nur Trades mit R aus dem Stop: Bei angenommenem
        // Risiko (`risikoAngenommen`) gibt es keinen Stop, der gebrochen werden könnte; ein Verlust über dem
        // geplanten Risiko ist „geplantes Risiko überschritten“ und steht in `RKennzahlen.verlusteUeber1R`.
        let mitStopR = nachEroeffnung.filter { $0.rMultiple != nil && !$0.risikoAngenommen }
        befunde.append(befund(.stopNichtEingehalten, mitStopR.filter { $0.rMultiple! < s.stopVerlustR },
                              stichprobe: mitStopR.count))

        // Gewinne zu früh: Gewinner, die weit vor dem gesetzten Ziel geschlossen wurden.
        let gewinnerMitZiel = nachEroeffnung.filter { $0.outcome == .win && zielanteil($0) != nil }
        befunde.append(befund(.gewinneZuFrueh, gewinnerMitZiel.filter { zielanteil($0)! < s.zielAnteil },
                              stichprobe: gewinnerMitZiel.count))

        // Verlierer laufen lassen: Verlierer im Schnitt deutlich länger gehalten als Gewinner.
        let k = Kennzahlen(trades: trades)
        if let g = k.haltedauerGewinner, let v = k.haltedauerVerlierer, g > 0, v / g > s.haltedauerFaktor {
            befunde.append(befund(.verliererLaufenLassen, mitUhrzeit.filter { $0.outcome == .loss },
                                  stichprobe: mitUhrzeit.count, wert: Decimal(v / g)))
        }

        // Verbilligen: Kauf in gleicher Richtung zu schlechterem Kurs als der Einstand des offenen Bestands. Jeder
        // Kauf aus eigener Entscheidung wird beurteilt, auch hinter einer Sparplan-Ausführung (Doc 02 Nr. 106, 119).
        befunde.append(befund(.verbilligen, einstiege.verbilligt(), stichprobe: einstiege.mitEigenemKauf.count))

        befunde.append(befund(.ohneStop, nachEroeffnung.filter { $0.stopLoss == nil }, stichprobe: n))

        // Schwankende Größe: Risiko je Trade stark gestreut. Wie „Größe nach Gewinnserie“ nur mit Risiko aus
        // dem Stop: Ein vorgegebenes Standard-Risiko ist keine echte Positionsgröße. Beide ohne die Verkäufe nur
        // aus dem Rest, wie „üblich“ bei der Revanche: Das Risiko eines Rests ist nicht das eines Einstiegs. Es
        // zöge den Median nach unten, und gewöhnliche Einstiege lägen darüber.
        let einstiegeMitStopR = mitStopR.filter { $0.ausRest != true }
        let risiken = einstiegeMitStopR.compactMap(\.stopRisiko).map { NSDecimalNumber(decimal: $0).doubleValue }
        if risiken.count >= 2 {
            let mittel = risiken.reduce(0, +) / Double(risiken.count)
            let streuung = (risiken.map { ($0 - mittel) * ($0 - mittel) }.reduce(0, +) / Double(risiken.count)).squareRoot()
            if mittel > 0, streuung / mittel > s.variationskoeffizient {
                befunde.append(Befund(muster: .schwankendeGroesse, trades: [], netto: 0, summeR: nil,
                                      wert: Decimal(streuung / mittel), stichprobe: risiken.count))
            }
        }

        // Größe nach Gewinnserie: nach mehreren Gewinnen in Folge deutlich mehr Risiko.
        let medianRisiko = median(einstiegeMitStopR.compactMap(\.stopRisiko))
        let nachSerie = einstiegeMitStopR.filter { t in
            guard let medianRisiko, let risiko = t.stopRisiko, risiko > medianRisiko * s.groessenFaktor else {
                return false
            }
            let davor = einstiege.sicherDavor(t).suffix(s.gewinnserie)
            return davor.count == s.gewinnserie && davor.allSatisfy { $0.outcome == .win }
        }
        befunde.append(befund(.groesseNachGewinnserie, nachSerie, stichprobe: einstiegeMitStopR.count))

        // Ständiges Umplanen: viele gelöschte Pending Orders.
        if let quote = Kennzahlen.stornoquote(ausgefuehrt: n, geloescht: geloeschteOrders), quote > s.stornoquote {
            befunde.append(Befund(muster: .staendigesUmplanen, trades: [], netto: 0, summeR: nil,
                                  wert: quote, stichprobe: n + geloeschteOrders))
        }
        return befunde.compactMap { $0 }
    }

    /// Einstiege je Tag: Tagesbeginn im Kalender der Zeitzone → Anzahl. Jeder Kauf zählt am Tag des Kaufs, auch
    /// ein Nachkauf in eine laufende Position; Teilverkäufe desselben Kaufs zählen einmal. Dieselbe Zählung wie die
    /// Regel „Höchstens Trades je Tag“ für geschlossene Trades (`Regelpruefung.Einstieg`; Tim 23.12.2026, Doc 02
    /// Nr. 83). Für die Begründung „22 Trades an diesem Tag, üblich sind 10“.
    /// - Parameter umfeld: alle Trades des Kontos wie bei `pruefe`. Die Tage bleiben die der geprüften Trades,
    ///   gezählt werden an ihnen alle Einstiege des Kontos.
    public static func tradesJeTag(_ trades: [Trade], zeitzone: TimeZone, umfeld: [Trade]? = nil) -> [Date: Int] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return Tageszaehlung(trades, konto: mitGeprueften(umfeld, trades), kalender: kalender).jeTag
    }

    /// Das Umfeld samt der geprüften Trades: Fehlt dort einer, zählt er trotzdem.
    static func mitGeprueften(_ umfeld: [Trade]?, _ trades: [Trade]) -> [Trade] {
        guard let umfeld else { return trades }
        let bekannt = Set(umfeld.map(\.id))
        return umfeld + trades.filter { !bekannt.contains($0.id) }
    }

    /// Einstiege je Tag für „Überhandeln“: gezählt über alle Trades des Kontos, gemeldet für die geprüften.
    /// Sparplan-Ausführungen und Gutschriften sind keine Einstiege (`Regelpruefung.Einstieg.automatisch`, Doc 02
    /// Nr. 88): Sie bekommen keine Nummer, und ein Tag nur mit ihnen ist kein Tag mit Trades. Gezählt wird wie in
    /// der Regelprüfung (`Regelpruefung.Einstieg.zaehlt`): Ein Nachkauf, dessen Stücke als Rest liegen blieben,
    /// zählt an dem Verkauf, der die Position schloss, und beim späteren Verkauf des Rests nicht noch einmal (E2).
    struct Tageszaehlung {
        /// Tage, an denen ein geprüfter Trade einen Einstieg hat, mit allen Einstiegen des Kontos an dem Tag.
        var jeTag: [Date: Int]
        /// Höchste laufende Nummer am Tag unter den Einstiegen eines geprüften Trades, je Trade-ID.
        var hoechsteNummer: [String: Int] = [:]

        init(_ trades: [Trade], konto: [Trade], kalender: Calendar) {
            let geprueft = Set(trades.map(\.id))
            var nummernJeTag: [Date: [String: Int]] = [:]
            var tage: Set<Date> = []
            for e in Regelpruefung.Einstieg.alle(konto, offene: [], kalender: kalender) where e.zaehlt {
                let tag = e.tag(kalender)
                let nummer = nummernJeTag[tag]?[e.schluessel] ?? (nummernJeTag[tag]?.count ?? 0) + 1
                nummernJeTag[tag, default: [:]][e.schluessel] = nummer
                guard geprueft.contains(e.id) else { continue }
                tage.insert(tag)
                hoechsteNummer[e.id] = max(hoechsteNummer[e.id] ?? 0, nummer)
            }
            jeTag = nummernJeTag.filter { tage.contains($0.key) }.mapValues(\.count)
        }
    }

    /// Grenze für „Überhandeln“: Einstiege eines Tages mit laufender Nummer darüber gelten als überhandelt.
    /// Ein eigenes Limit (`maxTradesProTag`) hat Vorrang; sonst Median der Einstiege je Tag plus
    /// `ueberhandelnUeberMedian`, aber erst ab `ueberhandelnMindestTage` Tagen mit Trades. `nil`: keine Prüfung.
    /// Ein halber Median wird abgerundet (Median 4,5 + 2 ergibt 6): Gezählt wird in ganzen Einstiegen.
    public static func ueberhandelnGrenze(_ trades: [Trade], zeitzone: TimeZone,
                                          schwellen: Schwellen = Schwellen(), umfeld: [Trade]? = nil) -> Int? {
        ueberhandelnGrenze(jeTag: tradesJeTag(trades, zeitzone: zeitzone, umfeld: umfeld), schwellen: schwellen)
    }

    static func ueberhandelnGrenze(jeTag: [Date: Int], schwellen s: Schwellen) -> Int? {
        if let limit = s.maxTradesProTag { return max(limit, 0) }
        let anzahlen = jeTag.values.sorted()
        guard !anzahlen.isEmpty, anzahlen.count >= s.ueberhandelnMindestTage else { return nil }
        let mitte = anzahlen.count / 2
        let medianTag = anzahlen.count % 2 == 1 ? anzahlen[mitte] : (anzahlen[mitte - 1] + anzahlen[mitte]) / 2
        return medianTag + s.ueberhandelnUeberMedian
    }

    /// Größe eines Trades für „mehr als üblich“ (Revanche). Bei Scheinen, Aktien, Fonds und Krypto der Einsatz
    /// (Eröffnungskurs mal Stück): Stückzahlen verschiedener Produkte sind nicht vergleichbar, ein Schein zu 3 €
    /// hat 700 Stück, einer zu 47 € 45 Stück. Bei CFD und allen übrigen Arten die Lots wie bisher.
    static func groessenmass(_ t: Trade) -> Decimal {
        misstEinsatz(t) ? t.openPrice * t.lots : t.lots
    }

    /// Wird die Größe als Einsatz gemessen? Verglichen wird nur innerhalb derselben Messart.
    static func misstEinsatz(_ t: Trade) -> Bool {
        switch t.produktart {
        case .derivat, .aktie, .fonds, .krypto: true
        case .cfd, .anleihe, .sonstiges, .unbekannt: false
        }
    }

    /// Erreichter Anteil der geplanten Bewegung bis zum Ziel. `nil` ohne Ziel auf der Gewinnseite.
    static func zielanteil(_ t: Trade) -> Decimal? {
        guard let ziel = t.takeProfit else { return nil }
        let geplant = t.side == .buy ? ziel - t.openPrice : t.openPrice - ziel
        let erzielt = t.side == .buy ? t.closePrice - t.openPrice : t.openPrice - t.closePrice
        return geplant > 0 ? erzielt / geplant : nil
    }

    static func median(_ werte: [Decimal]) -> Decimal? {
        guard !werte.isEmpty else { return nil }
        let s = werte.sorted()
        let mitte = s.count / 2
        return s.count % 2 == 1 ? s[mitte] : (s[mitte - 1] + s[mitte]) / 2
    }

    private static func befund(_ muster: Fehlermuster, _ trades: [Trade], stichprobe: Int,
                               wert: Decimal? = nil) -> Befund? {
        guard !trades.isEmpty else { return nil }
        let r = trades.compactMap(\.rMultiple)
        return Befund(muster: muster, trades: trades.map(\.id), netto: trades.map(\.netProfit).reduce(0, +),
                      summeR: r.isEmpty ? nil : r.reduce(0, +), wert: wert, stichprobe: stichprobe)
    }
}
