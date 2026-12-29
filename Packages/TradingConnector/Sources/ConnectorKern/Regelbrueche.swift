import Foundation
import TradingCore

/// Verstöße gegen die eigenen Handelsregeln und Muster für die Auswertung (P8). Gerechnet mit denselben
/// Funktionen wie in der App (`Regelpruefung`, `MusterFinder`); der Connector speichert nichts.
extension Anfrage {
    /// Tickets, die im Journal als „nicht regeltreu“ stehen; sie zählen wie in der App als Verstoß `manuell`.
    var manuellVerletzt: Set<String> {
        Set(konto.journal.filter { $0.value.regeltreue == false }.keys)
    }

    /// Verstöße der Trades in `trades`, geprüft über das ganze Konto in Kontowährung wie in der App (`regelkonto`):
    /// Anzahl-Regeln („Trades je Tag“, „Stopp nach Verlusten“) und Journal-Verstöße zählen alle Trades in jeder
    /// Währung, Betragsgrenzen alle Beträge, die sich in die Kontowährung umrechnen lassen (Rechenkern 0.22.0,
    /// Dritter Gegencheck G1 und G2). Das gilt auch, wenn die Antwort mit `waehrung` nur einen Teil des Kontos
    /// zeigt. Vorher zählte ein Verlust in anderer Währung dann nicht mehr in den Tagesverlust, obwohl er einen
    /// Kurs hatte, und in fremder Währung fehlten die Betragsgrenzen ganz (vierte ChatGPT-Prüfung 24.12.2026, E13).
    /// - Parameter ohneKurs: Trades ohne EZB-Kurs im selben Zeitraum; ihre Verstöße zählen mit wie in App und PDF.
    func verstoesse(_ trades: [Trade], ohneKurs: [Trade] = []) -> [Regelverstoss] {
        let ids = Set((trades + ohneKurs).map(\.id))
        return kontoverstoesse.filter { ids.contains($0.trade) }
    }

    /// Alle Verstöße des Kontos, an geschlossenen Trades und offenen Positionen.
    /// Setup-Grenzen (E4, E5) aus den Playbookkarten, verbunden über das Setup im Journal; offene Positionen
    /// (E5, E6) aus der Datei, geprüft zum Zeitpunkt des Exports wie in der App (Codex-Review 17.10.2026).
    var kontoverstoesse: [Regelverstoss] {
        Regelpruefung.pruefe(regelkonto, regeln: konto.regeln ?? Handelsregeln(), zeitzone: zeitzone,
                             manuell: manuellVerletzt, setups: konto.journal.compactMapValues(\.setup),
                             playbook: playbookRegeln, offene: offen, jetzt: export.erstellt)
    }

    /// Antwortet die Anfrage nur über einen Teil des Kontos oder in einer anderen Währung als der des Kontos? Dann
    /// sagt sie, worüber die Regeln geprüft sind.
    var teilantwort: Bool { nurEineWaehrungGewaehlt || !inKontowaehrung }

    /// Trades dieser Antwort, die sich nicht in die Kontowährung umrechnen lassen: Sie zählen bei den Anzahl-Regeln
    /// mit, an Betragsgrenzen und an denen der Prop-Firm sind sie nicht geprüft. Leer, wenn die Antwort das ganze
    /// Konto in Kontowährung zeigt; dort stehen sie in `ohneKurs`.
    func ohneKursGezeigt(_ trades: [Trade]) -> [Trade] {
        guard teilantwort else { return [] }
        let ohne = regelkonto.ohneKursIDs
        return trades.filter { ohne.contains($0.id) }
    }

    /// Trades des Kontos im Zeitraum, die eine Teilantwort nicht zeigt: die der anderen Währungen. Geprüft ist das
    /// ganze Konto, genannt sind nur die Verstöße an den Trades der Antwort. Damit „über alle Trades des Kontos
    /// geprüft, kein Verstoß“ nicht wie ein Urteil über das Konto klingt, nennt die Antwort auch, wie viele dieser
    /// Trades einen Verstoß tragen und wie vielen der Kurs fehlt. Leer, wenn die Antwort das ganze Konto zeigt.
    var nichtGezeigt: [Trade] {
        guard teilantwort else { return [] }
        let kalender = kalender
        return andereTrades.filter { zeitraum.enthaelt($0, kalender: kalender) }
    }

