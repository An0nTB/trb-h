import Foundation
import TradingCore

/// Kurs einer Quelle in der Währung der Position, umgerechnet mit dem letzten EZB-Referenzkurs (Tim 28.12.2026,
/// Doc 02 Nr. 112). Ein Ergebnis daraus ist eine Näherung: Der Referenzkurs gilt für einen Tag, der Kurs der
/// Position läuft.
public struct Kursumrechnung: Sendable, Equatable {
    /// Währung, in der die Quelle den Kurs nennt.
    public var von: String
    /// Währung der Position.
    public var nach: String
    /// Kurs in der Währung der Position; `nil`, solange noch kein Kurs da ist.
    public var kurs: Decimal?

    public init(von: String, nach: String, kurs: Decimal?) {
        self.von = von
        self.nach = nach
        self.kurs = kurs
    }

    /// Beide Währungen gelten beim Umrechnen als dieselbe (`Referenzkurse.gleichgesetzt`: USDT und USDC wie
    /// US-Dollar). Der Kurs bleibt dann gleich, ein Referenzkurs ist nicht im Spiel; eine Näherung bleibt es.
    public var gleichgesetzt: Bool { Self.code(von) == Self.code(nach) }

    private static func code(_ waehrung: String) -> String {
        let gross = waehrung.uppercased()
        return Referenzkurse.gleichgesetzt[gross] ?? gross
    }
}

extension Kurssperre {
    /// Hebt der letzte EZB-Referenzkurs die Sperre auf? Vorher blieb eine Position ohne Bewertung, sobald ihr Kurs
    /// auf eine andere Währung lautete, etwa eine US-Aktie im Euro-Depot mit Kurs in US-Dollar (Doc 02 Nr. 109).
    /// Jetzt rechnet der letzte Referenzkurs am oder vor `jetzt` um, höchstens
    /// `Referenzkurse.hoechstensTageZurueck` Tage alt; USDT und USDC gelten dabei wie US-Dollar.
    /// - Parameter preis: Kurs der Quelle; `nil` vor dem ersten Kurs. Die Umrechnung steht dann schon fest, ihr
    ///   Kurs fehlt noch.
    /// - Returns: `nil`, wenn die Sperre bleibt: Die Währung des Kurses ist unbekannt, oder für eine der beiden
    ///   Währungen liegt kein Referenzkurs vor.
    public func umrechnung(preis: Decimal?, referenz: Referenzkurse, am jetzt: Date) -> Kursumrechnung? {
        guard case .andereWaehrung(let von, let nach) = self,
              referenz.umrechnen(1, von: von, nach: nach, am: jetzt) != nil else { return nil }
        let kurs = preis.flatMap { referenz.umrechnen($0, von: von, nach: nach, am: jetzt) }
        return Kursumrechnung(von: von, nach: nach, kurs: kurs)
    }
}
