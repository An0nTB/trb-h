import Foundation

/// Bildet aus Käufen und Verkäufen abgeschlossene Trades nach FIFO: Jeder Verkauf schließt
/// die ältesten offenen Käufe derselben Kennung, so wie das deutsche Steuerrecht für
/// Wertpapiere im Depot rechnet. Kosten und Steuern der Käufe gehen anteilig in den Trade ein.
/// Splits ändern die Stückzahl der offenen Käufe, der Einstand bleibt gleich.
/// Käufe und Verkäufe in verschiedenen Währungen werden nie gegeneinander gerechnet: Ohne Umrechnungskurs
/// ergäbe 10 EUR plus 10 USD sonst „20“. Ein Verkauf ohne Kauf in seiner Währung zählt als ohne Bestand.
public enum Positionsbildung {
    public struct Ergebnis: Sendable, Equatable {
        /// Ein Trade je Verkauf, nach Verkaufszeit.
        public var trades: [Trade]
        /// Noch offene Käufe mit ihrer Restmenge, nach Kaufzeit.
        public var offen: [Ausfuehrung]
        /// Verkaufte Stücke ohne Kauf in den Daten, meist weil der Kauf vor dem Exportzeitraum liegt.
        /// Ohne Einstand gibt es kein Ergebnis; die App bittet um einen längeren Export.
        public var ohneBestand: [Ausfuehrung]
    }

    private enum Ereignis {
        case split(Kapitalmassnahme), kauf(Ausfuehrung), verkauf(Ausfuehrung)

        var zeit: Date {
            switch self {
            case .split(let m): m.zeit
            case .kauf(let a), .verkauf(let a): a.zeit
            }
        }

        /// Bei gleicher Zeit (Buchungen nur mit Datum): erst Split, dann Kauf, dann Verkauf.
        var rang: Int {
            switch self {
            case .split: 0
            case .kauf: 1
            case .verkauf: 2
            }
        }
    }

    /// Ein Bestand je Kennung und Währung. Gleichgesetzte Währungen (`Referenzkurse.gleichgesetzt`, USDT wie USD)
    /// sind derselbe Bestand: ETH über ETH/USD gekauft und über ETH/USDT verkauft schließt die Position
    /// (ChatGPT-Gegenprüfung 22.12.2026, Befund 16). Krypto-Paare tragen die Gegenwährung auch in der Kennung.
    private struct Bestand: Hashable {
        var kennung: String
        var waehrung: String
        init(_ a: Ausfuehrung) {
            waehrung = Referenzkurse.code(a.waehrung)
            kennung = Self.kennung(a.kennung)
        }

        /// Kennung eines Paars mit gleichgesetzter Gegenwährung als die ihres Ziels: „ETH/USDT“ wird „ETH/USD“.
        static func kennung(_ kennung: String) -> String {
            for (von, nach) in Referenzkurse.gleichgesetzt where kennung.hasSuffix("/" + von) {
                return String(kennung.dropLast(von.count)) + nach
            }
            return kennung
        }
    }

    public static func bilde(_ ausfuehrungen: [Ausfuehrung], kapitalmassnahmen: [Kapitalmassnahme] = []) -> Ergebnis {
        let splits = kapitalmassnahmen.filter { $0.art == .split }.map { Ereignis.split($0) }
        let handel = ausfuehrungen.map { $0.seite == .buy ? Ereignis.kauf($0) : Ereignis.verkauf($0) }
        let ereignisse = (splits + handel).enumerated()
            .sorted { ($0.element.zeit, $0.element.rang, $0.offset) < ($1.element.zeit, $1.element.rang, $1.offset) }
            .map { $0.element }
        var bestand: [Bestand: [Ausfuehrung]] = [:]
        var trades: [Trade] = []
        var ohneBestand: [Ausfuehrung] = []
        for ereignis in ereignisse {
            switch ereignis {
            case .split(let m):
                // Der Split gilt für alle Käufe der Kennung, gleich in welcher Währung.
                let kennung = Bestand.kennung(m.kennung)
                let schluessel = bestand.keys.filter { $0.kennung == kennung }
                var geteilt = teile(schluessel.flatMap { bestand[$0] ?? [] }, zusatz: m.menge)[...]
                for s in schluessel {
                    let anzahl = bestand[s]?.count ?? 0
                    bestand[s] = Array(geteilt.prefix(anzahl))
                    geteilt = geteilt.dropFirst(anzahl)
                }
            case .kauf(let a):
                bestand[Bestand(a), default: []].append(a)
            case .verkauf(let a):
                var rest = a.menge
                var lose: [(kauf: Ausfuehrung, menge: Decimal)] = []
                var kaeufe = bestand[Bestand(a)] ?? []
                while rest > 0, let kauf = kaeufe.first {
                    let menge = min(rest, kauf.menge)
                    lose.append((kauf: kauf, menge: menge))
                    rest -= menge
                    if menge == kauf.menge { kaeufe.removeFirst() } else { kaeufe[0] = anteil(kauf, kauf.menge - menge) }
                }
                bestand[Bestand(a)] = kaeufe
                if rest < a.menge { trades.append(trade(verkauf: rest == 0 ? a : anteil(a, a.menge - rest), lose: lose)) }
                if rest > 0 { ohneBestand.append(anteil(a, rest)) }
            }
        }
        let offen = bestand.values.flatMap { $0 }.sorted { ($0.zeit, $0.id) < ($1.zeit, $1.id) }
        return Ergebnis(trades: trades, offen: offen, ohneBestand: ohneBestand)
    }

