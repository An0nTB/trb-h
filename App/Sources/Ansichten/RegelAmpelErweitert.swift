import Foundation
import TradingCore

/// Was die Regel-Ampel außer dem Tagesstand braucht (E2 bis E6, Tim 17.10.2026). Leer heißt: wie vor 0.29.0,
/// nur Beträge, keine Monats-, Setup- und Positionsgrenzen.
struct Ampelbezug {
    /// Kontostand zu Beginn des Handelstags, Bezug der Prozentgrenzen; `nil` ohne eingetragenen Kontostand.
    var kontostand: Decimal?
    /// Realisiert netto im Kalendermonat des Handelstags bis zu dessen Ende.
    var monatsnetto: Decimal = 0
    /// Tiefster Zwischenstand des Monats bis zum Handelstag, höchstens 0 (`Regelpruefung.tiefststand`). Daran misst
    /// die Prüfung den Monatsverlust: Einmal erreicht, gilt die Grenze bis Monatsende.
    var monatstief: Decimal = 0
    /// Kontostand zu Beginn dieses Monats.
    var monatsstand: Decimal?
    /// Trades je Setup am Handelstag, nur Karten mit Grenze (E4), gezählt wie die Prüfung
    /// (`Tagesstand.tradesJeSetup`).
    var setupTrades: [Setupzaehlung] = []
    /// Mindestens eine Karte hat eine Haltedauer (E5).
    var haltedauerAktiv = false
    /// Jetzt offene Einträge (E6) mit dem Kontostand von heute; sie gehören zu keinem Handelstag.
    var offene: [OffenerTrade] = []
    /// Zahl der jetzt offenen Positionen aus Trades und offenen Einträgen zusammen, gezählt von der Prüfung
    /// (`Regelpruefung.offenJetzt`): auch ein Trade, dessen Schluss erst nach jetzt liegt. `nil`: nur die Einträge
    /// in `offene` (siebte ChatGPT-Prüfung 28.12.2026, H6).
    var offenePositionen: Int?
    /// Zahl der Lampe „Offene Positionen“ und des Kopfs ohne Handelstag.
    var positionenOffen: Int { offenePositionen ?? OffenerTrade.positionen(offene) }
    /// Risiko aus dem Stop und Verlust der Trades des Handelstags zum Zeitpunkt der Prüfung: Der Verlust zählt erst,
    /// wenn der Schluss da ist (`Regelpruefung.Risikomass`, H7). `nil`: aus den Trades der Lampe ohne Zeitpunkt.
    var risikomass: Regelpruefung.Risikomass?
    var standHeute: Decimal?
    /// Offenes Risiko jetzt, gerechnet von der Prüfung (`Regelpruefung.offenesRisiko`): nur die offenen Stücke, das
    /// geplante Risiko einmal je Position. Die Lampe rechnet die Summe nie selbst: Vorher zählte sie ohne diese
    /// Angabe die Einträge in `offene` zusammen, also je offenem Kauf statt je Position (fünfte ChatGPT-Prüfung
    /// 24.12.2026, Klasse FÜ1).
    var offenesRisiko: Decimal = 0
    /// Jetzt offene Positionen ohne Risiko aus Stop oder Plan, gezählt von der Prüfung
    /// (`Regelpruefung.offeneOhneRisiko`).
    var offeneOhneRisiko = 0
    /// Verstöße der jetzt offenen Positionen (offene Positionen, offenes Risiko, Haltedauer bis jetzt).
    var offeneVerstoesse: [Regelverstoss] = []
    /// Trades ohne Wechselkurs, die am Handelstag eröffnet oder im Monat bis zu ihm geschlossen wurden. Ihre Beträge
    /// fehlen in Tages- und Monatsverlust; beim Risiko zählt nur ihr geplantes Risiko.
    var ohneKurs = 0

    /// Trades eines Setups an einem Tag gegen die Grenze seiner Karte.
    struct Setupzaehlung: Equatable {
        var setup: String
        var anzahl: Int
        var grenze: Int
    }