    /// Wie viele Trades aus `nichtGezeigt` keinen EZB-Kurs am Schlusstag haben: Ihre Beträge fehlen an den Grenzen,
    /// auch für das Urteil über die gezeigten Trades (ein Verlust ohne Kurs zählt nicht in den Tagesverlust).
    var ohneKursNichtGezeigt: Int {
        let ohne = regelkonto.ohneKursIDs
        return nichtGezeigt.filter { ohne.contains($0.id) }.count
    }

    /// Satz über Trades des Kontos mit Verstoß, die die Antwort nicht zeigt; leer ohne solche. Er nennt die Regeln:
    /// Ohne Grenzen am Konto kann es nur die Markierung im Journal sein, und mit Prop-Firm-Regeln steht der Satz
    /// zweimal im Abschnitt, einmal je Regelwerk und mit verschiedenen Zahlen.
    /// - Parameters:
    ///   - verstoesse: Trade und Regel aller Verstöße des Kontos.
    ///   - name: Name der Regel im Text; die Regeln stehen in der Reihenfolge ihrer Aufzählung wie in der Tabelle.
    func ausserhalb<A: CaseIterable & Equatable>(_ verstoesse: [(trade: Trade.ID, art: A)], name: (A) -> String) -> String {
        let fehlt = Set(nichtGezeigt.map(\.id))
        let draussen = verstoesse.filter { fehlt.contains($0.trade) }
        guard !draussen.isEmpty else { return "" }
        let regeln = A.allCases.filter { art in draussen.contains { $0.art == art } }.map(name)
        return "Im Zeitraum tragen weitere Trades des Kontos einen Verstoß, die diese Antwort nicht zeigt: "
            + "\(Set(draussen.map(\.trade)).count) (\(regeln.joined(separator: ", ")))."
    }

    /// Grenzen der geltenden Karten für die Zeile „Regeln“. Die Setups heißen wie in den Tabellen (`Setupanzeige`);
    /// trägt einer der Namen eine angehängte Nummer, kommt der Satz dazu mit.
    var setupgrenzen: (texte: [String], hinweis: String?) {
        let anzeige = setupanzeige
        let mitGrenze = playbookRegeln.filter { !Self.setuptext([$0]).isEmpty }
        return (Self.setuptext(mitGrenze, namen: anzeige), anzeige.hinweis(mitGrenze.compactMap { anzeige.zuText($0.name) }))
    }

    /// Satz zu offenen Positionen mit Verstoß zum Stand des Exports; `nil` ohne solche.
    func jetztOffenSatz() -> String? {
        let offenVerletzt = offeneVerstoesse()
        guard !offenVerletzt.isEmpty else { return nil }
        let arten = Regelverstoss.Art.allCases.filter { art in offenVerletzt.contains { $0.art == art } }
        // Positionen zählen wie der Kern, nicht die Einträge der Datei: Sie führt je offenem Kauf einen, zwei
        // offene Käufe eines Werts sind aber eine Position (ChatGPT-Prüfung 23.12.2026, D2).
        // Offen ist zum Stand des Exports auch ein Trade, dessen Schluss erst danach liegt (`offenJetzt`): Er zählt
        // mit seiner Position, zusammen mit einem offenen Rest daneben.
        let offenJetzt = offenJetzt
        let verletzt = Set(offenVerletzt.compactMap { offenJetzt.positionJeKennung[$0.trade] }).count
        return "Jetzt offen (Stand des Exports, \(Format.datum(export.erstellt, zeitzone, mitZeit: true))): "
            + "\(verletzt) von \(offenJetzt.positionen) offenen Positionen mit Verstoß ("
            + arten.map(\.bezeichnung).joined(separator: ", ") + ")."
    }

    /// Gibt es Regeln, deren Prüfung die Antwort nennt: Grenzen am Konto oder an einer Karte, die gilt?
    var hatRegeln: Bool { konto.regeln != nil || !Self.setuptext(playbookRegeln).isEmpty }

