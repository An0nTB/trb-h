import Foundation

/// Prüft abgeschlossene Trades gegen die eigenen Handelsregeln (Doc 18, F1).
/// Tagesgrenze ist der Kalendertag der Eröffnung in der Zeitzone des Nutzers, wie bei „Überhandeln“.
/// Gezählt wird nur, was zum Eröffnungszeitpunkt schon feststand: Ergebnisse, die vorher am selben Tag
/// geschlossen wurden, auch aus Positionen, die an einem früheren Tag eröffnet wurden.
/// Ein Trade kann mehrere Regeln zugleich verletzen. Geprüft wird je Einstieg: Jeder Kauf ist einer, auch ein
/// Nachkauf in eine laufende Position (ChatGPT-Nachprüfung 23.12.2026, N7). Er zählt bei „Trades je Tag“ und der
/// Setup-Grenze als weiterer Trade seines Tages (Tim 23.12.2026, Doc 02 Nr. 80) und verstößt gegen Tages- und
/// Monatsverlust und „Stopp nach Verlusten“, wenn die Grenze vor ihm erreicht war. Derselbe Kauf, auf mehrere
/// Verkäufe verteilt oder teils noch offen, ist ein Einstieg. Bei „Verluste in Folge“ zählen alle Verkäufe einer
/// Position zusammen (`positionsschluessel`).
/// Noch offene Positionen sind Einstiege wie geschlossene Trades: Sie zählen bei „Trades je Tag“ und der
/// Setup-Grenze mit und verstoßen selbst gegen Tages- und Monatsverlust und „Stopp nach Verlusten“, solange sie
/// offen sind (ChatGPT-Gegenprüfung 22.12.2026, Befund 07).
/// Kein Einstieg ist ein Kauf ohne eigene Entscheidung am Tag der Buchung: eine Sparplan-Ausführung oder eine
/// Gutschrift (Staking, Erträge). Er bekommt keine Nummer bei „Trades je Tag“ und der Setup-Grenze und wird an
/// keiner Grenze geprüft (Tages- und Monatsverlust, „Stopp nach Verlusten“, offene Positionen, offenes Risiko).
/// Im Bestand bleibt er: Seine Position zählt als offen, und was je Trade gilt (Risiko je Trade, Journal,
/// Haltedauer), wird am Trade weiter geprüft (Tim 23.12.2026, Doc 02 Nr. 88).
/// Bleibt nach einem Verkauf nur ein Rest unter der Restschwelle, ist die Position mit ihm zu. Er trägt die Käufe
/// der Stücke im Rest (`Trade.rest`): Sie sind Einstiege und zählen bis dahin zu Bestand und Risiko. Ein späterer
/// Verkauf nur aus dem Rest (`Trade.ausRest`) ist kein Einstieg, steht bei offenen Positionen und offenem Risiko
/// in keiner Position und wird nicht an der Haltedauer gemessen: Was später mit dem Rest geschieht, ändert kein
/// Urteil über die Zeit davor (vierte ChatGPT-Prüfung 24.12.2026, E2).
public enum Regelpruefung {
    /// Ein Einstieg: ein Kauf hinter einem geschlossenen Trade, ein Ticket oder eine noch offene Position.
    struct Einstieg {
        /// Trade oder offene Position, die den Verstoß trägt.
        var id: String
        /// Zeit des Einstiegs: der Kauf, bei Tickets und offenen Positionen die Eröffnung.
        var openTime: Date
        /// Trägt dieser Einstieg nur ein Datum? Je Kauf, nicht je Trade (`Trade.ohneUhrzeit`): Ein Nachkauf mit
        /// Uhrzeit wird zeitgenau geprüft, auch wenn ein anderer Kauf seines Trades nur ein Datum hat
        /// (ChatGPT-Prüfung 23.12.2026, D7).
        var nurDatum: Bool
        /// Kauf ohne eigene Entscheidung (Sparplan-Ausführung, Gutschrift): Er steht in der Liste, damit ein Trade
        /// nur aus solchen Käufen seinen Tag behält, zählt aber nicht als Einstieg (Doc 02 Nr. 88).
        var automatisch: Bool
        /// Position (`Trade.positionsschluessel`), Zeit und Genauigkeit des Einstiegs. Teilverkäufe desselben Kaufs
        /// und sein offener Rest tragen denselben, ein Nachkauf einen eigenen.
        var schluessel: String
        /// `nil` bei einer offenen Position.
        var trade: Trade?
        /// Stelle des Trades in der geprüften Liste, `nil` bei einer offenen Position. Was je Trade gilt (Risiko,
        /// Journal, Haltedauer), wird je Trade einmal geprüft; die Stelle trennt auch zwei Trades gleicher Kennung.
        var tradeNummer: Int?
        /// Zählt als Einstieg: mit Nummer am Tag und geprüft an den Grenzen. Nicht so ein Kauf ohne eigene
        /// Entscheidung (`automatisch`) und der Kauf hinter einem Verkauf nur aus dem Rest (`Trade.ausRest`): Den
        /// trägt schon der Verkauf, der die Position schloss (`Trade.rest`, E2).
        var zaehlt: Bool { !automatisch && trade?.ausRest != true }

