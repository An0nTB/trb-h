import Foundation

/// Kontostand nach jedem Trade, Drawdown und Serien (R5, Kapitel 08 Abschnitt 4).
/// Trades werden nach Schlusszeit sortiert, bei gleicher Zeit nach ID. Mit `kalender` steht ein Schluss nur mit
/// Datum an seiner Stelle im Kalender des Nutzers (`Trade.nachSchluss`), wie in der Erweiterung.
public struct Kapitalverlauf: Sendable, Equatable {
    /// Kontostand nach jedem Trade.
    public var punkte: [Decimal]
    /// Größter Rückgang vom bisherigen Hoch, positiv.
    public var maxDrawdown: Decimal
    /// Rückgang bezogen auf das Hoch davor. `nil` ohne positives Startkapital.
    public var maxDrawdownProzent: Decimal?
    public var laengsteGewinnserie: Int
    public var laengsteVerlustserie: Int

    /// - Parameter kalender: Kalender des Nutzers. Ohne ihn zählt die gespeicherte Schlusszeit; ein Datum steht dann
    ///   westlich von UTC am Vorabend seines Buchungstags (vierte ChatGPT-Prüfung 24.12.2026, E12).
    public init(trades: [Trade], startkapital: Decimal = 0, kalender: Calendar? = nil) {
        let sortiert = Trade.nachSchluss(trades, kalender: kalender)
        var stand = startkapital
        var hoch = startkapital
        var dd: Decimal = 0
        var ddProzent: Decimal? = nil
        var gewinnSerie = 0, verlustSerie = 0
        punkte = []
        laengsteGewinnserie = 0
        laengsteVerlustserie = 0
        for trade in sortiert {
            stand += trade.netProfit
            punkte.append(stand)
            if stand > hoch { hoch = stand }
            if hoch - stand > dd {
                dd = hoch - stand
                ddProzent = hoch > 0 && startkapital > 0 ? dd / hoch : nil
            }
            gewinnSerie = trade.outcome == .win ? gewinnSerie + 1 : 0
            verlustSerie = trade.outcome == .loss ? verlustSerie + 1 : 0
            laengsteGewinnserie = max(laengsteGewinnserie, gewinnSerie)
            laengsteVerlustserie = max(laengsteVerlustserie, verlustSerie)
        }
        maxDrawdown = dd
        maxDrawdownProzent = ddProzent
    }
}
