import Foundation
import TradingCore

/// Werkzeug-Argumente, aufgelöst gegen die Exportdatei: welches Konto, welcher Zeitraum.
public struct Anfrage: Sendable {
    public var export: JournalExport
    public var konto: JournalExport.Kontodaten
    public var zeitraum: Zeitspanne
    /// Hinweis, wenn der Zeitraum nicht ausdrücklich gewählt wurde.
    public var vorgabe: String?
    /// Kontowährung laut Export; `konto` enthält nur Trades in `konto.waehrung` (Summen nie über Währungen).
    public var kontowaehrung: String = ""
    /// Trades des Kontos in anderen Währungen, je Währung; sie stehen nicht in den Summen dieser Antwort.
    public var andereWaehrungen: [String: [Trade]] = [:]
    /// Trades in fremder Währung ohne EZB-Kurs, wenn diese Anfrage in Kontowährung rechnet (wie
    /// `Waehrungsangleich.ohneKurs` der App); sonst leer. Sie zählen bei den Regeln nach Anzahl mit, ohne Betrag.
    public var ohneKurs: [Trade] = []
    /// Mit EZB-Referenzkursen in die Kontowährung umgerechnete Trades, Anzahl je Ursprungswährung.
    public var umgerechnet: [String: Int] = [:]
    /// Alle Trades des Kontos vor Währungswahl und Umrechnung, für `Zeitraumbericht` (Steuer, Umrechnung wie die App).
    public var alleTrades: [Trade] = []
    /// Kurse der Datei, wenn diese Anfrage in die Kontowährung umrechnet; sonst `nil`.
    public var angleichskurse: Referenzkurse?
    /// Gesuchte Tickets (`ticket`, mehrere mit Komma); leer ohne Filter.
    public var tickets: [String] = []
    /// `waehrung` war ausdrücklich angegeben: Die Antwort gilt dann nur den Trades mit dieser Originalwährung,
    /// auch ohne Gleichgesetztes (USDC im USD-Konto) und ohne Umrechnung.
    public var waehrungGewaehlt = false

    public var zeitzone: TimeZone { export.nutzerZeitzone }
    /// Kalender des Nutzers für Zeitraumfilter: Buchungen nur mit Datum zählen mit ihrem Buchungstag
    /// (`Zeitspanne.enthaelt(_:kalender:)`, ChatGPT-Gegenprüfung 22.12.2026, Befund 20).
    var kalender: Calendar { Self.kalender(zeitzone) }

    static func kalender(_ zeitzone: TimeZone) -> Calendar {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return kalender
    }
    /// Kurzname mit Kontoart (`JournalExport.bezeichnung`, E1).
    public var kontoname: String { export.bezeichnung(konto) }

