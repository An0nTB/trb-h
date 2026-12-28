import Charts
import SwiftUI
import TradingCore

/// Karten der Handelsregeln auf der Übersicht (P6; Doc 18 F1 und F10): Regel-Ampel des letzten Handelstags,
/// Disziplin-Kurve neben der Kapitalkurve, Stand der Prop-Firm-Challenge. Alle drei erscheinen nur, wenn
/// Regeln oder Setup-Grenzen gesetzt sind (`AppModell.regelnAktiv`); geprüft wird nach dem Import, nicht live (E3).

/// Ampelstufe einer Regel am Tagesende: frei, Grenze nah oder erreicht, Verstoß oder überschritten.
enum Ampelstufe {
    case gruen, gelb, rot
}

/// Eine Zeile der Regel-Ampel.
struct Ampellampe: Identifiable {
    let id: String
    let titel: String
    let wert: String
    let status: String
    let stufe: Ampelstufe

    /// Baut die Zeilen für einen Tagesstand: nur gesetzte Regeln, dazu Journal-Markierungen „nicht regeltreu“.
    /// Prozentgrenzen (E2) rechnen mit dem Kontostand aus `bezug`; Monat, Setups und offene Positionen (E3 bis E6)
    /// kommen aus `RegelAmpelErweitert.swift`.
    /// - Parameter trades: die Trades, an denen die Prüfung an diesem Tag das Risiko je Trade misst
    ///   (`AppModell.tradesJeTradeGeprueft`).
    static func lampen(regeln: Handelsregeln, stand: Regelpruefung.Tagesstand, verstoesse: [Regelverstoss],
                       trades: [Trade], waehrung: String, bezug: Ampelbezug = Ampelbezug()) -> [Ampellampe] {
        var lampen: [Ampellampe] = []
        func hat(_ art: Regelverstoss.Art) -> Bool { verstoesse.contains { $0.art == art } }
        let verstoss = String(localized: "Verstoß")
        let frei = String(localized: "frei")

        if let grenze = Handelsregeln.grenze(betrag: regeln.maxTagesverlust, prozent: regeln.maxTagesverlustProzent,
                                             stand: bezug.kontostand) {
            // Gemessen am Tiefststand des Tages wie die Prüfung: Ein späterer Gewinn hebt die Grenze nicht auf
            // (ChatGPT-Gegenprüfung 22.12.2026, Befund 06).
            let tief = min(stand.tiefststand, stand.netto)
            let verlust = max(0, -tief)
            let stufe: Ampelstufe = hat(.tagesverlust) || verlust >= grenze ? .rot : verlust >= grenze * 7 / 10 ? .gelb : .gruen
            let status = stufe == .rot ? (hat(.tagesverlust) ? verstoss : String(localized: "Grenze erreicht"))
                : stufe == .gelb ? String(localized: "nah an der Grenze") : frei
            lampen.append(Ampellampe(id: "tagesverlust", titel: String(localized: "Tagesverlust"),
                                     wert: verlustwert(netto: stand.netto, tief: tief, grenze: grenze, waehrung: waehrung),
                                     status: status, stufe: stufe))
        }
        if let grenze = regeln.maxTradesJeTag {
            let stufe: Ampelstufe = hat(.tradesJeTag) || stand.trades > grenze ? .rot : stand.trades == grenze ? .gelb : .gruen
            let status = stufe == .rot ? verstoss : stufe == .gelb ? String(localized: "Grenze erreicht") : frei
            lampen.append(Ampellampe(id: "tradesJeTag", titel: String(localized: "Trades am Tag"),
                                     wert: String(localized: "\(stand.trades) von \(grenze)"), status: status, stufe: stufe))
        }
        if let grenze = regeln.stoppNachVerlusten {
            let stufe: Ampelstufe = hat(.stoppNachVerlusten) ? .rot : stand.verlusteInFolge >= grenze ? .gelb : .gruen
            let status = stufe == .rot ? verstoss : stufe == .gelb ? String(localized: "Stopp erreicht") : frei
            lampen.append(Ampellampe(id: "verlusteInFolge", titel: String(localized: "Verluste in Folge"),
                                     wert: String(localized: "\(stand.verlusteInFolge) von \(grenze)"), status: status, stufe: stufe))
        }
        if let grenze = Handelsregeln.grenze(betrag: regeln.maxRisikoJeTrade, prozent: regeln.maxRisikoJeTradeProzent,
                                             stand: bezug.kontostand) {
            // Wert und Status aus denselben zwei Zahlen wie die Prüfung: Risiko aus dem Stop und Verlust
            // (`Regelpruefung.Risikomass`). Das geplante Risiko steht hier nicht mehr, es ist kein Verstoß je Trade
            // (Tim 27.12.2026, Doc 02 Nr. 107). Vorher: ohne Stop mit Standard-Risiko 150 bei Grenze 100 Gelb mit
            // „größtes 150 von 100“ ohne Verstoß; bei Stop-Risiko 50 und Verlust 130 Rot mit „größtes 50 von 100“.
            let mass = bezug.risikomass ?? Regelpruefung.Risikomass(trades)
            let stufe: Ampelstufe = hat(.risikoJeTrade) ? .rot
                : (mass.stopRisiko ?? 0) >= grenze * 8 / 10 ? .gelb : .gruen
            let status = stufe == .rot ? verstoss : stufe == .gelb ? String(localized: "nah an der Grenze") : frei
            lampen.append(Ampellampe(id: "risiko", titel: String(localized: "Risiko je Trade"),
                                     wert: risikowert(mass, grenze: grenze, waehrung: waehrung),
                                     status: status, stufe: stufe))
        }
        lampen += erweiterteLampen(regeln: regeln, verstoesse: verstoesse, waehrung: waehrung, bezug: bezug)
        let manuell = verstoesse.filter { $0.art == .manuell }.count
        if manuell > 0 {
            lampen.append(Ampellampe(id: "manuell", titel: String(localized: "Journal"),
                                     wert: String(localized: "\(manuell) als nicht regeltreu markiert"),
                                     status: verstoss, stufe: .rot))
        }
        return lampen
    }
}

