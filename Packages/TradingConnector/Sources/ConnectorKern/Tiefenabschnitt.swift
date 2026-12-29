import Foundation
import TradingCore

/// Werkzeug `hole_tiefenanalyse`: dieselben Rechnungen wie die Seite „Auswertung“ der App (`Tiefenanalyse`,
/// `RKennzahlen`, `Leistungsscore`, `BestExitAuswertung`), damit Claude dieselben Zahlen sieht (Doc 02 Nr. 65).
/// Beträge in Kontowährung nach dem Währungsangleich wie `hole_auswertung`.
extension Ausgabe {
    public static func tiefenanalyse(_ anfrage: Anfrage) -> String {
        let b = anfrage.bericht()
        let a = b.auswertung
        let zone = anfrage.zeitzone
        let trades = a.trades
        var t = ["# Henry · Tiefenanalyse \(Format.zeitraum(a.zeitraum, zone))", kopf(anfrage)]
        if let hinweis = anfrage.vorgabe { t.append(hinweis) }
        guard !trades.isEmpty else {
            // Fehlt allen Trades des Zeitraums der EZB-Kurs, nennt der Satz die Kurslücke, und Best-Exit rechnet sie
            // in R wie die App (achte ChatGPT-Prüfung 29.12.2026, Nebenbeobachtung zu I11 und I2).
            t.append(anfrage.keineTradesSatz)
            t.append(contentsOf: anfrage.bestExitAbschnittFuerR(trades))
            return t.joined(separator: "\n")
        }
        t.append(contentsOf: rAbschnitt(anfrage, trades))
        t.append(contentsOf: heatmapAbschnitt(trades, zone))
        t.append(contentsOf: staerkenAbschnitt(anfrage, trades))
        t.append(contentsOf: anfrage.setuppruefungAbschnitt())
        t.append(contentsOf: musterkostenAbschnitt(a))
        t.append(contentsOf: drawdownAbschnitt(trades, zone))
        t.append(contentsOf: scoreAbschnitt(anfrage, b))
        t.append(contentsOf: anfrage.bestExitAbschnittFuerR(trades))

        t.append("\n## Datenlage")
        let k = a.kennzahlen
        t.append(k.genugDaten ? "- \(k.anzahl) Trades: ab 30 belastbar, Gruppen darunter nur beschreiben."
                              : "- Nur \(k.anzahl) Trades (unter 30): nur beschreiben, nicht folgern.")
        // Die Stunde braucht nur den Einstieg, die Haltedauer beide Seiten (`Trade.einstiegOhneUhrzeit`).
        let ohneUhrzeit = trades.filter(\.nurDatum).count
        let ohneStunde = trades.filter { $0.einstiegOhneUhrzeit(im: anfrage.kalender) }.count
        if ohneUhrzeit > 0, ohneStunde == ohneUhrzeit {
            t.append("- \(ohneUhrzeit) Trades nur mit Datum: fehlen bei Wochentag × Stunde, Stunde und Haltedauer.")
        } else if ohneUhrzeit > 0 {
            t.append("- \(ohneUhrzeit) Trades ohne Uhrzeit an Kauf oder Schluss: fehlen bei der Haltedauer"
                + (ohneStunde > 0 ? "; \(ohneStunde) davon ohne Uhrzeit des Einstiegs fehlen auch bei Wochentag × "
                    + "Stunde und Stunde." : ". Die Uhrzeit des Einstiegs ist bei allen bekannt."))
        }
        t.append("- Die App zeigt dieselben Rechnungen auf der Seite „Auswertung“; Trades einer Gruppe über hole_trades "
            + "mit ticket.")
        t.append("\n" + Rezept.tiefenText)
        if anfrage.export.personaTon { t.append(Rezept.personaRegel) }
        return t.joined(separator: "\n")
    }

    /// Was „angenommen“ an einem R heißt; derselbe Satz in der Tiefenanalyse und bei den eigenen Trades eines Werts.
    static let angenommenSatz = "Angenommen heißt: ohne Risiko aus einem Stop, R aus dem in der App eingetragenen "
        + "geplanten Risiko."

