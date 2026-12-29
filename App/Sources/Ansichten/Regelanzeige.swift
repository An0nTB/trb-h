import Foundation
import TradingCore

/// Wann die Übersicht die Regelkarten zeigt (Codex-Befund, Tim 17.10.2026): `Handelsregeln.leer` kennt die Grenzen
/// der Playbook-Karten nicht, und ohne geschlossenen Trade gibt es keinen Tagesstand. Beides darf Warnungen zu
/// Setups und offenen Positionen (E4 bis E6) nicht verstecken.
extension AppModell {
    /// Eigene Regeln oder eine geltende Playbook-Karte mit Grenze je Tag oder Haltedauer. Der Kern entscheidet für
    /// App und Erweiterung gleich (`Regelpruefung.regelnAktiv`): Die Grenze einer zweiten Altkarte gleicher
    /// Schreibweise wendet die Prüfung nie an und zählt deshalb nicht (dritte ChatGPT-Prüfung 23.12.2026, D16).
    var regelnAktiv: Bool { Regelpruefung.regelnAktiv(regeln, playbook: playbook) }

    /// Bezug der Ampel nur für die jetzt offenen Positionen, ohne Handelstag (E5, E6): Kontostand von heute und
    /// die Verstöße dieser Positionen, wie in `ampelbezug(_:)`.
    var offenerAmpelbezug: Ampelbezug { ampelbezugOffen(jetzt: Date()) }

    /// `offenerAmpelbezug` für den Zeitpunkt `jetzt`: Offen ist nur, was bis dahin eröffnet hat
    /// (`Regelpruefung.jetztOffen`). Anzahl, Verstöße und Risikosumme gelten so für denselben Zeitpunkt (sechste
    /// ChatGPT-Prüfung 27.12.2026, G3; Doc 02 Nr. 108).
    func ampelbezugOffen(jetzt: Date) -> Ampelbezug {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        var bezug = Ampelbezug()
        bezug.haltedauerAktiv = Regelpruefung.haltedauerAktiv(playbook)
        let offene = offeneRegelpositionen
        let offenJetzt = Regelpruefung.offenJetzt(angleich, offene: offene, zeitzone: zeitzone, jetzt: jetzt)
        bezug.offene = Regelpruefung.jetztOffen(offene, zeitzone: zeitzone, jetzt: jetzt)
        bezug.offenePositionen = offenJetzt.positionen
        bezug.offenesRisiko = Regelpruefung.offenesRisiko(angleich, offene: offene, zeitzone: zeitzone, jetzt: jetzt)
        bezug.offeneOhneRisiko = Regelpruefung.offeneOhneRisiko(angleich, offene: offene, zeitzone: zeitzone,
                                                                jetzt: jetzt)
        let geschlossen = Regelpruefung.geschlossenBis(jetzt, angleich.trades, zeitzone: zeitzone)
        bezug.standHeute = regeln.kontostand?.stand(bei: kalender.startOfDay(for: jetzt), trades: geschlossen,
                                                    kalender: kalender)
        bezug.offeneVerstoesse = offeneVerstoesse(an: offenJetzt.kennungen, jetzt: jetzt)
        return bezug
    }

    /// Verstöße der jetzt offenen Positionen, die ihren Zustand von jetzt beschreiben: offene Positionen, offenes
    /// Risiko und Haltedauer. Ein Verstoß des Einstiegs gegen eine Tages- oder Monatsgrenze gehört zu seinem
    /// Handelstag und steht dort unter den Verstößen des Tags. Vorher gingen alle Verstöße offener Positionen in
    /// jede Lampe: Der Monatsverlust einer Position vom Oktober färbte die Lampe im November rot, solange die
    /// Position offen war (ChatGPT-Nachprüfung 23.12.2026, N9).
    /// - Parameters:
    ///   - ids: Kennungen der jetzt offenen Teile (`Regelpruefung.OffenJetzt.kennungen`): offene Einträge und
    ///     Trades, deren Schluss erst nach jetzt liegt.
    ///   - jetzt: Zeitpunkt der Prüfung, derselbe wie für die Kennungen (Doc 02 Nr. 115).
    func offeneVerstoesse(an ids: Set<String>, jetzt: Date) -> [Regelverstoss] {
        let arten: Set<Regelverstoss.Art> = [.offenePositionen, .offenesRisiko, .haltedauer]
        return regelverstoesse(jetzt: jetzt).filter { ids.contains($0.trade) && arten.contains($0.art) }
    }
}

/// Kontostände, mit denen die Prüfung die Prozentgrenzen eines Tages rechnet.
struct Bezugsstaende: Equatable {
    /// Stand zum Zeitpunkt selbst: eingetragener Stand plus alle Ergebnisse bis dahin.
    var jetzt: Decimal
    /// Stand zu Beginn des Tages: Bezug von Tagesverlust, Risiko je Trade und offenem Risiko.
    var tagesbeginn: Decimal
    /// Stand zu Beginn des Kalendermonats: Bezug des Monatsverlusts.
    var monatsbeginn: Decimal
}

