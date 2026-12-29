import Foundation
import TradingCore
import TradingStore

/// Reiter der Seite „Auswertung“ (vorher „Kennzahlen“; Tim 05.10.2026, Doc 02 Nr. 65).
enum Auswertungsreiter: String, CaseIterable, Identifiable {
    case ueberblick, zeit, setups, verhalten, risiko

    var id: String { rawValue }

    var titel: String {
        switch self {
        case .ueberblick: String(localized: "Überblick")
        case .zeit: String(localized: "Zeit")
        case .setups: String(localized: "Setups")
        case .verhalten: String(localized: "Verhalten")
        case .risiko: String(localized: "Risiko")
        }
    }
}

/// Auswahl für den Drill-down: Klick auf Zelle, Balken oder Kuchenstück zeigt diese Trades (IDs aus dem Kern).
struct Drilldown: Identifiable, Equatable {
    let titel: String
    let tradeIDs: [String]

    var id: String { titel + "|" + tradeIDs.joined(separator: ",") }
}

/// Eine Gruppe für Balkendiagramme: Name, Netto, Anzahl, Ø R und die Trades dahinter.
struct Balkenwert: Identifiable, Equatable {
    let id: String
    let name: String
    let netto: Decimal
    let anzahl: Int
    let durchschnittR: Decimal?
    let tradeIDs: [String]

    init(id: String, name: String, trades: [Trade]) {
        let kennzahlen = Kennzahlen(trades: trades)
        self.id = id
        self.name = name
        netto = kennzahlen.netto
        anzahl = kennzahlen.anzahl
        durchschnittR = kennzahlen.erwartungswertR
        tradeIDs = trades.map(\.id)
    }

    init(id: String, name: String, netto: Decimal, anzahl: Int, durchschnittR: Decimal?, tradeIDs: [String]) {
        self.id = id
        self.name = name
        self.netto = netto
        self.anzahl = anzahl
        self.durchschnittR = durchschnittR
        self.tradeIDs = tradeIDs
    }
}

/// Kosten eines Fehlermusters in Geld und R, aus den Befunden der App (gleiche Quelle wie die Seite Fehlermuster).
/// Eigener Typ, weil `Tiefenanalyse.fehlermusterKosten` eine `Auswertung` mit Zeitspanne braucht und die
/// Fehlermuster-Seite ihre Befunde mit den gelöschten Orders des Filters prüft.
struct Musterkosten: Identifiable, Equatable {
    let muster: Fehlermuster
    let anzahl: Int
    let netto: Decimal
    let summeR: Decimal?
    let tradeIDs: [String]

    var id: String { muster.rawValue }
}

/// Frei vergebene Merkmale eines Trades für die Merkmalauswertung des Kerns.
enum Merkmalart: String, CaseIterable, Identifiable {
    case tags, zustand, marktumfeld, setup

    var id: String { rawValue }

    var titel: String {
        switch self {
        case .tags: String(localized: "Tags")
        case .zustand: String(localized: "Zustand")
        case .marktumfeld: String(localized: "Marktumfeld")
        case .setup: String(localized: "Setup")
        }
    }
}

/// Daten der Auswertungsseite aus dem `AppModell`: Setups, Merkmale, Regeltreue, Musterkosten und Gruppen.
/// Beträge immer aus `angeglicheneTrades` (Anzeigewährung), wie Übersicht und Kennzahlen (Doc 40 W3).
@MainActor
enum Auswertungsquelle {
    /// Setup-Name je Trade-ID aus dem Journal; leere Namen fehlen. Ein Name je Setup, gleich wie es im Journal
    /// geschrieben ist (`AppModell.setupnamen`): „Ausbruch“ und „ausbruch“ sind in Balken, Anteilen, Stärken und
    /// im Drill-down eine Gruppe (dritte ChatGPT-Prüfung 23.12.2026, AÜ2).
    static func setups(_ modell: AppModell) -> [String: String] {
        modell.setupnamen.jeTrade(modell.setupsJeTicket)
    }