    /// Zählung je Karte mit Grenze, in der Reihenfolge des Playbooks. Gezählt hat der Kern
    /// (`Tagesstand.tradesJeSetup`): Teilverkäufe einer Position einmal, offene Positionen mit.
    ///
    /// Von zwei Altkarten, die sich nur in der Schreibweise unterscheiden, gilt die erste wie in der Prüfung, auch
    /// wenn sie keine Grenze hat. Vorher fiel eine erste Karte ohne Grenze vor dem Vergleich heraus, und die Lampe
    /// maß an der Grenze der zweiten, die die Prüfung nie anwendet (ChatGPT-Nachprüfung 23.12.2026, N12).
    static func setupzaehlung(playbook: [Setup], stand: Regelpruefung.Tagesstand) -> [Setupzaehlung] {
        var gesehen = Set<String>()
        var zaehlung: [Setupzaehlung] = []
        for karte in playbook {
            let schluessel = Setup.schluessel(karte.name)
            guard gesehen.insert(schluessel).inserted, let grenze = karte.maxTradesJeTag else { continue }
            zaehlung.append(Setupzaehlung(setup: karte.name, anzahl: stand.tradesJeSetup[schluessel] ?? 0,
                                          grenze: grenze))
        }
        return zaehlung
    }
}

extension Ampellampe {
    /// Lampen der Regeln aus 0.29.0: Monatsverlust, Trades je Setup, Haltedauer, offene Positionen und Risiko, dazu
    /// ein Hinweis, wenn Prozentgrenzen ohne Kontostand nicht geprüft werden können.
    static func erweiterteLampen(regeln: Handelsregeln, verstoesse: [Regelverstoss], waehrung: String,
                                 bezug: Ampelbezug) -> [Ampellampe] {
        var lampen: [Ampellampe] = []
        let verstoss = String(localized: "Verstoß")
        let frei = String(localized: "frei")
        // Nur noch für den Monatsverlust gefragt; die Lampen zu offenen Positionen fragen ihre eigenen Verstöße.
        func hat(_ art: Regelverstoss.Art) -> Bool { verstoesse.contains { $0.art == art } }

        if let grenze = Handelsregeln.grenze(betrag: regeln.maxMonatsverlust, prozent: regeln.maxMonatsverlustProzent,
                                             stand: bezug.monatsstand) {
            // Gemessen am Tiefststand wie die Prüfung: Ein späterer Gewinn hebt die Grenze nicht auf (Befund 06).
            let tief = min(bezug.monatstief, bezug.monatsnetto)
            let verlust = max(0, -tief)
            let stufe: Ampelstufe = hat(.monatsverlust) || verlust >= grenze ? .rot : verlust >= grenze * 7 / 10 ? .gelb : .gruen
            let status = stufe == .rot ? (hat(.monatsverlust) ? verstoss : String(localized: "Grenze erreicht"))
                : stufe == .gelb ? String(localized: "nah an der Grenze") : frei
            lampen.append(Ampellampe(id: "monatsverlust", titel: String(localized: "Monatsverlust"),
                                     wert: verlustwert(netto: bezug.monatsnetto, tief: tief, grenze: grenze,
                                                       waehrung: waehrung),
                                     status: status, stufe: stufe))
        }
        for zaehlung in bezug.setupTrades {
            let stufe: Ampelstufe = zaehlung.anzahl > zaehlung.grenze ? .rot : zaehlung.anzahl == zaehlung.grenze ? .gelb : .gruen
            let status = stufe == .rot ? verstoss : stufe == .gelb ? String(localized: "Grenze erreicht") : frei
            lampen.append(Ampellampe(id: "setup-" + Setup.schluessel(zaehlung.setup),
                                     titel: String(localized: "Trades am Tag mit \(zaehlung.setup)"),
                                     wert: String(localized: "\(zaehlung.anzahl) von \(zaehlung.grenze)"),
                                     status: status, stufe: stufe))
        }
        if bezug.haltedauerAktiv {
            let betroffen = Set((verstoesse + bezug.offeneVerstoesse).filter { $0.art == .haltedauer }.map(\.trade)).count
            lampen.append(Ampellampe(id: "haltedauer", titel: String(localized: "Haltedauer"),
                                     wert: betroffen == 0 ? String(localized: "alle im Rahmen")
                                         : String(localized: "\(betroffen) zu lange gehalten"),
                                     status: betroffen == 0 ? frei : verstoss, stufe: betroffen == 0 ? .gruen : .rot))
        }
        lampen += offeneLampen(regeln: regeln, waehrung: waehrung, bezug: bezug)
        let prozentGesetzt = regeln.maxTagesverlustProzent != nil || regeln.maxRisikoJeTradeProzent != nil
            || regeln.maxMonatsverlustProzent != nil || regeln.maxOffenesRisikoProzent != nil
        if prozentGesetzt && regeln.kontostand == nil {
            lampen.append(Ampellampe(id: "kontostand", titel: String(localized: "Prozentgrenzen"),
                                     wert: String(localized: "kein Kontostand eingetragen"),
                                     status: String(localized: "nicht geprüft"), stufe: .gelb))
        }
        let betragGesetzt = regeln.maxTagesverlust != nil || regeln.maxRisikoJeTrade != nil
            || regeln.maxMonatsverlust != nil || regeln.maxOffenesRisiko != nil || prozentGesetzt
        if bezug.ohneKurs > 0 && betragGesetzt {
            lampen.append(Ampellampe(id: "ohneKurs", titel: String(localized: "Fremdwährung"),
                                     wert: String(localized: "\(bezug.ohneKurs) Trades ohne Wechselkurs"),
                                     status: String(localized: "nicht mitgerechnet"), stufe: .gelb))
        }
        return lampen
    }

