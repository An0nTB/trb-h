import Foundation

/// Abgeschlossener Trade, unabhängig vom Broker. Grundlage aller Kennzahlen.
/// Beträge in `waehrung`, ohne Angabe in Kontowährung; Zeiten in UTC.
public struct Trade: Sendable, Equatable, Identifiable {
    public var id: String
    public var symbol: String
    public var side: Side
    public var lots: Decimal
    /// Bekannter Geldwert je Kurspunkt in `waehrung` (Hand-Trade: Stückzahl), sonst Rückrechnung aus dem Ergebnis.
    public var wertJePunkt: Decimal?
    public var openTime: Date
    public var closeTime: Date
    public var openPrice: Decimal
    public var closePrice: Decimal
    /// Stop laut Export. Bei MetaTrader der letzte Stand, nicht zwingend der beim Einstieg.
    public var stopLoss: Decimal?
    /// Geplantes Risiko (1 R) in Kontowährung, positiv, für Trades ohne brauchbaren Stop (Scalable,
    /// Trade Republic). Ohne Angabe `nil`, kein init-Parameter; setzen per Kopie oder `mitGeplantemRisiko(_:)`.
    /// Der Währungsangleich rechnet es nicht um; R aus dem geplanten Risiko stimmt erst nach dem Angleich.
    public var geplantesRisiko: Decimal?
    public var takeProfit: Decimal?
    public var commission: Decimal
    public var swap: Decimal
    /// Kursergebnis ohne Kosten.
    public var profit: Decimal
    /// Abgeführte oder erstattete Steuern (Trade Republic, Scalable); bei MetaTrader 0.
    public var taxes: Decimal
    public var produktart: Produktart
    /// Kauf oder Verkauf nur mit Datum gebucht (Trade Republic, Scalable): Uhrzeit und Haltedauer sind
    /// dann nicht bekannt; Stunden- und Haltedauer-Auswertungen lassen solche Trades aus.
    public var nurDatum: Bool
    /// Währung der Beträge, wenn sie von der Kontowährung abweichen kann (Positionsbildung aus Ausführungen,
    /// z. B. BTC/USD auf einem Euro-Konto). `nil` heißt Kontowährung (MetaTrader, XTB).
    public var waehrung: String?
    /// Basiswert eines Hebelprodukts („Nasdaq 100“), erkannt am Namen (`Hebelprodukt`). `symbol` bleibt der
    /// volle Name des Scheins; `nil` bei allem anderen.
    public var basiswert: String?
    /// Markterwartung eines Hebelprodukts: `.sell` bei Short und Put. `side` bleibt `.buy`, weil der Schein
    /// gekauft wird und das Ergebnis so stimmt. `nil` bei allem anderen.
    public var markterwartung: Side?
    /// Marktrichtung für Long/Short-Auswertungen: die Markterwartung eines Hebelprodukts, sonst `side`.
    /// Ein gekaufter Short-Schein zählt so als Short. Für Kursbewegung und Ergebnis bleibt `side` maßgeblich.
    public var richtung: Side { markterwartung ?? side }
    /// Käufe hinter diesem Trade nach Kaufzeit, wenn er aus Ausführungen gebildet wurde (`Positionsbildung`);
    /// `nil` bei Tickets eines Brokers und bei Hand-Trades. `openTime` ist der früheste Kauf; ein Nachkauf zählt
    /// beim offenen Risiko erst ab seinem Kauf (ChatGPT-Gegenprüfung 22.12.2026, Befund 09) und ist für die
    /// Regelprüfung ein eigener Einstieg (ChatGPT-Nachprüfung 23.12.2026, N7; Doc 02 Nr. 80). Kein init-Parameter.
    /// Leer heißt: Die Käufe sind nicht bekannt (im Export unlesbar, oder die Datei stammt von einer App vor
    /// 0.31.0 und nennt die Herkunft nicht). Die Position zählt dann ohne Einstiegskurs wie vor 0.31.0.
    public var lose: [Einstiegslos]?
    /// Beginn der Position, zu der der Trade gehört, wenn er nicht `openTime` ist: bei Trades aus Ausführungen der
    /// erste Kauf, seit dem der Bestand nie leer und nie nur ein Rest unter der Restschwelle war
    /// (`Positionsbildung.Restregel`). Nachkäufe und alle Verkäufe bis dahin gehören so
    /// zu einer Position (ChatGPT-Nachprüfung 23.12.2026, N2). `nil` heißt `openTime`: Tickets, Hand-Trades,
    /// Positionen ohne Nachkauf und Dateien einer App vor 0.36.0. Nur für `positionsschluessel`; kein init-Parameter.
    public var positionsbeginn: Date?
    /// Faktor der Splits nach diesem Verkauf, solange die Position noch gehalten wurde: `lots` mal diesem Faktor
    /// sind die Stücke des Trades in der Zählung des offenen Rests (N6). `nil` heißt 1. Kein init-Parameter.
    public var splitfaktor: Decimal?

