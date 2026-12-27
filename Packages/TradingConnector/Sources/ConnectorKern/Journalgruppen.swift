import Foundation
import TradingCore

/// Aufteilung nach eigenen Journalangaben (Setup, Regeltreue, Zustand). Liegt im Connector,
/// weil der Rechenkern die Angaben nicht am Trade führt; gerechnet wird mit `Kennzahlen`.
public enum Journalgruppe: String, Sendable, CaseIterable {
    case setup, regeltreue, zustand

    var name: String {
        switch self {
        case .setup: "Setup"
        case .regeltreue: "Regeltreue"
        case .zustand: "Zustand"
        }
    }

    /// Gruppenname eines Trades; `nil` ohne Angabe. Getrennt von „ohne Angabe“ als Text,
    /// damit ein Setup, das zufällig so heißt, nicht mit den leeren zusammenfällt.
    /// - Parameter setups: ein Name je Setup, gleich wie es im Journal geschrieben ist (`Anfrage.setupnamen`).
    ///   Vorher gruppierte die Antwort nach dem Text: „Ausbruch“ und „ausbruch“ standen als zwei Setups da
    ///   (dritte ChatGPT-Prüfung 23.12.2026, AÜ2).
    func schluessel(_ angaben: Journalangaben?, setups: Setupnamen) -> String? {
        switch self {
        case .setup: return setups.name(angaben?.setup)
        case .regeltreue: return angaben?.regeltreue.map { $0 ? "nach Regeln" : "Regel gebrochen" }
        case .zustand: return angaben?.zustand.map { "\($0) von 5" }
        }
    }

    static let ohneAngabe = "ohne Angabe"

    /// Name der Gruppe in der Antwort: „ohne Angabe“ für die Trades ohne Angabe. Eine Angabe, die selbst so heißt
    /// (auch groß geschrieben oder schon in Anführungszeichen), steht in Anführungszeichen: So tragen zwei Gruppen
    /// nie denselben Namen. Vorher standen ein Setup „ohne Angabe“ und die Trades ohne Setup als zwei Zeilen mit
    /// einem Namen da (vierte ChatGPT-Prüfung 24.12.2026, E16).
    ///
    /// Verglichen wird der Name, wie eine Tabelle ihn zeigt (`Format.einzeilig`): Eine Karte „ohne  Angabe“ mit zwei
    /// Leerzeichen blieb sonst ohne Anführungszeichen und hieß nach dem Kürzen wie die Trades ohne Setup (fünfte
    /// ChatGPT-Prüfung 24.12.2026, F15).
    static func gruppenname(_ schluessel: String?) -> String {
        guard let schluessel else { return ohneAngabe }
        var kern = Substring(Format.einzeilig(schluessel))
        while kern.hasPrefix("„"), kern.hasSuffix("“") { kern = kern.dropFirst().dropLast() }
        return Setup.schluessel(String(kern)) == ohneAngabe.lowercased() ? "„\(schluessel)“" : schluessel
    }
}

/// Namen der Setups in Tabellen der Erweiterung: je Setup des Kontos einer, und keine zwei gleich.
///
/// Eine Tabellenzelle ist einzeilig und höchstens 40 Zeichen lang (`Format.kurz`). Danach können zwei Setups gleich
/// heißen, die in der App getrennt stehen: „A  B“ mit zwei Leerzeichen und „A B“, oder zwei lange Namen mit gleichem
/// Anfang. Das zweite trägt dann eine Nummer, „A B (2)“. Gleich heißt wie in der App ohne Blick auf Groß- und
/// Kleinschreibung (`Setup.schluessel`): „Day  Trade“ und „day trade“ sind zwei Setups und läsen sich sonst wie
/// eines. Die Namen entstehen aus allen Setups des Kontos, nicht aus denen des Zeitraums: So heißt ein Setup in
/// jeder Antwort zu diesem Konto aus derselben Datei gleich (fünfte ChatGPT-Prüfung 24.12.2026, F15).
///
/// Grenze: Die Nummer gilt je Konto und Datei. Kommt später ein Setup dazu, das gekürzt gleich heißt, oder führt
/// ein anderes Konto es schon, kann sie wandern.
struct Setupanzeige {
    /// Gruppenname je Setup-Text des Kontos.
    let setups: Setupnamen
    /// Anzeigename je Gruppenname (`Setupnamen.name`).
    private(set) var namen: [String: String] = [:]
    /// Die Anzeigenamen, die eine Nummer tragen.
    private(set) var nummeriert: Set<String> = []

    init(_ setups: Setupnamen) {
        self.setups = setups
        var vergeben: Set<String> = [Journalgruppe.ohneAngabe.lowercased()]
        // Wen das Kürzen nicht verändert, der behält den Namen; die Nummer bekommt der, den es verändert hat.
        let geordnet = Set(setups.jeSchluessel.values)
            .map { (name: $0, rang: Format.kurz($0, zeichen: 40) == $0 ? 0 : 1) }
            .sorted { ($0.rang, $0.name) < ($1.rang, $1.name) }
        for eintrag in geordnet {
            let kurz = Format.kurz(Journalgruppe.gruppenname(eintrag.name), zeichen: 40)
            var anzeige = kurz
            var nummer = 1
            while !vergeben.insert(anzeige.lowercased()).inserted {
                nummer += 1
                anzeige = "\(kurz) (\(nummer))"
            }
            namen[eintrag.name] = anzeige
            if nummer > 1 { nummeriert.insert(anzeige) }
        }
    }

