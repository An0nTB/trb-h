import Foundation

/// Gesamtnote 0 bis 100 aus sechs Komponenten, für eine Kennzahl auf der Auswertungsseite und ein Netzdiagramm
/// (Tim 05.10.2026). Jede Komponente wird stückweise linear zwischen öffentlichen Ankerwerten auf 0 bis 100
/// abgebildet und außerhalb der Anker gekappt; der Gesamtwert ist der gewichtete Mittelwert. Die Anker sind
/// Richtwerte aus R5 (Kapitel 07 und 08), nicht an Daten belegt; der Nutzer kann sie ändern (`Richtwerte`,
/// Doc 02 Nr. 78). Beschreibt die Vergangenheit, keine Prognose. Beträge in Kontowährung (vorher `Waehrungsangleich`).
public struct Leistungsscore: Sendable, Equatable {
    public enum Komponente: String, Sendable, CaseIterable {
        /// Anteil Gewinner.
        case trefferquote
        /// Ø Gewinn ÷ |Ø Verlust| (`Kennzahlen.payoff`).
        case payoff
        /// Summe Gewinne ÷ |Summe Verluste|.
        case profitfaktor
        /// Anteil profitabler Handelstage (Schlusstag, Netto > 0). Gewählt statt 1 − Variationskoeffizient der
        /// Tagesergebnisse, weil der Variationskoeffizient bei einem Mittel nahe 0 beliebig groß wird.
        case bestaendigkeit
        /// Maximaler Drawdown ÷ Summe der Gewinne (netto aller Gewinner). Bezug auf die Gewinne statt auf ein
        /// Kapitalhoch, weil der Kern kein Startkapital kennt: Wie viel des Verdienten ging im schlimmsten
        /// Rückgang wieder verloren? Kleiner ist besser.
        case drawdown
        /// Anteil regeltreuer Trades 0 bis 1, von außen (liegt im Store).
        case regeltreue
    }

    /// Stützstelle der Skalierung: Rohwert `x` ergibt `punkte`.
    public struct Anker: Sendable, Equatable, Codable {
        public var x: Decimal
        public var punkte: Decimal

        public init(_ x: Decimal, _ punkte: Decimal) {
            self.x = x
            self.punkte = punkte
        }
    }

    /// Eine Achse des Netzdiagramms.
    public struct Komponentenwert: Sendable, Equatable {
        public var komponente: Komponente
        /// Rohwert vor der Skalierung; `nil`, wenn er nicht definiert ist (etwa Payoff ohne Verlierer).
        public var rohwert: Decimal?
        /// 0 bis 100.
        public var wert: Decimal
        /// Gewicht nach Normierung auf die vorhandenen Komponenten; zusammen 1.
        public var gewicht: Decimal

        /// `Komponente.rawValue`, für die Achsenbeschriftung in der App.
        public var schluessel: String { komponente.rawValue }
    }

    /// Unter dieser Zahl Trades gibt es keinen Score: dieselbe Grenze, unter der die App Kennzahlen nur
    /// beschreibt (`Kennzahlen.mindestanzahl`, 30; Doc 02 Nr. 78, vorher 20).
    public static let mindestanzahl = Kennzahlen.mindestanzahl

    /// Gewichte vor der Normierung. Der Profitfaktor zählt am meisten, weil er Trefferquote und Payoff verbindet
    /// und allein über Gewinn oder Verlust entscheidet.
    public static let gewichte: [Komponente: Decimal] = [
        .trefferquote: 15, .payoff: 15, .profitfaktor: 25, .bestaendigkeit: 15, .drawdown: 15, .regeltreue: 15,
    ]

    /// Anker aller Komponenten, je Komponente nach `x` aufsteigend. Die Vorgabe `standard` sind Richtwerte, nicht an
    /// Daten belegt (Doc 02 Nr. 78, 23.12.2026). Die App lässt sie ändern und gibt geänderte Werte im Export mit,
    /// damit die Erweiterung mit denselben Ankern rechnet.
    public struct Richtwerte: Sendable, Equatable, Codable {
        public var trefferquote: [Anker]
        public var payoff: [Anker]
        public var profitfaktor: [Anker]
        public var bestaendigkeit: [Anker]
        public var drawdown: [Anker]
        public var regeltreue: [Anker]