    /// Setup-Grenzen der Playbookkarten für `Regelpruefung.pruefe`, nur die Karten, die gelten (`Setup.geltend`).
    /// Eine zweite Altkarte gleicher Schreibweise wendet die Prüfung nie an; vorher stand ihre Grenze trotzdem in
    /// der Beschreibung der Regeln und schaltete die Regeltreue im Score ein (dritte ChatGPT-Prüfung 23.12.2026, D16).
    var playbookRegeln: [Setup] { Setup.geltend((export.playbook ?? []).map(\.setupRegeln)) }

    /// Jetzt offene Positionen des Kontos aus der Datei; leer in älteren Dateien.
    var offen: [OffenerTrade] { konto.offen ?? [] }

    /// Davon die, deren Einstieg zum Stand des Exports schon war (`Regelpruefung.jetztOffen`), wie in der Ampel
    /// der App. Ein Eintrag mit Einstieg danach ist noch keine offene Position (sechste ChatGPT-Prüfung
    /// 27.12.2026, G3; Doc 02 Nr. 108).
    var offenZumStand: [OffenerTrade] { Regelpruefung.jetztOffen(offen, zeitzone: zeitzone, jetzt: export.erstellt) }

    /// Die zum Stand des Exports offenen Positionen aus Trades und offenen Einträgen zusammen
    /// (`Regelpruefung.offenJetzt`), wie in der Ampel der App: auch ein Trade, dessen Schluss erst nach dem Stand
    /// liegt. Vorher zählte der Satz „Jetzt offen“ nur die Einträge der Datei, und der Verstoß an einem solchen
    /// Trade fehlte darin (siebte ChatGPT-Prüfung 28.12.2026, H6).
    var offenJetzt: Regelpruefung.OffenJetzt {
        Regelpruefung.offenJetzt(regelkonto, offene: offen, zeitzone: zeitzone, jetzt: export.erstellt)
    }

    /// Verstöße der jetzt offenen Positionen (Offene Positionen, offenes Risiko, Haltedauer), wie die Regel-Ampel
    /// der App sie zeigt.
    func offeneVerstoesse() -> [Regelverstoss] {
        let ids = offenJetzt.kennungen
        guard !ids.isEmpty else { return [] }
        return kontoverstoesse.filter { ids.contains($0.trade) }
    }

    /// Satz einer Teilantwort darüber, wie vielen Trades im Zeitraum der EZB-Kurs am Schlusstag fehlt: unter den
    /// Trades der Antwort und unter denen, die sie nicht zeigt. `nil` ohne solche Trades und wenn die Antwort das
    /// ganze Konto in Kontowährung zeigt. Der Satz steht im Abschnitt der Regeln und, wenn der entfällt, in der
    /// Datenlage: Vorher fehlte er einem Konto ohne Regeln ganz (sechste ChatGPT-Prüfung 27.12.2026, G12).
    func kursluecke(_ trades: [Trade]) -> String? {
        let hier = ohneKursGezeigt(trades).count, sonst = ohneKursNichtGezeigt
        guard hier + sonst > 0 else { return nil }
        return "Ohne EZB-Kurs am Schlusstag im Zeitraum: \(hier) Trades dieser Antwort, \(sonst) weitere im Konto."
    }

