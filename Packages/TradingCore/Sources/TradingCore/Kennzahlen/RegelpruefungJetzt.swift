import Foundation

/// Der Stand von „jetzt“ aus Trades und offenen Einträgen zusammen (siebte ChatGPT-Prüfung 28.12.2026, H6, H8 und
/// H10). Ein Kauf oder Schluss zählt erst, wenn seine Zeit da ist (Doc 02 Nr. 115). Das gilt auch für einen Trade,
/// der schon geschlossen importiert ist: Bis zu seinem Schluss ist er eine offene Position.
extension Regelposition.Teil {
    /// Der Teil für eine Rechnung an `stelle` (`Regelpruefung.stelleJetzt`): Ein Kauf mit Uhrzeit nach `jetzt` steht
    /// hinter dieser Stelle, auch wenn sie westlich von UTC abends bis zur nächsten Mitternacht des Nutzers reicht.
    /// Er bleibt Teil seiner Position (größter Bestand, Anteil am Plan) und ist nur noch nicht gekauft. Vorher
    /// rückten nur offene Einträge; ein geschlossen importierter Trade mit Kauf in diesem Fenster zählte schon mit.
    /// - Parameter mitSchluss: Auch ein Schluss mit Uhrzeit nach `jetzt` rückt hinter die Stelle: Der Teil ist bei
    ///   `jetzt` noch offen. Für Anzahl und Risiko von jetzt; die Prüfung am Einstieg lässt den Schluss stehen.
    func hinterJetzt(_ jetzt: Date, stelle: Regelposition.Kaufstelle, mitSchluss: Bool) -> Regelposition.Teil {
        guard stelle.zeit > jetzt else { return self }
        let danach = stelle.zeit.addingTimeInterval(1)
        func kuenftig(_ zeit: Date) -> Bool { zeit > jetzt && zeit <= stelle.zeit }
        var teil = self
        teil.lose = lose.map { kauf in
            guard kauf.nurDatum != true, kuenftig(kauf.zeit) else { return kauf }
            var spaeter = kauf
            spaeter.zeit = danach
            return spaeter
        }
        if lose.isEmpty {
            if !beginn.nurDatum, kuenftig(beginn.zeit) { teil.beginn = Regelposition.Kaufstelle(danach) }
        } else {
            teil.beginn = teil.lose.map(Self.stelle).min() ?? beginn
        }
        if mitSchluss, tagesende == nil, let schluss, kuenftig(schluss) { teil.schluss = danach }
        return teil
    }
}

extension Regelpruefung {
    /// Die bei `jetzt` offenen Positionen: ihre Zahl und die Kennungen ihrer offenen Teile.
    public struct OffenJetzt: Sendable, Equatable {
        /// Zahl der offenen Positionen, gezählt wie in der Prüfung am Einstieg (`regelpositionen`).
        public let positionen: Int
        /// Je Kennung eines Teils, der gekauft und noch nicht geschlossen ist, die Nummer seiner Position: offene
        /// Einträge und Trades, deren Schluss noch nicht da ist. Teile derselben Position tragen dieselbe Nummer.
        public let positionJeKennung: [String: Int]
        /// Kennungen der offenen Teile. An ihnen trägt die Prüfung die Verstöße einer offenen Position.
        public var kennungen: Set<String> { Set(positionJeKennung.keys) }
    }

    /// Die bei `jetzt` offenen Positionen aus denselben Positionen und an derselben Stelle wie `offenesRisiko`:
    /// Anzahl, Verstöße und Risikosumme der Ampel beschreiben so denselben Zeitpunkt. Vorher zählten Ampel und
    /// Erweiterung nur die Liste der offenen Einträge (`jetztOffen`). Sie entsteht nach allen importierten
    /// Verkäufen: Eine Position, deren Verkauf von 14:30 schon importiert war, fehlte um 12:00 in der Anzahl und
    /// mit ihren Verstößen, stand aber in der Risikosumme: „1 offen“ ohne Verstoß neben 80 von 70 (siebte
    /// ChatGPT-Prüfung 28.12.2026, H6).
    /// - Parameter zeitzone: Zeitzone des Nutzers, dieselbe wie in `pruefe`.
    public static func offenJetzt(_ trades: [Trade], offene: [OffenerTrade], ohneBetrag: Set<String> = [],
                                  zeitzone: TimeZone, jetzt: Date = Date()) -> OffenJetzt {
        let kalender = Tiefenanalyse.kalender(zeitzone)
        let nachEroeffnung = trades.sorted { ($0.openTime, $0.id) < ($1.openTime, $1.id) }
        let stelle = stelleJetzt(jetzt, kalender: kalender)
        let offen = regelpositionen(nachEroeffnung, offene: offene, ohneBetrag: ohneBetrag, kalender: kalender,
                                    hinter: jetzt)
            .filter { $0.offen(bei: stelle) }
        let teile = offen.enumerated().flatMap { nummer, position in
            position.teile.filter { $0.offen(bei: stelle, eigene: false) }.map { ($0.id, nummer) }
        }
        return OffenJetzt(positionen: offen.count,
                          positionJeKennung: Dictionary(teile, uniquingKeysWith: { erste, _ in erste }))
    }

    /// Wie oben über alle Trades eines Währungsangleichs, auch die ohne Kurs.
    public static func offenJetzt(_ angleich: Waehrungsangleich, offene: [OffenerTrade], zeitzone: TimeZone,
                                  jetzt: Date = Date()) -> OffenJetzt {
        offenJetzt(angleich.trades + angleich.ohneKurs, offene: offene, ohneBetrag: angleich.ohneKursIDs,
                   zeitzone: zeitzone, jetzt: jetzt)
    }

    /// Die Trades, von denen bei `jetzt` schon ein Einstieg war (`Einstieg.gekommen`): Nur sie prüft `pruefe`. Für
    /// einen Satz wie „N Trades geprüft“: Vorher zählte die Erweiterung dort alle Trades des Zeitraums, auch einen
    /// mit Einstieg nach dem Stand des Exports (siebte ChatGPT-Prüfung 28.12.2026, H10).
    public static func mitEinstieg(bis jetzt: Date, _ trades: [Trade], zeitzone: TimeZone) -> [Trade] {
        let kalender = Tiefenanalyse.kalender(zeitzone)
        let gekommen = Set(Einstieg.alle(trades, offene: [], kalender: kalender)
            .filter { $0.gekommen(bei: jetzt, kalender: kalender) }.compactMap(\.tradeNummer))
        return trades.enumerated().filter { gekommen.contains($0.offset) }.map(\.element)
    }
}