    /// Merkmale je Trade-ID für die gewählte Art. Tags liest der beobachtbare Modellzustand, Zustand, Marktumfeld
    /// und Setup das Journal.
    static func merkmale(_ modell: AppModell, art: Merkmalart) -> [String: [String]] {
        switch art {
        case .tags:
            return modell.tradeTags
        case .zustand:
            var ergebnis: [String: [String]] = [:]
            for (ticket, eintrag) in modell.journaleintraege {
                if let zustand = eintrag.zustand { ergebnis[ticket] = [zustandName(zustand)] }
            }
            return ergebnis
        case .marktumfeld:
            var ergebnis: [String: [String]] = [:]
            for (ticket, eintrag) in modell.journaleintraege {
                if let umfeld = eintrag.marktumfeld?.trimmingCharacters(in: .whitespacesAndNewlines), !umfeld.isEmpty {
                    ergebnis[ticket] = [umfeld]
                }
            }
            return ergebnis
        case .setup:
            return setups(modell).mapValues { [$0] }
        }
    }

    /// Name der Gruppe ohne Eintrag je Merkmal; bei Setup der Name aus der Aufteilung nach Setup.
    static func ohneMerkmalName(_ art: Merkmalart) -> String {
        switch art {
        case .tags: String(localized: "ohne Tag")
        case .zustand: String(localized: "ohne Zustand")
        case .marktumfeld: String(localized: "ohne Marktumfeld")
        case .setup: Gruppenname.setup(Gruppenname.ohneSetup)
        }
    }

    /// Gruppen der Karte „Tags, Zustand und Marktumfeld“: die ersten zwölf Merkmale, danach die Trades ohne Eintrag
    /// als eigene Gruppe mit denselben Kennzahlen, wie die Aufteilung nach Setup sie führt. Vorher nannte die Karte
    /// von ihnen nur die Zahl; ihr Netto fehlte (sechste ChatGPT-Prüfung 27.12.2026, G18). Ein Merkmal, das wie
    /// diese Gruppe heißt, steht in Anführungszeichen (`Gruppenname.neben`). Ohne ein einziges Merkmal ist die Liste
    /// leer: Dann sagt die Karte, wo es eingetragen wird.
    static func merkmalgruppen(_ auswertung: Merkmalauswertung, art: Merkmalart) -> [Merkmalauswertung.JeMerkmal] {
        guard !auswertung.merkmale.isEmpty else { return [] }
        let ohne = ohneMerkmalName(art)
        var gruppen: [Merkmalauswertung.JeMerkmal] = []
        for je in auswertung.merkmale.prefix(12) {
            var gruppe = je
            gruppe.merkmal = Gruppenname.neben(ohne, je.merkmal)
            gruppen.append(gruppe)
        }
        if var rest = auswertung.ohneGruppe {
            rest.merkmal = ohne
            gruppen.append(rest)
        }
        return gruppen
    }

    static func zustandName(_ zustand: Int) -> String {
        String(localized: "Zustand \(zustand) von 5")
    }

    /// Anteil der Trades ohne Regelverstoß (eigene und Prop-Firm-Regeln), 0 bis 1: die Quote der Disziplin-Kurve,
    /// dieselbe Zahl wie in Monatsbericht und Erweiterung. Trades ohne Wechselkurs zählen mit; vorher fehlte ihr
    /// Verstoß, und die App kam auf eine höhere Quote als die Erweiterung (ChatGPT-Nachprüfung 23.12.2026, N17).
    /// `nil` ohne Regeln und Journalbewertungen: Dann verteilt der Kern die Gewichte ohne Regeltreue neu. Als Regel
    /// zählt auch die Grenze einer Playbook-Karte (`regelnAktiv`); vorher galt ein Konto mit Grenzen nur an den
    /// Karten als regellos, und der Score ließ ihre Verstöße aus (N3). Die Journalbewertung sucht der Kern an allen
    /// Trades der Kurve (`Leistungsscore.regeltreue`), auch an denen ohne Wechselkurs: Vorher schaltete die einzige
    /// Bewertung an einem Trade ohne Kurs die Regeltreue nicht ein (dritte ChatGPT-Prüfung 23.12.2026, D15).
    static func regeltreue(_ modell: AppModell) -> Decimal? {
        let eintraege = modell.journaleintraege
        return Leistungsscore.regeltreue(modell.disziplin, regelnAktiv: modell.regelnAktiv) {
            eintraege[$0]?.regeltreue != nil
        }
    }

