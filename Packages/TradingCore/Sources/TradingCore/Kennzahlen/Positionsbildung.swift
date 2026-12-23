import Foundation

/// Bildet aus Käufen und Verkäufen abgeschlossene Trades nach FIFO: Jeder Verkauf schließt
/// die ältesten offenen Käufe derselben Kennung, so wie das deutsche Steuerrecht für
/// Wertpapiere im Depot rechnet. Kosten und Steuern der Käufe gehen anteilig in den Trade ein.
/// Splits ändern die Stückzahl der offenen Käufe, der Einstand bleibt gleich.
/// Käufe und Verkäufe in verschiedenen Währungen werden nie gegeneinander gerechnet: Ohne Umrechnungskurs
/// ergäbe 10 EUR plus 10 USD sonst „20“. Ein Verkauf ohne Kauf in seiner Währung zählt als ohne Bestand.
/// Eine Position ist die durchgehende Haltezeit eines Bestands: vom ersten Kauf, bis der Bestand wieder leer ist.
/// Nachkäufe und Teilverkäufe dazwischen gehören zu ihr, gleich welcher Verkauf welchen Kauf aufbraucht
/// (ChatGPT-Nachprüfung 23.12.2026, N2).
public enum Positionsbildung {
    public struct Ergebnis: Sendable, Equatable {
        /// Ein Trade je Verkauf, nach Verkaufszeit.
        public var trades: [Trade]
        /// Noch offene Käufe mit ihrer Restmenge und ihrer Position, nach Kaufzeit.
        public var offeneKaeufe: [OffenerKauf]
        /// Verkaufte Stücke ohne Kauf in den Daten, meist weil der Kauf vor dem Exportzeitraum liegt.
        /// Ohne Einstand gibt es kein Ergebnis; die App bittet um einen längeren Export.
        public var ohneBestand: [Ausfuehrung]

        /// Noch offene Käufe mit ihrer Restmenge, nach Kaufzeit.
        public var offen: [Ausfuehrung] { offeneKaeufe.map(\.kauf) }
    }

    /// Ein noch offener Kauf und die Position, zu der er gehört.
    public struct OffenerKauf: Sendable, Equatable {
        /// Der Kauf mit seiner Restmenge.
        public var kauf: Ausfuehrung
        /// Beginn der Position: der erste Kauf, seit dem der Bestand nie leer war (`Trade.positionsbeginn`).
        public var positionsbeginn: Date
        /// Symbol der Position wie bei ihren verkauften Teilen (`Trade.symbol`).
        public var symbol: String
    }

    /// Laufende Position eines Bestands: vom ersten Kauf, bis der Bestand wieder leer ist.
    private struct Haltephase {
        var beginn: Date
        /// Name, sonst Kennung des ersten Kaufs: So heißen Trades ohne eigenen Namen und der offene Rest.
        var symbol: String
        /// Stellen der bisherigen Verkäufe in `trades`: Ein späterer Split gilt auch für ihre Stückzahl.
        var verkaeufe: [Int] = []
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
        var phasen: [Bestand: Haltephase] = [:]
        var trades: [Trade] = []
        var ohneBestand: [Ausfuehrung] = []
        for ereignis in ereignisse {
            switch ereignis {
            case .split(let m):
                // Der Split gilt für alle Käufe der Kennung, gleich in welcher Währung.
                let kennung = Bestand.kennung(m.kennung)
                let schluessel = bestand.keys.filter { $0.kennung == kennung }
                let kaeufe = schluessel.flatMap { bestand[$0] ?? [] }
                var geteilt = teile(kaeufe, zusatz: m.menge)[...]
                for s in schluessel {
                    let anzahl = bestand[s]?.count ?? 0
                    bestand[s] = Array(geteilt.prefix(anzahl))
                    geteilt = geteilt.dropFirst(anzahl)
                }
                // Die schon verkauften Teile der laufenden Positionen zählen ab jetzt in neuen Stücken (N6).
                guard let faktor = splitfaktor(kaeufe, zusatz: m.menge) else { continue }
                for i in schluessel.flatMap({ phasen[$0]?.verkaeufe ?? [] }) {
                    trades[i].splitfaktor = (trades[i].splitfaktor ?? 1) * faktor
                }
            case .kauf(let a):
                let s = Bestand(a)
                if (bestand[s] ?? []).isEmpty {
                    phasen[s] = Haltephase(beginn: a.zeit, symbol: a.name.isEmpty ? a.kennung : a.name)
                }
                bestand[s, default: []].append(a)
            case .verkauf(let a):
                let s = Bestand(a)
                var rest = a.menge
                var lose: [(kauf: Ausfuehrung, menge: Decimal)] = []
                var kaeufe = bestand[s] ?? []
                while rest > 0, let kauf = kaeufe.first {
                    let menge = min(rest, kauf.menge)
                    lose.append((kauf: kauf, menge: menge))
                    rest -= menge
                    if menge == kauf.menge { kaeufe.removeFirst() } else { kaeufe[0] = anteil(kauf, kauf.menge - menge) }
                }
                bestand[s] = kaeufe
                if rest < a.menge {
                    trades.append(trade(verkauf: rest == 0 ? a : anteil(a, a.menge - rest), lose: lose, phase: phasen[s]))
                    phasen[s]?.verkaeufe.append(trades.count - 1)
                }
                // Bestand leer: Die Position ist zu, der nächste Kauf beginnt eine neue.
                if kaeufe.isEmpty { phasen[s] = nil }
                if rest > 0 { ohneBestand.append(anteil(a, rest)) }
            }
        }
        let offen = bestand.flatMap { s, kaeufe in
            kaeufe.map { kauf in
                OffenerKauf(kauf: kauf, positionsbeginn: phasen[s]?.beginn ?? kauf.zeit,
                            symbol: kauf.name.isEmpty ? phasen[s]?.symbol ?? kauf.kennung : kauf.name)
            }
        }.sorted { ($0.kauf.zeit, $0.kauf.id) < ($1.kauf.zeit, $1.kauf.id) }
        return Ergebnis(trades: trades, offeneKaeufe: offen, ohneBestand: ohneBestand)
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