        init(_ t: Trade, zeit: Date, nurDatum: Bool, automatisch: Bool = false, nummer: Int) {
            id = t.id
            openTime = zeit
            self.nurDatum = nurDatum
            self.automatisch = automatisch
            schluessel = Self.schluessel(t.positionsschluessel, zeit, nurDatum: nurDatum)
            trade = t
            tradeNummer = nummer
        }

        init(_ o: OffenerTrade) {
            id = o.id
            openTime = o.openTime
            nurDatum = o.nurDatum
            automatisch = o.automatisch == true
            schluessel = Self.schluessel(o.positionskennung, o.openTime, nurDatum: o.nurDatum)
            trade = nil
        }

        /// Ein Kauf nur mit Datum und einer mit Uhrzeit zur selben Zeit sind zwei Einstiege: Sonst verschmölze ein
        /// Datum, das die Erweiterung auf den Tagesbeginn des Nutzers rückt, mit einem echten Kauf zu dieser Zeit
        /// (ChatGPT-Prüfung 23.12.2026, D10).
        static func schluessel(_ position: String, _ zeit: Date, nurDatum: Bool) -> String {
            "\(position)|\(zeit.timeIntervalSinceReferenceDate)\(nurDatum ? "|Datum" : "")"
        }

        func tag(_ kalender: Calendar) -> Date { Trade.tagesbeginn(openTime, nurDatum: nurDatum, kalender: kalender) }

        /// War dieser Einstieg bei `jetzt` schon (`Regelpruefung.gekommen`)? Ein Eintrag mit Uhrzeit in der Zukunft,
        /// aus einem Import oder aus dem Altbestand, ist noch kein Einstieg: Er zählt am Tag nicht mit und meldet
        /// keinen Verstoß, bis seine Zeit da ist (Tim 28.12.2026, Doc 02 Nr. 115).
        func gekommen(bei jetzt: Date, kalender: Calendar) -> Bool {
            Regelpruefung.gekommen(Regelposition.Teil.stelle(openTime, nurDatum: nurDatum, kalender: kalender),
                                   jetzt: jetzt, kalender: kalender)
        }

        /// Einstiege aller Trades und offenen Positionen nach Zeit: je Kauf hinter einem Trade aus Ausführungen
        /// einer, auch für die Stücke, die nach ihm als Rest blieben (`Trade.kaufzeitenMitRest`), sonst die
        /// Eröffnung. Zur selben Zeit steht ein Kauf nur mit Datum vor einem mit Uhrzeit: So bleibt die Reihenfolge
        /// dieselbe, wenn die Erweiterung das Datum auf den Tagesbeginn des Nutzers rückt.
        /// - Parameter kalender: Kalender des Nutzers. Mit ihm trägt die Eröffnung eines Tickets oder Hand-Trades
        ///   nur dann ein Datum, wenn sie wirklich eines ist (`Trade.eroeffnungOhneUhrzeit`, F1).
        static func alle(_ trades: [Trade], offene: [OffenerTrade], kalender: Calendar) -> [Einstieg] {
            var alle = offene.map { Einstieg($0) }
            for (n, t) in trades.enumerated() {
                alle += t.kaufzeitenMitRest(im: kalender).map {
                    Einstieg(t, zeit: $0.zeit, nurDatum: $0.nurDatum, automatisch: $0.automatisch, nummer: n)
                }
            }
            return alle.sorted {
                ($0.openTime, $0.nurDatum ? 0 : 1, $0.id) < ($1.openTime, $1.nurDatum ? 0 : 1, $1.id)
            }
        }
    }

    /// Jeder Verstoß einmal: Zwei Einstiege desselben Trades am selben Tag melden dieselbe Regel sonst doppelt.
    static func einmal(_ verstoesse: [Regelverstoss]) -> [Regelverstoss] {
        var gesehen: Set<String> = []
        return verstoesse.filter {
            gesehen.insert("\($0.art.rawValue)|\($0.trade)|\($0.tag.timeIntervalSinceReferenceDate)").inserted
        }
    }

    /// Prüft alle Trades eines Währungsangleichs: auch die ohne Kurs, deren Beträge aber nicht (G1).
    public static func pruefe(_ angleich: Waehrungsangleich, regeln: Handelsregeln, zeitzone: TimeZone,
                              manuell: Set<String> = [], setups: [String: String] = [:], playbook: [Setup] = [],
                              offene: [OffenerTrade] = [], jetzt: Date = Date()) -> [Regelverstoss] {
        pruefe(angleich.trades + angleich.ohneKurs, regeln: regeln, zeitzone: zeitzone, manuell: manuell,
               ohneBetrag: angleich.ohneKursIDs, setups: setups, playbook: playbook, offene: offene, jetzt: jetzt)
    }

