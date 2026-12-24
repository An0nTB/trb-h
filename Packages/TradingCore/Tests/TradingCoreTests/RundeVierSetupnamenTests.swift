import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befund E18 im Rechenkern: Verpasste Trades heißen je Setup
/// wie die Setups des Kontos, in jedem Zeitraum gleich. Dazu die Grundlage für E16 (App): Ein Setup-Name ist nie
/// leer, der leere Schlüssel gehört also allein den Trades ohne Angabe. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!

private func verpasst(_ id: String, _ tag: String, _ setup: String?) -> VerpassterTrade {
    VerpassterTrade(id: id, zeit: zeit("\(tag)T09:00:00"), symbol: "BEISPIEL", seite: .buy, setup: setup,
                    grund: .zoegern)
}

// MARK: E18 Verpasste Trades heißen wie die Setups des Kontos

/// Karte „Day“. Im März steht am verpassten Trade „day“, im April „DAY“. Mit den Namen des Kontos heißt die Gruppe
/// in beiden Monaten „Day“. Vorher nahm jede Auswertung die Schreibweise ihres Ausschnitts: „day“ und „DAY“.
@Test func r4E18VerpassteTradesHeissenInJedemMonatWieDieKarte() {
    let namen = Setupnamen(journal: [String](), karten: ["Day"])
    let maerz = VerpassteAuswertung([verpasst("V1", "2026-03-02", "day")], namen: namen)
    let april = VerpassteAuswertung([verpasst("V2", "2026-04-02", "DAY")], namen: namen)
    #expect(maerz.jeSetup == ["Day": 1])
    #expect(april.jeSetup == ["Day": 1])
}

/// Ohne Karte gilt die erste Schreibweise im Journal des Kontos (sortiert, Großbuchstaben zuerst), nicht die am
/// verpassten Trade: „Ausbruch“ aus dem Journal gewinnt gegen „AUSBRUCH“ und „ausbruch “ am verpassten Trade.
@Test func r4E18OhneKarteGiltDieSchreibweiseDesJournals() {
    let namen = Setupnamen(journal: ["ausbruch", "Ausbruch"])
    let liste = [verpasst("V1", "2026-03-02", "AUSBRUCH"), verpasst("V2", "2026-03-03", "ausbruch ")]
    #expect(VerpassteAuswertung(liste, namen: namen).jeSetup == ["Ausbruch": 2])
}

/// Ein Setup, das nur an verpassten Trades steht (keine Karte, kein Journaleintrag), bleibt eine Gruppe unter der
/// ersten Schreibweise der Liste; ohne Setup fehlt der Trade in `jeSetup` wie bisher. Die übrigen Zahlen ändern
/// die Namen nicht.
@Test func r4E18SetupNurAnVerpasstenTradesBleibtEineGruppe() {
    let namen = Setupnamen(journal: ["Ausbruch"], karten: ["Day"])
    let liste = [verpasst("V1", "2026-03-02", "pullback "), verpasst("V2", "2026-03-03", "Pullback"),
                 verpasst("V3", "2026-03-04", "DAY"), verpasst("V4", "2026-03-05", " "),
                 verpasst("V5", "2026-03-06", nil)]
    let mit = VerpassteAuswertung(liste, namen: namen)
    #expect(mit.jeSetup == ["Pullback": 2, "Day": 1])
    #expect(mit.anzahl == 5)
    // Ohne Namen des Kontos wie bisher: die erste Schreibweise der Liste.
    let ohne = VerpassteAuswertung(liste)
    #expect(ohne.jeSetup == ["Pullback": 2, "DAY": 1])
    #expect(ohne.anzahl == mit.anzahl && ohne.jeGrund == mit.jeGrund && ohne.entgangenR == mit.entgangenR)
}

/// Der Bericht gibt die Namen des Kontos weiter: aus den Setups je Trade und den Karten, die er schon bekommt.
/// März und April nennen dasselbe Setup gleich, hier nach der Karte „Day“ und nach dem Journal „Ausbruch“.
@Test func r4E18BerichtNenntVerpassteTradesWieDasKonto() throws {
    let liste = [verpasst("V1", "2026-03-02", "day"), verpasst("V2", "2026-04-02", "DAY"),
                 verpasst("V3", "2026-03-03", "AUSBRUCH"), verpasst("V4", "2026-04-03", "ausbruch")]
    func bericht(_ monat: Int) throws -> Zeitraumbericht {
        Zeitraumbericht(trades: [], zeitraum: try #require(Zeitspanne.monat(jahr: 2026, monat: monat, zeitzone: utc)),
                        zeitzone: utc, kontowaehrung: "EUR", setups: ["TEST-1": "Ausbruch", "TEST-2": "ausbruch"],
                        playbook: [Setup(name: "Day")], verpasst: liste)
    }
    #expect(try bericht(3).verpasste.jeSetup == ["Day": 1, "Ausbruch": 1])
    #expect(try bericht(4).verpasste.jeSetup == ["Day": 1, "Ausbruch": 1])
    #expect(try bericht(3).verpasste.anzahl == 2)
}

// MARK: E16 Grundlage: Ein Setup-Name ist nie leer

/// Die App führt Trades ohne Setup unter dem leeren Schlüssel. Kein Journaltext und keine Karte kann so heißen:
/// Leere Texte und reiner Leerraum haben keinen Namen, und jeder andere Name ist nicht leer. Auch eine Karte, die
/// wörtlich „ohneSetup“ heißt, ist ein Setup wie jedes andere.
@Test func r4E16EinSetupNameIstNieLeer() {
    let namen = Setupnamen(journal: ["", "  ", "\n", "OHNESETUP", " x "], karten: ["", " ", "ohneSetup"])
    #expect(namen.name(nil) == nil && namen.name("") == nil && namen.name(" \n ") == nil)
    #expect(namen.name("OHNESETUP") == "ohneSetup")
    #expect(namen.jeSchluessel.values.allSatisfy { !$0.isEmpty })
    #expect(namen.jeTrade(["T1": "", "T2": " ", "T3": "OHNESETUP", "T4": " x "]) == ["T3": "ohneSetup", "T4": "x"])
}