    /// Kosten je Fehlermuster, teuerstes zuerst; Muster ohne Trades fehlen.
    static func musterkosten(_ modell: AppModell) -> [Musterkosten] {
        let kosten = modell.befunde.filter { !$0.trades.isEmpty }.map {
            Musterkosten(muster: $0.muster, anzahl: $0.trades.count, netto: $0.netto, summeR: $0.summeR,
                         tradeIDs: $0.trades)
        }
        return kosten.sorted { $0.netto < $1.netto }
    }

    /// Gruppen je Schlüssel, nach Netto absteigend; `name` macht aus dem Schlüssel den Text.
    static func gruppen(_ trades: [Trade], schluessel: (Trade) -> String?, name: (String) -> String) -> [Balkenwert] {
        var jeSchluessel: [String: [Trade]] = [:]
        for trade in trades {
            guard let s = schluessel(trade) else { continue }
            jeSchluessel[s, default: []].append(trade)
        }
        let werte = jeSchluessel.keys.map { Balkenwert(id: $0, name: name($0), trades: jeSchluessel[$0] ?? []) }
        return werte.sorted { $0.netto != $1.netto ? $0.netto > $1.netto : $0.name < $1.name }
    }

    /// Wochentag (1 = Montag) oder Stunde der Eröffnung aus den Zellen der Heatmap, damit Balken und Heatmap
    /// dieselben Trades zählen.
    static func zusammengefasst(_ heatmap: Tiefenanalyse.Heatmap, nachWochentag: Bool) -> [Balkenwert] {
        var jeSchluessel: [Int: [Tiefenanalyse.HeatmapZelle]] = [:]
        for zelle in heatmap.zellen {
            jeSchluessel[nachWochentag ? zelle.wochentag : zelle.stunde, default: []].append(zelle)
        }
        return jeSchluessel.keys.sorted().map { schluessel in
            let zellen = jeSchluessel[schluessel] ?? []
            let netto: Decimal = zellen.map(\.netto).reduce(0, +)
            let anzahl = zellen.map(\.anzahl).reduce(0, +)
            let mitR = zellen.map(\.anzahlMitR).reduce(0, +)
            var summeR: Decimal = 0
            for zelle in zellen {
                if let r = zelle.durchschnittR { summeR += r * Decimal(zelle.anzahlMitR) }
            }
            let name = nachWochentag ? Gruppenname.wochentag("\(schluessel)") : stundeName(schluessel)
            return Balkenwert(id: "\(schluessel)", name: name, netto: netto, anzahl: anzahl,
                              durchschnittR: mitR > 0 ? summeR / Decimal(mitR) : nil,
                              tradeIDs: zellen.flatMap(\.tradeIDs))
        }
    }

    static func stundeName(_ stunde: Int) -> String {
        String(localized: "\(String(format: "%02d", stunde)) Uhr")
    }

    /// Kurzname des Wochentags für die Heatmap, 1 = Montag.
    static func wochentagKurz(_ tag: Int) -> String {
        switch tag {
        case 1: String(localized: "Mo")
        case 2: String(localized: "Di")
        case 3: String(localized: "Mi")
        case 4: String(localized: "Do")
        case 5: String(localized: "Fr")
        case 6: String(localized: "Sa")
        default: String(localized: "So")
        }
    }

