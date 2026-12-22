import Foundation

/// Von Hand eingetragener Trade (Formular „Trade eintragen“, Import der Journal-Sicherung), geschlossen oder offen.
/// Eine Stelle für Ergebnis und Stop, damit Formular und Import gleich rechnen.
/// Beträge in Kontowährung; die Journal-Sicherung kennt nur Euro.
public struct ManuellerTrade: Sendable, Equatable {
    public enum Problem: Sendable, Equatable {
        case symbolLeer
        case groesseNichtPositiv
        /// Einstieg nicht über 0, Ausstieg unter 0 oder (ohne Schein) nicht über 0.
        case kursNichtPositiv
        case ausstiegVorEinstieg
        /// Stop nicht auf der Verlustseite des Einstiegs (Kauf: darunter, Verkauf: darüber).
        case stopAufFalscherSeite
    }

    public var symbol: String
    public var einstieg: Date
    /// `nil`: Ausstiegszeit unbekannt, die Position schließt dann zur Einstiegszeit (`ausstiegszeitBekannt` false).
    public var ausstieg: Date?
    /// Erwartete Marktrichtung. Bei Scheinen nicht die Handelsseite: Ein Short-Schein wird gekauft.
    public var markterwartung: Side
    /// Optionsschein, Knock-out oder Zertifikat: gekauft und verkauft, Gewinn bei steigendem Scheinpreis.
    public var schein: Bool
    public var groesse: Decimal
    public var einstiegskurs: Decimal
    /// `nil`: Trade noch offen (`offen`); dann gilt `offenePosition(ticket:)` statt `position(ticket:)`.
    public var ausstiegskurs: Decimal?
    /// Stop als Kurs; hat Vorrang vor `risiko`.
    public var stopKurs: Decimal?
    /// Geplantes Risiko in Kontowährung; ergibt den Stop, wenn `stopKurs` fehlt.
    public var risiko: Decimal?
    public var ziel: Decimal?
    /// Positiv eingegeben, als negative Kommission gebucht.
    public var gebuehren: Decimal
    public var produktart: Produktart

    public init(symbol: String, einstieg: Date, ausstieg: Date? = nil, markterwartung: Side, schein: Bool = false,
                groesse: Decimal, einstiegskurs: Decimal, ausstiegskurs: Decimal?, stopKurs: Decimal? = nil,
                risiko: Decimal? = nil, ziel: Decimal? = nil, gebuehren: Decimal = 0,
                produktart: Produktart = .unbekannt) {
        self.symbol = symbol
        self.einstieg = einstieg
        self.ausstieg = ausstieg
        self.markterwartung = markterwartung
        self.schein = schein
        self.groesse = groesse
        self.einstiegskurs = einstiegskurs
        self.ausstiegskurs = ausstiegskurs
        self.stopKurs = stopKurs
        self.risiko = risiko
        self.ziel = ziel
        self.gebuehren = gebuehren
        self.produktart = produktart
    }

    /// Noch ohne Ausstiegskurs.
    public var offen: Bool { ausstiegskurs == nil }

    /// Scheine werden immer gekauft; sonst handelt man in Richtung der Erwartung.
    public var handelsseite: Side { schein ? .buy : markterwartung }

    /// Kursergebnis ohne Gebühren: (Ausstieg − Einstieg) × Größe, bei Verkauf mit umgekehrtem Vorzeichen.
    /// Kaufmännisch auf 2 Stellen gerundet, halbe Cent vom Betrag weg. Rundet das Journal mit Math.round,
    /// weicht es nur bei genau −x,5 Cent ab (dort zur Null hin). Offen: 0.
    public var ergebnis: Decimal {
        guard let ausstiegskurs else { return 0 }
        let faktor: Decimal = handelsseite == .buy ? 1 : -1
        return ((ausstiegskurs - einstiegskurs) * groesse * faktor).gerundet(2)
    }

    /// `stopKurs`, sonst aus dem Risiko: Abstand = |Risiko| ÷ Größe unter (Kauf) oder über (Verkauf) dem Einstieg.
    /// `nil` ohne Stop, bei Risiko 0 oder Größe nicht über 0.
    public var stop: Decimal? {
        if let stopKurs { return stopKurs }
        guard let risiko, risiko != 0, groesse > 0 else { return nil }
        let abstand = abs(risiko) / groesse
        return handelsseite == .buy ? einstiegskurs - abstand : einstiegskurs + abstand
    }

