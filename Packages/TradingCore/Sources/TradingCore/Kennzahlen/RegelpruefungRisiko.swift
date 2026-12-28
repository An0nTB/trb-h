import Foundation

/// Regel „Risiko je Trade“: was sie misst und an welchem Tag. Prüfung und Ampel der App lesen dieselben Zahlen
/// (Tim 27.12.2026, Doc 02 Nr. 107). Vorher nahm die Lampe auch das geplante Risiko, die Prüfung nicht: Ein Trade
/// ohne Stop mit Standard-Risiko 150 bei Grenze 100 stand als „größtes 150 von 100“ in Gelb, ohne Verstoß; und bei
/// Stop-Risiko 50 mit Verlust 130 war die Lampe rot mit „größtes 50 von 100“.
extension Regelpruefung {
    /// Was die Regel „Risiko je Trade“ an Trades misst: das Risiko aus dem Stop und den tatsächlichen Verlust.
    /// Ein geplantes Risiko (`Trade.geplantesRisiko`) zählt nicht, auch nicht als angenommenes Risiko.
    public struct Risikomass: Equatable, Sendable {
        /// Größtes Risiko aus dem Stop (`Trade.stopRisiko`); `nil`, wenn kein Trade eines trägt.
        public let stopRisiko: Decimal?
        /// Größter Verlust nach Kosten als positive Zahl; `nil`, wenn kein Trade im Verlust schloss.
        public let verlust: Decimal?

        /// Ohne Zeitpunkt: Jeder Schluss gilt als gekommen. Für den Stand von jetzt gibt es die Fassung mit
        /// `jetzt`; Prüfung und Ampel nehmen die.
        public init(_ trades: [Trade]) {
            stopRisiko = trades.compactMap(\.stopRisiko).max()
            verlust = trades.map { -$0.netProfit }.filter { $0 > 0 }.max()
        }

        /// Für den Zeitpunkt `jetzt`: Das Risiko aus dem Stop gilt ab dem Einstieg, der Verlust erst, wenn der
        /// Schluss da ist (`Trade.schlussGekommen`). Vorher maß die Prüfung den Verlust eines Verkaufs von 14:30
        /// schon um 12:00 am Einstieg und meldete „Risiko je Trade“, während der Tageskopf realisiert 0 zeigte
        /// (siebte ChatGPT-Prüfung 28.12.2026, H7).
        /// - Parameter zeitzone: Zeitzone des Nutzers, dieselbe wie in `pruefe`.
        public init(_ trades: [Trade], zeitzone: TimeZone, jetzt: Date = Date()) {
            var kalender = Calendar(identifier: .gregorian)
            kalender.timeZone = zeitzone
            self.init(trades, jetzt: jetzt, kalender: kalender)
        }

        init(_ trades: [Trade], jetzt: Date, kalender: Calendar) {
            stopRisiko = trades.compactMap(\.stopRisiko).max()
            verlust = trades.filter { $0.schlussGekommen(bei: jetzt, kalender: kalender) }
                .map { -$0.netProfit }.filter { $0 > 0 }.max()
        }

        /// Verstoß gegen `grenze`: Risiko aus dem Stop oder Verlust darüber. Genau auf der Grenze ist keiner.
        public func ueber(_ grenze: Decimal) -> Bool {
            (stopRisiko ?? 0) > grenze || (verlust ?? 0) > grenze
        }
    }

    /// Trades, an denen `pruefe` am Tag `tag` misst, was je Trade gilt (Risiko je Trade, Journal, Haltedauer):
    /// jeder Trade einmal, am Tag seines frühesten Einstiegs im Kalender des Nutzers, jeder Kauf mit seiner
    /// eigenen Genauigkeit (`Einstieg.alle`). Das ist nicht immer `Trade.eroeffnungstag`: Westlich von UTC kann
    /// ein Kauf mit Uhrzeit am Vorabend liegen, während ein Kauf nur mit Datum, der früher gespeichert ist, beim
    /// Nutzer auf den Tag danach fällt. Trades ohne Betrag in Kontowährung (`ohneBetrag` in `pruefe`) lässt der
    /// Aufrufer weg: An ihnen misst die Prüfung das Risiko nicht.
    /// - Parameters:
    ///   - tag: Tagesbeginn im Kalender des Nutzers, wie `Tagesstand.tag` und `Regelverstoss.tag`.
    ///   - jetzt: Zeitpunkt der Prüfung. Ein Einstieg mit Zeit danach ist noch keiner (`Einstieg.gekommen`), wie in
    ///     `pruefe`.
    public static func jeTradeGeprueft(_ trades: [Trade], am tag: Date, zeitzone: TimeZone,
                                       jetzt: Date = Date()) -> [Trade] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        let einstiege = Einstieg.alle(trades, offene: [], kalender: kalender)
            .filter { $0.gekommen(bei: jetzt, kalender: kalender) }
        let erster = pruftage(einstiege, kalender: kalender)
        return trades.enumerated().filter { erster[$0.offset] == tag }.map(\.element)
    }

    /// Je Trade (Stelle in der geprüften Liste, `Einstieg.tradeNummer`) der Tag seines frühesten Einstiegs.
    static func pruftage(_ einstiege: [Einstieg], kalender: Calendar) -> [Int: Date] {
        var erster: [Int: Date] = [:]
        for e in einstiege {
            guard let nummer = e.tradeNummer else { continue }
            let tag = e.tag(kalender)
            if erster[nummer].map({ tag < $0 }) ?? true { erster[nummer] = tag }
        }
        return erster
    }
}
