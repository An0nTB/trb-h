import Foundation
import TradingCore

/// Produktart der Trades laut Broker-Export (Rechenkern 0.10.0, Doc 23). Beschreibt das Produkt, nicht den Steuertopf.
extension Produktart {
    var bezeichnung: String {
        switch self {
        case .aktie: "Aktie"
        case .fonds: "Fonds/ETF"
        case .anleihe: "Anleihe"
        case .derivat: "Derivat"
        case .cfd: "CFD/Forex"
        case .krypto: "Krypto"
        case .sonstiges: "Sonstiges"
        case .unbekannt: "unbekannt"
        }
    }
}

extension Anfrage {
    /// Kennzahlen je Produktart in der Reihenfolge von `Produktart.allCases`; leere Arten fehlen.
    func produktgruppen(_ trades: [Trade]) -> [(art: Produktart, kennzahlen: Kennzahlen)] {
        let nachArt = Dictionary(grouping: trades, by: \.produktart)
        return Produktart.allCases.compactMap { art in
            nachArt[art].map { (art: art, kennzahlen: Kennzahlen(trades: $0)) }
        }
    }

    /// Abschnitt „Nach Produktart“ der Auswertung; leer, wenn der Export für keinen Trade eine Art nennt.
    func produktartabschnitt(_ trades: [Trade]) -> [String] {
        let gruppen = produktgruppen(trades)
        guard gruppen.contains(where: { $0.art != .unbekannt }) else { return [] }
        if gruppen.count == 1, let g = gruppen.first {
            return ["\nProduktart laut Broker-Export: alle \(g.kennzahlen.anzahl) Trades \(g.art.bezeichnung)."]
        }
        return ["\n## Nach Produktart (laut Broker-Export)", produkttabelle(gruppen)]
    }

    func produkttabelle(_ gruppen: [(art: Produktart, kennzahlen: Kennzahlen)]) -> String {
        Format.tabelle(["Produktart", "Trades", "Netto", "Treffer", "Profitfaktor", "Erw. R"], gruppen.map { g in
            [g.art.bezeichnung, "\(g.kennzahlen.anzahl)", Format.zahl(g.kennzahlen.netto),
             Format.prozent(g.kennzahlen.trefferquote), Format.zahl(g.kennzahlen.profitfaktor),
             Format.r(g.kennzahlen.erwartungswertR)]
        })
    }
}

extension JournalExport {
    /// Trades nur mit Datum (Trade Republic, XTB) tragen 00:00 UTC. Westlich von UTC fiele das in der Zeitzone
    /// des Nutzers auf den Vortag (Befund Doc 36, Doc 40). Dort setzt der Connector sie auf den Beginn ihres
    /// Buchungstags im Kalender des Nutzers: An dieser Stelle rechnet auch der Rechenkern eine solche Buchung
    /// (`Regelposition`), und sie steht am Tag vor den Trades mit Uhrzeit wie in der App. Bis 0.33.0 war es 12:00
    /// UTC; die Buchung stand damit mitten im Tag, anders als in der App (ChatGPT-Prüfung 23.12.2026, D9).
    /// Östlich von UTC und für Zeiten zur Mitternacht in Ortszeit (Scalable) bleibt alles, wie die App es rechnet.
    /// Die Käufe hinter einem Trade und die offenen Positionen nur mit Datum rücken mit: Verkaufter Teil und
    /// offener Rest einer Position liegen sonst Stunden auseinander und zählten als zwei Positionen und zwei
    /// Trades des Tages (ChatGPT-Nachprüfung 23.12.2026, N10). Gerückt wird nur, was selbst nur ein Datum trägt:
    /// ein Kauf oder Verkauf mit Uhrzeit bleibt, auch hinter einem Trade mit `nurDatum`.
    func mitTageslage() -> JournalExport {
        let zone = nutzerZeitzone
        var export = self
        for i in export.konten.indices {
            export.konten[i].trades = export.konten[i].trades.map { Self.tageslage($0, zone) }
            export.konten[i].offen = export.konten[i].offen?.map { Self.tageslage($0, zone) }
        }
        return export
    }

    static func tageslage(_ trade: Trade, _ zone: TimeZone) -> Trade {
        func gerueckt(_ kauf: Einstiegslos) -> Einstiegslos {
            guard trade.ohneUhrzeit(kauf) else { return kauf }
            var k = kauf
            k.zeit = tagesanfang(kauf.zeit, zone)
            // Gerückt steht der Kauf nicht mehr auf Mitternacht UTC: Dass er nur ein Datum trägt, steht jetzt dabei.
            // Ein echter Kauf zur selben Zeit bleibt so ein zweiter Einstieg (ChatGPT-Prüfung 23.12.2026, D10).
            if k.zeit != kauf.zeit { k.nurDatum = true }
            return k
        }
        var t = trade
        // Die Käufe der Stücke im Rest (`Trade.rest`) rücken wie die der verkauften: Sonst stünde derselbe Kauf an
        // zwei Stellen und zählte als zwei Einstiege. Ein Kauf im Rest kann auch hinter einem Trade mit Uhrzeit nur
        // ein Datum tragen (vierte ChatGPT-Prüfung 24.12.2026, E2).
        t.rest = trade.rest?.map(gerueckt)
        guard trade.nurDatum else { return t }
        if trade.schlussOhneUhrzeit { t.closeTime = tagesanfang(trade.closeTime, zone) }
        t.lose = trade.lose?.map(gerueckt)
        // Die Eröffnung rückt mit ihrem Kauf: dem ersten in der Reihenfolge der App.
        if trade.kaufzeiten[0].nurDatum { t.openTime = tagesanfang(trade.openTime, zone) }
        // Der Schlüssel der Position bleibt bei der Zeit aus der App: Der offene Rest trägt ihn fertig gerechnet.
        // Nur wenn die Eröffnung gerückt ist; sonst bleibt der Trade, wie er in der Datei steht.
        if t.openTime != trade.openTime { t.positionsbeginn = trade.positionsbeginn ?? trade.openTime }
        return t
    }

    /// Offene Position nur mit Datum: Eröffnung wie bei den Trades; ihr Positionsschlüssel bleibt, wie die App ihn
    /// schrieb.
    static func tageslage(_ offen: OffenerTrade, _ zone: TimeZone) -> OffenerTrade {
        guard offen.nurDatum else { return offen }
        var o = offen
        o.openTime = tagesanfang(offen.openTime, zone)
        return o
    }

    /// Beginn des Buchungstags im Kalender des Nutzers für eine Buchung auf 00:00 UTC westlich von UTC; sonst die
    /// Zeit selbst.
    private static func tagesanfang(_ zeit: Date, _ zone: TimeZone) -> Date {
        let mitternachtUTC = zeit.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) == 0
        guard mitternachtUTC, zone.secondsFromGMT(for: zeit) < 0 else { return zeit }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        return Trade.tagesbeginn(zeit, nurDatum: true, kalender: kalender)
    }
}