    /// Abschnitt „Eigene Handelsregeln“; leer, wenn weder Regeln noch Journal-Verstöße vorliegen.
    /// Trades ohne EZB-Kurs (`ohneKurs`) im Zeitraum zählen wie in App und PDF bei Anzahl und Verstößen mit
    /// (Tim 02.10.2026), ihre Beträge nicht.
    /// - Parameter propFirm: Zeile zur Prop-Firm-Prüfung aus `propFirmzeile`; ohne sie nur der Hinweis auf die App.
    func regelabschnitt(_ trades: [Trade], propFirm: String? = nil) -> [String] {
        let kalender = kalender
        let ohneKurs = self.ohneKurs.filter { zeitraum.enthaelt($0, kalender: kalender) }
        let imKonto = kontoverstoesse
        let gezeigt = Set((trades + ohneKurs).map(\.id))
        let verstoesse = imKonto.filter { gezeigt.contains($0.trade) }
        // Geprüft ist ein Trade erst, wenn einer seiner Einstiege zum Stand des Exports da ist: Vorher prüft der
        // Kern ihn nicht. Der Satz zählte trotzdem alle Trades des Zeitraums: „Kein Verstoß (2 Trades geprüft)“,
        // wo um 12:00 nur der Trade von 09:00 geprüft war (siebte ChatGPT-Prüfung 28.12.2026, H10).
        let gekommen = Regelpruefung.mitEinstieg(bis: export.erstellt, trades, zeitzone: zeitzone)
        let ohneKursGekommen = Regelpruefung.mitEinstieg(bis: export.erstellt, ohneKurs, zeitzone: zeitzone)
        let geprueft = gekommen.count + ohneKursGekommen.count
        let spaeter = trades.count + ohneKurs.count - geprueft
        // Grenzen der Playbookkarten sind Regeln wie die des Kontos: Ohne Verstoß entfiele sonst der Abschnitt und die
        // Antwort meldete „keine Regeln eingetragen“ (ChatGPT-Gegenprüfung 22.12.2026, Befund 26).
        let (jeSetup, nummernhinweis) = setupgrenzen
        // Auch ein Verstoß außerhalb der Antwort hält den Abschnitt: Ohne Grenzen am Konto und mit dem einzigen
        // Journal-Verstoß an einem Trade, den die Antwort nicht zeigt, endete er hier, bevor der Satz über weitere
        // Trades gefragt war, und die Datenlage nannte nur fehlende Regeln (fünfte ChatGPT-Prüfung 24.12.2026, F13).
        let weitere = ausserhalb(imKonto.map { (trade: $0.trade, art: $0.art) }, name: \.bezeichnung)
        guard konto.regeln != nil || !jeSetup.isEmpty || !verstoesse.isEmpty || !offeneVerstoesse().isEmpty
            || !weitere.isEmpty else {
            return []
        }
        var t = ["\n## Eigene Handelsregeln (eingetragen in der App, geprüft nach dem Import)"]
        var regeln = konto.regeln.map { Self.regeltext($0, zeitzone: zeitzone) }
            ?? (jeSetup.isEmpty ? "keine Grenzen eingetragen" : "keine Grenzen je Konto eingetragen")
        if !jeSetup.isEmpty { regeln += "; je Setup: " + jeSetup.joined(separator: "; ") }
        // Die Grenzen lauten auf die Kontowährung, auch unter einem Kopf „Beträge in USD“.
        t.append("Regeln" + (inKontowaehrung ? "" : " (Beträge in \(waehrungOhneAngabe))") + ": " + regeln + ".")
        if let nummernhinweis { t.append(nummernhinweis) }
        if teilantwort {
            t.append("Geprüft wie in der App über alle Trades des Kontos in der Kontowährung \(waehrungOhneAngabe): "
                + "Beträge in anderer Währung zählen zum EZB-Kurs am Schlusstag an den Betragsgrenzen mit. Genannt "
                + "sind die Verstöße an den Trades dieser Antwort; ihr Netto steht in \(konto.waehrung).")
        }
        let zone = zeitzone
        let zeilen: [[String]] = Regelverstoss.Art.allCases.compactMap { art in
            let teil = verstoesse.filter { $0.art == art }
            guard !teil.isEmpty else { return nil }
            let ids = Set(teil.map(\.trade))
            let netto = trades.filter { ids.contains($0.id) }.map(\.netProfit).reduce(0, +)
            let tage = Set(teil.map(\.tag)).sorted().map { Format.datum($0, zone, mitZeit: false) }
            let tagtext = tage.count > 5 ? tage.prefix(5).joined(separator: ", ") + " …" : tage.joined(separator: ", ")
            return [art.bezeichnung, "\(ids.count)", "\(tage.count) (\(tagtext))", Format.zahl(netto)]
        }
        // Die Tabelle und der Satz darunter urteilen über die eigenen Grenzen, die Karten und das Journal. Die
        // Regeln der Prop-Firm prüft `propFirmzeile` getrennt; sind sie eingetragen, sagt der Abschnitt das. Vorher
        // stand unter der einzigen Regel „Prop-Firm-Regeln“ erst „Kein Verstoß an den 30 Trades dieser Antwort“ und
        // zwei Zeilen später der Verstoß gegen die Firmenregel (fünfte ChatGPT-Prüfung 24.12.2026, F14). Die Sätze
        // behaupten weder eigene Grenzen noch einen Verstoß in der Firmenzeile: Sie kann „nicht geprüft“ lauten.
        let mitFirma = konto.regeln?.propFirm != nil
        if zeilen.isEmpty {
            let urteil = teilantwort ? "Verstoß an den \(geprueft) \(spaeter > 0 ? "geprüften " : "")Trades dieser Antwort."
                                     : "Verstoß im Zeitraum (\(geprueft) Trades geprüft)."
            t.append(mitFirma ? "Ohne die Regeln der Prop-Firm: kein " + urteil : "Kein " + urteil)
        } else {
            t.append(Format.tabelle(["Regel", "Trades", "Tage", "Netto dieser Trades"], zeilen))
            let betroffen = Set(verstoesse.map(\.trade))
            let mit = Kennzahlen(trades: trades.filter { betroffen.contains($0.id) })
            let ohne = Kennzahlen(trades: gekommen.filter { !betroffen.contains($0.id) })
            t.append("Trades mit mindestens einem Verstoß: \(betroffen.count) von \(geprueft), netto \(Format.zahl(mit.netto)), "
                + "Erwartungswert \(Format.r(mit.erwartungswertR)). Ohne Verstoß: \(geprueft - betroffen.count) Trades, netto "
                + "\(Format.zahl(ohne.netto)), Erwartungswert \(Format.r(ohne.erwartungswertR)). "
                + "Ein Trade kann mehrere Regeln zugleich verletzen.")
            if mitFirma {
                t.append("Die Regeln der Prop-Firm zählen in dieser Tabelle und in „Ohne Verstoß“ nicht mit; zu ihnen "
                    + "steht unten eine eigene Zeile.")
            }
        }
        if spaeter > 0 {
            t.append("Noch nicht geprüft: \(spaeter) Trades mit Einstieg nach dem Stand des Exports "
                + "(\(Format.datum(export.erstellt, zeitzone, mitZeit: true))). Sie zählen, sobald ihre Zeit da ist.")
        }
        // Mitgezählt ist ein Trade ohne Kurs erst, wenn sein Einstieg zum Stand des Exports da ist: Vorher steht er
        // unter „Noch nicht geprüft“. Der Satz nahm alle Trades ohne Kurs des Zeitraums und nannte denselben Trade
        // „mitgezählt“, der in der Zahl der geprüften fehlte (achte ChatGPT-Prüfung 29.12.2026, I12).
        if !ohneKursGekommen.isEmpty {
            let mitVerstoss = Set(verstoesse.map(\.trade)).intersection(ohneKursGekommen.map(\.id)).count
            t.append("Mitgezählt wie in der App: \(ohneKursGekommen.count) Trades in anderer Währung ohne EZB-Kurs am "
                + "Schlusstag, davon \(mitVerstoss) mit Verstoß. Sie zählen bei Anzahl und Verstößen, ihre Beträge "
                + "fehlen in Netto, Erwartungswert und Tagesverlust.")
        }
        if !weitere.isEmpty {
            t.append(weitere + (mitFirma ? " Gezählt sind die eigenen Regeln; die Zeile zu den Prop-Firm-Regeln zählt "
                + "getrennt." : ""))
        }
        if let luecke = kursluecke(trades) {
            t.append(luecke + " Sie zählen bei Anzahl und Verstößen mit; ihre Beträge fehlen an den Betragsgrenzen, "
                + "etwa im Tagesverlust.")
        }
        if let hinweis = hinweisOhneEinstieg(trades + ohneKurs) { t.append(hinweis) }
        if let jetztOffen = jetztOffenSatz() { t.append(jetztOffen) }
        if let propFirm {
            t.append(propFirm)
        } else if konto.regeln?.propFirm != nil {
            t.append("Prop-Firm-Regeln sind eingetragen; ihre Prüfung zeigt die App, sie ist hier nicht enthalten.")
        }
        return t
    }