    /// Eingabefehler in fester Reihenfolge; leer, wenn der Trade gespeichert werden kann.
    /// Ein Schein darf mit 0 schließen (Knock-out ausgeknockt). Offen: Ausstiegskurs und -zeit zählen nicht.
    public func pruefe() -> [Problem] {
        var probleme: [Problem] = []
        if symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { probleme.append(.symbolLeer) }
        if groesse <= 0 { probleme.append(.groesseNichtPositiv) }
        let ausstiegOk = ausstiegskurs.map { schein ? $0 >= 0 : $0 > 0 } ?? true
        if einstiegskurs <= 0 || !ausstiegOk { probleme.append(.kursNichtPositiv) }
        if !offen, let ausstieg, ausstieg < einstieg { probleme.append(.ausstiegVorEinstieg) }
        if let stop {
            let falsch = handelsseite == .buy ? stop >= einstiegskurs : stop <= einstiegskurs
            if falsch { probleme.append(.stopAufFalscherSeite) }
        }
        return probleme
    }

    /// Geschlossene Position mit leerer Rohzeile; der Import setzt sie selbst.
    /// Ohne Ausstiegszeit schließt sie zur Einstiegszeit und trägt `ausstiegszeitBekannt` false.
    /// Nur für geschlossene Trades; offene gehen über `offenePosition(ticket:)`.
    public func position(ticket: String) -> ClosedPosition {
        precondition(!offen, "position(ticket:) nur für geschlossene Trades, offen: offenePosition(ticket:)")
        var position = ClosedPosition(ticket: ticket, rohzeile: [], side: handelsseite, lots: groesse,
                       symbol: symbol.trimmingCharacters(in: .whitespacesAndNewlines), openTime: einstieg,
                       openPrice: einstiegskurs, stopLoss: stop, takeProfit: ziel, closeTime: ausstieg ?? einstieg,
                       closePrice: ausstiegskurs ?? einstiegskurs, commission: gebuehren == 0 ? 0 : -abs(gebuehren), swap: 0,
                       profit: ergebnis, produktart: produktart, ausstiegszeitBekannt: ausstieg != nil)
        position.wertJePunkt = groesse
        return position
    }

    /// Offene Position mit leerer Rohzeile. Ohne Kursabruf steht der aktuelle Kurs auf dem Einstieg, das Ergebnis auf 0;
    /// Gebühren wie bei `position(ticket:)` als negative Kommission. Die Ausstiegszeit spielt keine Rolle.
    public func offenePosition(ticket: String) -> OpenPosition {
        OpenPosition(ticket: ticket, rohzeile: [], side: handelsseite, lots: groesse,
                     symbol: symbol.trimmingCharacters(in: .whitespacesAndNewlines), openTime: einstieg,
                     openPrice: einstiegskurs, stopLoss: stop, takeProfit: ziel, currentPrice: einstiegskurs,
                     commission: gebuehren == 0 ? 0 : -abs(gebuehren), swap: 0, profit: 0, produktart: produktart)
    }
}

extension ManuellerTrade {
    /// Kauf und Verkauf eines geschlossenen Krypto-Trades von Hand als Ausführungen, für die Haltefrist
    /// (`KryptoHaltefrist`; ChatGPT-Gegenprüfung 22.12.2026, Befund 19). Der Coin ist das Symbol bis zum
    /// Schrägstrich („ETH/EUR“ wird „ETH“). Gebühren mindern den Erlös. Leer bei offenen Trades, Short, Scheinen
    /// und anderen Produktarten: Dort gibt es keinen Kauf mit Anschaffungsdatum.
    public func kryptoAusfuehrungen(ticket: String, waehrung: String) -> [Ausfuehrung] {
        guard produktart == .krypto, !schein, markterwartung == .buy, let ausstiegskurs, groesse > 0 else { return [] }
        let coin = (symbol.split(separator: "/").first.map(String.init) ?? symbol)
            .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !coin.isEmpty else { return [] }
        let kennung = coin + "/" + waehrung.uppercased()
        return [Ausfuehrung(id: ticket + "-kauf", zeit: einstieg, kennung: kennung, name: coin, seite: .buy,
                            menge: groesse, preis: einstiegskurs, betrag: -groesse * einstiegskurs,
                            waehrung: waehrung, produktart: .krypto),
                Ausfuehrung(id: ticket + "-verkauf", zeit: ausstieg ?? einstieg, kennung: kennung, name: coin,
                            seite: .sell, menge: groesse, preis: ausstiegskurs, betrag: groesse * ausstiegskurs,
                            gebuehr: -gebuehren, waehrung: waehrung, produktart: .krypto)]
    }
}