    public init(id: String, symbol: String, side: Side, lots: Decimal, openTime: Date, closeTime: Date,
                openPrice: Decimal, closePrice: Decimal, stopLoss: Decimal? = nil, takeProfit: Decimal? = nil,
                commission: Decimal = 0, swap: Decimal = 0, profit: Decimal, taxes: Decimal = 0,
                produktart: Produktart = .unbekannt, nurDatum: Bool = false, waehrung: String? = nil,
                basiswert: String? = nil, markterwartung: Side? = nil) {
        self.id = id
        self.symbol = symbol
        self.side = side
        self.lots = lots
        self.openTime = openTime
        self.closeTime = closeTime
        self.openPrice = openPrice
        self.closePrice = closePrice
        self.stopLoss = stopLoss
        self.takeProfit = takeProfit
        self.commission = commission
        self.swap = swap
        self.profit = profit
        self.taxes = taxes
        self.produktart = produktart
        self.nurDatum = nurDatum
        self.waehrung = waehrung?.uppercased()
        self.basiswert = basiswert
        self.markterwartung = markterwartung
    }

    /// Währung der Beträge in Großbuchstaben, ohne eigene Angabe die Kontowährung.
    public func waehrung(kontowaehrung: String) -> String { waehrung ?? kontowaehrung.uppercased() }

    public init(_ p: ClosedPosition) {
        self.init(id: p.ticket, symbol: p.symbol, side: p.side, lots: p.lots, openTime: p.openTime,
                  closeTime: p.closeTime, openPrice: p.openPrice, closePrice: p.closePrice,
                  stopLoss: p.stopLoss, takeProfit: p.takeProfit, commission: p.commission,
                  swap: p.swap, profit: p.profit, produktart: p.produktart, nurDatum: !p.ausstiegszeitBekannt)
        wertJePunkt = p.wertJePunkt
    }

    /// Kosten (Kommission, Swap und Steuern), meist negativ.
    public var costs: Decimal { commission + swap + taxes }
    /// Ergebnis nach Kosten. Alle Kennzahlen rechnen damit.
    public var netProfit: Decimal { profit + costs }
    public var holdingTime: TimeInterval { closeTime.timeIntervalSince(openTime) }

    public enum Outcome: Sendable, Equatable {
        case win, loss, breakeven
    }

    public var outcome: Outcome {
        netProfit > 0 ? .win : (netProfit < 0 ? .loss : .breakeven)
    }

    /// Gleiche Position (Symbol, Richtung, Beginn): Teilverkäufe einer Position ergeben mehrere Trades mit diesem
    /// Schlüssel. Bei Trades aus Ausführungen ist der Beginn der erste Kauf der durchgehend gehaltenen Position
    /// (`positionsbeginn`), sonst die Eröffnung. Ohne Uhrzeit fallen zwei getrennte Positionen desselben Werts am
    /// selben Tag zusammen (Näherung).
    /// Tickets eines Brokers und Hand-Trades tragen dazu den Einstiegskurs: Eine Teilschließung behält ihn, zwei
    /// eigene Tickets zur selben Sekunde mit anderem Kurs sind zwei Positionen (ChatGPT-Gegenprüfung 22.12.2026,
    /// Befund 10). Trades aus Ausführungen (`lose`) nicht, ihr Einstiegskurs ist ein Durchschnitt je Verkauf.
    var positionsschluessel: String {
        Self.positionsschluessel(symbol: symbol, side: side, openTime: positionsbeginn ?? openTime,
                                 einstiegskurs: lose == nil ? openPrice : nil)
    }