    /// Faktor eines Splits: neue Stückzahl zu alter über alle offenen Käufe der Kennung; `nil` ohne Bestand.
    static func splitfaktor(_ kaeufe: [Ausfuehrung], zusatz: Decimal) -> Decimal? {
        let summe = kaeufe.map(\.menge).reduce(0, +)
        return summe > 0 ? (summe + zusatz) / summe : nil
    }

    /// Split: Stückzahl je Kauf im Verhältnis neu zu alt, gerundet auf zehn Stellen wie beim Broker.
    static func teile(_ kaeufe: [Ausfuehrung], zusatz: Decimal) -> [Ausfuehrung] {
        guard let faktor = splitfaktor(kaeufe, zusatz: zusatz) else { return kaeufe }
        return kaeufe.map { kauf in
            var neu = kauf
            neu.menge = (kauf.menge * faktor).gerundet(10)
            neu.preis = (kauf.preis / faktor).gerundet(10)
            return neu
        }
    }

    private static func trade(verkauf v: Ausfuehrung, lose: [(kauf: Ausfuehrung, menge: Decimal)],
                              phase: Haltephase?) -> Trade {
        let anteile = lose.map { anteil($0.kauf, $0.menge) }
        let einstand = anteile.map(\.betrag).reduce(0, +)
        let art = v.produktart != .unbekannt ? v.produktart : anteile.first?.produktart ?? .unbekannt
        // Hebelprodukt: Symbol bleibt der volle Name, damit jeder Schein eine eigene Position ist
        // (nötig für Fehlermuster wie Verbilligen); Basiswert und Markterwartung kommen dazu.
        let hebel = Hebelprodukt.erkenne(v.name)
        // Ohne Namen heißt der Trade wie der erste Kauf seiner Position: Nach Käufen über ETH/USD und ETH/USDT
        // gehören alle Verkäufe und der offene Rest (`OffenerKauf.symbol`) so zur selben Position.
        let ohneNamen = phase?.symbol ?? anteile.first.map { $0.name.isEmpty ? $0.kennung : $0.name } ?? v.kennung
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
        // Nur wenn die Position vor dem ersten Kauf dieses Verkaufs begann (Nachkauf, späterer Teilverkauf).
        if let phase, phase.beginn != trade.openTime { trade.positionsbeginn = phase.beginn }
        // Je Kaufzeit die Stückzahl und der Einstand je Stück, den der Verkauf daraus nahm.
        var jeZeit: [Date: (menge: Decimal, einstand: Decimal)] = [:]
        for teil in anteile {
            let bisher = jeZeit[teil.zeit] ?? (menge: 0, einstand: 0)
            jeZeit[teil.zeit] = (menge: bisher.menge + teil.menge, einstand: bisher.einstand - teil.betrag)
        }
        trade.lose = jeZeit.sorted { $0.key < $1.key }.map { zeit, kauf in
            Einstiegslos(zeit: zeit, menge: kauf.menge, preis: kauf.menge > 0 ? kauf.einstand / kauf.menge : nil)
        }
        return trade
    }
}
