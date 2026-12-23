import Foundation
import TradingCore

/// Woraus die Krypto-Zeile der Verlusttöpfe besteht, wenn sie aus der Haltefrist stammt
/// (`AppModell.topfsummen(jahr:krypto:)`): die Lose, dazu Krypto-Trades ohne Los.
struct Kryptoherkunft: Equatable {
    /// Lose der Haltefrist: Kauf und Verkauf je zum Kurs des eigenen Tags.
    var lose: Int
    /// Krypto-Trades der Zeile ohne Los dahinter, etwa ein Short von Hand ohne Kauf mit Anschaffungsdatum. Sie
    /// zählen mit ihrem Ergebnis zum Kurs am Schlusstag und stehen nicht in der Haltefrist.
    var ohneLos: Int

    /// `nil`, wenn es keine Krypto-Zeile gibt oder sie je Trade gerechnet ist (`lose` ist `nil`).
    init?(toepfe: [Topfsumme], lose: Int?) {
        guard let lose, let zeile = toepfe.first(where: { $0.topf == .krypto }) else { return nil }
        self.lose = lose
        ohneLos = max(0, zeile.anzahl - lose)
    }

    /// „2 Lose“, mit Trades ohne Los „Lose: 1, Trades ohne Los: 1“. Vorher hieß auch ein Short von Hand
    /// „Los“, obwohl die Haltefrist ihn nicht führt (ChatGPT-Nachprüfung 23.12.2026, N20).
    var anzahlText: String {
        ohneLos == 0 ? String(localized: "\(lose) Lose")
            : String(localized: "Lose: \(lose), Trades ohne Los: \(ohneLos)")
    }

    /// Satz zu den Trades ohne Los; `nil`, wenn es keine gibt.
    var ohneLosText: String? {
        guard ohneLos > 0 else { return nil }
        return String(localized: "Dazu \(ohneLos) Krypto-Trades ohne Los (kein Kauf mit Anschaffungsdatum, etwa ein Short von Hand) mit ihrem Ergebnis.")
    }
}

extension Topfsumme {
    /// Zeile unter dem Saldo eines Topfs im PDF: Anzahl, Gewinne, Verluste, CFD-Anteil und Lücken.
    ///
    /// Hat kein Trade des Topfs einen Euro-Wert, sind Gewinne und Verluste unbekannt und nicht 0. Vorher stand
    /// neben dem Saldo „–“ trotzdem ein Gewinn und ein Verlust von 0 Euro (ChatGPT-Nachprüfung 23.12.2026, N15).
    /// - Parameter krypto: Herkunft der Krypto-Zeile aus den Losen; `nil` bei jedem anderen Topf und wenn die
    ///   Zeile je Trade gerechnet ist.
    func berichtZusatz(krypto: Kryptoherkunft? = nil) -> String {
        let gewinnText: String = unbewertet ? "–" : Format.geld(gewinne, "EUR")
        let verlustText: String = unbewertet ? "–" : Format.geld(verluste, "EUR")
        let anzahlText: String = krypto?.anzahlText ?? String(localized: "\(anzahl) Trades")
        var teile: [String] = [anzahlText]
        teile.append(String(localized: "Gewinne \(gewinnText)"))
        teile.append(String(localized: "Verluste \(verlustText)"))
        if topf == .allgemein, davonCFD != 0 {
            teile.append(String(localized: "davon CFDs \(Format.geld(davonCFD, "EUR"))"))
        }
        if ohneEuro > 0 {
            // In der Krypto-Zeile aus den Losen sind das Lose und Trades ohne Los.
            let luecke: String = krypto == nil ? String(localized: "\(ohneEuro) Trades ohne Euro-Wert nicht enthalten")
                : String(localized: "\(ohneEuro) ohne Euro-Wert nicht enthalten")
            teile.append(luecke)
        }
        return teile.joined(separator: " · ")
    }
}