    /// R-Kennzahlen (`RKennzahlen`); R aus dem Stop oder, wenn er kein Risiko ergibt, aus dem geplanten Risiko
    /// (angenommen). In fremder Währung fehlt der Plan in der Antwort (`Anfrage.lies`); der Abschnitt sagt das, statt
    /// ihn zu verneinen (fünfte ChatGPT-Prüfung 24.12.2026, F16).
    static func rAbschnitt(_ anfrage: Anfrage, _ trades: [Trade]) -> [String] {
        let r = RKennzahlen(trades: trades)
        var t = ["\n## Ergebnis in R"]
        guard r.anzahlMitR > 0 else {
            t.append(anfrage.inKontowaehrung
                ? "Kein Trade mit R: weder ein Risiko aus einem Stop noch ein geplantes Risiko."
                : "Kein Trade mit R: kein Risiko aus einem Stop. " + planFehlt(anfrage))
            return t
        }
        let angenommen = trades.filter(\.risikoAngenommen).count
        let mitR = "\(r.anzahlMitR) von \(trades.count)" + (angenommen > 0 ? ", davon \(angenommen) angenommen" : "")
        t.append(Format.tabelle(["Kennzahl", "Wert"], [
            ["Trades mit R", mitR],
            ["Ø Gewinn / Ø Verlust", "\(Format.r(r.durchschnittGewinnR)) / \(Format.r(r.durchschnittVerlustR))"],
            ["Erwartungswert", Format.r(r.erwartungswertR)],
            ["Größter Verlust", Format.r(r.groessterVerlustR)],
            ["Verluste über 1 R", "\(r.verlusteUeber1R) (\(Format.prozent(r.anteilVerlusteUeber1R)) der Verlierer mit R)"],
        ]))
        if angenommen > 0 { t.append(angenommenSatz) }
        // Nur wenn einem Trade R fehlt: Bei „30 von 30“ gäbe es nichts zu erklären.
        if !anfrage.inKontowaehrung, r.anzahlMitR < trades.count {
            t.append("Trades ohne Risiko aus einem Stop haben hier kein R: " + planFehlt(anfrage))
        }
        return t
    }

    /// Beste und schlechteste Felder Wochentag × Stunde der Eröffnung (`Tiefenanalyse.heatmap`), nur belastbare.
    static func heatmapAbschnitt(_ trades: [Trade], _ zone: TimeZone) -> [String] {
        let karte = Tiefenanalyse.heatmap(trades, zeitzone: zone)
        var t = ["\n## Wochentag × Stunde der Eröffnung (Felder ab \(karte.mindestanzahl) Trades)"]
        let belastbar = karte.zellen.filter(\.belastbar)
        // Bei gleichem Netto früherer Wochentag und frühere Stunde zuerst.
        func vorher(_ x: Tiefenanalyse.HeatmapZelle, _ y: Tiefenanalyse.HeatmapZelle, absteigend: Bool) -> Bool {
            if x.netto != y.netto { return absteigend ? x.netto > y.netto : x.netto < y.netto }
            return (x.wochentag, x.stunde) < (y.wochentag, y.stunde)
        }
        let beste = belastbar.filter { $0.netto > 0 }.sorted { vorher($0, $1, absteigend: true) }
        let schlechteste = belastbar.filter { $0.netto < 0 }.sorted { vorher($0, $1, absteigend: false) }
        if beste.isEmpty && schlechteste.isEmpty {
            t.append("Kein Feld mit mindestens \(karte.mindestanzahl) Trades und Netto ungleich 0 "
                + "(\(karte.zellen.count) Felder mit Trades).")
        } else {
            func zeile(_ zelle: Tiefenanalyse.HeatmapZelle, _ art: String) -> [String] {
                ["\(gruppenname(String(zelle.wochentag), .wochentag)) \(zelle.stunde) Uhr", art, "\(zelle.anzahl)",
                 Format.zahl(zelle.netto), Format.prozent(zelle.trefferquote), Format.r(zelle.durchschnittR)]
            }
            let zeilen: [[String]] = beste.prefix(3).map { zeile($0, "stark") }
                + schlechteste.prefix(3).map { zeile($0, "schwach") }
            t.append(Format.tabelle(["Feld", "Art", "Trades", "Netto", "Treffer", "Ø R"], zeilen))
            t.append("\(belastbar.count) von \(karte.zellen.count) Feldern mit Trades haben mindestens "
                + "\(karte.mindestanzahl) Trades.")
        }
        if karte.ohneUhrzeit > 0 { t.append("\(karte.ohneUhrzeit) Trades ohne Uhrzeit fehlen hier.") }
        return t
    }