extension AppModell {
    /// Kontostände für die Vorschau der Prozentgrenzen in den Einstellungen, gerechnet wie die Prüfung
    /// (`Regelpruefung.pruefe`): Tagesbeginn und Monatsbeginn in der Zeitzone des Nutzers. Vorher rechnete die
    /// Vorschau alle Grenzen mit dem Stand von jetzt; nach einem Verlust am selben Tag stand dort ein kleinerer
    /// Betrag als der, an dem die Prüfung misst (ChatGPT-Gegenprüfung 22.12.2026, Befund 13).
    /// `kontostand` ist in den Einstellungen der noch nicht gespeicherte Entwurf.
    func bezugsstaende(_ kontostand: Kontostandbezug, jetzt: Date = Date()) -> Bezugsstaende {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        let tag = kalender.startOfDay(for: jetzt)
        let monat = kalender.dateInterval(of: .month, for: jetzt)?.start ?? tag
        // Nur Schlüsse, die bis jetzt gekommen sind, wie in Prüfung und Ampel (`ampelbezug`). Vorher rechnete die
        // Vorschau mit allen importierten Trades: Lag der Bezugszeitpunkt in der Zukunft, zog sie einen Verlust von
        // 14:30 schon um 12:00 ab und zeigte 10,20 statt der 10,00, an denen die Prüfung misst (achte
        // ChatGPT-Prüfung 29.12.2026, I16).
        let trades = Regelpruefung.geschlossenBis(jetzt, angleich.trades, zeitzone: zeitzone)
        func stand(_ zeit: Date) -> Decimal { kontostand.stand(bei: zeit, trades: trades, kalender: kalender) }
        return Bezugsstaende(jetzt: stand(jetzt), tagesbeginn: stand(tag), monatsbeginn: stand(monat))
    }
}

/// Prop-Firm-Prüfung und Disziplin zu einem Zeitpunkt (achte ChatGPT-Prüfung 29.12.2026, I3 und I4): Die App nimmt
/// die Uhr, ein Test einen festen Zeitpunkt, wie bei `regelverstoesse(jetzt:)`. Vorher kannten beide keinen
/// Zeitpunkt: Ein Trade mit Schluss in der Zukunft (Import mit verschobener Serverzeit) stand schon als Verlust und
/// Verstoß in der Challenge-Karte, und ein Trade mit Einstieg in der Zukunft zählte als regeltreu, während die
/// Regel-Ampel beide noch nicht führte.
extension AppModell {
    /// Stand der Challenge über die Trades des Kontos, deren Schluss bei `jetzt` gekommen ist; `nil` ohne
    /// Prop-Firm-Regeln. Grundlage von Challenge-Karte, Tagesverlust-Balken und Disziplin.
    func propFirmStand(jetzt: Date) -> PropFirmPruefung.Ergebnis? {
        regeln.propFirm.map { PropFirmPruefung.pruefe(angleich.trades, regeln: $0, zeitzone: zeitzone, jetzt: jetzt) }
    }

    /// Trades mit Verstoß gegen eigene oder Prop-Firm-Regeln zum Zeitpunkt `jetzt`.
    func verletzteTradeIDs(jetzt: Date) -> Set<String> {
        let firma = propFirmStand(jetzt: jetzt)?.verstoesse.map(\.trade) ?? []
        return Set(regelverstoesse(jetzt: jetzt).map(\.trade)).union(firma)
    }

    /// Disziplin-Kurve der gefilterten Trades zum Zeitpunkt `jetzt`: Verstöße, Prop-Firm-Verstöße und die Menge der
    /// gezählten Trades gelten demselben Zeitpunkt. Ein Trade zählt erst, wenn sein Einstieg gekommen ist; das
    /// entscheidet der Kern (`Disziplin.init` mit `jetzt`).
    func disziplinkurve(jetzt: Date) -> Disziplin {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return Disziplin(trades: kontoTrades + gefiltert(angleich.ohneKurs), verstoesse: regelverstoesse(jetzt: jetzt),
                         propFirm: propFirmStand(jetzt: jetzt)?.verstoesse ?? [], ohneBetrag: angleich.ohneKursIDs,
                         kalender: kalender, jetzt: jetzt)
    }

    /// Trades der Kachel „Ohne Regelbrüche“ in der Anzeigewährung: die gefilterten Trades ohne Verstoß, von denen
    /// bei `jetzt` ein Einstieg gekommen ist (`Regelpruefung.mitEinstieg`), dieselbe Menge wie die regeltreuen
    /// Trades mit Betrag in `disziplinkurve(jetzt:)`. Vorher nahm die Kachel alle gefilterten Trades ohne Verstoß,
    /// auch einen noch nicht geprüften.
    /// - Parameter verletzt: `verletzteTradeIDs(jetzt:)` zum selben Zeitpunkt; die Kachel braucht sie ohnehin.
    func tradesOhneRegelbruch(_ verletzt: Set<String>, jetzt: Date) -> [Trade] {
        Regelpruefung.mitEinstieg(bis: jetzt, angeglicheneTrades, zeitzone: zeitzone)
            .filter { !verletzt.contains($0.id) }
    }
}

extension Ampellampe {
    /// Lampen der offenen Positionen, wenn im Zeitraum kein Handelstag mit Trade liegt: Haltedauer, offene
    /// Positionen und offenes Risiko. Der Monatsverlust bleibt weg, er braucht einen Handelstag.
    static func positionslampen(regeln: Handelsregeln, waehrung: String, bezug: Ampelbezug) -> [Ampellampe] {
        var ohneMonat = regeln
        ohneMonat.maxMonatsverlust = nil
        ohneMonat.maxMonatsverlustProzent = nil
        return erweiterteLampen(regeln: ohneMonat, verstoesse: [], waehrung: waehrung, bezug: bezug)
    }
}
