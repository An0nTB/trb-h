import Foundation

extension Side: Codable {}

/// Beträge und Kurse stehen als Text („-0.07“), damit sie exakt als `Decimal` zurückkommen.
/// Eine JSON-Zahl ginge beim Lesen über `Double` und könnte Stellen verlieren.
extension Trade: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, symbol, side, lots, openTime, closeTime, openPrice, closePrice
        case stopLoss, takeProfit, commission, swap, profit, taxes, produktart, nurDatum, waehrung
        case geplantesRisiko, basiswert, markterwartung, wertJePunkt, lose, positionsbeginn, splitfaktor
        case schlussNurDatum, rest, ausRest, bestandskennung
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  symbol: try c.decode(String.self, forKey: .symbol),
                  side: try c.decode(Side.self, forKey: .side),
                  lots: try c.betrag(.lots),
                  openTime: try c.decode(Date.self, forKey: .openTime),
                  closeTime: try c.decode(Date.self, forKey: .closeTime),
                  openPrice: try c.betrag(.openPrice),
                  closePrice: try c.betrag(.closePrice),
                  stopLoss: try c.optionalerBetrag(.stopLoss),
                  takeProfit: try c.optionalerBetrag(.takeProfit),
                  commission: try c.betrag(.commission),
                  swap: try c.betrag(.swap),
                  profit: try c.betrag(.profit),
                  taxes: try c.optionalerBetrag(.taxes) ?? 0,
                  produktart: try c.decodeIfPresent(Produktart.self, forKey: .produktart) ?? .unbekannt,
                  nurDatum: try c.decodeIfPresent(Bool.self, forKey: .nurDatum) ?? false,
                  waehrung: try c.decodeIfPresent(String.self, forKey: .waehrung),
                  basiswert: try? c.decodeIfPresent(String.self, forKey: .basiswert),
                  markterwartung: try? c.decodeIfPresent(Side.self, forKey: .markterwartung))
        // Neuere Felder mit `try?`: ein unlesbarer Wert kostet nur das Feld, nicht den ganzen Export.
        geplantesRisiko = try? c.optionalerBetrag(.geplantesRisiko)
        wertJePunkt = try? c.optionalerBetrag(.wertJePunkt)
        // Vorhanden, aber unlesbar: leer statt `nil`, der Trade stammt weiter aus Ausführungen (`Trade.lose`).
        lose = c.contains(.lose) ? (try? c.decode([Einstiegslos].self, forKey: .lose)) ?? [] : nil
        // Ab Rechenkern 0.36.0; fehlen sie, zählt die Position ab `openTime` und die Stückzahl ohne Split.
        positionsbeginn = try? c.decodeIfPresent(Date.self, forKey: .positionsbeginn)
        splitfaktor = try? c.optionalerBetrag(.splitfaktor)
        // Ab Rechenkern 0.40.0; fehlt es, gilt der Schluss als so genau wie der Trade (`nurDatum`).
        schlussNurDatum = try? c.decodeIfPresent(Bool.self, forKey: .schlussNurDatum)
        // Ab Rechenkern 0.46.0; fehlen sie, zählt ein Rest wie vorher erst mit seinem Verkauf und als Teil der
        // Position (`Trade.rest`, `Trade.ausRest`).
        rest = try? c.decodeIfPresent([Einstiegslos].self, forKey: .rest)
        ausRest = (try? c.decodeIfPresent(Bool.self, forKey: .ausRest)) == true ? true : nil
        // Ab 0.69.0; fehlt sie, bleibt der Positionsschlüssel ohne Bestand wie vorher
        // (`Trade.bestandskennung`; siebte ChatGPT-Prüfung 28.12.2026, H5).
        bestandskennung = try? c.decodeIfPresent(String.self, forKey: .bestandskennung)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(side, forKey: .side)
        try c.encode(lots.description, forKey: .lots)
        try c.encode(openTime, forKey: .openTime)
        try c.encode(closeTime, forKey: .closeTime)
        try c.encode(openPrice.description, forKey: .openPrice)
        try c.encode(closePrice.description, forKey: .closePrice)
        try c.encodeIfPresent(stopLoss?.description, forKey: .stopLoss)
        try c.encodeIfPresent(takeProfit?.description, forKey: .takeProfit)
        try c.encode(commission.description, forKey: .commission)
        try c.encode(swap.description, forKey: .swap)
        try c.encode(profit.description, forKey: .profit)
        // Nur wenn vorhanden: Exporte ohne Steuern bleiben für ältere Connector-Versionen gleich.
        if taxes != 0 { try c.encode(taxes.description, forKey: .taxes) }
        // Ebenso: `unbekannt` fehlt im Export; ältere Leser ignorieren das neue Feld.
        if produktart != .unbekannt { try c.encode(produktart, forKey: .produktart) }
        if nurDatum { try c.encode(true, forKey: .nurDatum) }
        try c.encodeIfPresent(waehrung, forKey: .waehrung)
        try c.encodeIfPresent(geplantesRisiko?.description, forKey: .geplantesRisiko)
        try c.encodeIfPresent(wertJePunkt?.description, forKey: .wertJePunkt)
        try c.encodeIfPresent(basiswert, forKey: .basiswert)
        try c.encodeIfPresent(markterwartung, forKey: .markterwartung)
        try c.encodeIfPresent(lose, forKey: .lose)
        try c.encodeIfPresent(positionsbeginn, forKey: .positionsbeginn)
        try c.encodeIfPresent(splitfaktor?.description, forKey: .splitfaktor)
        try c.encodeIfPresent(schlussNurDatum, forKey: .schlussNurDatum)
        try c.encodeIfPresent(rest, forKey: .rest)
        if ausRest == true { try c.encode(true, forKey: .ausRest) }
        try c.encodeIfPresent(bestandskennung, forKey: .bestandskennung)
    }
}