/// Regel-Ampel: Stand des letzten Handelstags im gewählten Zeitraum je Regel. Ohne Handelstag im Zeitraum nur die
/// jetzt offenen Positionen (E6), damit deren Verstöße nicht erst mit dem ersten geschlossenen Trade sichtbar werden.
struct RegelAmpelKarte: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema

    var body: some View {
        // Die Karte zählt bis jetzt (Doc 02 Nr. 108 und 115). Sie zeichnet jede Minute neu, damit ein Eintrag zählt,
        // sobald seine Zeit da ist; Kopf, Verstöße und Lampen bekommen denselben Zeitpunkt.
        TimelineView(.periodic(from: .now, by: 60)) { kontext in
            karte(jetzt: kontext.date)
        }
    }

    @ViewBuilder private func karte(jetzt: Date) -> some View {
        if let ampel = inhalt(jetzt: jetzt), !ampel.lampen.isEmpty {
            Karte("Regel-Ampel") {
                Text(verbatim: ampel.kopf)
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
                ForEach(ampel.lampen) { lampe in
                    HStack(spacing: Abstand.raster * 2) {
                        Circle()
                            .fill(farbe(lampe.stufe))
                            .frame(width: 10, height: 10)
                        Text(verbatim: lampe.titel)
                            .foregroundStyle(thema.text)
                        Spacer()
                        Text(verbatim: lampe.wert)
                            .font(Schrift.tabelle)
                            .foregroundStyle(thema.textSchwach)
                        Text(verbatim: lampe.status)
                            .font(Schrift.beschriftung)
                            .foregroundStyle(farbe(lampe.stufe))
                            .frame(minWidth: 96, alignment: .trailing)
                    }
                }
                Text("Geprüft nach dem Import, nicht live. Regeln änderst du in den Einstellungen unter „Regeln“.")
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
            }
        }
    }

    /// Kopfzeile und Lampen: letzter Handelstag, sonst die offenen Positionen; `nil`, wenn es keins von beiden gibt.
    private func inhalt(jetzt: Date) -> (kopf: String, lampen: [Ampellampe])? {
        let waehrung = modell.waehrung
        if let stand = modell.tagesstand(jetzt: jetzt) {
            let amTag = modell.regelverstoesse(jetzt: jetzt).filter { $0.tag == stand.tag }
            let trades = modell.tradesJeTradeGeprueft(am: stand.tag, jetzt: jetzt)
            let lampen = Ampellampe.lampen(regeln: modell.regeln, stand: stand, verstoesse: amTag, trades: trades,
                                           waehrung: waehrung, bezug: modell.ampelbezug(stand, jetzt: jetzt))
            let betroffen = Set(amTag.map(\.trade)).count
            var kopf = String(localized: "Handelstag \(Format.datum(stand.tag)): \(stand.trades) Trades, \(Format.geld(stand.netto, waehrung)) netto, \(betroffen) mit Verstoß.")
            // Sparplan-Ausführungen und Gutschriften des Tages sind keine Einstiege (Doc 02 Nr. 88): Der Kopf sagt,
            // wie viele Käufe deshalb in der Zahl davor fehlen.
            if stand.ohneEinstieg > 0 {
                kopf += " " + String(localized: "Nicht als Einstieg gezählt: \(stand.ohneEinstieg) aus Sparplan oder Gutschrift.")
            }
            return (kopf, lampen)
        }
        let bezug = modell.ampelbezugOffen(jetzt: jetzt)
        guard bezug.positionenOffen > 0 else { return nil }
        let lampen = Ampellampe.positionslampen(regeln: modell.regeln, waehrung: waehrung, bezug: bezug)
        return (String(localized: "Noch kein Handelstag mit Trade im Zeitraum. Geprüft sind die \(bezug.positionenOffen) offenen Positionen."), lampen)
    }

    private func farbe(_ stufe: Ampelstufe) -> Color {
        switch stufe {
        case .gruen: thema.gewinn
        case .gelb: thema.warnung
        case .rot: thema.verlust
        }
    }
}

