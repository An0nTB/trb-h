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
    /// Kauf oder Verkauf nur mit Datum gebucht (Trade Republic, Scalable) oder von Hand ohne Ausstiegszeit
    /// eingetragen: Die Haltedauer ist dann nicht bekannt. Ob der Einstieg eine Uhrzeit hat, sagt sein Kauf
    /// (`einstiegOhneUhrzeit`), ob der Schluss eine hat, `schlussOhneUhrzeit`.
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
    /// Trägt der Schluss nur ein Datum? `nil` heißt wie `nurDatum`. `false` bei einem Verkauf mit Uhrzeit, dessen
    /// Trade nur wegen eines Kaufs ohne Uhrzeit `nurDatum` trägt: Für die Regelprüfung ist sein Schluss dann
    /// zeitgenau (ChatGPT-Prüfung 23.12.2026, D7). Kein init-Parameter.
    public var schlussNurDatum: Bool?
    /// Währung der Kurse, wenn der Währungsangleich die Beträge in die Kontowährung umgerechnet hat
    /// (`Waehrungsangleich`): Die Beträge stehen dann in Kontowährung (`waehrung == nil`), die Kurse weiter in dieser
    /// Währung. `nil` an jedem Trade, den der Angleich nicht umgerechnet hat. Nicht im Export, kein init-Parameter.
    public var kurswaehrung: String?
    /// Ergebnis nach Kosten in `kurswaehrung`, wie es vor dem Währungsangleich war; `nil` wie dort. Damit zählen die
    /// Teile einer Position in einer Währung zusammen, wenn einem von ihnen der Wechselkurs fehlt
    /// (`Regelpruefung.folgeergebnis`; vierte ChatGPT-Prüfung 24.12.2026, E3). Nicht im Export, kein init-Parameter.
    public var nettoVorAngleich: Decimal?
    /// Stücke der Position, die nach diesem Verkauf als Rest unter der Restschwelle im Bestand blieben
    /// (`Positionsbildung.Restregel`): je Kauf die Zeit, die Stückzahl und der Einstand je Stück. Mit diesem Verkauf
    /// ist die Position zu. Für die Regelprüfung gehören die Stücke bis dahin zu ihr: Ihre Käufe sind Einstiege,
    /// sie zählen im Bestand und im offenen Risiko, und einen Verstoß ihres Kaufs trägt dieser Trade. Was später
    /// mit dem Rest geschieht, ändert daran nichts (vierte ChatGPT-Prüfung 24.12.2026, E2). Ergebnis, Stückzahl
    /// und Kennzahlen des Trades bleiben ohne den Rest. `nil` an jedem anderen Trade und in Dateien einer App vor
    /// 0.46.0. Kein init-Parameter.
    public var rest: [Einstiegslos]?
    /// Verkauf aus dem Rest einer Position, die schon unter der Restschwelle geschlossen war. Ergebnis und
    /// Krypto-Haltefrist zählen wie bei jedem Trade, und er gehört zur alten Position (`positionsschluessel`). Für
    /// die Regelprüfung ist er kein Teil von ihr mehr: Sie endete mit dem Verkauf, der den Rest ließ (`rest`), und
    /// dort stehen seine Käufe als Einstiege. Der Rest zählt bei den Regeln nicht als offen, auch nicht für die
    /// Haltedauer einer Karte (E2). `nil` heißt nein, so auch in Dateien einer App vor 0.46.0. Kein init-Parameter.
    public var ausRest: Bool?
    /// Bestand, aus dem der Trade stammt, wenn er aus Ausführungen gebildet wurde: Kennung und Währung mit „|“
    /// dazwischen, wie die Positionsbildung ihre Bestände trennt (`Positionsbildung.bestandskennung`; USDT wie USD).
    /// Nur für `positionsschluessel`: Zwei Wertpapiere mit gleichem Namen, deren Positionen in derselben Sekunde
    /// beginnen, sind zwei Positionen, ebenso derselbe Wert in zwei Währungen. Vorher trugen sie einen Schlüssel:
    /// „Verbilligen“ mittelte beide Bestände zu einem, und die Regelprüfung sah eine Position statt zwei (siebte
    /// ChatGPT-Prüfung 28.12.2026, H5). `nil` bei Tickets, Hand-Trades und in Dateien einer App vor 0.69.0: Der
    /// Schlüssel bleibt dann, wie er war. Kein init-Parameter.
    public var bestandskennung: String?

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
    /// Befund 10). Trades aus Ausführungen (`lose`) nicht, ihr Einstiegskurs ist ein Durchschnitt je Verkauf. Sie
    /// tragen dafür ihren Bestand (`bestandskennung`): Der Name allein trennt zwei Wertpapiere nicht (H5).
    var positionsschluessel: String {
        Self.positionsschluessel(symbol: symbol, side: side, openTime: positionsbeginn ?? openTime,
                                 einstiegskurs: lose == nil ? openPrice : nil, bestand: bestandskennung)
    }

    /// Erster Einstieg des Trades: seine Position und seine Eröffnung. Teilverkäufe desselben Kaufs tragen denselben
    /// Schlüssel, ein Nachkauf, der für sich verkauft wird, einen eigenen. Danach zählen „Trade-Nummer am Tag“ und
    /// „Trades je Tag gegen Ergebnis“ wie vor 0.36.0: je Eröffnung, nicht je durchgehend gehaltener Position.
    /// „Überhandeln“ zählt seit 0.37.0 jeden Kauf (`Fehlermuster.tradesJeTag`, Doc 02 Nr. 83).
    /// Der Schlüssel nimmt den Kauf zur Eröffnung (`openTime`): Rückt die Erweiterung westlich von UTC einen Kauf
    /// nur mit Datum, bleibt es derselbe Kauf wie in der App, auch wenn dann ein anderer Kauf früher liegt.
    var einstiegsschluessel: String {
        let erster = kaufZurEroeffnung(im: nil)
        return Regelpruefung.Einstieg.schluessel(positionsschluessel, erster.zeit, nurDatum: erster.nurDatum)
    }

    /// Käufe hinter dem Trade nach Zeit: je Kauf einer, ohne bekannte Käufe (Ticket, Hand-Trade) die Eröffnung;
    /// mindestens einer. Ein Kauf nur mit Datum und einer mit Uhrzeit zur selben Zeit sind zwei Käufe, das Datum
    /// zuerst (ChatGPT-Prüfung 23.12.2026, D10). `automatisch`: Sparplan-Ausführung oder Gutschrift, kein Einstieg
    /// (`Einstiegslos.automatisch`); neben einem gewöhnlichen Kauf zur selben Zeit bleibt sie ein eigener Kauf.
    /// Ob die Eröffnung ohne bekannte Käufe nur ein Datum trägt, sagt `eroeffnungOhneUhrzeit`, hier ohne Kalender.
    public var kaufzeiten: [(zeit: Date, nurDatum: Bool, automatisch: Bool)] { kaufzeiten(im: nil) }

    /// Wie `kaufzeiten`, die Eröffnung ohne bekannte Käufe im Kalender des Nutzers (`eroeffnungOhneUhrzeit`). Für
    /// die Einstiege der Regelprüfung und des Musters „Überhandeln“ (`Regelpruefung.Einstieg.alle`), die Haltedauer,
    /// die Prop-Firm-Prüfung und die Frage nach der Uhrzeit des Einstiegs (`einstiegOhneUhrzeit`): Dort steht ein
    /// Datum, das die Erweiterung gerückt hat, wie in der App.
    /// `einstiegsschluessel` bleibt ohne Kalender: Er gruppiert nur die Trades eines Laufs.
    func kaufzeiten(im kalender: Calendar?) -> [(zeit: Date, nurDatum: Bool, automatisch: Bool)] {
        let kaeufe = kaufstellen(lose ?? [])
        guard kaeufe.isEmpty else { return kaeufe }
        return [(zeit: openTime, nurDatum: eroeffnungOhneUhrzeit(im: kalender), automatisch: false)]
    }

    /// Trägt die Eröffnung eines Trades ohne bekannte Käufe (Ticket, Hand-Trade) nur ein Datum? Das Merkmal des
    /// Trades allein sagt es nicht: Ein Hand-Trade ohne Ausstiegszeit trägt `nurDatum` für seinen Schluss und kennt
    /// seine Einstiegszeit. Vorher galt das Merkmal auch für den Einstieg: Die Regelprüfung verglich dann nur die
    /// Tage, und ein Einstieg um 11:00 nach einem Verlust um 09:30 blieb ohne Meldung zu Tagesverlust,
    /// Monatsverlust und „Stopp nach Verlusten“ (fünfte ChatGPT-Prüfung 24.12.2026, F1).
    /// Nur ein Datum ist die Eröffnung, wenn der Trade das Merkmal trägt und sie auf Mitternacht steht: in UTC oder
    /// deutscher Zeit (so speichern es die Importer), mit `kalender` auch am Tagesbeginn des Nutzers westlich von
    /// UTC, wohin die Erweiterung ein Datum rückt (`Trade.tagesende`). Dieselbe Regel gilt je Kauf
    /// (`ohneUhrzeit(_:)`) und bei offenen Positionen und offenem Risiko (`Regelposition.Teil.stelle`).
    /// Bekannte Grenze: Ein Hand-Trade ohne Ausstiegszeit, dessen Einstieg genau auf einer dieser Mitternächte
    /// liegt, gilt weiter als Buchung nur mit Datum.
    func eroeffnungOhneUhrzeit(im kalender: Calendar?) -> Bool {
        guard let kalender else { return Self.ohneUhrzeit(openTime, imTrade: nurDatum) }
        return Self.tagesende(openTime, nurDatum: nurDatum, kalender: kalender) != nil
    }

    /// Trägt der Kauf zur Eröffnung (`openTime`) nur ein Datum? Mit bekannten Käufen sagt es dieser Kauf
    /// (`ohneUhrzeit(_:)`), sonst die Eröffnung selbst (`eroeffnungOhneUhrzeit`). Das Merkmal des Trades allein sagt
    /// es nicht: `nurDatum` gilt, sobald eine Seite nur ein Datum trägt. Ein Hand-Trade ohne Ausstiegszeit und ein
    /// Kauf mit Uhrzeit vor einem Verkauf nur mit Datum haben eine Stunde der Eröffnung und einen Platz in der
    /// Reihenfolge ihres Tages. Für alles, was nur den Einstieg braucht: Stunde, Trade-Nummer am Tag, Heatmap („Plan
    /// vor dem ersten Trade“ fragt jeden Kauf: `Planwirkung.Einstiege`). Die Haltedauer braucht beide Seiten: `nurDatum`.
    public func einstiegOhneUhrzeit(im kalender: Calendar?) -> Bool {
        kaufZurEroeffnung(im: kalender).nurDatum
    }

    /// Der Kauf zur gespeicherten Eröffnung (`openTime`), ohne bekannte Käufe die Eröffnung selbst.
    private func kaufZurEroeffnung(im kalender: Calendar?) -> (zeit: Date, nurDatum: Bool, automatisch: Bool) {
        let kaeufe = kaufzeiten(im: kalender)
        return kaeufe.first { $0.zeit == openTime } ?? kaeufe[0]
    }

    /// Käufe, die für die Regelprüfung an diesem Trade stehen: seine eigenen (`kaufzeiten`) und die der Stücke, die
    /// nach ihm als Rest blieben (`rest`). Mit ihm schloss ihre Position, also trägt er ihre Einstiege: Ein Nachkauf
    /// in die laufende Position bleibt ein Einstieg, auch wenn seine Stücke danach als Rest liegen (E2).
    /// - Parameter kalender: Kalender des Nutzers für die Eröffnung ohne bekannte Käufe (`eroeffnungOhneUhrzeit`).
    func kaufzeitenMitRest(im kalender: Calendar?) -> [(zeit: Date, nurDatum: Bool, automatisch: Bool)] {
        guard let rest, !rest.isEmpty else { return kaufzeiten(im: kalender) }
        // Ohne bekannte eigene Käufe bleibt die Eröffnung stehen, die Käufe im Rest kommen dazu.
        guard let lose, !lose.isEmpty else { return kaufzeiten(im: kalender) + kaufstellen(rest) }
        return kaufstellen(lose + rest)
    }

    /// Je Kauf (Zeit, Genauigkeit, Art) eine Stelle, nach Zeit; zur selben Zeit nach `Einstiegslos.stufe`.
    private func kaufstellen(_ kaeufe: [Einstiegslos]) -> [(zeit: Date, nurDatum: Bool, automatisch: Bool)] {
        var gesehen: Set<String> = []
        return kaeufe.map { (zeit: $0.zeit, nurDatum: ohneUhrzeit($0), automatisch: $0.automatisch == true) }
            .filter {
                gesehen.insert("\($0.zeit.timeIntervalSinceReferenceDate)|\($0.nurDatum)|\($0.automatisch)").inserted
            }
            .sorted {
                ($0.zeit, Einstiegslos.stufe(nurDatum: $0.nurDatum, automatisch: $0.automatisch))
                    < ($1.zeit, Einstiegslos.stufe(nurDatum: $1.nurDatum, automatisch: $1.automatisch))
            }
    }

    /// - Parameter bestand: `Trade.bestandskennung` der Position, bei offenen Käufen die ihres Kaufs
    ///   (`OffenerTrade.sammle`); ohne sie bleibt der Schlüssel, wie er vor dem Feld war.
    static func positionsschluessel(symbol: String, side: Side, openTime: Date,
                                    einstiegskurs: Decimal? = nil, bestand: String? = nil) -> String {
        var eroeffnung = "\(symbol)|\(side)|\(openTime.timeIntervalSinceReferenceDate)"
        if let bestand { eroeffnung += "|\(bestand)" }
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
        guard abstand > 0, let punktwert else { return nil }
        return abstand * punktwert
    }

    /// Geldwert eines Kurspunkts für den ganzen Trade: der bekannte Wert, sonst Kursergebnis ÷ Kursbewegung.
    /// `nil` ohne bestimmbaren Wert (Schluss auf dem Einstand, Ergebnis gegen die Kursbewegung).
    var punktwert: Decimal? {
        if let wertJePunkt, wertJePunkt > 0 { return wertJePunkt }
        let bewegung = side == .buy ? closePrice - openPrice : openPrice - closePrice
        guard bewegung != 0 else { return nil }
        let wert = profit / bewegung
        return wert > 0 ? wert : nil
    }

    /// Ergebnis nach Kosten in Vielfachen des Risikos. `nil`, wenn das Risiko unbekannt ist.
    public var rMultiple: Decimal? {
        guard let risk else { return nil }
        return netProfit / risk
    }

    /// Wurde `self` sicher geschlossen, bevor `t` eröffnet wurde? Ohne Uhrzeit am Schluss von `self`
    /// (`schlussOhneUhrzeit`) oder am Kauf zur Eröffnung von `t` zählt nur ein früherer Kalendertag, weil die
    /// Reihenfolge am selben Tag unbekannt ist. Ob die Eröffnung eine Uhrzeit trägt, sagt ihr Kauf, nicht das
    /// Merkmal des ganzen Trades (`kaufzeiten`, F1).
    func sicherGeschlossen(vor t: Trade, kalender: Calendar) -> Bool {
        sicherGeschlossen(vor: t.openTime, nurDatum: t.einstiegOhneUhrzeit(im: kalender), id: t.id, kalender: kalender)
    }

    /// Wie oben für einen Einstieg, der kein geschlossener Trade ist (offene Position, Nachkauf). Schluss und
    /// Einstieg zur selben Sekunde sind nicht sicher nacheinander: Die Reihenfolge innerhalb der Sekunde ist
    /// unbekannt (ChatGPT-Nachprüfung 23.12.2026, N8). Verglichen werden deshalb ganze Sekunden: Ein Schluss um
    /// 10:00:00,0 liegt nicht sicher vor einem Einstieg um 10:00:00,5 (ChatGPT-Prüfung 23.12.2026, D8).
    /// Ob der Schluss eine Uhrzeit trägt, sagt `schlussOhneUhrzeit`, nicht `nurDatum`: Ein Verkauf mit Uhrzeit
    /// bleibt zeitgenau, auch wenn ein Kauf dahinter nur ein Datum hat (D7).
    func sicherGeschlossen(vor zeit: Date, nurDatum einstiegNurDatum: Bool, id einstieg: String,
                           kalender: Calendar) -> Bool {
        guard id != einstieg else { return false }
        guard schlussOhneUhrzeit || einstiegNurDatum else {
            return closeTime.timeIntervalSinceReferenceDate.rounded(.down)
                < zeit.timeIntervalSinceReferenceDate.rounded(.down)
        }
        // Nur die Tage vergleichen: Eine Buchung nur mit Datum steht auf 00:00 UTC und läge westlich von UTC nach
        // der Uhrzeit vor einem Schluss am Vorabend.
        return schlusstag(kalender) < Self.tagesbeginn(zeit, nurDatum: einstiegNurDatum, kalender: kalender)
    }

    /// Trägt der Schluss nur ein Datum (`schlussNurDatum`, sonst `nurDatum`)?
    public var schlussOhneUhrzeit: Bool { schlussNurDatum ?? nurDatum }

    /// Trägt dieser Kauf hinter dem Trade nur ein Datum? Ohne eigene Angabe (`Einstiegslos.nurDatum`) gilt das
    /// Merkmal des Trades, aber nur für einen Kauf auf Mitternacht (`Positionsbildung.tagesende`): So speichern
    /// die Importer ein Datum. Ein Kauf um 11:00 hinter einem Trade mit `nurDatum` hat eine Uhrzeit, auch in
    /// Dateien einer App vor 0.40.0.
    public func ohneUhrzeit(_ kauf: Einstiegslos) -> Bool {
        kauf.nurDatum ?? Self.ohneUhrzeit(kauf.zeit, imTrade: nurDatum)
    }

    /// Regel ohne eigene Angabe am Kauf; `Positionsbildung` schreibt die Angabe nur, wo sie davon abweicht.
    static func ohneUhrzeit(_ kaufzeit: Date, imTrade nurDatum: Bool) -> Bool {
        nurDatum && Positionsbildung.tagesende(kaufzeit) != nil
    }

    /// Zeitpunkt, mit dem der Trade in einen Zeitraum fällt: die Schlusszeit, bei Buchungen nur mit Datum ihr
    /// Buchungstag im Kalender des Nutzers. Mitternacht UTC läge westlich von UTC am Vorabend und damit im
    /// falschen Tag oder Monat (ChatGPT-Gegenprüfung 22.12.2026, Befund 20).
    public func schlussImKalender(_ kalender: Calendar) -> Date {
        schlussOhneUhrzeit ? schlusstag(kalender) : closeTime
    }

    /// Beginn des Eröffnungstags im Kalender des Nutzers; siehe `tagesbeginn`.
    public func eroeffnungstag(_ kalender: Calendar) -> Date {
        Self.tagesbeginn(openTime, nurDatum: nurDatum, kalender: kalender)
    }

    /// Tag des frühesten Kaufs im Kalender des Nutzers, jeder Kauf mit seiner eigenen Genauigkeit
    /// (`kaufzeiten`). Westlich von UTC kann ein Kauf mit Uhrzeit am Vorabend liegen, während ein Kauf nur mit
    /// Datum gespeichert früher steht (00:00 UTC) und beim Nutzer erst am Tag danach zählt: Die Position begann
    /// dann am Vortag, nicht am Tag der gespeicherten Eröffnung.
    func ersterKauftag(_ kalender: Calendar) -> Date {
        kaufzeiten(im: kalender).map { Self.tagesbeginn($0.zeit, nurDatum: $0.nurDatum, kalender: kalender) }.min()
            ?? eroeffnungstag(kalender)
    }

    /// Beginn des Schlusstags im Kalender des Nutzers; siehe `tagesbeginn`.
    public func schlusstag(_ kalender: Calendar) -> Date {
        Self.tagesbeginn(closeTime, nurDatum: schlussOhneUhrzeit, kalender: kalender)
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

    /// Ende des Buchungstags eines Datums ohne Uhrzeit, wie beim Bilden der Positionen
    /// (`Positionsbildung.tagesende`); `nil`, wenn `zeit` eine Uhrzeit ist. Das Merkmal allein sagt es nicht: Ein
    /// Hand-Trade ohne Ausstiegszeit trägt es auch und kennt seine Einstiegszeit. Ein Datum steht auf Mitternacht:
    /// in UTC oder deutscher Zeit (so speichern es die Importer) oder westlich von UTC im Kalender des Nutzers.
    /// Dorthin rückt die Erweiterung ein Datum von 00:00 UTC; sein Tag endet weiter um 00:00 UTC des Folgetags.
    /// Zurück geht es über den Kalendertag, nicht über den Versatz zur gerückten Zeit: Wo die Uhr um Mitternacht
    /// umgestellt wird (Havanna, Santiago, Azoren), beginnt der Tag um 01:00 Uhr, und dann gilt schon der neue
    /// Versatz. Der Tag endete dort in der Erweiterung eine Stunde später als in der App oder gar nicht.
    static func tagesende(_ zeit: Date, nurDatum: Bool, kalender: Calendar) -> Date? {
        guard nurDatum else { return nil }
        if let ende = Positionsbildung.tagesende(zeit) { return ende }
        guard kalender.startOfDay(for: zeit) == zeit else { return nil }
        // Gerückt hat die Erweiterung nur, wo der Nutzer um 00:00 UTC dieses Tags westlich von UTC steht
        // (`JournalExport.tageslage`).
        let tag = Journaltag(zeit, zeitzone: kalender.timeZone)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let mitternacht = utc.date(from: DateComponents(year: tag.jahr, month: tag.monat, day: tag.tag)),
              kalender.timeZone.secondsFromGMT(for: mitternacht) < 0 else { return nil }
        return mitternacht.addingTimeInterval(86_400)
    }

    /// Zeitpunkt einer Buchung für Vergleiche über Tagesgrenzen: mit Uhrzeit sie selbst. Ein Datum zählt, sobald
    /// sein Buchungstag begonnen hat, in UTC und im Kalender des Nutzers: östlich von UTC also ab 00:00 UTC wie
    /// gespeichert, westlich davon ab dem Tagesbeginn des Nutzers. Dort läge 00:00 UTC am Vorabend des Buchungstags
    /// und überlappte mit einer Position, die dann schon geschlossen war (ChatGPT-Prüfung 23.12.2026, D9).
    static func imKalender(_ zeit: Date, nurDatum: Bool, kalender: Calendar) -> Date {
        guard tagesende(zeit, nurDatum: nurDatum, kalender: kalender) != nil else { return zeit }
        return max(zeit, tagesbeginn(zeit, nurDatum: true, kalender: kalender))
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
    /// Trägt dieser Kauf nur ein Datum? `nil` heißt: nach der Regel in `Trade.ohneUhrzeit(_:)` (wie der Trade, wenn
    /// der Kauf auf Mitternacht steht), so auch in Dateien einer App vor 0.40.0. Gesetzt nur, wo die Regel nicht
    /// stimmt: ein Kauf mit Uhrzeit genau um Mitternacht hinter einem Trade mit `nurDatum`, und in der Erweiterung
    /// ein Kauf nur mit Datum, den sie auf den Tagesbeginn des Nutzers gerückt hat. Ein Kauf mit Uhrzeit wird so
    /// zeitgenau geprüft, auch wenn ein anderer Kauf des Trades nur ein Datum hat (ChatGPT-Prüfung 23.12.2026, D7).
    public var nurDatum: Bool?
    /// Kauf ohne eigene Entscheidung am Tag der Buchung: Sparplan-Ausführung oder Gutschrift
    /// (`Ausfuehrung.automatisch`). Er ist kein Einstieg für die Regelprüfung und für „Überhandeln“ (Tim
    /// 23.12.2026, Doc 02 Nr. 88). `nil` heißt nein, so auch in Dateien einer App vor 0.43.0; dort zählt jeder Kauf
    /// wie bisher, bis die App neu exportiert. Im Export nur, wenn wahr.
    public var automatisch: Bool?
    /// So viele gebuchte Kaufbeträge stehen hinter dem Einstand dieser Stücke, anteilig: `nil` heißt einer (der
    /// ganze Kauf hinter diesem Trade), 0,25 ein Viertel der Stücke eines Kaufs, 2 zwei ganze Käufe zur selben
    /// Zeit, 0 eine Gutschrift ohne Betrag. Ein Broker rundet den Betrag eines Kaufs auf ganze Cent; das Los trägt
    /// davon seinen Anteil, gleich wie die Verkäufe den Kauf später unter sich aufteilen. Daraus kommt, wie weit
    /// zwei Kurse nur durch diese Rundung auseinanderliegen können (`Fehlermuster.Einstiege.centrundung`, Doc 02
    /// Nr. 114). `nil` auch in Dateien einer App vor 0.66.0; im Export nur, wenn nicht eins.
    public var buchungen: Decimal?

    public init(zeit: Date, menge: Decimal, preis: Decimal? = nil, nurDatum: Bool? = nil,
                automatisch: Bool? = nil, buchungen: Decimal? = nil) {
        self.zeit = zeit
        self.menge = menge
        self.preis = preis
        self.nurDatum = nurDatum
        self.automatisch = automatisch
        self.buchungen = buchungen
    }
}

extension Einstiegslos {
    /// Reihenfolge von Käufen zur selben Zeit: das Datum vor der Uhrzeit, der Kauf ohne eigene Entscheidung vor
    /// dem gewöhnlichen.
    static func stufe(nurDatum: Bool, automatisch: Bool) -> Int { (nurDatum ? 0 : 2) + (automatisch ? 0 : 1) }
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