    /// Erster Einstieg des Trades: seine Position und seine Eröffnung. Teilverkäufe desselben Kaufs tragen denselben
    /// Schlüssel, ein Nachkauf, der für sich verkauft wird, einen eigenen. Danach zählen „Trade-Nummer am Tag“ und
    /// „Trades je Tag gegen Ergebnis“ wie vor 0.36.0: je Eröffnung, nicht je durchgehend gehaltener Position.
    /// „Überhandeln“ zählt seit 0.37.0 jeden Kauf (`Fehlermuster.tradesJeTag`, Doc 02 Nr. 83).
    var einstiegsschluessel: String { Regelpruefung.Einstieg.schluessel(positionsschluessel, openTime) }

    static func positionsschluessel(symbol: String, side: Side, openTime: Date,
                                    einstiegskurs: Decimal? = nil) -> String {
        let eroeffnung = "\(symbol)|\(side)|\(openTime.timeIntervalSinceReferenceDate)"
        guard let einstiegskurs else { return eroeffnung }
        // Über `Double`, damit 100 und 100,0 gleich geschrieben sind; für den Vergleich reicht die Genauigkeit.
        return "\(eroeffnung)|\(NSDecimalNumber(decimal: einstiegskurs).doubleValue)"
    }

    /// Risiko (1 R) aus dem Stop in Kontowährung: Abstand Einstieg bis Stop mal Wert je Kurspunkt.
    /// Der bekannte Wert je Kurspunkt hat Vorrang, sonst kommt er aus Kursergebnis ÷ Kursbewegung.
    /// `nil` ohne Stop, bei Stop auf der Gewinnseite (nachgezogen) oder ohne bestimmbaren Geldwert.
    /// Kennzahlen rechnen mit `risk`, das ohne solchen Wert auf `geplantesRisiko` zurückfällt.
    public var stopRisiko: Decimal? {
        guard let stop = stopLoss else { return nil }
        let abstand = side == .buy ? openPrice - stop : stop - openPrice
        guard abstand > 0 else { return nil }
        if let wertJePunkt, wertJePunkt > 0 { return abstand * wertJePunkt }
        let bewegung = side == .buy ? closePrice - openPrice : openPrice - closePrice
        guard bewegung != 0 else { return nil }
        let wertJePunkt = profit / bewegung
        guard wertJePunkt > 0 else { return nil }
        return abstand * wertJePunkt
    }

    /// Ergebnis nach Kosten in Vielfachen des Risikos. `nil`, wenn das Risiko unbekannt ist.
    public var rMultiple: Decimal? {
        guard let risk else { return nil }
        return netProfit / risk
    }

    /// Wurde `self` sicher geschlossen, bevor `t` eröffnet wurde? Ohne Uhrzeit (`nurDatum`) auf einer
    /// der beiden Seiten zählt nur ein früherer Kalendertag, weil die Reihenfolge am selben Tag unbekannt ist.
    func sicherGeschlossen(vor t: Trade, kalender: Calendar) -> Bool {
        sicherGeschlossen(vor: t.openTime, nurDatum: t.nurDatum, id: t.id, kalender: kalender)
    }