    /// - Parameters:
    ///   - ohneBetrag: Trades, deren Beträge nicht in Kontowährung vorliegen (`Waehrungsangleich.ohneKurs`).
    ///     Sie zählen für „Trades je Tag“, „Verluste in Folge“, „manuell“, Setup-Grenzen, Haltedauer und offene
    ///     Positionen, nicht für Beträge (Tages-, Monatsverlust, Risiko, offenes Risiko, Kontostand; G1, Doc 49).
    ///   - setups: Setup aus dem Journal je Trade-ID (auch für `offene`); verbindet Trades mit den Regeln ihrer
    ///     Karte in `playbook` (E4, E5), ohne Rücksicht auf Groß- und Kleinschreibung.
    ///   - offene: Positionen, die noch offen sind (Auszug, offene Käufe oder von Hand). Sie zählen bei offenen
    ///     Positionen und offenem Risiko (E6), bei der Haltedauer bis `jetzt` (E5) und als Einstiege ihres
    ///     Eröffnungstags bei „Trades je Tag“, der Setup-Grenze, Tages- und Monatsverlust und „Stopp nach Verlusten“.
    public static func pruefe(_ trades: [Trade], regeln: Handelsregeln, zeitzone: TimeZone,
                              manuell: Set<String> = [], ohneBetrag: Set<String> = [],
                              setups: [String: String] = [:], playbook: [Setup] = [], offene: [OffenerTrade] = [],
                              jetzt: Date = Date()) -> [Regelverstoss] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        let nachEroeffnung = trades.sorted { ($0.openTime, $0.id) < ($1.openTime, $1.id) }
        // Geprüft wird, was bei `jetzt` schon ein Einstieg war (`Einstieg.gekommen`, Doc 02 Nr. 115). Vorher zählte
        // ein Eintrag mit Uhrzeit in der Zukunft schon als Trade seines Tages und meldete Verstöße, während die
        // Lampen zu offenen Positionen ihn noch nicht kannten (Doc 02 Nr. 108).
        let einstiege = Einstieg.alle(trades, offene: offene, kalender: kalender)
            .filter { $0.gekommen(bei: jetzt, kalender: kalender) }
        let jeTag = Dictionary(grouping: einstiege) { $0.tag(kalender) }
        // Realisiert ist nur, was bei `jetzt` schon geschlossen hat (`Trade.schlussGekommen`), wie im Tagesstand:
        // Tages- und Monatsverlust, „Verluste in Folge“ und der Kontostand der Prozentgrenzen rechnen nur damit.
        // Vorher bekamen sie alle Trades. Westlich von UTC lag ein Verkauf von 22:00 schon um 18:00 „sicher vor“
        // einer Buchung nur mit Datum vom laufenden UTC-Tag, und sie trug den Monatsverstoß neben Monatsergebnis 0
        // (siebte ChatGPT-Prüfung 28.12.2026, H9). Einstiege und Positionen behalten alle Trades.
        let geschlossen = trades.filter { $0.schlussGekommen(bei: jetzt, kalender: kalender) }
        let heute = kalender.startOfDay(for: jetzt)
        let geschlossenJeTag = schlussJeTag(geschlossen, kalender: kalender)
        let folge = Folgestand(geschlossen, ohneBetrag: ohneBetrag, kalender: kalender)
        let karten = Dictionary(playbook.map { (Setup.schluessel($0.name), $0) }, uniquingKeysWith: { erste, _ in erste })
        func karte(_ id: String) -> Setup? { setups[id].flatMap { karten[Setup.schluessel($0)] } }
        let mitBetrag = geschlossen.filter { !ohneBetrag.contains($0.id) }
        func stand(_ zeit: Date) -> Decimal? { regeln.kontostand?.stand(bei: zeit, trades: mitBetrag, kalender: kalender) }
        var verstoesse: [Regelverstoss] = []
        // Was je Trade gilt (Risiko, Journal, Haltedauer), wird einmal geprüft: an seinem ersten Einstieg in der
        // Reihenfolge der Tage. So steht der Verstoß in App und Erweiterung am selben Tag, auch wenn ein Kauf nur
        // mit Datum westlich von UTC auf einen späteren Tag fällt als ein Kauf mit Uhrzeit nach ihm. Denselben Tag
        // liest die Ampel der App (`pruftage`, `jeTradeGeprueft(_:am:zeitzone:)`).
        let pruftag = pruftage(einstiege, kalender: kalender)
        var schonGeprueft: Set<Int> = []

