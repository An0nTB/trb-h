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
    static func gruppenname(_ schluessel: String?) -> String {
        guard let schluessel else { return ohneAngabe }
        var kern = Substring(schluessel)
        while kern.hasPrefix("„"), kern.hasSuffix("“") { kern = kern.dropFirst().dropLast() }
        return Setup.schluessel(String(kern)) == ohneAngabe.lowercased() ? "„\(schluessel)“" : schluessel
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

    /// Kennzahlen je Gruppe; „ohne Angabe“ zuletzt, sonst alphabetisch. Namen nach `Journalgruppe.gruppenname`.
    func gruppen(_ trades: [Trade], nach gruppe: Journalgruppe) -> [(name: String, kennzahlen: Kennzahlen)] {
        let setups = setupnamen
        return Dictionary(grouping: trades) { gruppe.schluessel(journal($0), setups: setups) }
            .sorted { a, b in
                switch (a.key, b.key) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _): return false
                }
            }
            .map { (name: Journalgruppe.gruppenname($0.key), kennzahlen: Kennzahlen(trades: $0.value)) }
    }

    /// Wie viele Trades eine Angabe haben: (Setup, Regeltreue, Zustand, Grund).
    func journalabdeckung(_ trades: [Trade]) -> (setup: Int, regeltreue: Int, zustand: Int, grund: Int) {
        let angaben = trades.compactMap { journal($0) }
        return (angaben.filter { $0.setup != nil }.count, angaben.filter { $0.regeltreue != nil }.count,
                angaben.filter { $0.zustand != nil }.count, angaben.filter { $0.grund != nil }.count)
    }
}
