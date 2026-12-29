import Foundation
import Observation
import TradingCore

/// Ausstiegsanalyse der App (Doc 39, Paket B3): hält die Übersicht des Kerzenspeichers, nimmt Kerzen aus dem
/// MT4-Import und später aus dem Kursabruf (Paket B2) an und rechnet je Trade `Ausstiegsanalyse` aus dem Kern.
/// Nur beschreibend: Rückblick auf vergangene Kurse, keine Aussage über künftige.
///
/// Eine geteilte Instanz statt eines Felds im `AppModell`, damit dieses Paket ohne Änderung fremder Dateien baut.
@Observable @MainActor
final class Ausstiegsdienst {
    static let geteilt = Ausstiegsdienst()

    /// Gespeicherte Symbole; leer, bis `ladeBestand()` lief.
    private(set) var bestand: [Kerzenbestand] = []
    /// Zählt jede Änderung am Speicher hoch, damit Karten und Seite neu rechnen.
    private(set) var stand = 0

    /// Bewegung nach dem Ausstieg: eine Stunde (Vorgabe des Kerns).
    nonisolated static let nachlauf: TimeInterval = 3_600

    private let speicher: Zeitkerzenspeicher
    private var bestandGeladen = false
    /// Letzter Schreibauftrag. Jeder neue wartet auf ihn, damit Abruf und Import nicht gleichzeitig dieselbe
    /// Monatsdatei oder `bestand.json` schreiben.
    private var schreibkette: Task<Void, Never>?

    init(speicher: Zeitkerzenspeicher = Zeitkerzenspeicher()) {
        self.speicher = speicher
    }

    /// Liest `bestand.json` einmal; weitere Aufrufe tun nichts.
    func ladeBestand() async {
        guard !bestandGeladen else { return }
        bestandGeladen = true
        let speicher = self.speicher
        bestand = await Task.detached { speicher.bestand() }.value
    }

    /// Gibt es Kerzen unter diesem Schlüssel? Für einen Trade ist das `Trade.kerzenschluessel`, nicht sein Symbol.
    func hatKerzen(_ symbol: String) -> Bool { bestand.contains { $0.symbol == symbol } }

    /// Gibt es unter dem Schlüssel des Trades Kerzen, die er lesen darf? Kerzen, die laut Bestand auf eine andere
    /// Währung lauten als der Trade, zählen nicht (`Trade.kerzenLesbar`; achte ChatGPT-Prüfung 29.12.2026, I1): Für
    /// die Anzeige ist das wie „keine Minutenkurse gespeichert“.
    func hatKerzen(fuer trade: Trade, kontowaehrung: String? = nil) -> Bool {
        let schluessel = trade.kerzenschluessel(kontowaehrung: kontowaehrung)
        return hatKerzen(schluessel) && trade.kerzenLesbar(waehrungen(schluessel))
    }

    /// Währungen, auf die die Kerzen unter einem Schlüssel laut Bestand lauten; `nil` ohne Angabe und ohne Kerzen
    /// (`Kerzenbestand.waehrungen`).
    func waehrungen(_ schluessel: String) -> [String]? {
        bestand.first { $0.symbol == schluessel }?.waehrungen
    }

    /// Schnittstelle für den Kursabruf (Paket B2) und den MT4-Import: Kerzen eines Journal-Symbols für ein
    /// Zeitfenster übernehmen. Gespeicherte Kerzen, die im Fenster beginnen, ersetzt der neue Stand;
    /// ohne Fenster gilt die Spanne der Kerzen.
    /// - Parameters:
    ///   - quelle: Herkunft für die Anzeige, z. B. „MT4“, „Alpaca“, „Binance“.
    ///   - waehrung: Währung, auf die die Kerzen lauten, wenn der Abruf sie kennt; der Speicher merkt sie sich je
    ///     Schlüssel, und ein Trade in anderer Währung liest diese Kerzen nicht (achte ChatGPT-Prüfung 29.12.2026,
    ///     I1). `nil` beim MT4-Import: Kerzen ohne Angabe liest jeder Trade unter dem Schlüssel.
    func uebernimm(_ kerzen: [Zeitkerze], symbol: String, quelle: String, fenster: DateInterval? = nil,
                   waehrung: String? = nil) async throws {
        let speicher = self.speicher
        let neu = try await nacheinander {
            try speicher.speichere(kerzen, symbol: symbol, quelle: quelle, fenster: fenster, waehrung: waehrung)
        }
        bestand.removeAll { $0.symbol == symbol }
        if let neu { bestand.append(neu) }
        bestand.sort { $0.symbol < $1.symbol }
        bestandGeladen = true
        stand += 1
    }

