import Foundation
import TradingCore

/// Teile der Auswertung aus `Zeitraumbericht` (Rechenkern 0.20.0, Doc 47): derselbe Bericht wie der Wochen- und
/// Monatsbericht der App, damit Claude für jede Spanne dieselben Zahlen nennt.
extension Anfrage {
    /// Bericht über den Zeitraum dieser Anfrage. In der Kontowährung bekommt er alle Trades des Kontos und gleicht
    /// selbst an wie die App: mit den Kursen der Datei, wenn die Anfrage umrechnet, sonst bleiben fremde Trades
    /// draußen wie in `lies`. Mit `waehrung` die Trades dieser Währung, auch wenn es die Kontowährung ist: Sonst
    /// zählte der Bericht Gleichgesetztes (USDC im USD-Konto) mit, das `lies` für dieselbe Antwort ausgeschlossen
    /// hat, und Kopf und Kennzahlen widersprächen sich (ChatGPT-Nachprüfung ab29cd3, N14). Die übrigen Trades des
    /// Kontos gehen dann als Umfeld mit: Fehlermuster urteilen über das ganze Konto (dritte Prüfung, D12). Derselbe
    /// Zweig gilt ohne `waehrung`, wenn die Antwort in einer fremden Währung steht (kein Trade in Kontowährung). Regeln
    /// und Prop-Firm-Grenzen prüft der Bericht dann über das ganze Konto in Kontowährung (`regelkonto`) wie der
    /// Abschnitt der Handelsregeln (`verstoesse`) und wie die App: Regeltreue und Score der Antwort zählen dieselben
    /// Verstöße (vierte ChatGPT-Prüfung 24.12.2026, E13 und E14).
    func bericht() -> Zeitraumbericht {
        let regeln = konto.regeln ?? Handelsregeln()
        let setups = konto.journal.compactMapValues(\.setup)
        // Alle Muster, damit `musterabschnitt` sie nicht ein zweites Mal sucht.
        guard inKontowaehrung, !waehrungGewaehlt else {
            return Zeitraumbericht(trades: konto.trades, umfeld: andereTrades, zeitraum: zeitraum, zeitzone: zeitzone,
                                   kontowaehrung: konto.waehrung, regeln: regeln, manuell: manuellVerletzt,
                                   setups: setups, playbook: playbookRegeln, offene: offen, jetzt: export.erstellt,
                                   ziele: konto.ziele, geloeschteOrders: konto.geloeschteOrders, musterAnzahl: .max,
                                   waehrungOhneAngabe: waehrungOhneAngabe, regelkonto: regelkonto)
        }
        return Zeitraumbericht(trades: alleTrades, zeitraum: zeitraum, zeitzone: zeitzone,
                               kontowaehrung: konto.waehrung, regeln: regeln, manuell: manuellVerletzt,
                               setups: setups, playbook: playbookRegeln, offene: offen, jetzt: export.erstellt,
                               ziele: konto.ziele, geloeschteOrders: konto.geloeschteOrders, kurse: angleichskurse,
                               musterAnzahl: .max)
    }

    /// Antwortet die Anfrage in der Kontowährung? Nur dann gibt es die Steuer-Orientierung, und die Summen lassen
    /// sich mit Zielen vergleichen. Regeln und Prop-Firm-Grenzen sind in jeder Antwort in Kontowährung geprüft.
    var inKontowaehrung: Bool { kontowaehrung.isEmpty || konto.waehrung == kontowaehrung }

    /// Abschnitt „Tage“ für Spannen bis 31 Tage (Woche, Monat, freie Tage): Ergebnis je Handelstag.
    func tagesabschnitt(_ b: Zeitraumbericht) -> [String] {
        guard !b.tage.isEmpty, b.zeitraum.bis.timeIntervalSince(b.zeitraum.von) <= 31 * 86_400 + 3_600 else { return [] }
        let zone = zeitzone
        let zeilen: [[String]] = b.tage.map { t in
            let beginn = t.tag.beginn(in: zone)
            return ["\(Format.wochentag(beginn, zone)) \(Format.datum(beginn, zone, mitZeit: false))", "\(t.anzahl)",
                    Format.zahl(t.netto)]
        }
        let plus = b.tage.filter { $0.netto > 0 }.count
        let minus = b.tage.filter { $0.netto < 0 }.count
        return ["\n## Tage (Schlusstag der Trades)",
                Format.tabelle(["Tag", "Trades", "Netto"], zeilen),
                "\(b.tage.count) Handelstage, davon \(plus) im Plus und \(minus) im Minus."]
    }