        public init(trefferquote: [Anker], payoff: [Anker], profitfaktor: [Anker], bestaendigkeit: [Anker],
                    drawdown: [Anker], regeltreue: [Anker]) {
            self.trefferquote = trefferquote
            self.payoff = payoff
            self.profitfaktor = profitfaktor
            self.bestaendigkeit = bestaendigkeit
            self.drawdown = drawdown
            self.regeltreue = regeltreue
        }

        public subscript(_ komponente: Komponente) -> [Anker] {
            get {
                switch komponente {
                case .trefferquote: trefferquote
                case .payoff: payoff
                case .profitfaktor: profitfaktor
                case .bestaendigkeit: bestaendigkeit
                case .drawdown: drawdown
                case .regeltreue: regeltreue
                }
            }
            set {
                switch komponente {
                case .trefferquote: trefferquote = newValue
                case .payoff: payoff = newValue
                case .profitfaktor: profitfaktor = newValue
                case .bestaendigkeit: bestaendigkeit = newValue
                case .drawdown: drawdown = newValue
                case .regeltreue: regeltreue = newValue
                }
            }
        }

        /// Vorgabe der App:
        /// - Trefferquote 25 % → 0, 40 % → 50, 60 % → 100: unter einem Viertel Treffer ist eine Serie kaum
        ///   durchzuhalten, 60 % ist für diskretionäres Daytrading sehr hoch.
        /// - Payoff 0,5 → 0, 1 → 50, 2 → 100: Gewinner halb so groß wie Verlierer ist ein Warnsignal, doppelt so
        ///   groß gilt als Ziel (R5).
        /// - Profitfaktor 1 → 0, 1,5 → 50, 2,5 → 100: unter 1 verliert das System, ab 1,5 gilt es als solide.
        /// - Beständigkeit 30 % → 0, 50 % → 50, 70 % → 100 profitable Tage.
        /// - Drawdown 0 → 100, 0,25 → 60, 0,5 → 30, 1 → 0: Ein Rückgang so groß wie alle Gewinne ergibt 0.
        /// - Regeltreue 50 % → 0, 75 % → 50, 100 % → 100: unter der Hälfte regeltreu ist kein System erkennbar.
        public static let standard = Richtwerte(
            trefferquote: [Anker(ankerwert("0.25"), 0), Anker(ankerwert("0.4"), 50), Anker(ankerwert("0.6"), 100)],
            payoff: [Anker(ankerwert("0.5"), 0), Anker(1, 50), Anker(2, 100)],
            profitfaktor: [Anker(1, 0), Anker(ankerwert("1.5"), 50), Anker(ankerwert("2.5"), 100)],
            bestaendigkeit: [Anker(ankerwert("0.3"), 0), Anker(ankerwert("0.5"), 50), Anker(ankerwert("0.7"), 100)],
            drawdown: [Anker(0, 100), Anker(ankerwert("0.25"), 60), Anker(ankerwert("0.5"), 30), Anker(1, 0)],
            regeltreue: [Anker(ankerwert("0.5"), 0), Anker(ankerwert("0.75"), 50), Anker(1, 100)])

        private enum CodingKeys: String, CodingKey {
            case trefferquote, payoff, profitfaktor, bestaendigkeit, drawdown, regeltreue
        }

        /// Liest nachsichtig: Fehlt eine Liste oder hat sie einen anderen Aufbau, bleibt sie leer. Die Richtwerte sind
        /// dann nicht `gueltig` und der Score rechnet mit der Vorgabe; das Lesen einer Exportdatei scheitert nie an
        /// diesem Feld.
        public init(from decoder: any Decoder) throws {
            let c = try? decoder.container(keyedBy: CodingKeys.self)
            func liste(_ schluessel: CodingKeys) -> [Anker] {
                (try? c?.decode([Anker].self, forKey: schluessel)) ?? []
            }
            self.init(trefferquote: liste(.trefferquote), payoff: liste(.payoff), profitfaktor: liste(.profitfaktor),
                      bestaendigkeit: liste(.bestaendigkeit), drawdown: liste(.drawdown),
                      regeltreue: liste(.regeltreue))
        }

        /// Zum Rechnen brauchbar: jede Komponente erfüllt `gueltig(_:)`.
        public var gueltig: Bool { Komponente.allCases.allSatisfy { Self.gueltig(self[$0]) } }