    /// Stärkste und schwächste Gruppen (`Tiefenanalyse.staerkenUndSchwaechen`), Setup aus dem Journal.
    static func staerkenAbschnitt(_ anfrage: Anfrage, _ trades: [Trade]) -> [String] {
        // Ein Name je Setup wie in der App (`Setupnamen`): „Ausbruch“ und „ausbruch“ sind eine Gruppe.
        let namen = anfrage.setupnamen
        var setups: [Trade.ID: String] = [:]
        for trade in trades {
            if let setup = namen.name(anfrage.journal(trade)?.setup) { setups[trade.id] = setup }
        }
        let s = Tiefenanalyse.staerkenUndSchwaechen(trades, zeitzone: anfrage.zeitzone, setups: setups)
        var t = ["\n## Stärken und Schwächen (Gruppen ab \(s.mindestanzahl) Trades)"]
        guard !s.staerkste.isEmpty || !s.schwaechste.isEmpty else {
            t.append("Keine Gruppe mit mindestens \(s.mindestanzahl) Trades und Netto ungleich 0.")
            return t
        }
        // Setups heißen wie in jeder Tabelle der Erweiterung, auch wenn zwei gekürzt gleich hießen (`Setupanzeige`).
        let anzeige = anfrage.setupanzeige
        func zeile(_ g: Tiefenanalyse.Gruppenbefund, _ art: String) -> [String] {
            [merkmalname(g.dimension), gruppenname(g, setups: anzeige), art, "\(g.anzahl)", Format.zahl(g.netto),
             Format.prozent(g.trefferquote), Format.r(g.durchschnittR)]
        }
        let zeilen: [[String]] = s.staerkste.map { zeile($0, "stark") } + s.schwaechste.map { zeile($0, "schwach") }
        t.append(Format.tabelle(["Merkmal", "Gruppe", "Art", "Trades", "Netto", "Treffer", "Ø R"], zeilen))
        let gezeigt = (s.staerkste + s.schwaechste).filter { $0.dimension == .setup }
        if let hinweis = anzeige.hinweis(gezeigt.map { gruppenname($0, setups: anzeige) }) { t.append(hinweis) }
        t.append("Merkmale: Wochentag, Stunde der Eröffnung, Haltedauer, Symbol, Schlussmonat"
            + (setups.isEmpty ? "; Setup fehlt, weil im Journal keins eingetragen ist." : ", Setup (Journal)."))
        return t
    }

    static func merkmalname(_ d: Tiefenanalyse.Gruppendimension) -> String {
        switch d {
        case .wochentag: "Wochentag"
        case .stunde: "Stunde"
        case .haltedauer: "Haltedauer"
        case .symbol: "Symbol"
        case .setup: "Setup"
        case .monat: "Monat"
        }
    }

    static func gruppenname(_ g: Tiefenanalyse.Gruppenbefund, setups: Setupanzeige) -> String {
        switch g.dimension {
        case .wochentag: gruppenname(g.schluessel, .wochentag)
        case .stunde: gruppenname(g.schluessel, .stunde)
        case .haltedauer: gruppenname(g.schluessel, .haltedauer)
        case .symbol, .monat: g.schluessel
        // Die Trades ohne Setup heißen wie in jeder Gruppierung der Erweiterung: „ohne Angabe“.
        case .setup:
            setups.name(g.schluessel == Tiefenanalyse.Gruppenbefund.ohneSetup ? nil : g.schluessel)
        }
    }

