import Foundation

/// Bericht über eine beliebige Zeitspanne (Tim 02.10.2026, Frage 4; Doc 47): Woche, Monat oder frei
/// gewählte Tage, etwa als Grundlage der wöchentlichen Auswertung mit Henry. Bündelt, was andere Teile
/// schon rechnen; `Monatsbericht` ist ein Zeitraumbericht über einen Kalendermonat. Ein Trade zählt zur
/// Spanne, in der er geschlossen wurde, wie in `Auswertung`.
public struct Zeitraumbericht: Sendable {
    public var zeitraum: Zeitspanne
    /// Kennzahlen, Vergleich mit dem gleich langen Zeitraum davor, Kapitalverlauf und Fehlermuster.
    public var auswertung: Auswertung
    /// Ergebnis je Kalendertag mit mindestens einem geschlossenen Trade, nach Datum.
    public var tage: [Tagesergebnis]
    /// Regelverstöße an Trades der Spanne, nach Eröffnung.
    public var regelverstoesse: [Regelverstoss]
    /// Verstöße gegen Prop-Firm-Regeln an Trades der Spanne, deren Schluss bei `jetzt` gekommen ist; leer ohne
    /// `regeln.propFirm`.
    public var propFirmVerstoesse: [PropFirmPruefung.Verstoss]
    /// Eigene und Prop-Firm-Verstöße zusammen; ein Trade zählt einmal, und erst, wenn sein Einstieg gekommen ist.
    public var disziplin: Disziplin
    /// Stärkste Unterschiede laut Muster-Finder; leer unter `Kennzahlen.mindestanzahl` Trades.
    public var muster: [Muster]
    /// Ziele, deren Zeitraum die Spanne berührt, nach Beginn.
    public var ziele: [Reviewziel]
    /// Jahr des letzten Tags der Spanne; danach richtet sich die Steuer-Orientierung.
    public var steuerjahr: Int
    /// Steuer-Orientierung: Summen je Topf vom Beginn des Steuerjahrs bis zum Ende der Spanne
    /// (kein Steuerbescheid).
    public var steuerBisEnde: [Topfsumme]
    public var planwirkung: Planwirkung
    public var verpasste: VerpassteAuswertung
    public var beste: [Trade]
    public var schlechteste: [Trade]
    /// Trades der Spanne in fremder Währung, die zum Referenzkurs in die Kontowährung umgerechnet wurden
    /// (Näherung, Doc 40 W2); alle Summen oben rechnen damit.
    public var umgerechnet: Int
    /// Trades der Spanne in fremder Währung ohne Kurs: fehlen in allen Summen außer der Steuer.
    public var ohneKurs: Int
    /// Fremde Währungen der Trades in der Spanne, sortiert.
    public var fremdwaehrungen: [String]
    /// Trades der Spanne, deren Kauf zur Eröffnung nur ein Datum trägt (`Trade.einstiegOhneUhrzeit`): Ihnen fehlen
    /// auch Stunde und Reihenfolge am Tag. Höchstens `tradesOhneUhrzeit`; der Rest dort hat eine Uhrzeit am
    /// Einstieg und keine am Schluss (Hand-Trade ohne Ausstiegszeit, Verkauf nur mit Datum).
    public var tradesOhneEinstiegszeit: Int

    /// Netto und Anzahl der an einem Tag geschlossenen Trades, in Kontowährung.
    public struct Tagesergebnis: Sendable, Equatable {
        public var tag: Journaltag
        public var anzahl: Int
        public var netto: Decimal
    }