    /// Ausführung mit kleinerer Menge; Betrag, Gebühr und Steuer im gleichen Verhältnis.
    static func anteil(_ a: Ausfuehrung, _ menge: Decimal) -> Ausfuehrung {
        var teil = a
        let faktor = menge / a.menge
        teil.menge = menge
        teil.betrag = a.betrag * faktor
        teil.gebuehr = a.gebuehr * faktor
        teil.steuer = a.steuer * faktor
        return teil
    }

    /// Split: Stückzahl je Kauf im Verhältnis neu zu alt, gerundet auf zehn Stellen wie beim Broker.
    static func teile(_ kaeufe: [Ausfuehrung], zusatz: Decimal) -> [Ausfuehrung] {
        let summe = kaeufe.map(\.menge).reduce(0, +)
        guard summe > 0 else { return kaeufe }
        let faktor = (summe + zusatz) / summe
        return kaeufe.map { kauf in
            var neu = kauf
            neu.menge = (kauf.menge * faktor).gerundet(10)
            neu.preis = (kauf.preis / faktor).gerundet(10)
            return neu
        }
    }

    private static func trade(verkauf v: Ausfuehrung, lose: [(kauf: Ausfuehrung, menge: Decimal)]) -> Trade {
        let anteile = lose.map { anteil($0.kauf, $0.menge) }
        let einstand = anteile.map(\.betrag).reduce(0, +)
        let art = v.produktart != .unbekannt ? v.produktart : anteile.first?.produktart ?? .unbekannt
        // Hebelprodukt: Symbol bleibt der volle Name, damit jeder Schein eine eigene Position ist
        // (nötig für Fehlermuster wie Verbilligen); Basiswert und Markterwartung kommen dazu.
        let hebel = Hebelprodukt.erkenne(v.name)
        // Ohne Namen heißt der Trade wie sein erster Kauf: Nach einem Kauf über ETH/USD und einem Teilverkauf über
        // ETH/USDT gehören verkaufter Teil und offener Rest (`OffenerTrade.sammle`) so zur selben Position.
        let ohneNamen = anteile.first.map { $0.name.isEmpty ? $0.kennung : $0.name } ?? v.kennung
        var trade = Trade(id: v.id, symbol: v.name.isEmpty ? ohneNamen : v.name, side: .buy, lots: v.menge,
                          openTime: anteile.map(\.zeit).min() ?? v.zeit, closeTime: v.zeit,
                          openPrice: -einstand / v.menge, closePrice: v.betrag / v.menge,
                          commission: anteile.map(\.gebuehr).reduce(0, +) + v.gebuehr,
                          profit: v.betrag + einstand,
                          taxes: anteile.map(\.steuer).reduce(0, +) + v.steuer,
                          produktart: art == .unbekannt && hebel != nil ? .derivat : art,
                          nurDatum: v.nurDatum || anteile.contains(where: \.nurDatum), waehrung: v.waehrung,
                          basiswert: hebel?.basiswert, markterwartung: hebel?.markterwartung)
        // Ein Stück bewegt das Ergebnis um einen Kurspunkt: Das Risiko aus dem Stop ist damit auch dann bekannt,
        // wenn der Verkauf genau auf dem Einstand liegt (ChatGPT-Gegenprüfung 22.12.2026, Befund 04).
        trade.wertJePunkt = v.menge
        var jeZeit: [Date: Decimal] = [:]
        for los in lose { jeZeit[los.kauf.zeit, default: 0] += los.menge }
        trade.lose = jeZeit.sorted { $0.key < $1.key }.map { Einstiegslos(zeit: $0.key, menge: $0.value) }
        return trade
    }
}