    /// Name eines Anteils im Donut.
    static func anteilName(_ anteil: Tiefenanalyse.Anteil) -> String {
        switch anteil.art {
        case .rest: return String(localized: "Rest")
        case .ohne: return String(localized: "ohne Zuordnung")
        case .eintrag: break
        }
        switch anteil.schluessel {
        case "gewinner": return String(localized: "Gewinner")
        case "verlierer": return String(localized: "Verlierer")
        case "breakeven": return String(localized: "Null")
        case Side.buy.rawValue: return Format.richtung(.buy)
        case Side.sell.rawValue: return Format.richtung(.sell)
        default: return Fehlermuster(rawValue: anteil.schluessel)?.titel ?? anteil.schluessel
        }
    }

    /// Text einer Dimension bei Stärken und Schwächen.
    static func gruppenName(_ befund: Tiefenanalyse.Gruppenbefund) -> String {
        switch befund.dimension {
        case .wochentag: return Gruppenname.wochentag(befund.schluessel)
        case .stunde: return Int(befund.schluessel).map(stundeName) ?? befund.schluessel
        case .haltedauer: return Gruppenname.haltedauer(befund.schluessel)
        // Ein Wert, der wörtlich „ohne Setup“ heißt, steht in Anführungszeichen wie ein Setup dieses Namens: In der
        // Liste stehen Werte und die Gruppe ohne Setup untereinander (sechste ChatGPT-Prüfung 27.12.2026, G17).
        case .symbol: return Gruppenname.neben(Gruppenname.setup(Gruppenname.ohneSetup), befund.schluessel)
        // Die Trades ohne Setup heißen wie in der Aufteilung nach Setup: „ohne Setup“ (`Gruppenname.setup`).
        case .setup:
            guard befund.schluessel != Tiefenanalyse.Gruppenbefund.ohneSetup else { return Gruppenname.setup(befund.schluessel) }
            return String(localized: "Setup \(befund.schluessel)")
        case .monat: return monatName(befund.schluessel)
        }
    }

    /// „JJJJ-MM“ als „Oktober 2026“.
    static func monatName(_ schluessel: String) -> String {
        let teile = schluessel.split(separator: "-")
        guard teile.count == 2, let jahr = Int(teile[0]), let monat = Int(teile[1]) else { return schluessel }
        return monatName(jahr: jahr, monat: monat)
    }

    static func monatName(jahr: Int, monat: Int) -> String {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = .current
        guard let datum = kalender.date(from: DateComponents(year: jahr, month: monat, day: 15)) else {
            return "\(monat)/\(jahr)"
        }
        return Format.monat(datum)
    }

    /// Name eines Basiswerts in der Karte „Setups und Basiswerte“. Die Liste steht neben der Liste der Setups mit
    /// ihrer Gruppe „ohne Setup“: Ein Wert, der wörtlich so heißt, steht in Anführungszeichen wie unter „Stärken
    /// und Schwächen“ (`gruppenName`). Vorher trugen zwei Balken derselben Karte denselben Namen mit verschiedenen
    /// Zahlen (siebte ChatGPT-Prüfung 28.12.2026, H23).
    static func basiswertName(_ name: String) -> String {
        Gruppenname.neben(Gruppenname.setup(Gruppenname.ohneSetup), name)
    }

    /// Satz für eine Karte, die keine Gruppe zu zeigen hat, obwohl der Zeitraum Trades enthält: Dann fehlt jedem
    /// der EZB-Kurs am Schlusstag, und keiner steht in den Summen (`AppModell.angeglicheneTrades`).
    static var ohneTradesInSummen: String {
        String(localized: "Kein Trade im gewählten Zeitraum steht in den Summen: Allen fehlt der EZB-Kurs am Schlusstag.")
    }