    /// Was die Fehlermuster gekostet haben (`Tiefenanalyse.fehlermusterKosten`), teuerstes zuerst.
    static func musterkostenAbschnitt(_ a: Auswertung) -> [String] {
        let kosten = Tiefenanalyse.fehlermusterKosten(a)
        var t = ["\n## Kosten der Fehlermuster"]
        guard !kosten.isEmpty else {
            t.append("Kein Fehlermuster mit Treffern im Zeitraum.")
            return t
        }
        let zeilen: [[String]] = kosten.map { k in
            [k.muster.bezeichnung + (k.istRegelbruch ? " (Regelbruch)" : ""), "\(k.anzahl)", Format.zahl(k.netto),
             "\(Format.r(k.summeR)) (\(k.anzahlMitR))", Format.zahl(k.nettoOhne)]
        }
        t.append(Format.tabelle(["Muster", "Trades", "Netto", "Summe R (Trades mit R)", "Netto ohne diese"], zeilen))
        t.append("„Netto ohne diese“ nur bei Regelbrüchen: das Ergebnis des Zeitraums ohne diese Trades. "
            + "Ein Trade kann mehreren Mustern angehören; die Zeilen nicht addieren.")
        return t
    }

    /// Größter Rückgang vom Hoch und längste Serien (`Tiefenanalyse.drawdown`), ab Kontostand 0 im Zeitraum.
    static func drawdownAbschnitt(_ trades: [Trade], _ zone: TimeZone) -> [String] {
        let d = Tiefenanalyse.drawdown(trades, zeitzone: zone)
        var t = ["\n## Rückgang und Serien"]
        if d.maxDrawdown > 0, let tief = d.tiefpunkt {
            // Mit dem Vorzeichen der App („Rückgang und Serien“ zeigt −30), wie der Max. Drawdown im Überblick.
            var zeile = "Größter Rückgang \(Format.zahl(-d.maxDrawdown))"
            zeile += d.hochVorMaxDrawdown.map { " vom Hoch am \(Format.datum($0, zone, mitZeit: false))" }
                ?? " vom Start des Zeitraums"
            zeile += " bis zum Tiefpunkt am \(Format.datum(tief, zone, mitZeit: false)); "
            if let erholt = d.erholt {
                zeile += "wieder erreicht am \(Format.datum(erholt, zone, mitZeit: false)), "
                    + "\(Format.dauer(d.dauerBisErholung)) nach dem Tiefpunkt."
            } else {
                zeile += "bis Ende des Zeitraums nicht wieder erreicht."
            }
            t.append(zeile)
        } else {
            t.append("Kein Rückgang vom Hoch im Zeitraum.")
        }
        func serie(_ s: Tiefenanalyse.Serie, _ name: String) -> String {
            guard s.anzahl > 0, let von = s.von, let bis = s.bis else { return "keine \(name)" }
            return "\(s.anzahl) \(name), zusammen \(Format.zahl(s.summe)) (\(Format.datum(von, zone, mitZeit: false)) "
                + "bis \(Format.datum(bis, zone, mitZeit: false)))"
        }
        t.append("Längste Serien: \(serie(d.laengsteVerlustserie, "Verluste")); "
            + "\(serie(d.laengsteGewinnserie, "Gewinne")).")
        return t
    }

