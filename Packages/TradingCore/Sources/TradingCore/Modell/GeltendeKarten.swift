import Foundation

// Welche Karte gilt, und wie ein Setup in Gruppen heißt: eine Stelle für App, Speicher und Erweiterung.
//
// Das Feld „Setup“ im Journal ist freier Text und wird über `Setup.schluessel` mit den Karten verglichen. Neue Karten,
// die sich nur in Schreibweise oder Leerraum von einer vorhandenen unterscheiden, nimmt die Speicherung seit 0.34.0
// nicht mehr an; im Altbestand kann es „Day“ und „day“ nebeneinander geben. Dann gilt überall die erste in der
// Reihenfolge des Playbooks (nach Namen). Die zweite hat keine Wirkung: Ihre Grenzen prüft niemand, ihr
// Standard-Risiko gilt nie, in Auswertungen steht sie mit 0 da.

extension Setup {
    /// Die Karten, die gelten: je `schluessel` die erste der übergebenen Reihenfolge.
    public static func geltend(_ playbook: [Setup]) -> [Setup] {
        var gesehen = Set<String>()
        return playbook.filter { gesehen.insert(schluessel($0.name)).inserted }
    }

    /// Name der Karte, die für einen Setup-Namen aus dem Journal gilt; `nil` ohne Karte.
    /// - Parameter karten: Namen der Karten in der Reihenfolge des Playbooks.
    public static func geltenderName(_ setup: String, karten: [String]) -> String? {
        let gesucht = schluessel(setup)
        return karten.first { schluessel($0) == gesucht }
    }
}

extension Regelpruefung {
    /// Gibt es Regeln, an denen sich ein Trade messen lässt: eigene Regeln des Kontos oder eine Grenze (Trades je
    /// Tag, Haltedauer) an einer geltenden Karte. Danach richten sich die Regelkarten der Übersicht, der Satz „keine
    /// Regeln hinterlegt“ im Bericht und die Regeltreue im Score.
    ///
    /// Gefragt werden nur die geltenden Karten. Vorher zählte auch die Grenze einer zweiten Altkarte gleicher
    /// Schreibweise, die die Prüfung nie anwendet: 30 Verlierer mit dem Setup „Day“ bekamen neben einer Karte „day“
    /// mit Haltedauer 15 Punkte Regeltreue für eine Regel, die es für sie nicht gibt (dritte ChatGPT-Prüfung
    /// 23.12.2026, D16).
    public static func regelnAktiv(_ regeln: Handelsregeln?, playbook: [Setup]) -> Bool {
        !(regeln?.leer ?? true) || Setup.geltend(playbook).contains(where: \.hatRegelgrenze)
    }

    /// Hat eine geltende Karte eine Haltedauer-Regel? Nur dann zeigt die Ampel die Lampe „Haltedauer“ (D16).
    public static func haltedauerAktiv(_ playbook: [Setup]) -> Bool {
        Setup.geltend(playbook).contains { $0.haltedauer != nil }
    }
}

/// Namen der Setups für Gruppen und Auswertungen. Damit „Ausbruch“ und „ausbruch “ überall eine Gruppe sind und
/// überall gleich heißen, gibt es je `Setup.schluessel` einen Namen: den der Karte, die gilt, ohne Karte die erste
/// Schreibweise aus dem Journal (sortiert, ohne Leerraum am Rand; Großbuchstaben stehen dabei vor kleinen).
///
/// Vorher gruppierten App und Erweiterung nach dem Text, wie er im Journal steht: Ein Gewinner mit „Ausbruch“ und ein
/// Verlierer mit „ausbruch“ standen als zwei Setups mit 100 % und 0 % Treffern da, während Regelprüfung und
/// Playbook-Auswertung beide zur selben Karte zählten (dritte ChatGPT-Prüfung 23.12.2026, AÜ2).
public struct Setupnamen: Sendable, Equatable {
    /// Name je `Setup.schluessel`.
    public private(set) var jeSchluessel: [String: String]

    /// - Parameters:
    ///   - journal: Setup-Texte, wie sie im Journal stehen; am besten alle des Kontos und nicht nur die des
    ///     gewählten Zeitraums, damit ein Setup ohne Karte in jedem Zeitraum gleich heißt. Leere zählen nicht.
    ///   - karten: Namen der Karten in der Reihenfolge des Playbooks.
    public init(journal: some Sequence<String>, karten: [String] = []) {
        var namen: [String: String] = [:]
        for text in journal {
            let sauber = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sauber.isEmpty else { continue }
            let schluessel = Setup.schluessel(sauber)
            if let bisher = namen[schluessel], bisher <= sauber { continue }
            namen[schluessel] = sauber
        }
        // Die Karte gewinnt gegen die Schreibweise im Journal; von zwei Karten gleicher Schreibweise die erste.
        var mitKarte = Set<String>()
        for karte in karten {
            let schluessel = Setup.schluessel(karte)
            guard !schluessel.isEmpty, mitKarte.insert(schluessel).inserted else { continue }
            namen[schluessel] = karte.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        jeSchluessel = namen
    }

    /// Name der Gruppe zu einem Setup-Text aus dem Journal; `nil` ohne Angabe (kein Text oder nur Leerraum).
    public func name(_ text: String?) -> String? {
        guard let sauber = text?.trimmingCharacters(in: .whitespacesAndNewlines), !sauber.isEmpty else { return nil }
        return jeSchluessel[Setup.schluessel(sauber)] ?? sauber
    }

    /// Gruppenname je Trade aus dem Setup je Trade laut Journal; Trades ohne Angabe fehlen.
    public func jeTrade(_ setups: [String: String]) -> [String: String] {
        setups.compactMapValues { name($0) }
    }
}