    /// Prop-Firm-Verstöße wie in der App (`PropFirmPruefung`); `nil` ohne Prop-Firm-Regeln. Geprüft ist immer das
    /// ganze Konto in Kontowährung: Zeigt die Antwort nur einen Teil davon oder eine fremde Währung, sagt die Zeile
    /// das. Trades ohne EZB-Kurs lassen sich an den Grenzen der Firma nicht messen; sie sind wie in der App nicht
    /// geprüft, und die Zeile nennt ihre Zahl. Vorher fehlte die Zeile in fremder Währung, während die Regeltreue
    /// derselben Antwort Verstöße zählte, gemessen an fremden Beträgen (vierte ChatGPT-Prüfung 24.12.2026, E14).
    /// Geprüft ist zum Stand des Exports (`export.erstellt`): Ein Trade mit Schluss danach zählt noch nicht (I3).
    func propFirmzeile(_ b: Zeitraumbericht) -> String? {
        guard let firma = konto.regeln?.propFirm else { return nil }
        let gezeigt = b.auswertung.trades
        let ohneKurs = ohneKursGezeigt(gezeigt).count
        let pruefweg = teilantwort
            ? " Geprüft wie in der App in der Kontowährung \(waehrungOhneAngabe) über alle Trades des Kontos." : ""
        // Was außerhalb der Teilantwort liegt: Trades des Kontos mit Verstoß und Trades ohne Kurs. Ein Tagesverlust
        // steht an einem Trade; zeigt die Antwort ihn nicht, hieße „kein Verstoß“ sonst: keiner im Konto.
        var weitere = ""
        if teilantwort {
            let imKonto = PropFirmPruefung.pruefe(regelkonto.trades, regeln: firma, zeitzone: zeitzone,
                                                  jetzt: export.erstellt).verstoesse
            let satz = ausserhalb(imKonto.map { (trade: $0.trade, art: $0.art) }, name: \.bezeichnung)
            if !satz.isEmpty { weitere = " " + satz }
        }
        guard ohneKurs < gezeigt.count || gezeigt.isEmpty else {
            return "Prop-Firm-Regeln: nicht geprüft. Kein Trade dieser Antwort hat einen EZB-Kurs am Schlusstag; "
                + "die Grenzen der Firma lauten auf \(waehrungOhneAngabe)." + weitere
        }
        // Antwort über das ganze Konto: Die Trades ohne Kurs stehen nicht unter den gezeigten, sondern in
        // `self.ohneKurs`. Fehlt jedem Trade des Zeitraums der Kurs, ist nichts geprüft. Vorher stand hier „kein
        // Verstoß im Zeitraum (0 Trades geprüft)“, wo die Challenge-Karte der App „Nicht geprüft“ zeigt (siebte
        // ChatGPT-Prüfung 28.12.2026, H22). Ein Zeitraum ganz ohne Trades behält den Satz darunter.
        if gezeigt.isEmpty {
            let kalender = kalender
            let luecke = self.ohneKurs.filter { zeitraum.enthaelt($0, kalender: kalender) }.count
            if luecke > 0 {
                return "Prop-Firm-Regeln: nicht geprüft. Kein Trade im Zeitraum hat einen EZB-Kurs am Schlusstag "
                    + "(\(luecke) Trades ohne Kurs); die Grenzen der Firma lauten auf \(waehrungOhneAngabe)."
            }
        }
        let ohneKursSonst = ohneKursNichtGezeigt
        var ungeprueft = ohneKurs + ohneKursSonst == 0 ? ""
            : " Ohne EZB-Kurs am Schlusstag nicht geprüft: \(ohneKurs) Trades dieser Antwort, \(ohneKursSonst) "
                + "weitere im Konto; ihre Ergebnisse fehlen in den Salden."
        // Die Firma rechnet nur mit Trades, deren Schluss zum Stand des Exports gekommen ist, wie die eigenen Regeln
        // (`PropFirmPruefung.pruefe` mit `jetzt`). Vorher meldete die Zeile den Tagesverlust eines Verkaufs von
        // 14:30 schon um 12:00, unter dem Satz „Noch nicht geprüft“ der eigenen Regeln (achte ChatGPT-Prüfung
        // 29.12.2026, I3). Die Zahl der geprüften Trades und der Satz dazu folgen derselben Menge.
        let geschlossen = Regelpruefung.geschlossenBis(export.erstellt, gezeigt, zeitzone: zeitzone)
        let geprueft = geschlossen.count - ohneKursGezeigt(geschlossen).count
        let spaeter = gezeigt.count - ohneKurs - geprueft
        if spaeter > 0 {
            ungeprueft += " Noch nicht geprüft: \(spaeter) Trades mit Schluss nach dem Stand des Exports "
                + "(\(Format.datum(export.erstellt, zeitzone, mitZeit: true))). Sie zählen, sobald ihre Zeit da ist."
        }
        guard !b.propFirmVerstoesse.isEmpty else {
            let kein = teilantwort ? "kein Verstoß an den \(geprueft) geprüften Trades dieser Antwort."
                                   : "kein Verstoß im Zeitraum (\(geprueft) Trades geprüft)."
            return "Prop-Firm-Regeln: " + kein + pruefweg + weitere + ungeprueft
        }
        let teile = PropFirmPruefung.Art.allCases.compactMap { art -> String? in
            let n = Set(b.propFirmVerstoesse.filter { $0.art == art }.map(\.trade)).count
            return n > 0 ? "\(art.bezeichnung) \(n)" : nil
        }
        return "Prop-Firm-Regeln, Trades mit Verstoß: " + teile.joined(separator: ", ") + ". Tages- und Gesamtverlust "
            + "nur auf realisierten Salden, offene Verluste fehlen; maßgeblich ist die Prüfung der Firma."
            + pruefweg + weitere + ungeprueft
    }

