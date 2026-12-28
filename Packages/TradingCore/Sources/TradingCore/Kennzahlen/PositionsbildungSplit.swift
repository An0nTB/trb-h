import Foundation

/// Splits und Zusammenlegungen in der Positionsbildung: Faktor und neue Stückzahl je Kauf.
extension Positionsbildung {
    /// Faktor eines Splits: neue Stückzahl zu alter über alle offenen Käufe der Kennung; `nil` ohne Bestand.
    static func splitfaktor(_ kaeufe: [Ausfuehrung], zusatz: Decimal) -> Decimal? {
        let summe = kaeufe.map(\.menge).reduce(0, +)
        return summe > 0 ? (summe + zusatz) / summe : nil
    }

    /// Split über die Bestände einer Kennung (je Währung einer): Stückzahl je Kauf im Verhältnis neu zu alt,
    /// gerundet auf zehn Stellen wie beim Broker.
    ///
    /// Gerundet wird nicht der einzelne Kauf, sondern die Grenze hinter ihm: Nach jedem Kauf steht die Summe der
    /// Stücke bis dahin mal Faktor, auf zehn Stellen gerundet; der Kauf hält den Abstand zur Grenze davor. Die
    /// Grenzen zwischen den Käufen bleiben so, wo sie waren, und jeder Bestand hält seine alte Stückzahl mal Faktor,
    /// gerundet. Vorher wurden aus drei Käufen zu je einem Stück bei einer Zusammenlegung 3 zu 1 dreimal
    /// 0,3333333333, zusammen 0,9999999999: Der Verkauf des einen Stücks ließ ein Zehnmilliardstel „ohne Kauf“
    /// zurück, und ein Bestand genau an der Restschwelle galt weiter als Rest (sechste ChatGPT-Prüfung 27.12.2026,
    /// G4). Den Unterschied einem Kauf zuzuschlagen, verschob dagegen die Grenzen: Ein Verkauf bis genau zu einer
    /// Kaufgrenze ließ einen Splitter des letzten Kaufs zurück, mit dem der nächste Trade begann, an dessen Tag und
    /// zu dessen Kurs (Durchsicht zum Paket, 27.12.2026).
    ///
    /// Alle Bestände zusammen halten die gebuchte neue Stückzahl (alte Stücke plus `zusatz`). Was dazu nach der
    /// Rundung je Bestand fehlt (mehrere Währungen, oder eine Buchung mit mehr als zehn Stellen), trägt der jüngste
    /// Kauf des größten Bestands, des ersten bei Gleichstand: Hinter ihm liegt keine Grenze mehr.
    ///
    /// Ein Kauf kann dabei auf null Stück fallen (`ohneNullstuecke` nimmt ihn aus dem Bestand). Nimmt die Buchung
    /// alle Stücke oder mehr (Faktor null oder darunter), steht jeder Kauf mit null Stück da; sein Kurs bleibt.
    static func teile(_ bestaende: [[Ausfuehrung]], zusatz: Decimal) -> [[Ausfuehrung]] {
        let alle = bestaende.flatMap { $0 }
        guard let faktor = splitfaktor(alle, zusatz: zusatz) else { return bestaende }
        guard faktor > 0 else { return bestaende.map { $0.map { mit($0, menge: 0, preis: $0.preis) } } }
        var geteilt = bestaende.map { kaeufe -> [Ausfuehrung] in
            var alt: Decimal = 0, grenze: Decimal = 0
            return kaeufe.map { kauf -> Ausfuehrung in
                alt += kauf.menge
                let davor = grenze
                grenze = (alt * faktor).gerundet(10)
                return mit(kauf, menge: grenze - davor, preis: (kauf.preis / faktor).gerundet(10))
            }
        }
        let gebucht = alle.map(\.menge).reduce(0, +) + zusatz
        let differenz = gebucht - geteilt.flatMap { $0 }.map(\.menge).reduce(0, +)
        let summen = geteilt.map { $0.map(\.menge).reduce(0, +) }
        if differenz != 0, let stelle = summen.indices.max(by: { summen[$0] < summen[$1] }),
           let juengster = geteilt[stelle].indices.last(where: { geteilt[stelle][$0].menge + differenz > 0 }) {
            geteilt[stelle][juengster].menge += differenz
        }
        return geteilt
    }

    /// Die Käufe ohne die mit null Stück. Den Einstand eines solchen Kaufs (Betrag, Gebühr, Steuer) trägt der
    /// größte verbleibende Kauf: Der Einstand des Bestands bleibt, wie bei jedem Split. Mit null Stück ließe sich
    /// der Kauf nicht anteilig verkaufen (null durch null), und sein Einstand fehlte im Ergebnis. Bleibt kein Kauf,
    /// ist der Bestand leer.
    static func ohneNullstuecke(_ kaeufe: [Ausfuehrung]) -> [Ausfuehrung] {
        var bleibt = kaeufe.filter { $0.menge > 0 }
        guard bleibt.count < kaeufe.count,
              let groesster = bleibt.indices.max(by: { bleibt[$0].menge < bleibt[$1].menge }) else { return bleibt }
        for kauf in kaeufe where kauf.menge <= 0 {
            bleibt[groesster].betrag += kauf.betrag
            bleibt[groesster].gebuehr += kauf.gebuehr
            bleibt[groesster].steuer += kauf.steuer
        }
        return bleibt
    }

    private static func mit(_ kauf: Ausfuehrung, menge: Decimal, preis: Decimal) -> Ausfuehrung {
        var neu = kauf
        neu.menge = menge
        neu.preis = preis
        return neu
    }
}