    /// Wie oben für einen Einstieg, der kein geschlossener Trade ist (offene Position, Nachkauf). Schluss und
    /// Einstieg zur selben Sekunde sind nicht sicher nacheinander: Die Reihenfolge innerhalb der Sekunde ist
    /// unbekannt (ChatGPT-Nachprüfung 23.12.2026, N8).
    func sicherGeschlossen(vor zeit: Date, nurDatum einstiegNurDatum: Bool, id einstieg: String,
                           kalender: Calendar) -> Bool {
        guard id != einstieg else { return false }
        guard nurDatum || einstiegNurDatum else { return closeTime < zeit }
        // Nur die Tage vergleichen: Eine Buchung nur mit Datum steht auf 00:00 UTC und läge westlich von UTC nach
        // der Uhrzeit vor einem Schluss am Vorabend.
        return schlusstag(kalender) < Self.tagesbeginn(zeit, nurDatum: einstiegNurDatum, kalender: kalender)
    }

    /// Zeitpunkt, mit dem der Trade in einen Zeitraum fällt: die Schlusszeit, bei Buchungen nur mit Datum ihr
    /// Buchungstag im Kalender des Nutzers. Mitternacht UTC läge westlich von UTC am Vorabend und damit im
    /// falschen Tag oder Monat (ChatGPT-Gegenprüfung 22.12.2026, Befund 20).
    public func schlussImKalender(_ kalender: Calendar) -> Date { nurDatum ? schlusstag(kalender) : closeTime }

    /// Beginn des Eröffnungstags im Kalender des Nutzers; siehe `tagesbeginn`.
    public func eroeffnungstag(_ kalender: Calendar) -> Date {
        Self.tagesbeginn(openTime, nurDatum: nurDatum, kalender: kalender)
    }

    /// Beginn des Schlusstags im Kalender des Nutzers; siehe `tagesbeginn`.
    public func schlusstag(_ kalender: Calendar) -> Date {
        Self.tagesbeginn(closeTime, nurDatum: nurDatum, kalender: kalender)
    }

    /// Tagesbeginn eines Zeitpunkts. Buchungen nur mit Datum (Trade Republic, Scalable) stehen auf 00:00 UTC;
    /// westlich von UTC fielen sie damit auf den Vortag. Ein solcher Zeitpunkt zählt deshalb mit seinem
    /// UTC-Datum. Zeitpunkte mit Uhrzeit bleiben beim Kalendertag des Nutzers (Zweiter Gegencheck, Doc 40).
    public static func tagesbeginn(_ zeit: Date, nurDatum: Bool, kalender: Calendar) -> Date {
        guard nurDatum, zeit.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) == 0 else {
            return kalender.startOfDay(for: zeit)
        }
        let tag = Journaltag(zeit, zeitzone: TimeZone(secondsFromGMT: 0)!)
        // Mittag statt Mitternacht: In Zeitzonen mit Umstellung um 0 Uhr gibt es Mitternacht nicht an jedem Tag.
        let mittag = kalender.date(from: DateComponents(year: tag.jahr, month: tag.monat, day: tag.tag, hour: 12))!
        return kalender.startOfDay(for: mittag)
    }
}

/// Ein Kauf hinter einem Trade aus Ausführungen: Kaufzeit und Stückzahl, die der Verkauf daraus nahm.
public struct Einstiegslos: Sendable, Equatable {
    public var zeit: Date
    public var menge: Decimal
    /// Einstand je Stück dieses Kaufs in der Währung des Trades. Damit trägt jeder Kauf beim Risiko aus dem Stop
    /// seinen eigenen Abstand (ChatGPT-Nachprüfung 23.12.2026, N5). `nil` in Dateien einer App vor 0.36.0; dann
    /// verteilt sich das Risiko nach Stückzahl.
    public var preis: Decimal?

    public init(zeit: Date, menge: Decimal, preis: Decimal? = nil) {
        self.zeit = zeit
        self.menge = menge
        self.preis = preis
    }
}

extension Decimal {
    /// Kaufmännisch gerundet auf `stellen` Nachkommastellen.
    public func gerundet(_ stellen: Int) -> Decimal {
        var wert = self
        var ergebnis = Decimal()
        NSDecimalRound(&ergebnis, &wert, stellen, .plain)
        return ergebnis
    }
}