/// Kapitalkurve und Disziplin-Kurve nebeneinander am Mac, untereinander am iPhone.
struct Kurvenpaar<Links: View, Rechts: View>: View {
    private let links: () -> Links
    private let rechts: () -> Rechts

    init(@ViewBuilder links: @escaping () -> Links, @ViewBuilder rechts: @escaping () -> Rechts) {
        self.links = links
        self.rechts = rechts
    }

    var body: some View {
        #if os(macOS)
        HStack(alignment: .top, spacing: Abstand.kachelAbstand) {
            links()
            rechts()
        }
        #else
        VStack(spacing: Abstand.kachelAbstand) {
            links()
            rechts()
        }
        #endif
    }
}

/// Disziplin-Kurve (Vorbild Edgewonk „Tiltmeter“): je regeltreuem Trade +1, je Trade mit Verstoß −1.
struct DisziplinKarte: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema

    private struct Punkt: Identifiable {
        let id: Int
        let wert: Int
        let regeltreu: Bool
    }

    var body: some View {
        let disziplin = modell.disziplin
        let waehrung = modell.waehrung
        let daten = [Punkt(id: 0, wert: 0, regeltreu: true)]
            + disziplin.punkte.enumerated().map { Punkt(id: $0.offset + 1, wert: $0.element.wert, regeltreu: $0.element.regeltreu) }
        Karte("Disziplin-Kurve") {
            Chart(daten) { punkt in
                if punkt.id == 0 {
                    RuleMark(y: .value("Null", 0))
                        .foregroundStyle(thema.linie)
                }
                LineMark(x: .value("Trade", punkt.id), y: .value("Disziplin", punkt.wert))
                    .foregroundStyle(thema.akzent)
                    .lineStyle(StrokeStyle(lineWidth: Diagramm.linie))
                if !punkt.regeltreu {
                    PointMark(x: .value("Trade", punkt.id), y: .value("Disziplin", punkt.wert))
                        .foregroundStyle(thema.verlust)
                        .symbolSize(Diagramm.marker * Diagramm.marker / 2)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(thema.linie)
                    AxisValueLabel().foregroundStyle(thema.textSchwach)
                }
            }
            .frame(height: 160)
            HStack(spacing: Abstand.raster * 2) {
                Kapsel(text: String(localized: "\(disziplin.regeltreu) regeltreu"))
                Kapsel(text: String(localized: "\(disziplin.verletzt) mit Verstoß"), betont: disziplin.verletzt > 0)
                if let quote = disziplin.quote {
                    Kapsel(text: String(localized: "\(Format.prozent(quote)) regeltreu"))
                }
            }
            Text("Netto regeltreu \(Format.geld(disziplin.nettoRegeltreu, waehrung)), mit Regelbruch \(Format.geld(disziplin.nettoVerletzt, waehrung)). Rote Punkte sind Trades mit Verstoß gegen eigene oder Prop-Firm-Regeln; gezählt im gewählten Zeitraum.")
                .font(Schrift.beschriftung)
                .foregroundStyle(thema.textSchwach)
            if !disziplin.genugDaten {
                StichprobenHinweis(anzahl: disziplin.punkte.count)
            }
        }
    }
}