        /// Mindestens zwei Anker, `x` nicht negativ und streng aufsteigend, Punkte zwischen 0 und 100. Kein Rohwert
        /// des Scores kann unter 0 liegen.
        public static func gueltig(_ anker: [Anker]) -> Bool {
            guard anker.count >= 2, anker[0].x >= 0,
                  anker.allSatisfy({ $0.punkte >= 0 && $0.punkte <= 100 }) else { return false }
            return zip(anker, anker.dropFirst()).allSatisfy { $0.x < $1.x }
        }
    }

    /// Gewichteter Mittelwert der Komponenten, 0 bis 100, ungerundet.
    public var gesamt: Decimal
    /// In der Reihenfolge von `Komponente.allCases`; ohne Regeltreue, wenn keine übergeben wurde.
    public var komponenten: [Komponentenwert]
    public var anzahl: Int
    /// Anker, mit denen gerechnet wurde.
    public var richtwerte: Richtwerte
    /// Der Nutzer hat die Anker geändert; App und Erweiterung kennzeichnen den Score dann.
    public var eigeneRichtwerte: Bool { richtwerte != .standard }

    public func wert(_ komponente: Komponente) -> Decimal? {
        komponenten.first { $0.komponente == komponente }?.wert
    }

    /// `nil` unter `mindestanzahl` Trades.
    /// - Parameters:
    ///   - zeitzone: Tagesgrenze für die Beständigkeit.
    ///   - regeltreue: Anteil regeltreuer Trades 0 bis 1; ohne Wert fällt die Komponente weg und die übrigen
    ///     Gewichte werden neu normiert.
    ///   - richtwerte: Anker je Komponente; sind sie nicht `gueltig`, gilt `Richtwerte.standard`.
    public init?(trades: [Trade], zeitzone: TimeZone, regeltreue: Decimal? = nil,
                 mindestanzahl: Int = Leistungsscore.mindestanzahl, richtwerte: Richtwerte = .standard) {
        guard !trades.isEmpty, trades.count >= mindestanzahl else { return nil }
        let anker = richtwerte.gueltig ? richtwerte : .standard
        let k = Kennzahlen(trades: trades)
        // Der Rückgang in der Reihenfolge des Kalenders, wie ihn Auswertung und Drawdown-Karte nennen (E12).
        let verlauf = Kapitalverlauf(trades: trades, kalender: Tiefenanalyse.kalender(zeitzone))
        let summeGewinne: Decimal = trades.filter { $0.outcome == .win }.map(\.netProfit).reduce(0, +)

        var werte: [Komponentenwert] = []
        func neu(_ komponente: Komponente, _ rohwert: Decimal?, _ punkte: Decimal) {
            werte.append(Komponentenwert(komponente: komponente, rohwert: rohwert, wert: punkte, gewicht: 0))
        }
        let treffer = k.trefferquote ?? 0
        neu(.trefferquote, treffer, Self.skaliert(treffer, anker: anker.trefferquote))
        // Ohne Verlierer sind Payoff und Profitfaktor unendlich. Mit Gewinnern liegt der Rohwert dann über jedem
        // Anker und zählt wie außerhalb gekappt: die Punkte des letzten Ankers, bei der Vorgabe 100 (ChatGPT-
        // Nachprüfung 23.12.2026). Ohne Gewinner keine Punkte, auch wenn der Profitfaktor dann als Zahl 0 vorliegt:
        // Eine eigene Kurve, die schon am ersten Anker Punkte gibt, belohnte sonst 30 Verlierer (dritte Prüfung, D18).
        func punkte(_ rohwert: Decimal?, _ kurve: [Anker]) -> Decimal {
            guard k.gewinner > 0 else { return 0 }
            return rohwert.map { Self.skaliert($0, anker: kurve) } ?? kurve.last?.punkte ?? 0
        }
        neu(.payoff, k.payoff, punkte(k.payoff, anker.payoff))
        neu(.profitfaktor, k.profitfaktor, punkte(k.profitfaktor, anker.profitfaktor))
        let tage = Self.anteilProfitableTage(trades, zeitzone: zeitzone)
        neu(.bestaendigkeit, tage, Self.skaliert(tage, anker: anker.bestaendigkeit))
        if summeGewinne > 0 {
            let verhaeltnis = verlauf.maxDrawdown / summeGewinne
            neu(.drawdown, verhaeltnis, Self.skaliert(verhaeltnis, anker: anker.drawdown))
        } else {
            // Ohne Gewinne: ohne Rückgang volle Punkte, sonst keine.
            neu(.drawdown, nil, verlauf.maxDrawdown > 0 ? 0 : 100)
        }
        if let regeltreue {
            neu(.regeltreue, regeltreue, Self.skaliert(regeltreue, anker: anker.regeltreue))
        }

        let summeGewichte: Decimal = werte.map { Self.gewichte[$0.komponente] ?? 0 }.reduce(0, +)
        var summe: Decimal = 0
        for i in werte.indices {
            let gewicht = Self.gewichte[werte[i].komponente] ?? 0
            summe += gewicht * werte[i].wert
            werte[i].gewicht = summeGewichte > 0 ? gewicht / summeGewichte : 0
        }
        gesamt = summeGewichte > 0 ? summe / summeGewichte : 0
        komponenten = werte
        anzahl = trades.count
        self.richtwerte = anker
    }