    /// Satz zu Käufen ohne eigene Entscheidung (Sparplan-Ausführung, Gutschrift) hinter den geprüften Trades und
    /// unter den offenen Käufen: Sie sind keine Einstiege (Tim 23.12.2026, Doc 02 Nr. 88). Ohne den Satz bliebe
    /// offen, warum ein Tag mit vielen Käufen keinen Verstoß „Trades am Tag“ trägt. Die offenen Käufe zählen zum
    /// Stand des Exports wie die Zeile „Jetzt offen“, nicht zum abgefragten Zeitraum; deshalb heißt es „jetzt“.
    /// `nil` ohne solche Käufe und bei Dateien einer App vor Rechenkern 0.43.0: Dort fehlt das Merkmal, und jeder
    /// Kauf zählt wie bisher. Ein solcher Kauf, dessen Stücke beim Schluss der Position als Rest blieben
    /// (`Trade.rest`), zählt an dem Trade, der sie schloss: Dort steht er für die Regelprüfung (E2).
    func hinweisOhneEinstieg(_ trades: [Trade]) -> String? {
        let geschlossen = trades.filter { trade in
            ((trade.lose ?? []) + (trade.rest ?? [])).contains { $0.automatisch == true }
        }.count
        let offene = offenZumStand.filter { $0.automatisch == true }.count
        guard geschlossen + offene > 0 else { return nil }
        return "Sparplan-Ausführungen und Gutschriften (Staking, Erträge) sind keine Einstiege: Sie zählen nicht bei "
            + "„Trades am Tag“ und werden an keiner Verlust- oder Positionsgrenze geprüft. Betroffen: Trades im "
            + "Zeitraum \(geschlossen), jetzt offene Käufe \(offene). Ihre Positionen zählen weiter als offen; was "
            + "je Trade gilt (Risiko je Trade, Journal, Haltedauer), wird weiter geprüft."
    }