    /// Leistungsscore 0 bis 100 (`Leistungsscore`). Regeltreue nur, wenn es Regeln oder Journalangaben dazu gibt;
    /// sonst wäre jeder Trade „regeltreu“ und der Score zu gut. Regeln sind auch die Grenzen der Playbookkarten
    /// (`Setup.hatRegelgrenze`), wie im Regelabschnitt und in der App: Sonst meldete dieselbe Antwort Verstöße
    /// gegen eine Setup-Grenze und rechnete den Score, als gäbe es keine Regeln (ChatGPT-Nachprüfung ab29cd3, N3).
    /// Ob es etwas zu messen gibt, entscheidet der Kern für App und Erweiterung gleich (`Leistungsscore.regeltreue`,
    /// `Regelpruefung.regelnAktiv`): nur geltende Karten, Journalangaben an allen Trades der Disziplin-Kurve, auch
    /// an denen ohne Wechselkurs (dritte ChatGPT-Prüfung 23.12.2026, D15 und D16).
    /// Gerechnet mit den Richtwerten der App: den geänderten aus dem Export, sonst der Vorgabe des Kerns; die
    /// Tabelle nennt sie je Teil (Doc 02 Nr. 78).
    /// Zeigt die Antwort eine fremde Währung (`waehrung`), rechnet auch der Score in ihr: Seine Rohwerte sind die
    /// Kennzahlen derselben Antwort. Der Score der App rechnet in Kontowährung über alle Trades; der Abschnitt nennt
    /// deshalb die Währung und den Unterschied (ChatGPT-Prüfung 23.12.2026, D14).
    static func scoreAbschnitt(_ anfrage: Anfrage, _ b: Zeitraumbericht) -> [String] {
        let trades = b.auswertung.trades
        let mitRegeln = Regelpruefung.regelnAktiv(anfrage.konto.regeln, playbook: anfrage.playbookRegeln)
        let regeltreue = Leistungsscore.regeltreue(b.disziplin, regelnAktiv: mitRegeln) {
            anfrage.konto.journal[$0]?.regeltreue != nil
        }
        var t = ["\n## Leistungsscore (0 bis 100)"]
        guard let score = Leistungsscore(trades: trades, zeitzone: anfrage.zeitzone, regeltreue: regeltreue,
                                         richtwerte: anfrage.export.wirksameScoreRichtwerte) else {
            t.append("Kein Score: erst ab \(Leistungsscore.mindestanzahl) Trades im Zeitraum (hier \(trades.count)).")
            return t
        }
        t.append("Gesamt \(Format.zahl(score.gesamt, stellen: 0)) aus \(score.anzahl) Trades.")
        let zeilen: [[String]] = score.komponenten.map { k in
            [teilname(k.komponente), rohwert(k), Format.zahl(k.wert, stellen: 0), Format.prozent(k.gewicht),
             richtwerte(k.komponente, score.richtwerte)]
        }
        t.append(Format.tabelle(["Teil", "Rohwert", "Punkte", "Gewicht", "Richtwerte (Rohwert → Punkte)"], zeilen))
        var hinweis = score.eigeneRichtwerte
            ? "Richtwerte vom Nutzer in der App geändert, nicht belegt; "
            : "Richtwerte sind die Vorgabe der App, nicht belegt, in der App änderbar; "
        hinweis += "dazwischen linear, außerhalb gekappt. Beschreibt den Zeitraum, keine Prognose."
        // Die Teilantwort zählt nur ihre Trades: Eine Journalangabe an einem Trade, den sie nicht zeigt, gibt es
        // im Konto trotzdem, und der Abschnitt „Eigene Handelsregeln“ nennt ihn.
        if regeltreue == nil {
            hinweis += " Ohne Regeltreue: keine Handelsregeln und keine Journalangabe dazu"
                + (anfrage.teilantwort ? " an den Trades dieser Antwort." : ".")
        }
        t.append(hinweis)
        // Gilt nur eine Betragsgrenze und fehlt der Kurs, ist kein Trade messbar; die Regeltreue stünde ohne den
        // Satz als geprüft da. Gezählt sind nur Trades der Disziplin-Kurve: Einen Trade, dessen Einstieg zum Stand
        // des Exports noch nicht gekommen ist, zählt die Regeltreue nicht (achte ChatGPT-Prüfung 29.12.2026, I4).
        let inDerKurve = Set(b.disziplin.punkte.map(\.trade))
        let ohneKurs = anfrage.ohneKursGezeigt(trades).filter { inDerKurve.contains($0.id) }.count
        if regeltreue != nil, ohneKurs > 0 {
            t.append("\(ohneKurs) Trades dieser Antwort ohne EZB-Kurs am Schlusstag sind an Betragsgrenzen nicht "
                + "geprüft; die Regeltreue zählt sie wie in der App als regeltreu, solange sie keine andere Regel "
                + "verletzen.")
        }
        if !anfrage.inKontowaehrung {
            t.append("Gerechnet in \(anfrage.konto.waehrung), der Währung dieser Antwort, nur mit ihren Trades. Die App "
                + "rechnet den Score in der Kontowährung \(anfrage.kontowaehrung) über alle Trades: Payoff, Profitfaktor "
                + "und Rückgang und damit die Punkte können dort anders sein.")
        }
        return t
    }

