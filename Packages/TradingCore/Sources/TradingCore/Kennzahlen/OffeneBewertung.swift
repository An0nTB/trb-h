import Foundation

/// Buchgewinn offener Positionen zu einem neuen Kurs (Paket Kurse offener Trades).
/// Was offen ist, weiß die App nur aus dem letzten Import; der Kurs kommt von außen (TradingQuotes).
public enum OffeneBewertung {
    public struct Ergebnis: Sendable, Equatable {
        /// Ticket (MetaTrader) oder Kennung der Ausführung.
        public var id: String
        public var symbol: String
        public var seite: Side
        /// Lots (MetaTrader) oder Stück.
        public var menge: Decimal
        public var einstieg: Decimal
        public var kurs: Decimal
        /// Ergebnis aus der Kursbewegung, ohne Kosten. `nil`, wenn der Wert je Kurspunkt unbekannt ist.
        public var brutto: Decimal?
        /// Bisher angefallene Kosten (Kommission, Swap, Kaufgebühr, beim Kauf gebuchte Steuer), als Kassenwirkung
        /// meist negativ.
        public var kosten: Decimal
        /// Brutto plus Kosten.
        public var netto: Decimal? { brutto.map { $0 + kosten } }
        /// Wert einer Kurseinheit in Kontowährung.
        public var wertJePunkt: Decimal?
        /// Wert je Punkt stammt aus einem kleinen Auszugsergebnis (unter 0,50) und ist durch die
        /// Rundung auf Cent um mehr als 1 % unsicher.
        public var unsicher: Bool
        /// Währung des Ergebnisses: Kontowährung bei MetaTrader (`nil`, steht nicht im Auszug), sonst die der Ausführung.
        public var waehrung: String?
    }

    /// MetaTrader: Wert je Kurspunkt aus dem Auszug selbst (Kursergebnis ÷ Kursbewegung, wie bei `Trade.stopRisiko`),
    /// deshalb ohne Kontraktgrößen. Näherung bei Paaren, deren Gegenwährung nicht die Kontowährung ist:
    /// Der Umrechnungskurs zum Auszugszeitpunkt bleibt stehen.
    public static func bewerte(_ p: OpenPosition, kurs: Decimal) -> Ergebnis {
        let wertJePunkt = wertJePunkt(p)
        let neueBewegung = bewegung(p.side, von: p.openPrice, nach: kurs)
        let brutto = wertJePunkt.map { (neueBewegung * $0).gerundet(2) }
        let unsicher = wertJePunkt != nil && abs(p.profit) < Decimal(string: "0.5")!
        return Ergebnis(id: p.ticket, symbol: p.symbol, seite: p.side, menge: p.lots, einstieg: p.openPrice,
                        kurs: kurs, brutto: brutto, kosten: p.commission + p.swap,
                        wertJePunkt: wertJePunkt, unsicher: unsicher, waehrung: nil)
    }

    /// Offener Kauf aus der Positionsbildung (Trade Republic, Scalable, Krypto): Stück × Kurs gegen den Einstand.
    /// Kurs in der Währung der Ausführung; umrechnen muss der Aufrufer vorher.
    ///
    /// Zu den Kosten zählt auch die Steuer, die der Kauf selbst gebucht hat (etwa eine Finanztransaktionssteuer):
    /// Sie ist bezahlt und geht beim Verkauf in das Ergebnis des Trades ein (`Positionsbildung.trade`). Vorher
    /// stand das offene Netto um diese Steuer höher als das Ergebnis nach einem Verkauf zum selben Kurs
    /// (ChatGPT-Prüfung 28.12.2026, H14).
    public static func bewerte(_ kauf: Ausfuehrung, kurs: Decimal) -> Ergebnis {
        let einstand = -kauf.betrag
        let brutto = (kauf.menge * kurs - einstand).gerundet(2)
        let einstieg = kauf.menge == 0 ? kauf.preis : einstand / kauf.menge
        return Ergebnis(id: kauf.id, symbol: kauf.name.isEmpty ? kauf.kennung : kauf.name, seite: .buy,
                        menge: kauf.menge, einstieg: einstieg, kurs: kurs, brutto: brutto,
                        kosten: kauf.gebuehr + kauf.steuer, wertJePunkt: kauf.menge, unsicher: false, waehrung: kauf.waehrung)
    }

    /// Summe der Nettoergebnisse mit der Währung, auf die sie lautet; `nil`, wenn ein Ergebnis fehlt oder die
    /// Währungen gemischt sind. Ein Ergebnis ohne eigene Währung (Ticket aus einem Auszug, Hand-Trade) lautet auf
    /// die Kontowährung.
    ///
    /// Für die Fußzeile der offenen Positionen: Die Summe trägt die Währung ihrer Zeilen. Vorher stand unter zwei
    /// offenen Käufen in US-Dollar auf einem Euro-Konto „Summe 300,00 €“, und ein Hand-Trade neben einem offenen
    /// Kauf in Euro galt als gemischte Währung (Durchsicht zur fünften ChatGPT-Prüfung 24.12.2026, Klasse FÜ1).
    /// Die Fassung ohne Kontowährung ist entfallen; sie hatte außer der Fußzeile keinen Aufrufer.
    public static func summe(_ ergebnisse: [Ergebnis], kontowaehrung: String) -> (betrag: Decimal, waehrung: String)? {
        let waehrungen = Set(ergebnisse.map { $0.waehrung ?? kontowaehrung })
        guard waehrungen.count <= 1 else { return nil }
        var gesamt: Decimal = 0
        for e in ergebnisse {
            guard let netto = e.netto else { return nil }
            gesamt += netto
        }
        return (gesamt, waehrungen.first ?? kontowaehrung)
    }

    /// Wert einer Kurseinheit in Kontowährung aus dem Auszug selbst: Kursergebnis ÷ Kursbewegung seit dem Einstieg.
    /// `nil`, solange der Kurs auf dem Einstieg steht, und wenn sich kein positiver Wert ergibt: Ein Auszug, der
    /// sich widerspricht (Kauf, Kurs über dem Einstieg, Ergebnis negativ), gäbe einen negativen Wert je Punkt, und
    /// jeder neue Kurs würde in die falsche Richtung bewertet; ein Ergebnis von 0 bei bewegtem Kurs gäbe zu jedem
    /// Kurs 0. Beides sagt nichts über den Wert einer Kurseinheit (sechste ChatGPT-Prüfung 27.12.2026, Vermutung
    /// zu B2).
    static func wertJePunkt(_ p: OpenPosition) -> Decimal? {
        let bisher = bewegung(p.side, von: p.openPrice, nach: p.currentPrice)
        guard bisher != 0 else { return nil }
        let wert = p.profit / bisher
        return wert > 0 ? wert : nil
    }

    /// Kursbewegung in Gewinnrichtung: Kauf gewinnt bei steigendem, Verkauf bei fallendem Kurs.
    static func bewegung(_ seite: Side, von einstieg: Decimal, nach kurs: Decimal) -> Decimal {
        seite == .buy ? kurs - einstieg : einstieg - kurs
    }
}