/// Stand der Prop-Firm-Challenge über alle Trades des Kontos: Gewinnziel, Abstand zur Gesamtgrenze, Handelstage,
/// Konsistenz, Verstöße. Tagesverlust und Gesamtgrenze sind eine Näherung auf Schlusssalden (Stand-Doc 21).
struct ChallengeKarte: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema

    var body: some View {
        if let regeln = modell.regeln.propFirm, let ergebnis = modell.propFirmErgebnis {
            let waehrung = modell.waehrung
            let netto = ergebnis.saldo - regeln.startkapital
            let ungeprueft = modell.propFirmUngeprueft
            let ohneKurs = modell.propFirmOhneKurs
            let stand = Self.stand(ergebnis, ungeprueft: ungeprueft)
            Karte(verbatim: regeln.name) {
                HStack(alignment: .firstTextBaseline, spacing: Abstand.raster * 2) {
                    Text(verbatim: Format.betrag(ergebnis.saldo, waehrung))
                        .font(Schrift.zahlGross)
                        .foregroundStyle(thema.text)
                    Text("Saldo nach Schlusskursen, Start \(Format.betrag(regeln.startkapital, waehrung)), \(Format.geld(netto, waehrung))")
                        .font(Schrift.beschriftung)
                        .foregroundStyle(thema.textSchwach)
                    Spacer()
                    Text(verbatim: statusText(stand))
                        .font(Schrift.beschriftung)
                        .foregroundStyle(statusFarbe(stand))
                }
                if let ziel = regeln.gewinnziel {
                    Fortschrittsbalken(titel: "Gewinnziel", anteil: Format.double(netto / ziel),
                                       text: "\(Format.geld(netto, waehrung)) von +\(Format.betrag(ziel, waehrung))",
                                       farbe: netto >= ziel ? thema.gewinn : thema.akzent)
                }
                if let grenze = ergebnis.gesamtverlustGrenze, let maxVerlust = regeln.maxGesamtverlust {
                    let puffer = ergebnis.saldo - grenze
                    Fortschrittsbalken(titel: "Abstand zur Gesamtgrenze", anteil: Format.double(puffer / maxVerlust),
                                       text: String(localized: "\(Format.betrag(puffer, waehrung)) bis \(Format.betrag(grenze, waehrung))"),
                                       farbe: puffer <= maxVerlust * 3 / 10 ? thema.verlust : thema.akzent)
                }
                HStack(spacing: Abstand.raster * 2) {
                    Kapsel(text: handelstageText(ergebnis, regeln))
                    if let anteil = ergebnis.konsistenzAnteil {
                        Kapsel(text: konsistenzText(anteil, regeln), betont: regeln.konsistenzMaxAnteil.map { anteil > $0 } ?? false)
                    }
                    if !ungeprueft {
                        Kapsel(text: String(localized: "\(ergebnis.verstoesse.count) Verstöße"), betont: !ergebnis.verstoesse.isEmpty)
                    }
                }
                if !ergebnis.verstoesse.isEmpty {
                    Text(verbatim: verstoesseText(ergebnis.verstoesse))
                        .font(Schrift.beschriftung)
                        .foregroundStyle(thema.verlust)
                }
                if ohneKurs > 0 {
                    Text("\(ohneKurs) Trades ohne EZB-Kurs am Schlusstag sind nicht geprüft; ihre Ergebnisse fehlen im Saldo.")
                        .font(Schrift.beschriftung)
                        .foregroundStyle(thema.warnung)
                }
                Text(verbatim: Self.naeherungstext(ohneKurs: ohneKurs, tageswechsel: tageswechsel(regeln)))
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
            }
        }
    }

    /// Satz unter der Karte zur Näherung auf Schlusssalden. Fehlen Trades ohne EZB-Kurs im Saldo, ist auch ein
    /// gemeldeter Verstoß nicht sicher: Ein Gewinn ohne Kurs davor hätte den Saldo gehoben. Vorher stand unter dem
    /// Hinweis auf die ungeprüften Trades „Ein gemeldeter Verstoß ist sicher“ (siebte ChatGPT-Prüfung 28.12.2026,
    /// H25).
    /// - Parameters:
    ///   - ohneKurs: Trades des Kontos ohne EZB-Kurs am Schlusstag (`AppModell.propFirmOhneKurs`).
    ///   - tageswechsel: Uhrzeit und Zeitzone des Handelstags der Firma, wie die Karte sie nennt.
    static func naeherungstext(ohneKurs: Int, tageswechsel: String) -> String {
        if ohneKurs > 0 {
            return String(localized: "Näherung: Tagesverlust und Gesamtgrenze sind auf Schlusssalden geprüft, ohne Equity zwischen den Trades. Mit den fehlenden Ergebnissen kann ein Verstoß an Tagesverlust oder Gesamtgrenze entfallen oder dazukommen. Handelstag der Firma ab \(tageswechsel).")
        }
        return String(localized: "Näherung: Tagesverlust und Gesamtgrenze sind auf Schlusssalden geprüft, ohne Equity zwischen den Trades. Ein gemeldeter Verstoß ist sicher, ein fehlender nicht. Handelstag der Firma ab \(tageswechsel).")
    }

    /// Urteil in der Kopfzeile der Karte.
    enum Stand: Equatable { case bestanden, laeuft, verstoss, ohneVerstoss, nichtGeprueft }

    /// - Parameter ungeprueft: Kein Trade des Kontos ließ sich prüfen, weil allen der EZB-Kurs am Schlusstag fehlt
    ///   (`AppModell.propFirmUngeprueft`). Dann gibt es kein Urteil. Vorher stand dort „Ohne Verstoß“ oder „Läuft“
    ///   über einer Prüfung ohne einen einzigen Trade; die Erweiterung sagt in dem Fall „nicht geprüft“ (sechste
    ///   ChatGPT-Prüfung 27.12.2026, G14).
    static func stand(_ ergebnis: PropFirmPruefung.Ergebnis, ungeprueft: Bool) -> Stand {
        if !ergebnis.verstoesse.isEmpty { return .verstoss }
        if ungeprueft { return .nichtGeprueft }
        switch ergebnis.bestanden {
        case .some(true): return .bestanden
        case .some(false): return .laeuft
        case .none: return .ohneVerstoss
        }
    }

    private func statusText(_ stand: Stand) -> String {
        switch stand {
        case .bestanden: String(localized: "Bestanden")
        case .laeuft: String(localized: "Läuft")
        case .verstoss: String(localized: "Verstoß")
        case .ohneVerstoss: String(localized: "Ohne Verstoß")
        case .nichtGeprueft: String(localized: "Nicht geprüft")
        }
    }

    private func statusFarbe(_ stand: Stand) -> Color {
        switch stand {
        case .verstoss: thema.verlust
        case .bestanden: thema.gewinn
        case .nichtGeprueft: thema.warnung
        case .laeuft, .ohneVerstoss: thema.akzent
        }
    }

    private func handelstageText(_ ergebnis: PropFirmPruefung.Ergebnis, _ regeln: PropFirmRegeln) -> String {
        if let mindestens = regeln.mindestHandelstage {
            return String(localized: "\(ergebnis.handelstage) von \(mindestens) Handelstagen")
        }
        return String(localized: "\(ergebnis.handelstage) Handelstage")
    }

    private func konsistenzText(_ anteil: Decimal, _ regeln: PropFirmRegeln) -> String {
        if let grenze = regeln.konsistenzMaxAnteil {
            return String(localized: "Bester Tag \(Format.prozent(anteil)), erlaubt \(Format.prozent(grenze))")
        }
        return String(localized: "Bester Tag \(Format.prozent(anteil))")
    }

    private func verstoesseText(_ verstoesse: [PropFirmPruefung.Verstoss]) -> String {
        let jeArt = Dictionary(grouping: verstoesse, by: \.art)
        return PropFirmPruefung.Art.allCases.compactMap { art in
            jeArt[art].map { "\(art.titel) \($0.count)" }
        }.joined(separator: " · ")
    }

    private func tageswechsel(_ regeln: PropFirmRegeln) -> String {
        let m = max(0, min(regeln.tageswechselMinuten, 24 * 60 - 1))
        return String(format: "%02ld:%02ld", m / 60, m % 60) + " " + regeln.zeitzone
    }
}