    static func teilname(_ k: Leistungsscore.Komponente) -> String {
        switch k {
        case .trefferquote: "Trefferquote"
        case .payoff: "Payoff"
        case .profitfaktor: "Profitfaktor"
        case .bestaendigkeit: "Beständigkeit (profitable Tage)"
        case .drawdown: "Rückgang (Anteil der Gewinne)"
        case .regeltreue: "Regeltreue"
        }
    }

    static func rohwert(_ k: Leistungsscore.Komponentenwert) -> String {
        rohwert(k.komponente, k.rohwert)
    }

    /// Anteile in Prozent, Verhältnisse als Zahl.
    static func rohwert(_ komponente: Leistungsscore.Komponente, _ wert: Decimal?) -> String {
        switch komponente {
        case .trefferquote, .bestaendigkeit, .drawdown, .regeltreue: Format.prozent(wert)
        case .payoff, .profitfaktor: Format.zahl(wert)
        }
    }

    /// Anker eines Teils als Text, etwa „25,0 % → 0, 40,0 % → 50, 60,0 % → 100“.
    static func richtwerte(_ komponente: Leistungsscore.Komponente, _ werte: Leistungsscore.Richtwerte) -> String {
        werte[komponente].map { "\(rohwert(komponente, $0.x)) → \(Format.zahl($0.punkte, stellen: 0))" }
            .joined(separator: ", ")
    }
}