    /// Wert einer Verlustlampe: „−30 € von −100 €“. Lag der Zwischenstand tiefer als das Ergebnis, steht das Tief
    /// dabei, denn daran misst die Lampe.
    static func verlustwert(netto: Decimal, tief: Decimal, grenze: Decimal, waehrung: String) -> String {
        let ergebnis = Format.geld(netto, waehrung)
        let bis = Format.betrag(grenze, waehrung)
        guard tief < netto else { return String(localized: "\(ergebnis) von −\(bis)") }
        return String(localized: "\(ergebnis), Tief \(Format.geld(tief, waehrung)) von −\(bis)")
    }

    /// Wert der Lampe „Risiko je Trade“: das größte Risiko aus dem Stop gegen die Grenze, dazu der größte Verlust,
    /// wenn er über der Grenze liegt (auch er ist ein Verstoß). Ohne Risiko aus einem Stop steht ein solcher
    /// Verlust allein gegen die Grenze, sonst „kein Risiko aus einem Stop“; das gilt auch für einen Tag, an dem die
    /// Prüfung keinen Trade misst. Ein geplantes Risiko nennt die Lampe nicht, die Prüfung misst es nicht
    /// (Tim 27.12.2026, Doc 02 Nr. 107).
    static func risikowert(_ mass: Regelpruefung.Risikomass, grenze: Decimal, waehrung: String) -> String {
        let bis = Format.betrag(grenze, waehrung)
        let verlust = mass.verlust.flatMap { $0 > grenze ? Format.betrag($0, waehrung) : nil }
        guard let stop = mass.stopRisiko else {
            guard let verlust else { return String(localized: "kein Risiko aus einem Stop") }
            return String(localized: "größter Verlust \(verlust) von \(bis)")
        }
        let groesstes = Format.betrag(stop, waehrung)
        guard let verlust else { return String(localized: "größtes \(groesstes) von \(bis)") }
        return String(localized: "größtes \(groesstes) von \(bis), Verlust \(verlust)")
    }