/// Tagesverlust-Balken der Prop-Firm (Doc 18 F10, Stand-Doc 35): je Handelstag der Firma der realisierte Verbrauch
/// der Tagesgrenze in Prozent, Linie bei 100 %. Nur Tage mit geschlossenen Trades; offene Verluste fehlen.
struct TagesverlustKarte: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema

    private struct Balkentag: Identifiable {
        let id: Date
        let prozent: Double
        let verbraucht: Decimal
        let verletzt: Bool
    }

    /// Höchstens so viele Handelstage im Balken, die jüngsten zuletzt.
    private static let tageImBalken = 20

    var body: some View {
        if let regeln = modell.regeln.propFirm, let grenze = regeln.maxTagesverlust, let ergebnis = modell.propFirmErgebnis {
            let waehrung = modell.waehrung
            let tage = Self.tage(ergebnis.tage)
            Karte("Tagesverlust je Handelstag") {
                if tage.isEmpty {
                    Text("Noch kein Handelstag mit geschlossenen Trades.")
                        .font(Schrift.beschriftung)
                        .foregroundStyle(thema.textSchwach)
                } else {
                    balken(tage)
                    HStack(spacing: Abstand.raster * 2) {
                        if let heute = tage.last {
                            // Der letzte Balken ist der letzte Handelstag mit geschlossenem Trade, nicht zwingend heute (K6, Doc 36).
                            Kapsel(text: String(localized: "\(Format.datum(heute.id)): \(Format.betrag(heute.verbraucht, waehrung)) von \(Format.betrag(grenze, waehrung)) (\(Format.prozent(Decimal(heute.prozent) / 100)))"),
                                   betont: heute.verletzt)
                        }
                        let verletzt = tage.filter(\.verletzt).count
                        Kapsel(text: verletzt == 0 ? String(localized: "kein Tag über der Grenze")
                                                   : String(localized: "\(verletzt) Tage über der Grenze"),
                               betont: verletzt > 0)
                    }
                }
                Text("Verbrauch am tiefsten realisierten Saldo des Tages gegen die Tagesgrenze \(regeln.name); Tage ohne geschlossenen Trade fehlen, offene Verluste auch (Näherung wie in der Challenge-Karte). Höchstens \(Self.tageImBalken) Tage.")
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
            }
        }
    }

    private static func tage(_ staende: [PropFirmPruefung.Tagesstand]) -> [Balkentag] {
        staende.suffix(tageImBalken).compactMap { stand in
            guard let anteil = stand.anteilTagesverlust else { return nil }
            // Mittag des Firmen-Handelstags statt seines Beginns: Beschriftung und Tagesraster laufen in Nutzerzeit,
            // am Tagesanfang rutscht der Tag bei versetzter Zeitzone sonst um einen zurück (Zweiter Gegencheck X8).
            return Balkentag(id: stand.tag.addingTimeInterval(12 * 60 * 60), prozent: Format.double(anteil * 100),
                             verbraucht: stand.verbraucht, verletzt: anteil > 1)
        }
    }

    private func balken(_ tage: [Balkentag]) -> some View {
        Chart(tage) { tag in
            BarMark(x: .value("Tag", tag.id, unit: .day), y: .value("Verbrauch", tag.prozent))
                .foregroundStyle(farbe(tag))
                .cornerRadius(Diagramm.balkenEndeRadius)
            RuleMark(y: .value("Grenze", 100.0))
                .foregroundStyle(thema.verlust)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .chartYScale(domain: 0...max(110, (tage.map(\.prozent).max() ?? 0) * 1.1))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(thema.textSchwach)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 50.0, 100.0]) { wert in
                AxisGridLine().foregroundStyle(thema.linie)
                AxisValueLabel {
                    if let zahl = wert.as(Double.self) {
                        Text(verbatim: "\(Int(zahl)) %")
                    }
                }
                .foregroundStyle(thema.textSchwach)
            }
        }
        .frame(height: 140)
    }

    private func farbe(_ tag: Balkentag) -> Color {
        if tag.verletzt { return thema.verlust }
        return tag.prozent >= 70 ? thema.akzent : thema.gewinn
    }
}