    /// Zeitraum aus `monat` („JJJJ-MM“), `woche` (ein Tag der Woche, „JJJJ-MM-TT“), `kw` (ISO-Kalenderwoche,
    /// „JJJJ-Www“ oder „JJJJ-WW“) oder `von` und `bis` („JJJJ-MM-TT“, beide einschließlich). Ohne Angabe:
    /// der letzte Monat mit Trades, mit `ticket` die Monate dieser Trades. Konto über `konto` (Endziffern oder
    /// Broker), bei nur einem Konto entbehrlich.
    /// Ohne `waehrung` rechnet sie Trades in fremder Währung mit den EZB-Kursen der Datei in die Kontowährung um
    /// (`Waehrungsangleich` wie die App); ohne Kurs bleiben sie draußen. Mit `waehrung` oder ohne Kurse in der Datei
    /// nur Trades dieser Währung; ohne Angabe die Kontowährung, gibt es darin keine Trades (auch keine
    /// gleichgesetzten wie USDT im USD-Konto), die häufigste.
    public static func lies(_ argumente: [String: String], export: JournalExport) throws -> Anfrage {
        var konto = try waehleKonto(argumente["konto"], in: export)
        let alleTrades = konto.trades
        var angleichskurse: Referenzkurse?
        let kontowaehrung = konto.waehrung.uppercased()
        var (waehrung, andere) = try waehleWaehrung(argumente["waehrung"], konto)
        var umgerechnet: [String: Int] = [:]
        let wunsch = argumente["waehrung"]?.trimmingCharacters(in: .whitespaces) ?? ""
        // Ohne Kurse in der Datei gleicht sie trotzdem an, wenn sie in der Kontowährung rechnet: Gleichgesetztes
        // (USDT wie USD) zählt wie in App und Bericht mit, statt einmal in den Summen und einmal als „ohne Kurs“.
        if wunsch.isEmpty, export.angleichskurse != nil || waehrung == kontowaehrung, konto.trades.contains(where: {
            $0.waehrung(kontowaehrung: kontowaehrung) != kontowaehrung
        }) {
            // Kurstag in deutscher Zeit wie in App und Bericht (Dritter Gegencheck G6).
            let angleich = Waehrungsangleich(konto.trades, kontowaehrung: kontowaehrung, kurse: export.angleichskurse)
            for t in konto.trades where angleich.umgerechnet.contains(t.id) {
                umgerechnet[t.waehrung(kontowaehrung: kontowaehrung), default: 0] += 1
            }
            andere = Dictionary(grouping: angleich.ohneKurs) { $0.waehrung(kontowaehrung: kontowaehrung) }
            waehrung = kontowaehrung
            konto.trades = angleich.trades
            angleichskurse = export.angleichskurse
        } else {
            konto.trades = konto.trades.filter { $0.waehrung(kontowaehrung: kontowaehrung) == waehrung }
            // Das geplante Risiko steht in Kontowährung; gegen Ergebnisse in anderer Währung gäbe es ein falsches R.
            // Umgerechnete Trades (oben) behalten es wie in der App (AppModell, nach dem Angleich).
            if waehrung != kontowaehrung { konto.trades = konto.trades.map { $0.mitGeplantemRisiko(nil) } }
        }
        konto.waehrung = waehrung
        // Ziele sind in Kontowährung eingetragen; gegen die Summen einer anderen Währung sind sie bedeutungslos.
        // Die Handelsregeln bleiben ganz: Geprüft wird immer das ganze Konto in Kontowährung (`regelkonto`), nie
        // gegen die Beträge dieser Antwort. Vorher fielen hier die Betragsgrenzen weg, die Prop-Firm-Grenze blieb
        // und maß an fremden Beträgen (vierte ChatGPT-Prüfung 24.12.2026, E13 und E14).
        if waehrung != kontowaehrung { konto.ziele = [] }
        // In Kontowährung ohne Wahl sind die übrigen Trades genau die ohne Kurs, mit oder ohne Kurse in der Datei.
        let ohneKurs = wunsch.isEmpty && waehrung == kontowaehrung ? andere.values.flatMap { $0 } : []
        let zone = export.nutzerZeitzone
        let kalender = Self.kalender(zone)
        var vorgabe: String?
        let zeitraum: Zeitspanne
        let tickets = (argumente["ticket"] ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let gesucht = konto.trades.filter { tickets.contains($0.id) }
        if !tickets.isEmpty, gesucht.isEmpty {
            let fremd = alleTrades.first { tickets.contains($0.id) }?.waehrung(kontowaehrung: kontowaehrung)
            throw AnfrageFehler.ticketUnbekannt(tickets.joined(separator: ", "), export.bezeichnung(konto), fremd)
        }
        if let text = argumente["monat"] {
            let teile = zahlen(text)
            guard teile.count == 2, let z = Zeitspanne.monat(jahr: teile[0], monat: teile[1], zeitzone: zone) else {
                throw AnfrageFehler.ungueltigerMonat(text)
            }
            zeitraum = z
        } else if let text = argumente["kw"] {
            zeitraum = try kalenderwoche(text, zone)
        } else if let text = argumente["woche"] {
            zeitraum = Zeitspanne.woche(mit: try tag(text, zone), zeitzone: zone)
        } else if argumente["von"] != nil || argumente["bis"] != nil {
            guard let von = argumente["von"], let bis = argumente["bis"] else { throw AnfrageFehler.vonOhneBis }
            guard let z = Zeitspanne.tage(von: try komponenten(von), bis: try komponenten(bis), zeitzone: zone) else {
                throw AnfrageFehler.bisVorVon(von, bis)
            }
            zeitraum = z
        } else if let erster = gesucht.map({ $0.schlussImKalender(kalender) }).min(),
                  let letzter = gesucht.map({ $0.schlussImKalender(kalender) }).max() {
            zeitraum = Zeitspanne(von: Zeitspanne.monat(mit: erster, zeitzone: zone).von,
                                  bis: Zeitspanne.monat(mit: letzter, zeitzone: zone).bis)
            vorgabe = "Kein Zeitraum angegeben, daher die Monate der gesuchten Tickets."
        } else {
            // Fehlt jedem Trade des Kontos der EZB-Kurs, nennt die Meldung die Kurslücke, nicht „keine Trades“
            // (achte ChatGPT-Prüfung 29.12.2026, Nebenbeobachtung zu I11).
            guard let letzter = konto.trades.map({ $0.schlussImKalender(kalender) }).max() else {
                throw AnfrageFehler.ohneTrades(export.bezeichnung(konto), ohneKurs: ohneKurs,
                                               kontowaehrung: kontowaehrung)
            }
            zeitraum = Zeitspanne.monat(mit: letzter, zeitzone: zone)
            vorgabe = "Kein Zeitraum angegeben, daher der letzte Monat mit Trades."
        }
        return Anfrage(export: export, konto: konto, zeitraum: zeitraum, vorgabe: vorgabe,
                       kontowaehrung: kontowaehrung, andereWaehrungen: andere, ohneKurs: ohneKurs,
                       umgerechnet: umgerechnet, alleTrades: alleTrades, angleichskurse: angleichskurse,
                       tickets: tickets, waehrungGewaehlt: !wunsch.isEmpty)
    }

    /// Gewählte Währung und die Trades der übrigen Währungen des Kontos.
    static func waehleWaehrung(_ wunsch: String?, _ konto: JournalExport.Kontodaten) throws
        -> (String, [String: [Trade]]) {
        let kontowaehrung = konto.waehrung.uppercased()
        let jeWaehrung = Dictionary(grouping: konto.trades) { $0.waehrung(kontowaehrung: kontowaehrung) }
        let wunsch = wunsch?.trimmingCharacters(in: .whitespaces).uppercased() ?? ""
        let gewaehlt: String
        if !wunsch.isEmpty {
            guard wunsch == kontowaehrung || jeWaehrung[wunsch] != nil else {
                throw AnfrageFehler.waehrungUnbekannt(wunsch, Set(jeWaehrung.keys).union([kontowaehrung]).sorted())
            }
            gewaehlt = wunsch
        } else if let haeufigste = jeWaehrung.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }),
                  // Gleichgesetztes zählt wie die Kontowährung: Dann rechnet die Antwort in ihr und behält Plan und
                  // Betragsgrenzen wie die App (ChatGPT-Gegenprüfung 22.12.2026, Befund 17). Das gilt in beide
                  // Richtungen, auch für USD-Trades in einem Konto in USDT oder USDC.
                  !jeWaehrung.keys.contains(where: { gleichgesetzt($0, kontowaehrung) }) {
            gewaehlt = haeufigste.key
        } else {
            gewaehlt = kontowaehrung
        }
        var andere = jeWaehrung
        andere[gewaehlt] = nil
        return (gewaehlt, andere)
    }

    /// Ob zwei Währungen ohne Kurs eins zu eins zählen: dieselbe oder gleichgesetzte (`Referenzkurse.gleichgesetzt`,
    /// USDT und USDC wie USD). Verglichen wird wie in `Referenzkurse.umrechnen`, also in beide Richtungen.
    static func gleichgesetzt(_ a: String, _ b: String) -> Bool {
        func code(_ waehrung: String) -> String {
            let gross = waehrung.uppercased()
            return Referenzkurse.gleichgesetzt[gross] ?? gross
        }
        return code(a) == code(b)
    }

    var musterSchwellen: Fehlermuster.Schwellen {
        var schwellen = Fehlermuster.Schwellen()
        schwellen.maxTradesProTag = konto.regeln?.maxTradesJeTag
        return schwellen
    }

    /// Trades des Kontos, die nicht in den Summen dieser Antwort stehen: ohne Kurs oder in einer anderen Währung als
    /// der gewählten. Sie sind Umfeld der Fehlermuster: Ob ein Trade der zweite Einstieg seines Tages war, hängt
    /// nicht davon ab, welche Währung die Antwort zeigt. In der Regelprüfung zählen sie über `regelkonto` mit, mit
    /// Kurs auch an den Betragsgrenzen.
    var andereTrades: [Trade] { andereWaehrungen.values.flatMap { $0 } }

    /// Fehlermuster mit dem ganzen Konto als Umfeld wie im Zeitraumbericht (`bericht()`): Ein Einstieg oder Verlust
    /// davor zählt, auch wenn sein Betrag fehlt (ChatGPT-Prüfung 23.12.2026, D12).
    public func auswertung() -> Auswertung {
        Auswertung(trades: konto.trades, umfeld: andereTrades, geloeschteOrders: konto.geloeschteOrders,
                   zeitraum: zeitraum, zeitzone: zeitzone, schwellen: musterSchwellen,
                   kontowaehrung: waehrungOhneAngabe)
    }

    /// Das ganze Konto in Kontowährung für die Regelprüfung, gerechnet wie in der App (`Waehrungsangleich` mit den
    /// Kursen der Datei): fremde Währungen zum EZB-Kurs am Schlusstag, ohne Kurs nur bei den Anzahl-Regeln. Eigene
    /// Regeln und Prop-Firm-Grenzen gelten dem ganzen Konto und lauten auf seine Währung. Welche Währung eine Antwort
    /// zeigt, wählt nur, an welchen Trades sie die Verstöße nennt: Das Urteil über einen Trade bleibt dasselbe
    /// (vierte ChatGPT-Prüfung 24.12.2026, E13 und E14).
    var regelkonto: Waehrungsangleich {
        Waehrungsangleich(alleTrades, kontowaehrung: waehrungOhneAngabe, kurse: export.angleichskurse)
    }

    /// Währung der Trades ohne eigene Angabe (von Hand eingetragen, Ticket): die des Kontos, auch wenn die Antwort
    /// mit `waehrung` eine andere zeigt und `konto.waehrung` dann diese ist. „Verbilligen“ vergleicht Kurse nur in
    /// einer Währung (`Fehlermuster.pruefe`; vierte ChatGPT-Prüfung 24.12.2026, E11).
    var waehrungOhneAngabe: String { kontowaehrung.isEmpty ? konto.waehrung : kontowaehrung }

    /// Zahl aus den Werkzeug-Argumenten als Text. Ganze Zahlen wie „5“, alles andere (2.5, 1e100, NaN)
    /// unverändert als Text, damit die Prüfung danach es ablehnt, statt dass die Umwandlung den Server beendet.
    public static func zahltext(_ wert: Double) -> String {
        Int(exactly: wert).map { String($0) } ?? String(wert)
    }

    static func waehleKonto(_ wunsch: String?, in export: JournalExport) throws -> JournalExport.Kontodaten {
        let konten = export.konten
        // Mit Kontoart, damit „demo“ oder „echtgeld“ ein Konto wählt; der reine Kurzname (Frag Henry) trifft
        // weiter genau.
        let namen = konten.map(export.bezeichnung)
        let kurz = konten.map(export.kurzname)
        guard !konten.isEmpty else { throw AnfrageFehler.keineKonten }
        let wunsch = wunsch?.trimmingCharacters(in: .whitespaces) ?? ""
        if wunsch.isEmpty {
            guard konten.count == 1 else { throw AnfrageFehler.kontoUnklar(namen) }
            return konten[0]
        }
        var treffer = konten.indices.filter {
            konten[$0].kontonummer.hasSuffix(wunsch) || namen[$0].localizedCaseInsensitiveContains(wunsch)
        }
        // Genau der Kurzname oder genau die Nummer gewinnt, wenn der Wunsch auch in anderen Namen steckt.
        let genau = treffer.filter {
            namen[$0].caseInsensitiveCompare(wunsch) == .orderedSame || kurz[$0].caseInsensitiveCompare(wunsch) == .orderedSame
                || konten[$0].kontonummer == wunsch
        }
        if genau.count == 1 { treffer = genau }
        if treffer.count == 1 { return konten[treffer[0]] }
        throw treffer.isEmpty
            ? AnfrageFehler.kontoUnbekannt(wunsch, namen)
            : AnfrageFehler.kontoUnklar(treffer.map { namen[$0] })
    }

    private static func zahlen(_ text: String) -> [Int] {
        let teile = text.trimmingCharacters(in: .whitespaces).split(separator: "-").map { Int($0) }
        return teile.contains(nil) ? [] : teile.compactMap { $0 }
    }

    /// ISO-Kalenderwoche aus „2026-W40“, „2026-w40“ oder „2026-40“.
    private static func kalenderwoche(_ text: String, _ zone: TimeZone) throws -> Zeitspanne {
        let teile = zahlen(text.uppercased().replacingOccurrences(of: "W", with: ""))
        guard teile.count == 2, let z = Zeitspanne.kalenderwoche(jahr: teile[0], woche: teile[1], zeitzone: zone) else {
            throw AnfrageFehler.ungueltigeKalenderwoche(text)
        }
        return z
    }

    private static func komponenten(_ text: String) throws -> DateComponents {
        let teile = zahlen(text)
        guard teile.count == 3 else { throw AnfrageFehler.ungueltigesDatum(text) }
        return DateComponents(year: teile[0], month: teile[1], day: teile[2])
    }

    private static func tag(_ text: String, _ zone: TimeZone) throws -> Date {
        guard let z = Zeitspanne.tage(von: try komponenten(text), bis: try komponenten(text), zeitzone: zone) else {
            throw AnfrageFehler.ungueltigesDatum(text)
        }
        return z.von
    }
}