    /// Abschnitt „Steuer-Orientierung“: Summen je Verlusttopf in Euro vom Beginn des Jahres bis zum Ende des
    /// Zeitraums, über alle Trades des Kontos mit den Kursen der Datei wie die Steuerseite der App. Leer mit
    /// `waehrung` in fremder Währung oder ohne Trades im Jahr. Krypto ist hier eine Näherung je Trade: Die App
    /// rechnet die Zeile aus den Losen der Haltefrist, dafür fehlen der Datei die Ausführungen.
    /// Mit `waehrung` gleich der Kontowährung nur die Trades dieser Währung wie der Rest der Antwort; der Abschnitt
    /// sagt dann, dass die Steuerseite der App alle Währungen zählt (ChatGPT-Prüfung 23.12.2026, D13).
    func steuerabschnitt(_ b: Zeitraumbericht) -> [String] {
        let kalender = kalender
        let bisEnde = tradesInOriginalwaehrung.filter { zeitraum.bisEndeGeschlossen($0, kalender: kalender) }
        let toepfe = Steuerorientierung.toepfe(bisEnde, kontowaehrung: konto.waehrung, jahr: b.steuerjahr,
                                               kurse: export.angleichskurse).filter { $0.anzahl > 0 }
        guard inKontowaehrung, !toepfe.isEmpty else { return [] }
        // Ohne einen einzigen Euro-Betrag sind die Summen unbekannt, nicht 0: „–“ wie in App und Steuer-PDF
        // (ChatGPT-Gegenprüfung 22.12.2026, Befund 21).
        let zeilen: [[String]] = toepfe.map {
            $0.unbewertet ? [$0.topf.bezeichnung, "\($0.anzahl)", "–", "–", "–"]
                : [$0.topf.bezeichnung, "\($0.anzahl)", Format.zahl($0.gewinne), Format.zahl($0.verluste),
                   Format.zahl($0.saldo)]
        }
        var t = ["\n## Steuer-Orientierung \(b.steuerjahr) bis Ende des Zeitraums in EUR (keine Steuerberechnung)",
                 Format.tabelle(["Topf", "Trades", "Gewinne", "Verluste", "Saldo"], zeilen)]
        let ohneEuro = toepfe.map(\.ohneEuro).reduce(0, +)
        if ohneEuro > 0 { t.append("\(ohneEuro) Trades ohne Euro-Kurs fehlen in den Summen.") }
        // Die App rechnet die Krypto-Zeile aus den Losen der Haltefrist (Befund 18). Die Datei trägt keine
        // Ausführungen: Hier bleibt die Näherung je Trade, und der Abschnitt sagt es, statt Gleichheit zu behaupten.
        let mitKrypto = toepfe.contains { $0.topf == .krypto }
        if mitKrypto {
            t.append("Krypto zählt hier je Trade (fremde Währung zum Kurs am Schlusstag). Die App rechnet diese Zeile "
                + "aus den Losen der Haltefrist, Kauf und Verkauf je zum eigenen Tageskurs: Die Zahlen können "
                + "abweichen, genauer ist die Steuerseite der App.")
        }
        if nurEineWaehrungGewaehlt {
            t.append("Nur die Trades in \(konto.waehrung) dieser Antwort; die Steuerseite der App zählt alle Währungen "
                + "des Kontos. Maßgeblich sind Steuerbescheinigung und Steuerberatung.")
        } else {
            t.append((mitKrypto ? "Übrige Summen" : "Summen")
                + " wie auf der Steuerseite der App; maßgeblich sind Steuerbescheinigung und Steuerberatung.")
        }
        return t
    }
}

/// Wortwahl wie in der App (RegelnView, SteuerView).
extension PropFirmPruefung.Art {
    var bezeichnung: String {
        switch self {
        case .tagesverlust: "Tagesverlust"
        case .gesamtverlust: "Gesamtgrenze"
        case .haltenUeberTageswechsel: "Halten über den Tageswechsel"
        case .haltenUeberWochenende: "Halten übers Wochenende"
        case .lotsJeTrade: "Lots je Trade"
        case .ohneStop: "Ohne Stop"
        }
    }
}

extension Verlusttopf {
    var bezeichnung: String {
        switch self {
        case .aktien: "Aktien"
        case .allgemein: "Allgemein (Fonds, Anleihen, Derivate, CFDs)"
        case .krypto: "Krypto (Haltefrist ein Jahr)"
        case .nichtZugeordnet: "Nicht zugeordnet"
        }
    }
}