    func loesche(symbol: String) async throws {
        let speicher = self.speicher
        try await nacheinander { try speicher.loesche(symbol: symbol) }
        bestand.removeAll { $0.symbol == symbol }
        stand += 1
    }

    /// Führt einen Schreibauftrag abseits des Hauptthreads aus, erst nach dem vorigen.
    private func nacheinander<T: Sendable>(_ arbeit: @escaping @Sendable () throws -> T) async throws -> T {
        let vorher = schreibkette
        let auftrag = Task.detached { () throws -> T in
            await vorher?.value
            return try arbeit()
        }
        schreibkette = Task { _ = try? await auftrag.value }
        return try await auftrag.value
    }

    /// Analyse eines Trades; `nil` ohne Uhrzeit oder ohne Kerze in der Haltedauer.
    func analyse(_ trade: Trade, kontowaehrung: String? = nil) async -> Ausstiegsanalyse? {
        guard !trade.nurDatum else { return nil }
        return await analysen([trade], kontowaehrung: kontowaehrung)[trade.id]
    }

    /// Kerzen für den Chart eines Trades (F8): Haltedauer, davor ein Viertel der Haltedauer (mindestens 30 Minuten),
    /// danach mindestens der Nachlauf. Leer ohne Uhrzeit oder ohne gespeicherte Kurse.
    /// Gelesen wird unter `Trade.kerzenschluessel`; `kontowaehrung` wählt dort für einen Hand-Trade das Paar.
    /// Leer auch, wenn die Kerzen dort auf eine andere Währung lauten als der Trade (`hatKerzen(fuer:)`, I1).
    func chartkerzen(_ trade: Trade, kontowaehrung: String? = nil) async -> [Zeitkerze] {
        let symbol = trade.kerzenschluessel(kontowaehrung: kontowaehrung)
        guard !trade.nurDatum, hatKerzen(fuer: trade, kontowaehrung: kontowaehrung) else { return [] }
        let speicher = self.speicher
        let rand = max(trade.holdingTime / 4, 1_800)
        let von = trade.openTime.addingTimeInterval(-rand)
        let bis = max(trade.openTime, trade.closeTime).addingTimeInterval(max(rand, Self.nachlauf))
        return await Task.detached { speicher.kerzen(symbol: symbol, von: von, bis: bis) }.value
    }

    /// Analysen mehrerer Trades nach Trade-ID. Liest je Symbol nur die Monate der Trades.
    func analysen(_ trades: [Trade], kontowaehrung: String? = nil) async -> [String: Ausstiegsanalyse] {
        await analysen(trades, angeglichen: [], kontowaehrung: kontowaehrung).original
    }

    /// Wie `analysen(_:)`, dazu dieselbe Rechnung für die in die Kontowährung angeglichenen Trades
    /// (`Waehrungsangleich.trades`, gleiche IDs und Kurse), damit `liegengelassen` sich summieren lässt (Doc 40 W2).
    /// Die Kerzen werden dafür nur einmal gelesen. Ein Trade, dessen Währung nicht zu der der Kerzen unter seinem
    /// Schlüssel passt, bleibt ohne Analyse, wie ein Trade ohne Kerzen (`Trade.kerzenLesbar`; achte ChatGPT-Prüfung
    /// 29.12.2026, I1).
    func analysen(_ trades: [Trade], angeglichen: [Trade], kontowaehrung: String? = nil)
        async -> (original: [String: Ausstiegsanalyse], angeglichen: [String: Ausstiegsanalyse]) {
        let speicher = self.speicher
        let waehrungen: [String: [String]] = Dictionary(bestand.map { ($0.symbol, $0.waehrungen ?? []) },
                                                        uniquingKeysWith: { erste, _ in erste })
        let passend = trades.filter { trade in
            guard !trade.nurDatum,
                  let kerzen = waehrungen[trade.kerzenschluessel(kontowaehrung: kontowaehrung)] else { return false }
            return trade.kerzenLesbar(kerzen)
        }
        guard !passend.isEmpty else { return ([:], [:]) }
        let varianten = Dictionary(angeglichen.map { ($0.id, $0) }, uniquingKeysWith: { erste, _ in erste })
        return await Task.detached {
            Self.rechne(passend, varianten: varianten, speicher: speicher, kontowaehrung: kontowaehrung)
        }.value
    }