    /// - Parameters:
    ///   - trades: alle Trades des Kontos, auch außerhalb der Spanne (Vorzeitraum, Steuerjahr).
    ///   - umfeld: weitere Trades des Kontos, die dieser Bericht nicht zeigt, etwa die anderer Originalwährung, wenn
    ///     die Erweiterung nur eine Währung auswertet. Sie stehen in keiner Summe, keiner Liste und nicht in der
    ///     Disziplin-Kurve, zählen aber wie Trades ohne Kurs bei den Zählregeln (Trades je Tag, Verluste in Folge)
    ///     und im Umfeld der Fehlermuster mit: Ob ein Trade der dritte Einstieg seines Tages war, hängt nicht davon
    ///     ab, welche Trades ein Bericht zeigt (ChatGPT-Prüfung 23.12.2026, D12). Mit `regelkonto` läuft die
    ///     Regelprüfung über dieses statt über `trades` und `umfeld`; das Umfeld gilt dann nur den Fehlermustern.
    ///   - zeitraum: etwa `Zeitspanne.woche(mit:zeitzone:)` oder `Zeitspanne.kalenderwoche(jahr:woche:zeitzone:)`.
    ///   - manuell: Trades, die im Journal als „nicht regeltreu“ markiert sind.
    ///   - kontowaehrung: alle Summen lauten darauf; Trades in anderer Währung rechnet `kurse` um
    ///     (`Waehrungsangleich`), ohne Kurs fehlen sie und zählen in `ohneKurs`.
    ///   - setups, playbook, offene, jetzt: wie bei `Regelpruefung.pruefe`, damit der Bericht Setup-Grenzen,
    ///     Haltedauer und offene Positionen prüft wie die App (Codex-Review 17.10.2026). Aus `setups` (alle
    ///     Journaleinträge des Kontos) und `playbook` kommen auch die Namen, unter denen `verpasste` je Setup zählt.
    ///     `jetzt` gilt auch der Prop-Firm-Prüfung und der Disziplin (I3, I4).
    ///   - waehrungOhneAngabe: Währung der Trades ohne eigene Angabe, wenn es nicht `kontowaehrung` ist: Zeigt die
    ///     Erweiterung nur eine fremde Währung, lautet der Bericht auf sie, und die Trades ohne Angabe im Umfeld
    ///     stehen weiter in der Währung des Kontos. „Verbilligen“ vergleicht Kurse nur in einer Währung (E11).
    ///   - regelkonto: das ganze Konto in seiner Kontowährung, wenn `trades` nur ein Teil davon ist oder in einer
    ///     anderen Währung steht (Erweiterung mit `waehrung`). Eigene Regeln und Prop-Firm-Grenzen gelten dem ganzen
    ///     Konto und lauten auf dessen Währung: Der Bericht prüft sie dann über diesen Angleich wie die App und nimmt
    ///     daraus die Verstöße an den Trades der Spanne; `regeln` trägt alle Grenzen des Kontos. Vorher zählte ein
    ///     Verlust in anderer Währung mit Kurs nicht in den Tagesverlust, und die Grenze der Prop-Firm in EUR maß an
    ///     Beträgen in USD (vierte ChatGPT-Prüfung 24.12.2026, E13 und E14). Ohne Angabe wie bisher über `trades`
    ///     und `umfeld`.
    public init(trades: [Trade], umfeld: [Trade] = [], zeitraum: Zeitspanne, zeitzone: TimeZone,
                kontowaehrung: String, regeln: Handelsregeln = Handelsregeln(), manuell: Set<String> = [],
                setups: [String: String] = [:], playbook: [Setup] = [], offene: [OffenerTrade] = [],
                jetzt: Date = Date(),
                ziele: [Reviewziel] = [], notizen: [Tagesnotiz] = [], verpasst: [VerpassterTrade] = [],
                geloeschteOrders: [Date] = [], kurse: Referenzkurse? = nil, musterAnzahl: Int = 3,
                topAnzahl: Int = 3, waehrungOhneAngabe: String? = nil, regelkonto: Waehrungsangleich? = nil) {
        self.zeitraum = zeitraum
        // Kurstag in deutscher Zeit wie überall (G6); die Zeitzone des Nutzers gilt nur für Tage und Regeln.
        let angleich = Waehrungsangleich(trades, kontowaehrung: kontowaehrung, kurse: kurse)
        let alle = angleich.trades
        var schwellen = Fehlermuster.Schwellen()
        schwellen.maxTradesProTag = regeln.maxTradesJeTag
        // Trades ohne Kurs und das übrige Umfeld gehören zu den Fehlermustern wie zur Regelprüfung unten (D12).
        let ohneBetrag = angleich.ohneKurs + umfeld
        auswertung = Auswertung(trades: alle, umfeld: ohneBetrag, geloeschteOrders: geloeschteOrders,
                                zeitraum: zeitraum, zeitzone: zeitzone, schwellen: schwellen,
                                kontowaehrung: waehrungOhneAngabe ?? kontowaehrung)
        let imZeitraum = auswertung.trades
        // Nach Buchungstag wie die Trades der Auswertung (ChatGPT-Gegenprüfung 22.12.2026, Befund 20).
        let kalender = Journaltag.gregorianisch(zeitzone)
        tradesOhneEinstiegszeit = imZeitraum.filter { $0.einstiegOhneUhrzeit(im: kalender) }.count
        let ohneKursImZeitraum = angleich.ohneKurs.filter { zeitraum.enthaelt($0, kalender: kalender) }
        tage = Self.tage(imZeitraum, zeitzone: zeitzone)
        // Regeln über alle Trades, auch die ohne Kurs (G1): Anzahl zählt, Betrag nicht. Mit `regelkonto` über das
        // ganze Konto in dessen Währung; an den Trades der Spanne stehen dann dieselben Verstöße wie in der App.
        let ids = Set((imZeitraum + ohneKursImZeitraum).map(\.id))
        let mitBetrag = regelkonto?.trades ?? alle
        let ohneBetragRegeln = regelkonto?.ohneKurs ?? ohneBetrag
        regelverstoesse = Regelpruefung.pruefe(mitBetrag + ohneBetragRegeln, regeln: regeln, zeitzone: zeitzone,
                                               manuell: manuell, ohneBetrag: Set(ohneBetragRegeln.map(\.id)),
                                               setups: setups, playbook: playbook, offene: offene, jetzt: jetzt)
            .filter { ids.contains($0.trade) }
        // Firma und Disziplin zum selben Zeitpunkt wie die Regelprüfung darüber: die Firma nur mit Schlüssen, die
        // gekommen sind, die Disziplin nur mit Trades, deren Einstieg gekommen ist (achte ChatGPT-Prüfung
        // 29.12.2026, I3 und I4). Kennzahlen und Kapitalverlauf der Auswertung kennen den Zeitpunkt nicht.
        propFirmVerstoesse = regeln.propFirm
            .map { PropFirmPruefung.pruefe(mitBetrag, regeln: $0, zeitzone: zeitzone, jetzt: jetzt).verstoesse }?
            .filter { ids.contains($0.trade) } ?? []
        disziplin = Disziplin(trades: imZeitraum + ohneKursImZeitraum, verstoesse: regelverstoesse,
                              propFirm: propFirmVerstoesse, ohneBetrag: angleich.ohneKursIDs, kalender: kalender,
                              jetzt: jetzt)
        muster = Array(MusterFinder.finde(imZeitraum, zeitzone: zeitzone).prefix(musterAnzahl))
        self.ziele = ziele.filter { $0.von < zeitraum.bis && $0.bis > zeitraum.von }.sorted { $0.von < $1.von }
        let jahr = Journaltag(zeitraum.bis.addingTimeInterval(-1), zeitzone: zeitzone).jahr
        steuerjahr = jahr
        steuerBisEnde = Steuerorientierung.toepfe(trades.filter { zeitraum.bisEndeGeschlossen($0, kalender: kalender) },
                                                  kontowaehrung: kontowaehrung, jahr: jahr, kurse: kurse)
        // Der erste Trade eines Tages kann in einem anderen Zeitraum schließen: Das ganze Konto ist das Umfeld.
        planwirkung = Planwirkung(trades: imZeitraum, notizen: notizen, zeitzone: zeitzone, umfeld: alle + ohneBetrag)
        // Verpasste Trades heißen je Setup wie das Konto: nach der Karte, sonst nach dem Journal (E18).
        let setupnamen = Setupnamen(journal: setups.values, karten: playbook.map(\.name))
        verpasste = VerpassteAuswertung(verpasst.filter { zeitraum.enthaelt($0.zeit) }, namen: setupnamen)
        beste = auswertung.beste(topAnzahl)
        schlechteste = auswertung.schlechteste(topAnzahl)
        let original = Dictionary(trades.map { ($0.id, $0.waehrung(kontowaehrung: kontowaehrung)) },
                                  uniquingKeysWith: { erste, _ in erste })
        let umgerechnetImZeitraum = imZeitraum.filter { angleich.umgerechnet.contains($0.id) }
        umgerechnet = umgerechnetImZeitraum.count
        ohneKurs = ohneKursImZeitraum.count
        fremdwaehrungen = Set((umgerechnetImZeitraum + ohneKursImZeitraum).compactMap { original[$0.id] }).sorted()
    }