    /// Leer-Meldung einer Karte der Auswertung. Steht kein Trade des Zeitraums in den Summen, weil allen der EZB-Kurs
    /// am Schlusstag fehlt, nennt sie diesen Grund (`ohneTradesInSummen`); sonst bleibt der Satz der Karte. Vorher
    /// sagten Heatmap, Balken, Verteilung und Tagesverlauf dann „Keine Trades …“ oder „Kein Trade mit bekanntem
    /// Risiko“, obwohl der Zeitraum Trades hat (achte ChatGPT-Prüfung 29.12.2026, I11).
    /// - Parameters:
    ///   - sonst: Satz der Karte für einen Zeitraum ohne passende Trades.
    ///   - inSummen: Trades des Zeitraums in den Summen (`AppModell.angeglicheneTrades`).
    ///   - ohneKurs: Trades des Zeitraums ohne EZB-Kurs am Schlusstag (`AppModell.waehrungsstand`).
    static func leerMeldung(_ sonst: String, inSummen: Int, ohneKurs: Int) -> String {
        inSummen == 0 && ohneKurs > 0 ? ohneTradesInSummen : sonst
    }

    /// Hinweis der Karte „Aufschlüsselung“ statt der Tabelle; `nil` ab zwei Gruppen. Vorher stand „Nur eine Gruppe“
    /// auch bei null Gruppen (siebte ChatGPT-Prüfung 28.12.2026, H21).
    static func aufschluesselungHinweis(gruppen: Int) -> String? {
        if gruppen <= 0 { return ohneTradesInSummen }
        if gruppen == 1 {
            return String(localized: "Nur eine Gruppe im gewählten Zeitraum. Ein anderes Merkmal oder ein längerer Zeitraum zeigt Unterschiede.")
        }
        return nil
    }

    /// Hinweis der Karte „Monate“; `nil` ab zwei Monaten. Vorher stand „Nur ein Monat“ auch bei null Monaten
    /// (siebte ChatGPT-Prüfung 28.12.2026, H21).
    static func monateHinweis(monate: Int) -> String? {
        if monate <= 0 { return ohneTradesInSummen }
        if monate == 1 {
            return String(localized: "Nur ein Monat im gewählten Zeitraum. Unter „Zeitraum“ alle Monate wählen, um Monate zu vergleichen.")
        }
        return nil
    }
}

extension AppModell {
    /// Leer-Meldung einer Karte der Auswertung für den gewählten Zeitraum: `sonst`, bei vollständiger Kurslücke der
    /// Satz dazu (`Auswertungsquelle.leerMeldung`; achte ChatGPT-Prüfung 29.12.2026, I11).
    func leerMeldung(_ sonst: String) -> String {
        Auswertungsquelle.leerMeldung(sonst, inSummen: angeglicheneTrades.count, ohneKurs: waehrungsstand.ohneKurs)
    }

    /// Leistungsscore des gewählten Zeitraums, gerechnet in Kontowährung wie im Kern und in der Erweiterung, auch
    /// wenn die App Summen in einer anderen Währung zeigt. In der Anzeigewährung verschoben die Tageskurse
    /// Gewinn-Verlust-Verhältnis, Profitfaktor und Drawdown: Dieselben Trades bekamen in App und Erweiterung
    /// verschiedene Punkte (ChatGPT-Nachprüfung 23.12.2026, N18). `nil` unter `Leistungsscore.mindestanzahl` Trades.
    var leistungsscore: Leistungsscore? {
        Leistungsscore(trades: kontoTrades, zeitzone: zeitzone, regeltreue: Auswertungsquelle.regeltreue(self),
                       richtwerte: scoreRichtwerte)
    }

    /// Satz der Score-Karte, solange die Anzeigewährung von der Kontowährung abweicht; sonst `nil`.
    var scoreWaehrungshinweis: String? {
        let konto = waehrung.uppercased()
        let anzeige = summenwaehrung
        guard anzeige != konto else { return nil }
        return String(localized: "Der Score rechnet in Kontowährung \(konto), nicht in der Anzeigewährung \(anzeige).")
    }
}