    /// Abschnitt „Muster“: Gruppen, die sich deutlich vom Rest unterscheiden, mit Zufallsprüfung.
    /// Leer, wenn keine Gruppe und kein Rest 30 Trades erreicht.
    /// - Parameter vorgegeben: schon gefundene Muster (`Zeitraumbericht.muster`), sonst sucht der Abschnitt selbst.
    func musterabschnitt(_ trades: [Trade], vorgegeben: [Muster]? = nil, hoechstens: Int = 5) -> [String] {
        let gefunden = vorgegeben ?? MusterFinder.finde(trades, zeitzone: zeitzone)
        var gezeigt: [Muster] = []
        for m in gefunden where gezeigt.count < hoechstens {
            // Bei zwei Gruppen (etwa Kauf und Verkauf) ist das Gegenstück dieselbe Aussage.
            let gegenstueck = gezeigt.contains {
                $0.aufteilung == m.aufteilung && $0.anzahl == m.anzahlRest && $0.anzahlRest == m.anzahl
                    && $0.effekt == -m.effekt
            }
            if !gegenstueck { gezeigt.append(m) }
        }
        guard !gezeigt.isEmpty else { return [] }
        let zeilen: [[String]] = gezeigt.map { m in
            ["\(Ausgabe.dimensionsname(m.aufteilung)): \(Ausgabe.gruppenname(m.schluessel, m.aufteilung))",
             "\(m.anzahl) / \(m.anzahlRest)", Format.zahl(m.erwartungswert), Format.zahl(m.erwartungswertRest),
             Format.zahl(m.effekt), Format.zahl(m.zufallsanteil(trades: trades, zeitzone: zeitzone), stellen: 3)]
        }
        return ["\n## Muster (beschreiben vergangene Trades, keine Prognose)",
                Format.tabelle(["Gruppe", "Trades / Rest", "Netto je Trade", "Rest je Trade", "Unterschied",
                                "Zufallsanteil"], zeilen),
                "Nur Gruppen mit je mindestens 30 Trades in Gruppe und Rest (\(gefunden.count) gefunden), nach Größe des "
                    + "Unterschieds. Zufallsanteil: Anteil von 1.000 zufällig gezogenen Gruppen gleicher Größe mit "
                    + "mindestens so großem Unterschied; unter 0,05 schwer mit Zufall zu erklären. Wer viele Gruppen "
                    + "vergleicht, findet auch zufällige Unterschiede."]
    }

