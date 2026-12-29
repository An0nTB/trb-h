import Foundation

/// Disziplin-Kurve neben der Kapitalkurve (Doc 18, F1; Vorbild Edgewonk „Tiltmeter“):
/// je regeltreuem Trade +1, je Trade mit mindestens einem Verstoß −1, fortlaufend summiert.
/// Dazu der Vergleich „ohne Regelbrüche“ (R5 Kapitel 13, Nr. 8). Sortiert wie `Kapitalverlauf`, mit `kalender`
/// also nach Schluss im Kalender des Nutzers: Beide Kurven stehen nebeneinander (E12). Mit `jetzt` fehlt ihr ein
/// Trade, dessen Einstieg noch nicht gekommen ist; die Kapitalkurve führt ihn schon.
public struct Disziplin: Sendable, Equatable {
    public struct Punkt: Sendable, Equatable {
        public var trade: String
        /// Schluss des Trades. Mit `kalender` die Stelle, nach der die Kurve geordnet ist (`Trade.nachSchluss`):
        /// So läuft die Zeit nie rückwärts, und App und Erweiterung nennen dieselbe.
        public var zeit: Date
        public var regeltreu: Bool
        /// Kontostand nach diesem Trade, ab 0.
        public var kapital: Decimal
        /// Fortlaufende Summe aus +1 und −1.
        public var wert: Int
    }

    public var punkte: [Punkt]
    public var regeltreu: Int
    public var verletzt: Int
    /// Anteil regeltreuer Trades; `nil` ohne Trades.
    public var quote: Decimal?
    public var nettoRegeltreu: Decimal
    public var nettoVerletzt: Decimal

    /// - Parameter propFirm: Verstöße gegen Prop-Firm-Regeln (Doc 18 F10, Tim 02.10.2026 Antwort 12d);
    ///   ein Trade mit eigenem oder Prop-Firm-Verstoß zählt einmal als verletzt.
    /// - Parameter ohneBetrag: Trades ohne Umrechnungskurs (`Waehrungsangleich.ohneKursIDs`, Doc 52 H4):
    ///   Sie zählen als regeltreu oder verletzt, ihr Ergebnis fließt nicht in Kapital und Netto.
    /// - Parameter kalender: Kalender des Nutzers für die Reihenfolge (`Kapitalverlauf.init`).
    /// - Parameter jetzt: Zeitpunkt, zu dem `verstoesse` geprüft sind. Mit ihm zählt die Kurve nur Trades, von denen
    ///   bis dahin ein Einstieg gekommen ist (`Regelpruefung.mitEinstieg`), in der Zeitzone von `kalender`, ohne ihn
    ///   in UTC: Nur diese Trades prüft `Regelpruefung.pruefe`, und nur sie nennt der Regelsatz der Erweiterung.
    ///   Vorher zählte ein noch nicht geprüfter Trade als regeltreu: 2 von 3 und netto +51 in App und PDF, wo die
    ///   Erweiterung für dieselben Daten „1 von 2“ und netto 1 nannte (achte ChatGPT-Prüfung 29.12.2026, I4). Ohne
    ///   Angabe zählen alle `trades` wie bisher.
    public init(trades: [Trade], verstoesse: [Regelverstoss], propFirm: [PropFirmPruefung.Verstoss] = [],
                ohneBetrag: Set<String> = [], kalender: Calendar? = nil, jetzt: Date? = nil) {
        let betroffen = Set(verstoesse.map(\.trade)).union(propFirm.map(\.trade))
        let zone = kalender?.timeZone ?? TimeZone(secondsFromGMT: 0)!
        let geprueft = jetzt.map { Regelpruefung.mitEinstieg(bis: $0, trades, zeitzone: zone) } ?? trades
        let sortiert = Trade.nachSchluss(geprueft, kalender: kalender)
        var kapital: Decimal = 0
        var wert = 0
        punkte = sortiert.map { t in
            let treu = !betroffen.contains(t.id)
            if !ohneBetrag.contains(t.id) { kapital += t.netProfit }
            wert += treu ? 1 : -1
            let zeit = kalender.map { t.schlussstelle($0) } ?? t.closeTime
            return Punkt(trade: t.id, zeit: zeit, regeltreu: treu, kapital: kapital, wert: wert)
        }
        let treue = sortiert.filter { !betroffen.contains($0.id) }
        let brueche = sortiert.filter { betroffen.contains($0.id) }
        regeltreu = treue.count
        verletzt = brueche.count
        quote = sortiert.isEmpty ? nil : Decimal(treue.count) / Decimal(sortiert.count)
        nettoRegeltreu = treue.filter { !ohneBetrag.contains($0.id) }.map(\.netProfit).reduce(0, +)
        nettoVerletzt = brueche.filter { !ohneBetrag.contains($0.id) }.map(\.netProfit).reduce(0, +)
    }

    /// Grundgesamtheit für Schlüsse: unter 30 Trades nur beschreiben.
    public var genugDaten: Bool { punkte.count >= Kennzahlen.mindestanzahl }
}
