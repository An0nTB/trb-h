#if os(macOS)
import Foundation
import TradingQuotes

/// Angaben zu den Minutenkerzen im Export: Hinweis je Ausstiegsanalyse und die Währungen der gespeicherten Kerzen.
/// Eigene Datei, damit ExportOrdner.swift unter der Längengrenze bleibt.
extension ExportOrdner {
    /// Was an den Minutenkerzen anders ist als an den Fills, wie die Seite „Ausstieg“ es nennt: MetaTrader liefert den
    /// Geldkurs (Bid) des Brokers, Binance führt kein USD und rechnet in einem Stablecoin (Doc 59 B9). `nil`, wenn
    /// nichts zu sagen ist.
    /// - Parameter waehrungen: Währungen, auf die die Kerzen unter dem Schlüssel laut Bestand lauten
    ///   (`Kerzenbestand.waehrungen`); leer, wenn die App sie nicht kennt. Vorher kam der Satz aus dem Vorschlag zum
    ///   Schlüssel und nannte unter „BTC/USD“ immer USDT, auch nach einem Abruf aus „BTCUSDC“ über eine eigene
    ///   Zuordnung (achte ChatGPT-Prüfung 29.12.2026, I7). Ohne Vorgabewert, damit kein Aufrufer sie vergisst.
    static func kerzenhinweis(symbol: String, quelle: String, waehrungen: [String]) -> String? {
        var teile: [String] = []
        if quelle.contains("MT4") {
            teile.append("MetaTrader-Kurse des eigenen Brokers, Geldkurs (Bid); Abweichung um den Spread möglich.")
        }
        if quelle.localizedCaseInsensitiveContains("binance"),
           let naeherung = Minutenlader.hinweis(fuer: symbol, geladen: waehrungen) {
            teile.append(naeherung)
        }
        return teile.isEmpty ? nil : teile.joined(separator: " ")
    }

    /// Je Kerzenschlüssel die Währungen, auf die die gespeicherten Kerzen laut Bestand lauten; ohne Angabe fehlt der
    /// Schlüssel. Für den Hinweis im Export (I7) und die Prüfung vor dem Lesen in `bestExits` (I1).
    static func waehrungenJeSchluessel(_ bestand: [Kerzenbestand]) -> [String: [String]] {
        var ergebnis: [String: [String]] = [:]
        for eintrag in bestand {
            if let waehrungen = eintrag.waehrungen, !waehrungen.isEmpty { ergebnis[eintrag.symbol] = waehrungen }
        }
        return ergebnis
    }
}
#endif