    /// Name der Gruppe in einer Tabelle; `nil` sind die Trades ohne Setup.
    func name(_ gruppe: String?) -> String {
        guard let gruppe else { return Journalgruppe.ohneAngabe }
        return namen[gruppe] ?? Format.kurz(Journalgruppe.gruppenname(gruppe), zeichen: 40)
    }

    /// Derselbe Name zu einem Setup-Text, wie er im Journal oder an einer Karte steht; `nil` ohne Text.
    func zuText(_ text: String?) -> String? { setups.name(text).map { name($0) } }

    /// Satz zu den Nummern; `nil`, wenn keiner der gezeigten Namen eine trägt. Er nennt die Namen mit Nummer, denn
    /// ein Setup kann von sich aus „D x (2)“ heißen.
    func hinweis(_ gezeigt: [String]) -> String? {
        let mitNummer = Set(gezeigt).intersection(nummeriert).sorted().map { "„\($0)“" }
        guard !mitNummer.isEmpty else { return nil }
        return "Die Nummer bei \(mitNummer.joined(separator: ", ")) hat die Erweiterung angehängt: Ohne sie hieße das "
            + "Setup in der Tabelle wie ein anderes. Was beide unterscheidet (Leerraum, ein senkrechter Strich oder "
            + "Text hinter dem 40. Zeichen), zeigt die Tabelle nicht; in der App stehen sie getrennt."
    }
}

/// Was `hole_aufschluesselung` als `dimension` annimmt: Merkmale des Rechenkerns oder des Journals.
public enum Aufschluesselung: Sendable, Equatable {
    case kern(Aufteilung)
    case journal(Journalgruppe)
    /// Produktart laut Broker-Export (`Trade.produktart`).
    case produktart

    public init?(rawValue: String) {
        if rawValue == "produktart" {
            self = .produktart
        } else if let a = Aufteilung(rawValue: rawValue) {
            self = .kern(a)
        } else if let j = Journalgruppe(rawValue: rawValue) {
            self = .journal(j)
        } else {
            return nil
        }
    }

    public static var alleWerte: [String] {
        Aufteilung.allCases.map(\.rawValue) + Journalgruppe.allCases.map(\.rawValue) + ["produktart"]
    }
}

extension Anfrage {
    /// Journalangaben eines Trades dieses Kontos.
    public func journal(_ trade: Trade) -> Journalangaben? { konto.journal[trade.id] }

    /// Ein Name je Setup für Gruppen, aus allen Journaleinträgen dieses Kontos und den Karten der Datei: der Name
    /// der Karte, die gilt, sonst die erste Schreibweise im Journal. Dieselbe Rechnung wie in der App.
    var setupnamen: Setupnamen {
        Setupnamen(journal: konto.journal.values.compactMap(\.setup), karten: (export.playbook ?? []).map(\.name))
    }

    /// Namen der Setups für Tabellen dieses Kontos (`Setupanzeige`).
    var setupanzeige: Setupanzeige { Setupanzeige(setupnamen) }

    /// Kennzahlen je Gruppe; „ohne Angabe“ zuletzt, sonst alphabetisch, Setups nach dem Namen in der Tabelle. Namen
    /// nach `Journalgruppe.gruppenname`, bei Setups nach `Setupanzeige`: fertig für die Tabelle und nie zwei gleich.
    func gruppen(_ trades: [Trade], nach gruppe: Journalgruppe) -> [(name: String, kennzahlen: Kennzahlen)] {
        let setups = setupnamen
        let anzeige = Setupanzeige(setups)
        let gruppiert = Dictionary(grouping: trades) { gruppe.schluessel(journal($0), setups: setups) }
        let benannt: [(schluessel: String?, name: String, trades: [Trade])] = gruppiert.map {
            ($0.key, gruppe == .setup ? anzeige.name($0.key) : Journalgruppe.gruppenname($0.key), $0.value)
        }
        return benannt
            .sorted { a, b in
                switch (a.schluessel, b.schluessel) {
                // Setups nach dem gezeigten Namen: „A B“ steht vor „A B (2)“, das in der App „A  B“ heißt.
                case let (x?, y?): return gruppe == .setup ? a.name < b.name : x < y
                case (_?, nil): return true
                case (nil, _): return false
                }
            }
            .map { (name: $0.name, kennzahlen: Kennzahlen(trades: $0.trades)) }
    }

    /// Wie viele Trades eine Angabe haben: (Setup, Regeltreue, Zustand, Grund).
    func journalabdeckung(_ trades: [Trade]) -> (setup: Int, regeltreue: Int, zustand: Int, grund: Int) {
        let angaben = trades.compactMap { journal($0) }
        return (angaben.filter { $0.setup != nil }.count, angaben.filter { $0.regeltreue != nil }.count,
                angaben.filter { $0.zustand != nil }.count, angaben.filter { $0.grund != nil }.count)
    }
}