public enum AnfrageFehler: Error, Equatable, Sendable {
    case keineKonten
    case kontoUnklar([String])
    case kontoUnbekannt(String, [String])
    case ungueltigerMonat(String)
    case ungueltigesDatum(String)
    case ungueltigeKalenderwoche(String)
    /// Ticket, Konto, Währung des Trades, wenn er nur in einer anderen Währung vorkommt.
    case ticketUnbekannt(String, String, String?)
    case vonOhneBis
    case bisVorVon(String, String)
    case keineTrades(String)
    /// Konto, Zahl der Trades ohne EZB-Kurs am Schlusstag, Kontowährung, Währungen dieser Trades: Das Konto hat
    /// Trades, aber keinen in den Summen (`AnfrageFehler.ohneTrades`).
    case keinTradeMitKurs(String, Int, String, [String])
    case waehrungUnbekannt(String, [String])

    /// Meldung für Claude, mit dem, was stattdessen geht.
    public var text: String {
        switch self {
        case .keineKonten:
            "KEINE KONTEN: Die Exportdatei enthält noch kein Konto. Erst in der App einen Auszug importieren."
        case let .kontoUnklar(konten):
            "KONTO UNKLAR: Bitte `konto` angeben, eines von: \(konten.joined(separator: "; "))."
        case let .kontoUnbekannt(wunsch, konten):
            "KONTO UNBEKANNT: „\(wunsch)“ passt zu keinem Konto. Vorhanden: \(konten.joined(separator: "; "))."
        case let .ungueltigerMonat(text):
            "UNGÜLTIGER MONAT: „\(text)“. Format JJJJ-MM, etwa 2025-05."
        case let .ungueltigesDatum(text):
            "UNGÜLTIGES DATUM: „\(text)“. Format JJJJ-MM-TT, etwa 2025-05-12."
        case let .ungueltigeKalenderwoche(text):
            "UNGÜLTIGE KALENDERWOCHE: „\(text)“. Format JJJJ-Www nach ISO, etwa 2026-W40."
        case let .ticketUnbekannt(ticket, konto, waehrung?):
            "TICKET NICHT IN DIESER ABFRAGE: „\(ticket)“ ist im Konto \(konto) ein Trade in \(waehrung) und fehlt "
                + "in diesen Summen; abfragen mit waehrung=\(waehrung)."
        case let .ticketUnbekannt(ticket, konto, nil):
            "TICKET UNBEKANNT: „\(ticket)“ steht nicht im Konto \(konto). Tickets nennt hole_trades in der ersten Spalte."
        case .vonOhneBis:
            "ZEITRAUM UNVOLLSTÄNDIG: `von` und `bis` nur zusammen angeben."
        case let .bisVorVon(von, bis):
            "ZEITRAUM UNGÜLTIG: \(von) bis \(bis). Gültige Tage angeben, `bis` nicht vor `von`."
        case let .keineTrades(konto):
            "KEINE TRADES: Für \(konto) sind noch keine abgeschlossenen Trades exportiert."
        case let .keinTradeMitKurs(konto, anzahl, kontowaehrung, waehrungen):
            "KEIN TRADE MIT EZB-KURS: Für \(konto) sind \(anzahl) abgeschlossene Trades exportiert, aber keiner hat "
                + "einen EZB-Kurs am Schlusstag. Sie lassen sich nicht in \(kontowaehrung) umrechnen und stehen in "
                + "keiner Summe. " + Anfrage.waehrungsweg(waehrungen)
        case let .waehrungUnbekannt(wunsch, vorhanden):
            "WÄHRUNG UNBEKANNT: „\(wunsch)“ kommt in diesem Konto nicht vor. "
                + "Vorhanden: \(vorhanden.joined(separator: ", "))."
        }
    }
}