    /// Grenzen der Playbookkarten (E4, E5) als Text je Karte; Karten ohne Grenze fehlen.
    /// - Parameter namen: Namen der Setups wie in den Tabellen; ohne sie der Name der Karte.
    static func setuptext(_ playbook: [Setup], namen: Setupanzeige? = nil) -> [String] {
        playbook.compactMap { karte in
            var teile: [String] = []
            if let n = karte.maxTradesJeTag { teile.append("höchstens \(n) Trades je Tag") }
            switch karte.haltedauer {
            case .gleicherTag: teile.append("am selben Tag schließen")
            case .keinWochenende: teile.append("nicht übers Wochenende halten")
            case nil: break
            }
            return teile.isEmpty ? nil : "\(namen?.zuText(karte.name) ?? karte.name) " + teile.joined(separator: ", ")
        }
    }

    static func regeltext(_ r: Handelsregeln, zeitzone: TimeZone) -> String {
        var teile: [String] = []
        if let n = r.maxTradesJeTag { teile.append("höchstens \(n) Trades je Tag") }
        if let n = r.stoppNachVerlusten { teile.append("Schluss nach \(n) Verlusten in Folge am Tag") }
        if let b = r.maxTagesverlust { teile.append("Tagesverlust höchstens \(Format.zahl(b))") }
        if let b = r.maxRisikoJeTrade { teile.append("Risiko je Trade höchstens \(Format.zahl(b))") }
        if let p = r.maxTagesverlustProzent { teile.append("Tagesverlust höchstens \(Format.zahl(p)) % vom Kontostand") }
        if let p = r.maxRisikoJeTradeProzent { teile.append("Risiko je Trade höchstens \(Format.zahl(p)) % vom Kontostand") }
        if let b = r.maxMonatsverlust { teile.append("Monatsverlust höchstens \(Format.zahl(b))") }
        if let p = r.maxMonatsverlustProzent { teile.append("Monatsverlust höchstens \(Format.zahl(p)) % vom Kontostand") }
        if let n = r.maxOffenePositionen { teile.append("höchstens \(n) Positionen gleichzeitig offen") }
        if let b = r.maxOffenesRisiko { teile.append("offenes Risiko höchstens \(Format.zahl(b))") }
        if let p = r.maxOffenesRisikoProzent { teile.append("offenes Risiko höchstens \(Format.zahl(p)) % vom Kontostand") }
        if let k = r.kontostand {
            teile.append("Kontostand für Prozentgrenzen: \(Format.zahl(k.betrag)) am "
                + "\(Format.datum(k.seit, zeitzone, mitZeit: false)), fortgeschrieben mit "
                + "den Ergebnissen")
        }
        if r.propFirm != nil { teile.append("Prop-Firm-Regeln") }
        return teile.isEmpty ? "keine Grenzen eingetragen" : teile.joined(separator: "; ")
    }
}

extension Regelverstoss.Art {
    /// Gleiche Wortwahl wie die Regel-Ampel der App.
    var bezeichnung: String {
        switch self {
        case .tagesverlust: "Tagesverlust"
        case .tradesJeTag: "Trades am Tag"
        case .stoppNachVerlusten: "Verluste in Folge"
        case .risikoJeTrade: "Risiko je Trade"
        case .manuell: "Im Journal „nicht regeltreu“"
        case .monatsverlust: "Monatsverlust"
        case .tradesJeSetup: "Trades am Tag je Setup"
        case .haltedauer: "Haltedauer des Setups"
        case .offenePositionen: "Offene Positionen"
        case .offenesRisiko: "Offenes Risiko"
        }
    }
}