        for tag in jeTag.keys.sorted() {
            var eroeffnungen: [String] = []
            var jeSetup: [String: [String]] = [:]
            let standTag = stand(tag)
            let vorTag = folge.vor(tag)
            let tagesgrenze = Handelsregeln.grenze(betrag: regeln.maxTagesverlust,
                                                   prozent: regeln.maxTagesverlustProzent, stand: standTag)
            let risikogrenze = Handelsregeln.grenze(betrag: regeln.maxRisikoJeTrade,
                                                    prozent: regeln.maxRisikoJeTradeProzent, stand: standTag)
            for e in jeTag[tag]! {
                let erster = e.tradeNummer.map { pruftag[$0] == tag && schonGeprueft.insert($0).inserted } ?? false
                var arten: [Regelverstoss.Art] = []
                // Sparplan-Ausführung, Gutschrift oder Kauf hinter einem Verkauf nur aus dem Rest: kein Einstieg, also
                // keine Nummer am Tag und keine Prüfung an einer Grenze (`Einstieg.zaehlt`). Was je Trade gilt, wird
                // unten weiter geprüft (Doc 02 Nr. 88).
                if e.zaehlt {
                    if !eroeffnungen.contains(e.schluessel) { eroeffnungen.append(e.schluessel) }
                    let nummer = eroeffnungen.firstIndex(of: e.schluessel)!
                    let vorher = geschlossenVor(e, in: geschlossenJeTag[tag] ?? [], kalender: kalender)
                    if let max = regeln.maxTradesJeTag, nummer >= max { arten.append(.tradesJeTag) }
                    // Einmal erreicht, gilt die Grenze bis Tagesende, auch nach einem späteren Gewinn (Befund 06).
                    if let max = tagesgrenze,
                       tiefststand(vorher.filter { !ohneBetrag.contains($0.id) }, kalender: kalender) <= -max {
                        arten.append(.tagesverlust)
                    }
                    if let n = regeln.stoppNachVerlusten, n > 0 {
                        let bisher = vorTag.stand(geschlossen: vorher)
                        if verlusteInFolge(vorher, frueher: bisher.frueher, ergebnis: bisher.ergebnis) >= n {
                            arten.append(.stoppNachVerlusten)
                        }
                    }
                }
                if let t = e.trade, erster {
                    // Nur das Risiko aus dem Stop: Ein selbst gesetztes geplantes Risiko ist kein Verstoß je Trade.
                    // Der tatsächliche Verlust über der Grenze zählt weiter, auch bei angenommenem Risiko, aber erst,
                    // wenn der Schluss da ist (H7). Die Ampel zeigt dieselben zwei Zahlen (`Risikomass`).
                    if let max = risikogrenze, !ohneBetrag.contains(t.id),
                       Risikomass([t], jetzt: jetzt, kalender: kalender).ueber(max) {
                        arten.append(.risikoJeTrade)
                    }
                    if manuell.contains(t.id) { arten.append(.manuell) }
                }
                if let k = karte(e.id) {
                    if e.zaehlt {
                        let schluessel = Setup.schluessel(k.name)
                        var eigene = jeSetup[schluessel, default: []]
                        if !eigene.contains(e.schluessel) { eigene.append(e.schluessel) }
                        jeSetup[schluessel] = eigene
                        if let max = k.maxTradesJeTag, eigene.firstIndex(of: e.schluessel)! >= max {
                            arten.append(.tradesJeSetup)
                        }
                    }
                    // Die Haltedauer offener Positionen läuft bis `jetzt`, siehe unten. Ein Verkauf nur aus dem Rest
                    // wird nicht gemessen: Der Rest zählt bei den Regeln nicht als offen (E2).
                    // Gemessen wird vom Tag des frühesten Kaufs bis zum Schlusstag, jede Seite mit ihrer eigenen
                    // Genauigkeit. Vorher galten die gespeicherte Eröffnung und das Merkmal des ganzen Trades:
                    // Westlich von UTC fehlte der Verstoß, wenn ein Kauf mit Uhrzeit am Vorabend lag und ein Kauf
                    // nur mit Datum gespeichert früher stand (wie F10, fünfte ChatGPT-Prüfung 24.12.2026).
                    // Ist der Schluss bei `jetzt` noch nicht da, läuft die Haltedauer wie bei einer offenen Position
                    // bis heute und höchstens bis zum gebuchten Schlusstag. Vorher zählte der gebuchte Schlusstag
                    // sofort: Ein Kauf von heute mit Verkauf morgen trug „gleicher Tag“ schon am Einstiegstag
                    // (siebte ChatGPT-Prüfung 28.12.2026, H7).
                    if let t = e.trade, erster, t.ausRest != true, let h = k.haltedauer {
                        var ende = t.schlusstag(kalender)
                        if !t.schlussGekommen(bei: jetzt, kalender: kalender) { ende = min(ende, heute) }
                        if verletzt(h, beginn: t.ersterKauftag(kalender), ende: ende, kalender: kalender) {
                            arten.append(.haltedauer)
                        }
                    }
                }
                verstoesse += arten.map { Regelverstoss(art: $0, trade: e.id, tag: tag) }
            }
        }
        verstoesse += monatsverstoesse(einstiege, trades: geschlossen, regeln: regeln, kalender: kalender,
                                       ohneBetrag: ohneBetrag, stand: stand)
        verstoesse += offenVerstoesse(nachEroeffnung, offene: offene, regeln: regeln, kalender: kalender,
                                      ohneBetrag: ohneBetrag, jetzt: jetzt, stand: stand)
        for o in offene {
            guard let h = karte(o.id)?.haltedauer,
                  verletzt(h, von: o.openTime, bis: jetzt, nurDatum: o.nurDatum, kalender: kalender) else { continue }
            let tag = Trade.tagesbeginn(o.openTime, nurDatum: o.nurDatum, kalender: kalender)
            verstoesse.append(Regelverstoss(art: .haltedauer, trade: o.id, tag: tag))
        }
        return einmal(verstoesse)
    }

    /// Stand eines Tages für die Ampel in der Übersicht: was bis Tagesende verbraucht war.
    public struct Tagesstand: Sendable, Equatable {
        public var tag: Date
        public var trades: Int
        public var netto: Decimal
        /// Verluste in Folge am Tagesende.
        public var verlusteInFolge: Int
        public var verstoesse: Int
        /// Tiefster Zwischenstand des realisierten Ergebnisses an diesem Tag, höchstens 0 (`tiefststand`). Daran
        /// misst die Prüfung den Tagesverlust: Einmal erreicht, gilt die Grenze bis Tagesende.
        public var tiefststand: Decimal = 0
        /// Einstiege des Tages je Setup laut Journal (`Setup.schluessel`), gezählt wie in `pruefe`: Teilverkäufe
        /// eines Kaufs einmal, Nachkäufe und offene Positionen mit.
        public var tradesJeSetup: [String: Int] = [:]
        /// Käufe des Tages aus Sparplan oder Gutschrift: keine Einstiege, in `trades` nicht gezählt (Doc 02 Nr. 88).
        /// Für den Hinweis an der Ampel, warum sie fehlen.
        public var ohneEinstieg: Int = 0
        /// Der Tag hat einen eigenen Einstieg oder einen Schluss. `false`: Den Stand gibt es nur, damit ein Verstoß
        /// an einem automatischen Kauf einen Tag hat. Die Ampel zeigt den letzten Handelstag, nicht einen solchen
        /// Stand (vierte ChatGPT-Prüfung 24.12.2026, E8).
        public var handelstag: Bool = true
    }

    /// Der letzte Handelstag unter `staende`: der letzte Stand mit eigenem Einstieg oder Schluss, auf den `passt`
    /// zutrifft (etwa „liegt im gewählten Monat“). Ein Stand, den es nur wegen eines Verstoßes an einer
    /// Sparplan-Ausführung oder Gutschrift gibt, ist kein Handelstag.
    public static func letzterHandelstag(_ staende: [Tagesstand],
                                         wo passt: (Tagesstand) -> Bool = { _ in true }) -> Tagesstand? {
        staende.last { $0.handelstag && passt($0) }
    }

    /// Tagesstände über alle Trades eines Währungsangleichs; Netto ohne die Trades ohne Kurs (G1).
    public static func tagesstaende(_ angleich: Waehrungsangleich, regeln: Handelsregeln, zeitzone: TimeZone,
                                    manuell: Set<String> = [], setups: [String: String] = [:],
                                    playbook: [Setup] = [], offene: [OffenerTrade] = [],
                                    jetzt: Date = Date()) -> [Tagesstand] {
        tagesstaende(angleich.trades + angleich.ohneKurs, regeln: regeln, zeitzone: zeitzone, manuell: manuell,
                     ohneBetrag: angleich.ohneKursIDs, setups: setups, playbook: playbook, offene: offene, jetzt: jetzt)
    }

    /// Tagesstand je Handelstag, sortiert nach Tag. Trades zählen am Tag ihres Einstiegs (jeder Kauf, auch ein
    /// Nachkauf), Netto und Verluste in Folge am Tag des Schlusses (realisiert, auch aus Übernacht-Positionen).
    /// Einstieg und Schluss zählen erst, wenn ihre Zeit bei `jetzt` da ist (Doc 02 Nr. 115).
    /// `ohneBetrag` wie bei `pruefe`. Offene Positionen zählen am Tag ihrer Eröffnung als Trade; ein Tag nur mit
    /// einer offenen Position hat damit einen Tagesstand.
    /// Sparplan-Ausführungen und Gutschriften sind keine Einstiege (Doc 02 Nr. 88): Sie zählen hier nicht, und ein
    /// Tag nur mit ihnen ist kein Handelstag. Trägt ein solcher Tag doch einen Verstoß (was je Trade gilt, steht am
    /// ersten Kauf des Trades), hat er einen Tagesstand mit 0 Trades, damit kein Verstoß ohne Tag bleibt; er trägt
    /// `handelstag == false`.
    public static func tagesstaende(_ trades: [Trade], regeln: Handelsregeln, zeitzone: TimeZone,
                                    manuell: Set<String> = [], ohneBetrag: Set<String> = [],
                                    setups: [String: String] = [:], playbook: [Setup] = [],
                                    offene: [OffenerTrade] = [], jetzt: Date = Date()) -> [Tagesstand] {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        let verstoesse = pruefe(trades, regeln: regeln, zeitzone: zeitzone, manuell: manuell, ohneBetrag: ohneBetrag,
                                setups: setups, playbook: playbook, offene: offene, jetzt: jetzt)
        // Nur was bei `jetzt` schon ein Einstieg war, wie in `pruefe`: Kopf und Lampe „Trades am Tag“ zählen einen
        // Eintrag mit Uhrzeit in der Zukunft erst, wenn seine Zeit da ist (Doc 02 Nr. 115).
        let alle = Einstieg.alle(trades, offene: offene, kalender: kalender)
            .filter { $0.gekommen(bei: jetzt, kalender: kalender) }
        let jeTag = Dictionary(grouping: alle.filter(\.zaehlt)) { $0.tag(kalender) }
        let ohneEinstiegJeTag = Dictionary(grouping: alle.filter(\.automatisch)) { $0.tag(kalender) }
        // Auch ein Schluss zählt erst, wenn seine Zeit da ist: Netto, Verluste in Folge und Tiefststand kommen nur
        // aus Schlüssen bis `jetzt`. Sonst stünde ein Trade mit Zeiten in der Zukunft mit 0 Trades, aber schon mit
        // seinem Ergebnis im Tageskopf, und sein Tag wäre ein Handelstag, bevor er begonnen hat.
        let geschlossen = trades.filter { $0.schlussGekommen(bei: jetzt, kalender: kalender) }
        let geschlossenJeTag = schlussJeTag(geschlossen, kalender: kalender)
        let folge = Folgestand(geschlossen, ohneBetrag: ohneBetrag, kalender: kalender)
        return Set(jeTag.keys).union(geschlossenJeTag.keys).union(verstoesse.map(\.tag)).sorted().map { tag in
            let nachSchluss = geschlossenJeTag[tag] ?? []
            let betroffen = Set(verstoesse.filter { $0.tag == tag }.map(\.trade))
            let eroeffnungen = Set((jeTag[tag] ?? []).map(\.schluessel)).count
            let mitBetrag = nachSchluss.filter { !ohneBetrag.contains($0.id) }
            let amTagesende = folge.vor(tag).stand(geschlossen: nachSchluss)
            var jeSetup: [String: Set<String>] = [:]
            for e in jeTag[tag] ?? [] {
                guard let setup = setups[e.id] else { continue }
                jeSetup[Setup.schluessel(setup), default: []].insert(e.schluessel)
            }
            return Tagesstand(tag: tag, trades: eroeffnungen, netto: mitBetrag.map(\.netProfit).reduce(0, +),
                              verlusteInFolge: verlusteInFolge(nachSchluss, frueher: amTagesende.frueher,
                                                               ergebnis: amTagesende.ergebnis),
                              verstoesse: betroffen.count,
                              tiefststand: tiefststand(mitBetrag, kalender: kalender),
                              tradesJeSetup: jeSetup.mapValues(\.count),
                              ohneEinstieg: Set((ohneEinstiegJeTag[tag] ?? []).map(\.schluessel)).count,
                              handelstag: jeTag[tag] != nil || geschlossenJeTag[tag] != nil)
        }
    }

    /// Tiefster Zwischenstand der realisierten Ergebnisse von `trades`, höchstens 0, gerechnet wie in der Prüfung
    /// von Tages- und Monatsverlust. Für die Ampel: die Trades eines Monats bis zum Handelstag.
    public static func tiefststand(_ trades: [Trade], zeitzone: TimeZone) -> Decimal {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return tiefststand(trades.sorted { ($0.closeTime, $0.id) < ($1.closeTime, $1.id) }, kalender: kalender)
    }

    /// Trades je Kalendertag des Schlusses, nach Schluss im Kalender des Nutzers, an derselben Stelle nach ID
    /// (`Trade.nachSchluss`), wie Kapitalverlauf und Serien. Vorher ordnete die gespeicherte Schlusszeit: Westlich
    /// von UTC stand ein Schluss nur mit Datum (00:00 UTC) vor einem Schluss mit Uhrzeit genau auf dem Tagesbeginn
    /// des Nutzers, obwohl beide an derselben Stelle stehen und dort die ID entscheidet. „Verluste in Folge“ am
    /// Tagesstand der Ampel zählten dann anders als mit dem Datum, das die Erweiterung beim Lesen rückt (fünfte
    /// ChatGPT-Prüfung 24.12.2026, F9). An einem Einstieg ändert es nichts: Vor ihm stehen am selben Tag nur
    /// Schlüsse mit Uhrzeit (`geschlossenVor`).
    static func schlussJeTag(_ trades: [Trade], kalender: Calendar) -> [Date: [Trade]] {
        Dictionary(grouping: Trade.nachSchluss(trades, kalender: kalender)) { $0.schlusstag(kalender) }
    }

    /// Trades, die am Tag des Einstiegs sicher vor ihm geschlossen wurden, gleich wann eröffnet; nach Schlusszeit.
    /// Ohne Uhrzeit ist die Reihenfolge am selben Tag unbekannt, solche zählen nicht; ebenso ein Schluss zur
    /// selben Sekunde (`Trade.sicherGeschlossen`).
    static func geschlossenVor(_ e: Einstieg, in geschlossenAmTag: [Trade], kalender: Calendar) -> [Trade] {
        geschlossenAmTag.filter {
            $0.sicherGeschlossen(vor: e.openTime, nurDatum: e.nurDatum, id: e.id, kalender: kalender)
        }
    }

    /// Verluste am Ende der Folge, ohne Unterbrechung durch einen Gewinner oder Breakeven.
    /// Teilverkäufe einer Position zählen zusammen, nach ihrem letzten Schluss: auch die von früheren Tagen
    /// (`frueher`, aus `Folgestand`). Vorher zählte nur der Teil des Tages: +20 gestern und −10 heute aus einer
    /// Position galten als Verlust (ChatGPT-Prüfung 23.12.2026, D4).
    /// - Parameter ergebnis: Ergebnis je Trade in einer Währung je Position (`folgeergebnis`).
    static func verlusteInFolge(_ nachSchluss: [Trade], frueher: [String: Decimal] = [:],
                                ergebnis: (Trade) -> Decimal = { $0.netProfit }) -> Int {
        var reihenfolge: [String] = []
        var netto: [String: Decimal] = [:]
        for t in nachSchluss {
            let position = t.positionsschluessel
            reihenfolge.removeAll { $0 == position }
            reihenfolge.append(position)
            netto[position, default: frueher[position] ?? 0] += ergebnis(t)
        }
        return reihenfolge.reversed().prefix { netto[$0]! < 0 }.count
    }

    /// Ergebnis eines Trades für „Verluste in Folge“. Die Teile einer Position zählen dort zusammen, also müssen
    /// sie in einer Währung stehen. Trades ohne Wechselkurs (`ohneBetrag`) tragen ihre Beträge in der Kurswährung,
    /// alle anderen in Kontowährung. Hat eine Position beides, zählen alle ihre Teile in der Kurswährung: die
    /// umgerechneten mit ihrem Ergebnis vor dem Angleich (`Trade.nettoVorAngleich`). Vorher addierte die Zählung
    /// die nackten Zahlen: +80 EUR aus dem ersten Teilverkauf und −90 USD aus dem zweiten ohne Kurs galten als
    /// Verlust von 10, obwohl die Position +10 USD brachte (vierte ChatGPT-Prüfung 24.12.2026, E3).
    /// Lässt sich die gemeinsame Währung nicht herstellen (ein Teil ohne Ergebnis vor dem Angleich, oder Teile in
    /// verschiedenen Währungen), zählt die Position mit 0: Ein Verlust ist dann nicht belegt. Gleichgesetzte
    /// Währungen (`Referenzkurse.gleichgesetzt`, USDT wie USD) sind dabei eine Währung, wie beim Umrechnen.
    static func folgeergebnis(_ trades: [Trade], ohneBetrag: Set<String>) -> (Trade) -> Decimal {
        guard !ohneBetrag.isEmpty else { return { $0.netProfit } }
        var ohneKurs: [String: Set<String>] = [:]
        var mitKurs: Set<String> = []
        for t in trades {
            if ohneBetrag.contains(t.id) {
                ohneKurs[t.positionsschluessel, default: []].insert(t.waehrung.map(Referenzkurse.code) ?? "")
            } else {
                mitKurs.insert(t.positionsschluessel)
            }
        }
        let gemischt = ohneKurs.filter { mitKurs.contains($0.key) }
        // Mehr als eine Währung ohne Kurs unter einem Schlüssel: nicht verrechenbar, auch wenn kein Teil einen Kurs
        // hat. Vorher kehrte die Funktion ohne gemischte Position zurück und addierte die nackten Zahlen: −110 GBP
        // und +100 USD galten als Verlust von 10 (fünfte ChatGPT-Prüfung 24.12.2026, F6).
        var unbestimmt = Set(ohneKurs.filter { $0.value.count > 1 }.keys)
        guard !gemischt.isEmpty || !unbestimmt.isEmpty else { return { $0.netProfit } }
        unbestimmt.formUnion(gemischt.filter { $0.value.contains("") }.keys)
        for t in trades where !ohneBetrag.contains(t.id) {
            guard let waehrungen = gemischt[t.positionsschluessel] else { continue }
            if t.nettoVorAngleich == nil || t.kurswaehrung.map({ waehrungen == [Referenzkurse.code($0)] }) != true {
                unbestimmt.insert(t.positionsschluessel)
            }
        }
        return { t in
            let position = t.positionsschluessel
            guard !unbestimmt.contains(position) else { return 0 }
            guard gemischt[position] != nil else { return t.netProfit }
            return ohneBetrag.contains(t.id) ? t.netProfit : t.nettoVorAngleich ?? 0
        }
    }

    /// „Verluste in Folge“ zu einem Zeitpunkt: das Netto je Position aus früheren Tagen und das Ergebnis je Trade,
    /// beides in einer Währung je Position. Die Währung einer Position wird nur aus den Teilen gewählt, die bis zu
    /// dem Zeitpunkt geschlossen sind (`folgeergebnis`): Was danach schließt, ändert das Urteil davor nicht. Vorher
    /// fiel die Wahl einmal über alle Trades. Ein Restverkauf ohne Kurs eine Woche später stellte die Position
    /// rückwirkend auf die Kurswährung um: Aus −2,50 EUR wurden +1 USD, und der Stopp am Einstieg davor verschwand
    /// (fünfte ChatGPT-Prüfung 24.12.2026, F4).
    struct Folgestand {
        private let ohneBetrag: Set<String>
        /// Je Position mit einem Teil ohne Wechselkurs: ihre Teile mit Schlusstag. Nur ihre Währung hängt am
        /// Zeitpunkt.
        private let teile: [String: [(tag: Date, trade: Trade)]]
        /// Netto der übrigen Positionen aus früheren Tagen (`nettoVorTag`), in Kontowährung.
        private let frueherOhneWahl: (Date) -> [String: Decimal]

        init(_ trades: [Trade], ohneBetrag: Set<String>, kalender: Calendar) {
            self.ohneBetrag = ohneBetrag
            let mitWahl = Set(trades.filter { ohneBetrag.contains($0.id) }.map(\.positionsschluessel))
            guard !mitWahl.isEmpty else {
                self.teile = [:]
                self.frueherOhneWahl = Regelpruefung.nettoVorTag(trades, kalender: kalender)
                return
            }
            var jePosition: [String: [(tag: Date, trade: Trade)]] = [:]
            var uebrige: [Trade] = []
            for t in trades {
                let position = t.positionsschluessel
                if mitWahl.contains(position) {
                    jePosition[position, default: []].append((tag: t.schlusstag(kalender), trade: t))
                } else {
                    uebrige.append(t)
                }
            }
            self.teile = jePosition
            self.frueherOhneWahl = Regelpruefung.nettoVorTag(uebrige, kalender: kalender)
        }

        /// Was vor `tag` geschlossen wurde: einmal je Tag, für alle Zeitpunkte dieses Tags.
        func vor(_ tag: Date) -> VorTag { VorTag(folge: self, tag: tag, frueher: frueherOhneWahl(tag)) }

        struct VorTag {
            fileprivate let folge: Folgestand
            fileprivate let tag: Date
            /// Netto der Positionen ohne Wahl aus früheren Tagen.
            fileprivate let frueher: [String: Decimal]

            /// - Parameter geschlossen: Trades des Tags, die zum Zeitpunkt geschlossen sind: vor einem Einstieg die
            ///   aus `geschlossenVor`, am Tagesende alle des Tags.
            /// - Returns: `frueher` und `ergebnis` für `verlusteInFolge`. Dort zählen nur Positionen, die in
            ///   `geschlossen` vorkommen; nur für sie werden die Teile früherer Tage herangezogen. So wächst der
            ///   Aufwand je Zeitpunkt nicht mit allen früheren Trades ohne Wechselkurs.
            func stand(geschlossen: [Trade]) -> (frueher: [String: Decimal], ergebnis: (Trade) -> Decimal) {
                guard !folge.teile.isEmpty else { return (frueher, { $0.netProfit }) }
                var heute: [Trade] = []
                var davor: [Trade] = []
                var gesehen: Set<String> = []
                for t in geschlossen {
                    let position = t.positionsschluessel
                    guard let ihreTeile = folge.teile[position] else { continue }
                    heute.append(t)
                    if gesehen.insert(position).inserted { davor += ihreTeile.filter { $0.tag < tag }.map(\.trade) }
                }
                guard !heute.isEmpty else { return (frueher, { $0.netProfit }) }
                let ergebnis = Regelpruefung.folgeergebnis(davor + heute, ohneBetrag: folge.ohneBetrag)
                var alle = frueher
                for t in davor { alle[t.positionsschluessel, default: 0] += ergebnis(t) }
                return (alle, ergebnis)
            }
        }
    }

    /// Netto je Position aus den Schlusstagen vor einem Tag, für `verlusteInFolge`. Nur Positionen, deren Verkäufe
    /// an mehr als einem Tag schlossen; die anderen brauchen es nicht. Was an einem früheren Tag schloss, ist vor
    /// jedem Einstieg des Tages sicher geschlossen. Für Positionen, deren Teile alle in Kontowährung stehen; die
    /// mit einem Teil ohne Wechselkurs rechnet `Folgestand` je Zeitpunkt.
    static func nettoVorTag(_ trades: [Trade], kalender: Calendar) -> (Date) -> [String: Decimal] {
        var jePosition: [String: [(tag: Date, netto: Decimal)]] = [:]
        for t in trades {
            jePosition[t.positionsschluessel, default: []].append((tag: t.schlusstag(kalender), netto: t.netProfit))
        }
        let mehrtaegig = jePosition.filter { Set($0.value.map(\.tag)).count > 1 }
        return { tag in
            mehrtaegig.compactMapValues { teile in
                let davor = teile.filter { $0.tag < tag }
                return davor.isEmpty ? nil : davor.map(\.netto).reduce(0, +)
            }
        }
    }
}
