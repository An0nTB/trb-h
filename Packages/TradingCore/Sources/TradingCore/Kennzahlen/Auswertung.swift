import Foundation

/// Alles, was eine Wochen- oder Monatsauswertung braucht (R5, Kapitel 10 Abschnitt 5),
/// für einen Zeitraum gerechnet, dazu der gleich lange Zeitraum davor zum Vergleich.
/// Gerechnet wird hier; Claude bekommt nur die Ergebnisse.
public struct Auswertung: Sendable {
    public var zeitraum: Zeitspanne
    public var vorzeitraum: Zeitspanne
    /// Im Zeitraum geschlossene Trades, nach Schluss im Kalender des Nutzers (`Trade.nachSchluss`).
    public var trades: [Trade]
    /// Im Zeitraum gelöschte Pending Orders.
    public var geloeschteOrders: Int
    public var kennzahlen: Kennzahlen
    public var kennzahlenVorzeitraum: Kennzahlen
    public var kapitalverlauf: Kapitalverlauf
    public var befunde: [Befund]

    /// - Parameters:
    ///   - alle: Trades eines Kontos, auch außerhalb des Zeitraums (für den Vergleich und als Umfeld der
    ///     Fehlermuster: Ein Einstieg oder Verlust davor zählt, auch wenn sein Trade in einem anderen Zeitraum
    ///     schloss; ChatGPT-Prüfung 23.12.2026, D12).
    ///   - umfeld: weitere Trades des Kontos, deren Beträge hier nicht zählen: ohne Wechselkurs
    ///     (`Waehrungsangleich.ohneKurs`) oder in einer Währung, die diese Auswertung nicht zeigt. Sie stehen in
    ///     keiner Summe und in keinem Befund, gehören aber zum Umfeld der Fehlermuster (`Fehlermuster.pruefe`).
    ///   - zeitzone: Zeitzone des Nutzers für Tagesgrenzen, Vorzeitraum und die Reihenfolge der Schlüsse.
    ///   - kontowaehrung: Währung der Trades ohne eigene Angabe, für „Verbilligen“ (`Fehlermuster.pruefe`).
    public init(trades alle: [Trade], umfeld: [Trade] = [], geloeschteOrders: [Date] = [], zeitraum: Zeitspanne,
                zeitzone: TimeZone, schwellen: Fehlermuster.Schwellen = Fehlermuster.Schwellen(),
                kontowaehrung: String? = nil) {
        let vor = zeitraum.vorzeitraum(zeitzone: zeitzone)
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        // Buchungen nur mit Datum (00:00 UTC) zählen mit ihrem Buchungstag, sonst landen sie westlich von UTC
        // im Vormonat (Codex 04.10.2026, M3); Trades mit Uhrzeit mit ihrer Schlusszeit.
        // In der Reihenfolge des Kalenders, wie Kapitalverlauf und Disziplin-Kurve (E12).
        let imZeitraum = Trade.nachSchluss(alle.filter { zeitraum.enthaelt($0, kalender: kalender) },
                                           kalender: kalender)
        let geloescht = geloeschteOrders.filter { zeitraum.enthaelt($0) }.count

        self.zeitraum = zeitraum
        vorzeitraum = vor
        trades = imZeitraum
        self.geloeschteOrders = geloescht
        kennzahlen = Kennzahlen(trades: imZeitraum)
        kennzahlenVorzeitraum = Kennzahlen(trades: alle.filter { vor.enthaelt($0, kalender: kalender) })
        kapitalverlauf = Kapitalverlauf(trades: imZeitraum, kalender: kalender)
        befunde = Fehlermuster.pruefe(imZeitraum, geloeschteOrders: geloescht, zeitzone: zeitzone,
                                      schwellen: schwellen, umfeld: alle + umfeld, kontowaehrung: kontowaehrung)
    }

    public var stornoquote: Decimal? {
        Kennzahlen.stornoquote(ausgefuehrt: kennzahlen.anzahl, geloescht: geloeschteOrders)
    }

    /// Kennzahlen ohne die Trades eines Befunds: Was hätte der Zeitraum ohne diesen Regelbruch
    /// gebracht? (R5, Kapitel 10, Frage 5). `nil` bei Mustern, die kein Regelbruch je Trade sind.
    public func ohne(_ befund: Befund) -> Kennzahlen? {
        guard befund.muster.istRegelbruch, !befund.trades.isEmpty else { return nil }
        let ids = Set(befund.trades)
        return Kennzahlen(trades: trades.filter { !ids.contains($0.id) })
    }

    /// Muster, die bei einem Trade angeschlagen haben.
    public func muster(_ trade: Trade) -> [Fehlermuster] {
        befunde.filter { $0.trades.contains(trade.id) }.map(\.muster)
    }

    /// Die besten Trades nach Netto, bester zuerst.
    public func beste(_ anzahl: Int) -> [Trade] { Array(nachNetto.reversed().prefix(anzahl)) }

    /// Die schlechtesten Trades nach Netto, schlechtester zuerst.
    public func schlechteste(_ anzahl: Int) -> [Trade] { Array(nachNetto.prefix(anzahl)) }

    private var nachNetto: [Trade] { trades.sorted { ($0.netProfit, $0.id) < ($1.netProfit, $1.id) } }
}

extension Fehlermuster {
    /// Regelbruch eines einzelnen Trades. Bei den übrigen Mustern beschreiben die Trades
    /// ein Verhalten über viele Trades (etwa alle Verlierer) oder es gibt keine Trades;
    /// sie herauszurechnen ergäbe keine sinnvolle Zahl.
    public var istRegelbruch: Bool {
        switch self {
        case .revancheTrade, .ueberhandeln, .stopNichtEingehalten, .verbilligen, .ohneStop,
             .groesseNachGewinnserie:
            true
        case .gewinneZuFrueh, .verliererLaufenLassen, .schwankendeGroesse, .staendigesUmplanen:
            false
        }
    }
}
