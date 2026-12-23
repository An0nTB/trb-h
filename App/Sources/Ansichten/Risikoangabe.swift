import Foundation
import TradingCore
import TradingStore

/// Risiko (1 R) eines Trades, wie es der Inspektor nennt.
struct Risikoangabe: Equatable {
    var betrag: Decimal
    /// Währung des Betrags: die des Trades beim Risiko aus dem Stop, die Kontowährung beim geplanten Risiko eines
    /// Trades in fremder Währung.
    var waehrung: String
    /// Das Risiko ist das geplante (Doc 02 Nr. 64) und stammt nicht aus einem Stop; R ist dann angenommen.
    var angenommen: Bool
    /// Woher ein angenommenes Risiko stammt; `nil` beim Risiko aus dem Stop.
    var herkunft: Risikoherkunft?
}

extension AppModell {
    /// Risiko (1 R) des Trades für den Inspektor; `nil` ohne Stop und ohne geplantes Risiko.
    ///
    /// Ein Trade in fremder Währung ohne Stop trägt roh kein Risiko: Sein geplantes Risiko steht in Kontowährung
    /// und gilt erst nach dem Währungsangleich. `r(_:)` zeigt dieses R seit 0.34.0; daneben stand weiter „–“
    /// statt des Betrags, aus dem es gerechnet ist (ChatGPT-Nachprüfung 23.12.2026, N19).
    ///
    /// Der Plan ist auch ohne R bekannt: Fehlt der Kurs am Schlusstag, bleibt das R leer, der Betrag in
    /// Kontowährung steht trotzdem da, als angenommen. Vorher hing die Angabe am R und zeigte dann „–“
    /// (ChatGPT-Prüfung 23.12.2026, D20). 0 und negative Beträge zählen nicht, wie im Kern.
    func risikoangabe(_ trade: Trade) -> Risikoangabe? {
        let wirksam = wirksamesRisiko(trade)
        if let risiko = trade.risk {
            let angenommen = trade.risikoAngenommen
            return Risikoangabe(betrag: risiko, waehrung: trade.waehrung(kontowaehrung: waehrung),
                                angenommen: angenommen, herkunft: angenommen ? wirksam?.herkunft : nil)
        }
        guard let wirksam, wirksam.betrag > 0 else { return nil }
        return Risikoangabe(betrag: wirksam.betrag, waehrung: waehrung.uppercased(), angenommen: true,
                            herkunft: wirksam.herkunft)
    }
}