/// Stückzahl und Einstand je Stück als Text wie die Beträge des Trades.
extension Einstiegslos: Codable {
    private enum CodingKeys: String, CodingKey {
        case zeit, menge, preis, nurDatum, automatisch, buchungen
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Der Einstand fehlt in Dateien vor 0.36.0; unlesbar kostet er nur das Feld, nicht den Kauf.
        // Die Genauigkeit je Kauf steht nur dabei, wo die Regel ohne Angabe nicht stimmt (`Trade.ohneUhrzeit`,
        // ab 0.40.0).
        // Ab 0.43.0, nur wenn wahr: Sparplan-Ausführung oder Gutschrift, kein Einstieg (Doc 02 Nr. 88).
        // Ab 0.66.0, nur wenn nicht eins: Anteil gebuchter Kaufbeträge hinter dem Los (`Einstiegslos.buchungen`);
        // unlesbar oder negativ kostet er nur das Feld.
        let buchungen = try? c.optionalerBetrag(.buchungen)
        self.init(zeit: try c.decode(Date.self, forKey: .zeit), menge: try c.betrag(.menge),
                  preis: try? c.optionalerBetrag(.preis),
                  nurDatum: try? c.decodeIfPresent(Bool.self, forKey: .nurDatum),
                  automatisch: (try? c.decodeIfPresent(Bool.self, forKey: .automatisch)) == true ? true : nil,
                  buchungen: buchungen.flatMap { $0 >= 0 ? $0 : nil })
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(zeit, forKey: .zeit)
        try c.encode(menge.description, forKey: .menge)
        try c.encodeIfPresent(preis?.description, forKey: .preis)
        try c.encodeIfPresent(nurDatum, forKey: .nurDatum)
        if automatisch == true { try c.encode(true, forKey: .automatisch) }
        try c.encodeIfPresent(buchungen?.description, forKey: .buchungen)
    }
}

extension KeyedDecodingContainer {
    fileprivate func betrag(_ key: Key) throws -> Decimal {
        let text = try decode(String.self, forKey: key)
        guard let wert = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "Kein Betrag: \(text)")
        }
        return wert
    }

    fileprivate func optionalerBetrag(_ key: Key) throws -> Decimal? {
        try decodeIfPresent(String.self, forKey: key) == nil ? nil : betrag(key)
    }
}