extension Anfrage {
    /// Best-Exit der Trades mit R (`BestExitAuswertung`) aus den Analysen der App, auch mit angenommenem Risiko
    /// (Kern 0.26.0); leer, wenn das Konto keine Ausstiegsdaten führt (wer keine Minutenkerzen nutzt) oder der
    /// Zeitraum keinen Trade hat. Warum ein Trade fehlt, sagt der Kern (`BestExit.ausschluss`), nicht die Differenz
    /// der Anzahlen: Ein Trade ohne Kursbewegung hat Kerzen und stand vorher als „ohne Minutenkerzen“ (sechste
    /// ChatGPT-Prüfung 27.12.2026, GÜ1).
    /// Scheiden alle Trades aus, steht der Abschnitt mit den Gründen da, ohne Tabelle. Vorher fehlte er dann ganz:
    /// Ein Trade mit Plan und Minutenkerzen, aber ohne Kursbewegung, blieb ohne ein Wort (siebte ChatGPT-Prüfung
    /// 28.12.2026, H19). Das gilt auch, wenn die App für keinen Trade des Zeitraums Minutenkerzen hat: Der Grund
    /// „ohne Minutenkerzen“ steht dann mit seiner Zahl da wie auf der Karte der App. Vorher blieb der Abschnitt in
    /// dieser Lage weg, etwa für jeden Monat vor dem automatischen Abruf (achte ChatGPT-Prüfung 29.12.2026, I10).
    func bestExitAbschnitt(_ trades: [Trade]) -> [String] {
        guard konto.ausstieg != nil, !trades.isEmpty else { return [] }
        let jeTrade = konto.ausstiegJeTrade
        let gruende = trades.map(BestExit.ausschluss)
        let moeglich = zip(trades, gruende).filter { $0.1 == nil }.map(\.0)
        let einzeln = moeglich.compactMap { t in jeTrade[t.id]?.bestExit?.bestExit(tradeID: t.id) }
        let ohneRisiko = gruende.filter { $0 == .ohneRisiko }.count
        let ohneAbstand = gruende.filter { $0 == .ohneAbstand }.count
        let titel = "\n## Best-Exit (feste Ziele in R gegen den tatsächlichen Ausstieg)"
        guard !einzeln.isEmpty else {
            return [titel, "Kein Trade des Zeitraums ausgewertet. "
                + Self.bestExitAusgelassen(ohneRisiko: ohneRisiko, ohneKerzen: moeglich.count, ohneAbstand: ohneAbstand)]
        }
        // Beträge nur, wenn 1 R bei allen analysierten Trades in Kontowährung steht: Der Trade lautet auf sie, oder
        // sein Risiko ist angenommen, also das geplante Risiko in Kontowährung (bei fremder Währung rechnet die App
        // Best-Exit dann nach dem Angleich, G9).
        let original = Dictionary(alleTrades.map { ($0.id, $0.waehrung(kontowaehrung: kontowaehrung)) },
                                  uniquingKeysWith: { erste, _ in erste })
        let gleich = !kontowaehrung.isEmpty && einzeln.allSatisfy {
            original[$0.tradeID] == kontowaehrung || $0.risikoAngenommen
        }
        let b = BestExitAuswertung(einzeln, ohneRisiko: ohneRisiko, ohneAbstand: ohneAbstand,
                                   ohneKerzen: moeglich.count - einzeln.count, gleicheWaehrung: gleich)
        var t = [titel]
        func zeile(_ s: BestExitAuswertung.Stufe) -> [String] {
            var differenz = Format.r(s.differenzR)
            if let betrag = s.differenzBetrag { differenz += " (\(Format.zahl(betrag)))" }
            return [Format.r(s.ziel), "\(s.anzahl)", "\(s.zielErreicht)", "\(s.stopZuerst)", "\(s.ohneEntscheidung)",
                    Format.r(s.summeR), Format.r(s.durchschnittR), differenz]
        }
        let kopf = ["Ziel", "Trades", "Ziel erreicht", "Stop zuerst", "Offen", "Summe R", "Ø R",
                    "Differenz R" + (gleich ? " (Betrag in \(kontowaehrung))" : "")]
        t.append(Format.tabelle(kopf, b.stufen.map(zeile)))
        t.append("Tatsächlich: Summe \(Format.r(b.summeTatsaechlichR)), Ø \(Format.r(b.durchschnittTatsaechlichR)) "
            + "aus \(b.anzahl) Trades" + (b.besteStufe.map { "; höchste Summe bei \(Format.r($0))" } ?? "") + ". "
            + "Ausstieg jeweils am besten Kurs (nicht planbar, nur Obergrenze): Summe "
            + "\(Format.r(b.summeTheoretischesMaximumR)).")
        var lage = Self.bestExitAusgelassen(ohneRisiko: b.ohneRisiko, ohneKerzen: b.ohneKerzen,
                                            ohneAbstand: b.ohneAbstand)
        let unscharf = b.stufen.map(\.anzahlUnscharf).reduce(0, +)
        if unscharf > 0 { lage += " \(unscharf) Fälle mit Stop und Ziel in derselben Kerze, als Stop gezählt." }
        if b.anzahlKerzenUnscharf > 0 {
            lage += " Bei \(b.anzahlKerzenUnscharf) Trades reichen die Kerzen über Ein- oder Ausstieg hinaus."
        }
        if b.anzahlRisikoAngenommen > 0 {
            lage += " \(b.anzahlRisikoAngenommen) Trades mit angenommenem Risiko: 1 R ist dort der Kursabstand, der dem "
                + "geplanten Risiko entspricht, kein echter Stop."
        }
        t.append(lage + " Ausführung genau am Kurs, ohne Schlupf; 1 R ist der Abstand zum Stop wie beim Ergebnis in R.")
        return t
    }

    /// Satz über die Trades, die Best-Exit auslässt, je Grund gezählt. Er steht unter der Tabelle und, wenn kein
    /// Trade ausgewertet ist, allein im Abschnitt (siebte ChatGPT-Prüfung 28.12.2026, H19).
    static func bestExitAusgelassen(ohneRisiko: Int, ohneKerzen: Int, ohneAbstand: Int) -> String {
        var satz = "Ausgelassen: \(ohneRisiko) ohne R, \(ohneKerzen) ohne Minutenkerzen."
        if ohneAbstand > 0 {
            satz += " \(ohneAbstand) weitere ohne Kursbewegung: Aus dem geplanten Risiko lässt sich dort kein "
                + "Kursabstand für 1 R bestimmen."
        }
        return satz
    }
}