    /// Stückweise linear zwischen den Ankern der Komponente, außerhalb gekappt. Wie der Score selbst: Sind die
    /// Richtwerte nicht als Ganzes `gueltig`, gilt für jede Komponente die Vorgabe (ChatGPT-Nachprüfung 23.12.2026, N23).
    public static func skaliert(_ x: Decimal, _ komponente: Komponente,
                                richtwerte: Richtwerte = .standard) -> Decimal {
        skaliert(x, anker: (richtwerte.gueltig ? richtwerte : .standard)[komponente])
    }

    /// Regeltreue für den Score: die Quote der Disziplin-Kurve, wenn es etwas zu messen gibt, also Regeln
    /// (`Regelpruefung.regelnAktiv`) oder eine Journalbewertung an einem Trade der Kurve. Sonst `nil`: Jeder Trade
    /// wäre „regeltreu“, der Score zu gut, und die übrigen Gewichte werden neu normiert.
    ///
    /// Gefragt werden alle Trades der Kurve, auch die ohne Wechselkurs. Vorher suchten App und Erweiterung die
    /// Bewertung nur unter den Trades mit Kurs: Stand die einzige Bewertung „nicht regeltreu“ an einem Trade ohne
    /// Kurs, zählte die Quote seinen Verstoß (30 von 31), der Score aber ließ die Regeltreue weg und kam auf 100
    /// statt 99 (dritte ChatGPT-Prüfung 23.12.2026, D15).
    /// - Parameter bewertet: Hat der Trade mit dieser ID im Journal eine Angabe zur Regeltreue, gleich welche?
    public static func regeltreue(_ disziplin: Disziplin, regelnAktiv: Bool,
                                  bewertet: (String) -> Bool) -> Decimal? {
        guard regelnAktiv || disziplin.punkte.contains(where: { bewertet($0.trade) }) else { return nil }
        return disziplin.quote
    }

    static func skaliert(_ x: Decimal, anker: [Anker]) -> Decimal {
        guard let erster = anker.first, let letzter = anker.last else { return 0 }
        if x <= erster.x { return erster.punkte }
        if x >= letzter.x { return letzter.punkte }
        for i in anker.indices.dropLast() where x < anker[i + 1].x {
            let a = anker[i]
            let b = anker[i + 1]
            return a.punkte + (x - a.x) * (b.punkte - a.punkte) / (b.x - a.x)
        }
        return letzter.punkte
    }

    /// Anteil der Handelstage (Schlusstag in der Zeitzone) mit Netto > 0; 0 ohne Trades.
    static func anteilProfitableTage(_ trades: [Trade], zeitzone: TimeZone) -> Decimal {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        var jeTag: [Date: Decimal] = [:]
        for t in trades { jeTag[t.schlusstag(kalender), default: 0] += t.netProfit }
        guard !jeTag.isEmpty else { return 0 }
        let profitabel = jeTag.values.filter { $0 > 0 }.count
        return Decimal(profitabel) / Decimal(jeTag.count)
    }
}

private func ankerwert(_ text: String) -> Decimal { Decimal(string: text)! }
