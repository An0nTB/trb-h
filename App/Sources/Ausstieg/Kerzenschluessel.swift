import Foundation
import TradingCore
import TradingQuotes

/// Schlüssel und Währung der Minutenkerzen eines Trades, an einer Stelle für Abruf, Speicher und alles, was die
/// Kerzen liest (Ausstiegsanalyse, Best-Exit, Export).
///
/// Vorher lief der ganze Minutenweg über das bloße Symbol. Die Krypto-Importe nennen das Symbol nach dem Basiswert
/// („BTC“) und führen die Gegenwährung getrennt; der Vorschlag zu „BTC“ ist das Euro-Paar. Ein Trade „BTC“ gegen
/// USDT bekam deshalb Kerzen in Euro: Best-Exit verglich einen Stop in USDT mit Kursen in Euro und endete bei jedem
/// Kauf gegen US-Dollar, USDT oder USDC mit „Stop zuerst“, die Ausstiegsanalyse zeigte den Abstand der beiden
/// Währungen als Bewegung gegen den Trade (siebte ChatGPT-Prüfung 28.12.2026, H1).
///
/// Wo der Schlüssel die Währung nicht trägt (Aktien und alles außerhalb der Krypto-Liste), merkt sich der
/// Kerzenspeicher die Währung des Abrufs, und `kerzenLesbar` prüft sie beim Lesen (achte ChatGPT-Prüfung
/// 29.12.2026, I1).
extension Trade {
    /// Währung, auf die die Kurse des Trades lauten, soweit der Trade sie trägt: nach dem Währungsangleich
    /// `kurswaehrung`, sonst `waehrung`. `nil` bei einem Ticket aus einem Auszug und bei einem Hand-Trade; deren
    /// Kurs gehört zum Symbol (`Kurszuordner.sperre`).
    var kerzenwaehrung: String? { kurswaehrung ?? waehrung }

    /// Von Hand eingetragen: Die Speicherung vergibt dafür das Ticket „hand-<UUID>“
    /// (`Journal.speichereHandtrade`).
    var istHandTrade: Bool { id.hasPrefix("hand-") }

    /// Schlüssel für Zuordnung, Speicher und Lesen der Minutenkerzen (`Kurszuordner.kursschluessel`): das Symbol;
    /// bei Krypto, das nicht auf Euro lautet, das Paar mit seiner Währung („BTC/USDT“), wie bei der offenen
    /// Position (`OffenePosition.kursschluessel`). Kerzen, die vorher unter „BTC“ gespeichert wurden, bleiben
    /// liegen: Es sind Euro-Kerzen, und für Trades gegen Euro stimmen sie.
    /// - Parameter kontowaehrung: Währung des Kontos. Sie wählt nur für einen Hand-Trade das Paar („BTC“ von Hand
    ///   auf einem Dollar-Konto sucht unter „BTC/USD“), wie bei der offenen Position (Doc 02 Nr. 113 und 117). Ein
    ///   Ticket aus einem Auszug bleibt bei seinem Symbol.
    func kerzenschluessel(kontowaehrung: String? = nil) -> String {
        let waehrung = kerzenwaehrung ?? (istHandTrade ? kontowaehrung : nil)
        return Kurszuordner.kursschluessel(symbol: symbol, waehrung: waehrung)
    }

    /// Lauten die Kerzen dieser Minuten-Zuordnung auf die Währung des Trades? USDT und USDC gelten wie US-Dollar
    /// (`Referenzkurse.gleichgesetzt`; Binance führt kein USD und liefert USDT). Trägt der Trade keine Währung, gibt
    /// es nichts zu vergleichen. Ergibt sich die Währung der Kerzen nicht, passen sie nicht: Kerzen in der falschen
    /// Währung sind schlechter als keine. So lädt auch eine eigene Zuordnung auf ein Paar in anderer Währung oder
    /// ein US-Kürzel für eine in Euro gehandelte Aktie keine Kerzen mehr.
    func kerzenPassen(_ ziel: Kurszuordnung) -> Bool {
        guard let eigene = kerzenwaehrung?.trimmingCharacters(in: .whitespaces), !eigene.isEmpty else { return true }
        guard let kerzen = ziel.waehrung else { return false }
        return Self.gleichgesetzt(kerzen) == Self.gleichgesetzt(eigene)
    }

    /// Darf der Trade gespeicherte Kerzen lesen, die laut Bestand auf `waehrungen` lauten
    /// (`Kerzenbestand.waehrungen`)? Dieselbe Regel wie `kerzenPassen` beim Abruf, jetzt auch beim Lesen: Eine Aktie
    /// behält in jeder Währung ihr Kürzel als Schlüssel, und ein Trade in Euro las die Dollar-Kerzen, die für einen
    /// Dollar-Trade unter demselben Schlüssel geladen wurden; Ausstiegsanalyse und Best-Exit zeigten dann den
    /// Abstand der beiden Währungen als Kursbewegung (achte ChatGPT-Prüfung 29.12.2026, I1). Trägt der Trade keine
    /// Währung, gibt es nichts zu vergleichen. Ist zu den Kerzen keine Währung gespeichert (MT4-Import, Bestand aus
    /// der Zeit vor diesem Feld), liest der Trade sie wie bisher. Die Währung gilt je Schlüssel: Liegen dort Kerzen
    /// in zwei Währungen, passt eine davon nicht, und ein Trade mit eigener Währung liest keine; Kerzen in der
    /// falschen Währung sind schlechter als keine.
    func kerzenLesbar(_ waehrungen: [String]?) -> Bool {
        guard let eigene = kerzenwaehrung?.trimmingCharacters(in: .whitespaces), !eigene.isEmpty else { return true }
        let bekannt = (waehrungen ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return bekannt.allSatisfy { Self.gleichgesetzt($0) == Self.gleichgesetzt(eigene) }
    }

    private static func gleichgesetzt(_ waehrung: String) -> String {
        let gross = waehrung.uppercased()
        return Referenzkurse.gleichgesetzt[gross] ?? gross
    }
}