    /// Offene Positionen und offenes Risiko jetzt (E6); die neue Position zählt mit, also ist die vierte bei
    /// Grenze 3 ein Verstoß.
    ///
    /// Beide Lampen zeigen den Stand von jetzt, im Wert wie im Status: Rot mit „Verstoß“ sind sie nur, solange die
    /// Prüfung den Verstoß an einer jetzt offenen Position meldet (`bezug.offeneVerstoesse`). Die Verstöße des
    /// Handelstags zählen hier nicht. Vorher färbte ein Einstieg, der um 10:00 die Grenze riss, die Lampe bis zum
    /// Tagesende rot, auch wenn um 12:00 alles zu war: „0 offen von 1 · Verstoß“. Der Verstoß bleibt in der Liste
    /// des Tages und im Tageskopf (fünfte ChatGPT-Prüfung 24.12.2026, F2; Tim 24.12.2026, Doc 02 Nr. 104).
    private static func offeneLampen(regeln: Handelsregeln, waehrung: String, bezug: Ampelbezug) -> [Ampellampe] {
        var lampen: [Ampellampe] = []
        let verstoss = String(localized: "Verstoß")
        let frei = String(localized: "frei")
        func hat(_ art: Regelverstoss.Art) -> Bool { bezug.offeneVerstoesse.contains { $0.art == art } }
        if let grenze = regeln.maxOffenePositionen {
            // Positionen wie in der Prüfung: `offene` führt je offenem Kauf einen Eintrag, zwei offene Käufe eines
            // Werts sind eine Position. Vorher stand hier „2 offen von 1“ und rot, wo der Kern keinen Verstoß sah
            // (ChatGPT-Prüfung 23.12.2026, D2).
            let anzahl = bezug.positionenOffen
            // Rot nur, wenn ein Einstieg die Grenze gerissen hat, wie beim offenen Risiko. Mehr Positionen als
            // erlaubt ohne einen solchen Einstieg gibt es durch Sparplan-Ausführungen und Gutschriften: Sie zählen
            // als offen, sind aber keine Einstiege (Doc 02 Nr. 88 und 98). Vorher stand dann „Verstoß“, obwohl die
            // Prüfung keinen meldet (vierte ChatGPT-Prüfung 24.12.2026, E1).
            let verletzt = hat(.offenePositionen)
            let stufe: Ampelstufe = verletzt ? .rot : anzahl >= grenze ? .gelb : .gruen
            let status = verletzt ? verstoss : anzahl > grenze ? String(localized: "über der Grenze")
                : stufe == .gelb ? String(localized: "Grenze erreicht") : frei
            lampen.append(Ampellampe(id: "offenePositionen", titel: String(localized: "Offene Positionen"),
                                     wert: String(localized: "\(anzahl) offen von \(grenze)"), status: status, stufe: stufe))
        }
        if let grenze = Handelsregeln.grenze(betrag: regeln.maxOffenesRisiko, prozent: regeln.maxOffenesRisikoProzent,
                                             stand: bezug.standHeute) {
            let summe = bezug.offenesRisiko
            let ohneRisiko = bezug.offeneOhneRisiko
            // Rot nur, wenn ein Einstieg die Grenze gerissen hat. Liegt die Summe erst jetzt über der Grenze von
            // heute (Kontostand gesunken, Grenze gesenkt), ist das eine Warnung und kein Verstoß (Befund 12,
            // Tim 22.12.2026).
            let verletzt = hat(.offenesRisiko)
            let stufe: Ampelstufe = verletzt ? .rot : summe >= grenze * 8 / 10 ? .gelb : .gruen
            let status = verletzt ? verstoss : summe > grenze ? String(localized: "über der Grenze von heute")
                : stufe == .gelb ? String(localized: "nah an der Grenze") : frei
            var wert = String(localized: "\(Format.betrag(summe, waehrung)) von \(Format.betrag(grenze, waehrung))")
            if ohneRisiko > 0 { wert += " · " + String(localized: "\(ohneRisiko) ohne Stop und Risiko") }
            lampen.append(Ampellampe(id: "offenesRisiko", titel: String(localized: "Offenes Risiko"), wert: wert,
                                     status: status, stufe: stufe))
        }
        return lampen
    }
}