/// Schmaler Balken mit Beschriftung links und Wert rechts; `anteil` wird auf 0 bis 1 begrenzt.
struct Fortschrittsbalken: View {
    let titel: LocalizedStringKey
    let anteil: Double
    let text: String
    let farbe: Color
    @Environment(\.thema) private var thema

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.raster) {
            HStack {
                Text(titel)
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
                Spacer()
                Text(verbatim: text)
                    .font(Schrift.beschriftung)
                    .monospacedDigit()
                    .foregroundStyle(thema.text)
            }
            GeometryReader { geometrie in
                ZStack(alignment: .leading) {
                    Capsule().fill(thema.flaeche2)
                    Capsule()
                        .fill(farbe)
                        .frame(width: geometrie.size.width * min(max(anteil, 0), 1))
                }
            }
            .frame(height: 8)
        }
    }
}

extension PropFirmPruefung.Art {
    var titel: String {
        switch self {
        case .tagesverlust: String(localized: "Tagesverlust")
        case .gesamtverlust: String(localized: "Gesamtgrenze")
        case .haltenUeberTageswechsel: String(localized: "Halten über den Tageswechsel")
        case .haltenUeberWochenende: String(localized: "Halten übers Wochenende")
        case .lotsJeTrade: String(localized: "Lots je Trade")
        case .ohneStop: String(localized: "Ohne Stop")
        }
    }
}