    /// Je Kerzenschlüssel (`Trade.kerzenschluessel`) in zeitlicher Reihenfolge; jede Monatsdatei wird einmal gelesen
    /// und verworfen, sobald kein späterer Trade sie mehr braucht. So liegen nie alle Monate eines Symbols auf einmal
    /// im Speicher.
    nonisolated private static func rechne(_ trades: [Trade], varianten: [String: Trade], speicher: Zeitkerzenspeicher,
                                           kontowaehrung: String?)
        -> (original: [String: Ausstiegsanalyse], angeglichen: [String: Ausstiegsanalyse]) {
        var ergebnis: [String: Ausstiegsanalyse] = [:]
        var angeglichen: [String: Ausstiegsanalyse] = [:]
        let gruppen = Dictionary(grouping: trades) { $0.kerzenschluessel(kontowaehrung: kontowaehrung) }
        for (symbol, gruppe) in gruppen {
            var geladen: [String: [Zeitkerze]] = [:]
            for trade in gruppe.sorted(by: { $0.openTime < $1.openTime }) {
                let bis = max(trade.openTime, trade.closeTime).addingTimeInterval(nachlauf)
                // Eine Kerze, die vor dem Einstieg beginnt, kann noch im Vormonat liegen: einen Tag Vorlauf wie im Ausschnitt.
                let monate = Zeitkerzenspeicher.monate(von: trade.openTime.addingTimeInterval(-86_400), bis: bis)
                guard let erster = monate.first else { continue }
                geladen = geladen.filter { $0.key >= erster }
                var kerzen: [Zeitkerze] = []
                for monat in monate {
                    if geladen[monat] == nil { geladen[monat] = speicher.kerzen(symbol: symbol, monat: monat) }
                    kerzen += ausschnitt(geladen[monat] ?? [], von: trade.openTime, bis: bis)
                }
                guard !kerzen.isEmpty else { continue }
                ergebnis[trade.id] = Ausstiegsanalyse(trade: trade, kerzen: kerzen, nachlauf: nachlauf)
                if let variante = varianten[trade.id] {
                    angeglichen[trade.id] = Ausstiegsanalyse(trade: variante, kerzen: kerzen, nachlauf: nachlauf)
                }
            }
        }
        return (ergebnis, angeglichen)
    }

    /// Kerzen, die vor `bis` beginnen und nach `von` enden, aus einer aufsteigend sortierten Liste.
    /// Sucht den Anfang binär, weil ein Monat Minutenkurse rund 40.000 Kerzen hat.
    nonisolated private static func ausschnitt(_ kerzen: [Zeitkerze], von: Date, bis: Date) -> [Zeitkerze] {
        // Längste übliche Kerze (Tag) als Vorlauf, damit eine Kerze, die vor `von` beginnt, nicht fehlt.
        let suchbeginn = von.addingTimeInterval(-86_400)
        var unten = 0
        var oben = kerzen.count
        while unten < oben {
            let mitte = (unten + oben) / 2
            if kerzen[mitte].beginn < suchbeginn { unten = mitte + 1 } else { oben = mitte }
        }
        var ergebnis: [Zeitkerze] = []
        var i = unten
        while i < kerzen.count, kerzen[i].beginn < bis {
            if kerzen[i].ende > von { ergebnis.append(kerzen[i]) }
            i += 1
        }
        return ergebnis
    }
}
