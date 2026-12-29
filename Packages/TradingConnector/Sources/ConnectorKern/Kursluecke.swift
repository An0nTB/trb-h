import Foundation
import TradingCore

/// Was eine Antwort in Kontowährung über die Trades sagt, denen der EZB-Kurs am Schlusstag fehlt (achte
/// ChatGPT-Prüfung 29.12.2026, I2 und die Nebenbeobachtung zu I11). Diese Trades stehen in keiner Geldsumme. Sie sind
/// trotzdem Trades des Kontos: Die Antwort sagt deshalb nicht „keine Trades“, wenn es nur solche gibt, und Best-Exit
/// rechnet sie in R wie die Karte der App.
extension Anfrage {
    /// Trades des Zeitraums ohne EZB-Kurs am Schlusstag. Leer, wenn die Antwort eine Währung zeigt (`waehrung`) oder
    /// in einer fremden Währung steht: Dort gibt es `ohneKurs` nicht.
    var ohneKursImZeitraum: [Trade] {
        guard !ohneKurs.isEmpty else { return [] }
        let kalender = kalender
        return ohneKurs.filter { zeitraum.enthaelt($0, kalender: kalender) }
    }

    /// Abschnitt „Best-Exit“ der Tiefenanalyse mit den Trades, die auch die Karte „Best-Exit“ der App nimmt
    /// (`AppModell.tradesFuerR`, `Waehrungsangleich.fuerR`): die Trades der Antwort und dazu die Trades des Zeitraums
    /// ohne EZB-Kurs. Ein solcher Trade mit Risiko aus dem eigenen Stop behält sein R, denn R ist dort ein Verhältnis
    /// in einer Währung; ohne Stop verliert er das geplante Risiko und zählt als „ohne R“. Vorher nahm der Abschnitt
    /// nur die Trades der Geldsummen: Die App wertete zwei Trades aus, die Erweiterung einen, obwohl der Eintrag des
    /// zweiten in der Datei steht (achte ChatGPT-Prüfung 29.12.2026, I2).
    /// Der Abschnitt nennt dann mehr Trades als der Kopf und die übrigen Abschnitte; ein Satz am Ende sagt, warum.
    /// Ohne Trades ohne Kurs im Zeitraum ist es wörtlich der Abschnitt aus `bestExitAbschnitt`.
    /// - Parameter gezeigt: die Trades der Antwort im Zeitraum (`Zeitraumbericht.auswertung.trades`).
    func bestExitAbschnittFuerR(_ gezeigt: [Trade]) -> [String] {
        let luecke = ohneKursImZeitraum
        guard !luecke.isEmpty else { return bestExitAbschnitt(gezeigt) }
        let abschnitt = bestExitAbschnitt(gezeigt + regelkonto.fuerR(luecke))
        guard !abschnitt.isEmpty else { return [] }
        return abschnitt + ["Hier zählen \(luecke.count) Trades des Zeitraums ohne EZB-Kurs am Schlusstag mit, die in "
            + "den Summen dieser Antwort fehlen (siehe Kopf): R ist ein Verhältnis in der Währung des Trades und braucht "
            + "keinen Kurs. Ohne Risiko aus einem Stop stehen sie unter „ohne R“, weil das geplante Risiko in "
            + "\(waehrungOhneAngabe) steht. Die Karte „Best-Exit“ der App rechnet ebenso."]
    }

    /// Satz der Tiefenanalyse, wenn kein Trade des Zeitraums in den Summen steht. Fehlt allen Trades des Zeitraums
    /// der EZB-Kurs, nennt er die Kurslücke mit ihrer Zahl und den Weg zu den Trades. Vorher stand auch dann „Keine
    /// Trades im Zeitraum.“, während der Kopf derselben Antwort die Trades nannte (achte ChatGPT-Prüfung 29.12.2026,
    /// Nebenbeobachtung zu I11).
    var keineTradesSatz: String {
        let luecke = ohneKursImZeitraum
        guard !luecke.isEmpty else { return "Keine Trades im Zeitraum." }
        let waehrungen = Set(luecke.map { $0.waehrung(kontowaehrung: kontowaehrung) }).sorted()
        return "Kein Trade im Zeitraum hat einen EZB-Kurs am Schlusstag (\(luecke.count) Trades ohne Kurs): Sie lassen "
            + "sich nicht in \(waehrungOhneAngabe) umrechnen und fehlen in den Summen, deshalb gibt es hier keine "
            + "Kennzahlen. " + Self.waehrungsweg(waehrungen)
    }

    /// Wie die Trades ohne Kurs trotzdem auszuwerten sind: je Währung mit `waehrung`.
    static func waehrungsweg(_ waehrungen: [String]) -> String {
        waehrungen.count == 1 ? "Abfragen mit waehrung=\(waehrungen[0])."
                              : "Abfragen je Währung mit waehrung: \(waehrungen.joined(separator: ", "))."
    }
}

extension AnfrageFehler {
    /// Fehler einer Anfrage ohne Zeitraum, für die das Konto keinen Trade in den Summen hat. Stehen Trades in der
    /// Datei und fehlt jedem der EZB-Kurs am Schlusstag, nennt die Meldung die Kurslücke. Vorher hieß es auch dann,
    /// es seien noch keine abgeschlossenen Trades exportiert (achte ChatGPT-Prüfung 29.12.2026, Nebenbeobachtung zu
    /// I11).
    /// - Parameter ohneKurs: Trades des Kontos ohne EZB-Kurs, wenn die Anfrage in Kontowährung rechnet; sonst leer.
    static func ohneTrades(_ konto: String, ohneKurs: [Trade], kontowaehrung: String) -> AnfrageFehler {
        guard !ohneKurs.isEmpty else { return .keineTrades(konto) }
        let waehrungen = Set(ohneKurs.map { $0.waehrung(kontowaehrung: kontowaehrung) }).sorted()
        return .keinTradeMitKurs(konto, ohneKurs.count, kontowaehrung, waehrungen)
    }
}