    /// Anzahl der Verstöße einer Art in der Spanne: Meldungen, nicht Trades.
    public func anzahl(_ art: Regelverstoss.Art) -> Int {
        regelverstoesse.filter { $0.art == art }.count
    }

    /// Anzahl der Trades mit mindestens einem Verstoß dieser Art in der Spanne. Ein Trade mit Einstiegen an zwei
    /// Tagen kann dieselbe Tagesregel zweimal verletzen (zwei Meldungen in `anzahl`); als Trade zählt er einmal,
    /// wie in der Regeltabelle der Erweiterung. Das PDF nannte die Zahl der Meldungen „Trades“
    /// (ChatGPT-Prüfung 23.12.2026, D19).
    public func tradesMitVerstoss(_ art: Regelverstoss.Art) -> Int {
        Set(regelverstoesse.filter { $0.art == art }.map(\.trade)).count
    }

    /// Trades ohne Uhrzeit an Kauf oder Schluss (Trade Republic, Scalable, von Hand ohne Ausstiegszeit); ein
    /// Bericht nennt sie, weil die Haltedauer für sie fehlt. Wie vielen davon auch die Stunde fehlt, sagt
    /// `tradesOhneEinstiegszeit`.
    public var tradesOhneUhrzeit: Int { auswertung.trades.filter(\.nurDatum).count }

    private static func tage(_ trades: [Trade], zeitzone: TimeZone) -> [Tagesergebnis] {
        let kalender = Journaltag.gregorianisch(zeitzone)
        let nachTag = Dictionary(grouping: trades) { Journaltag($0.schlusstag(kalender), zeitzone: zeitzone) }
        var ergebnis: [Tagesergebnis] = []
        for (tag, liste) in nachTag {
            let netto = liste.reduce(Decimal(0)) { $0 + $1.netProfit }
            ergebnis.append(Tagesergebnis(tag: tag, anzahl: liste.count, netto: netto))
        }
        return ergebnis.sorted { $0.tag < $1.tag }
    }
}
