import Foundation

/// Bildet aus Käufen und Verkäufen abgeschlossene Trades nach FIFO: Jeder Verkauf schließt
/// die ältesten offenen Käufe derselben Kennung, so wie das deutsche Steuerrecht für
/// Wertpapiere im Depot rechnet. Kosten und Steuern der Käufe gehen anteilig in den Trade ein.
/// Splits ändern die Stückzahl der offenen Käufe, der Einstand bleibt gleich.
/// Käufe und Verkäufe in verschiedenen Währungen werden nie gegeneinander gerechnet: Ohne Umrechnungskurs
/// ergäbe 10 EUR plus 10 USD sonst „20“. Ein Verkauf ohne Kauf in seiner Währung zählt als ohne Bestand.
/// Eine Position ist die durchgehende Haltezeit eines Bestands: vom ersten Kauf, bis der Bestand wieder leer ist.
/// Nachkäufe und Teilverkäufe dazwischen gehören zu ihr, gleich welcher Verkauf welchen Kauf aufbraucht
/// (ChatGPT-Nachprüfung 23.12.2026, N2). Bleibt nach einem Verkauf nur ein Rest unter der Restschwelle, ist die
/// Position ebenfalls zu (`Restregel`). Der Verkauf, der sie so schließt, hält fest, welche Stücke als Rest blieben
/// (`Trade.rest`); ein späterer Verkauf nur aus dem Rest trägt das Merkmal `Trade.ausRest`. Damit bleibt die
/// Regelprüfung bei ihrem Urteil, was auch später mit dem Rest geschieht (vierte ChatGPT-Prüfung 24.12.2026, E2).
public enum Positionsbildung {
    /// Ab wann ein Rest nach einem Verkauf die Position nicht mehr offen hält (Tim 23.12.2026, Doc 02 Nr. 82;
    /// Zahlen in der Recherche R8): Er ist weniger wert als `wert` Einheiten der Handelswährung, bewertet zum Kurs
    /// dieses Verkaufs, und macht weniger als `anteil` am größten Bestand der Position aus. Der Anteil verhindert,
    /// dass eine zur Hälfte verkaufte Kleinstposition als geschlossen gilt. Bewertet wird ohne Umrechnung: Die
    /// Positionen hängen so nicht davon ab, ob Wechselkurse geladen sind. Ausführungen stehen immer in einer
    /// Geldwährung (`KryptoWerte.geldwaehrungen`, Wertpapiere in ihrer Handelswährung).
    public struct Restregel: Sendable, Equatable {
        public var wert: Decimal
        public var anteil: Decimal

        public init(wert: Decimal, anteil: Decimal) {
            self.wert = wert
            self.anteil = anteil
        }

        /// Unter 5 Einheiten (Mindestorder bei Binance: 5 USDT) und unter 10 % des größten Bestands.
        public static let standard = Restregel(wert: 5, anteil: Decimal(string: "0.1")!)
        /// Ohne Schwelle: Eine Position endet erst mit leerem Bestand, wie bis Kern 0.37.0.
        public static let keine = Restregel(wert: 0, anteil: 0)

        /// Ist ein Bestand von `menge` Stück zum Kurs `kurs` weniger wert als die Schwelle? Ohne Kurs (Ausbuchung
        /// zu 0) lässt sich das nicht sagen: Dann ist es kein Rest.
        func unterWert(menge: Decimal, kurs: Decimal) -> Bool { kurs > 0 && menge * kurs < wert }

        /// Ist `menge` nach einem Verkauf zum Kurs `kurs` nur noch ein Rest einer Position mit dem größten Bestand
        /// `groesster`?
        func istRest(menge: Decimal, kurs: Decimal, groesster: Decimal) -> Bool {
            unterWert(menge: menge, kurs: kurs) && menge < anteil * groesster
        }
    }

    public struct Ergebnis: Sendable, Equatable {
        /// Ein Trade je Verkauf, nach Verkaufszeit.
        public var trades: [Trade]
        /// Noch offene Käufe mit ihrer Restmenge und ihrer Position, nach Kaufzeit.
        public var offeneKaeufe: [OffenerKauf]
        /// Verkaufte Stücke ohne Kauf in den Daten, meist weil der Kauf vor dem Exportzeitraum liegt.
        /// Ohne Einstand gibt es kein Ergebnis; die App bittet um einen längeren Export.
        public var ohneBestand: [Ausfuehrung]
        /// Reste geschlossener Positionen unter der Restschwelle (`Restregel`), nach Kaufzeit. Sie liegen weiter im
        /// Bestand und gehen mit ihrem Einstand in den Verkauf ein, der sie aufbraucht, zählen aber nicht als offene
        /// Position: auch nach einem neuen Kauf nicht, sonst stünde der Rest wieder als eigener Kauf in der Liste.
        /// Für die Regeln zählen sie dann bei dem Kauf mit, der die neue Position begann
        /// (`OffenerKauf.reststuecke`). Das ist der Stand von jetzt. Was beim Schluss einer Position als Rest blieb,
        /// steht dauerhaft an dem Verkauf, der sie schloss (`Trade.rest`).
        public var reste: [Ausfuehrung] = []

        /// Noch offene Käufe mit ihrer Restmenge, nach Kaufzeit.
        public var offen: [Ausfuehrung] { offeneKaeufe.map(\.kauf) }
    }

    /// Ein noch offener Kauf und die Position, zu der er gehört.
    public struct OffenerKauf: Sendable, Equatable {
        /// Der Kauf mit seiner Restmenge.
        public var kauf: Ausfuehrung
        /// Beginn der Position: der erste Kauf, seit dem der Bestand nie leer und nie nur ein Rest unter der
        /// Restschwelle war (`Trade.positionsbeginn`).
        public var positionsbeginn: Date
        /// Symbol der Position wie bei ihren verkauften Teilen (`Trade.symbol`).
        public var symbol: String
        /// Stücke aus dem Rest der Position davor, die für die Regeln mit diesem Kauf zählen: Er hat den Bestand
        /// wieder über die Restschwelle gehoben und eine neue Position begonnen, die Reststücke tragen seitdem
        /// seine Zeit. Nach FIFO nimmt der nächste Verkauf sie zuerst, und an ihm stehen sie als Teil dieses Kaufs
        /// (`Trade.lose`). In `kauf.menge` stehen sie nicht: Die Liste der offenen Käufe zeigt weiter nur den Kauf
        /// selbst. Vorher fehlten sie der Regelprüfung, solange die Position offen war: Der größte Bestand war
        /// kleiner und mit ihm der Anteil am geplanten Risiko, und das Urteil über einen früheren Einstieg kippte,
        /// sobald die Position schloss (fünfte ChatGPT-Prüfung 24.12.2026, F5).
        public var reststuecke: Decimal = 0

        /// Stückzahl des Kaufs für die Regelprüfung: seine eigene und die der Reststücke davor.
        public var regelmenge: Decimal { kauf.menge + reststuecke }
    }

    /// Laufende Position eines Bestands: vom ersten Kauf, bis der Bestand wieder leer ist oder nur noch ein Rest
    /// unter der Restschwelle bleibt (`zu`).
    private struct Haltephase {
        var beginn: Date
        /// Name, sonst Kennung des ersten Kaufs: So heißen Trades ohne eigenen Namen und der offene Rest.
        var symbol: String
        /// Stellen der bisherigen Verkäufe in `trades`: Ein späterer Split gilt auch für ihre Stückzahl.
        var verkaeufe: [Int] = []
        /// Größter Bestand der Position in Stück; ein Split rechnet ihn um.
        var groesster: Decimal = 0
        /// Unter der Restschwelle geschlossen: Der Rest liegt noch im Bestand, die Position ist zu.
        var zu = false
    }

    private enum Ereignis {
        case split(Kapitalmassnahme), kauf(Ausfuehrung), verkauf(Ausfuehrung)

        /// Stelle in der Reihenfolge; bei gleichem Zeitpunkt erst Split, dann Kauf, dann Verkauf.
        var stelle: (zeit: Date, stufe: Int) {
            switch self {
            case .split(let m): (m.zeit, 0)
            case .kauf(let a), .verkauf(let a): a.stelle
            }
        }

        /// Sekundenbruchteil laut Quelle (`Ausfuehrung.bruchteil`); ein Split trägt keinen.
        var bruchteil: Int {
            switch self {
            case .split: 0
            case .kauf(let a), .verkauf(let a): a.bruchteil
            }
        }
    }

    /// Ende des Buchungstags einer Buchung nur mit Datum: die nächste Mitternacht in der Zone, in der das Datum
    /// gespeichert ist. Die Importer schreiben es als 00:00 UTC (Trade Republic) oder als Mitternacht deutscher Zeit
    /// (Scalable mit „00:00:00“). `nil` bei jeder anderen Zeit: Das ist eine Uhrzeit.
    /// Der Tag hängt nicht von der Zeitzone des Nutzers ab: Wer verreist, behält dieselben Trades.
    static func tagesende(_ zeit: Date) -> Date? {
        if zeit.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) == 0 {
            return zeit.addingTimeInterval(86_400)
        }
        let deutsch = Steuerorientierung.kalender(in: Steuerorientierung.deutscheZeit)
        guard deutsch.startOfDay(for: zeit) == zeit else { return nil }
        return deutsch.date(byAdding: .day, value: 1, to: zeit)
    }

    /// Ein Bestand je Kennung und Währung. Gleichgesetzte Währungen (`Referenzkurse.gleichgesetzt`, USDT wie USD)
    /// sind derselbe Bestand: ETH über ETH/USD gekauft und über ETH/USDT verkauft schließt die Position
    /// (ChatGPT-Gegenprüfung 22.12.2026, Befund 16). Krypto-Paare tragen die Gegenwährung auch in der Kennung.
    /// Fehlt die Kennung (leeres ISIN-Feld), führt der Name den Bestand: Sonst lägen alle Werte ohne Kennung in
    /// einem Bestand, und der Verkauf des einen verbrauchte den Kauf des anderen (achte ChatGPT-Prüfung
    /// 29.12.2026, I17). Das Fragezeichen davor hält den Namen von jeder echten Kennung getrennt.
    private struct Bestand: Hashable {
        var kennung: String
        var waehrung: String
        init(_ a: Ausfuehrung) {
            waehrung = Referenzkurse.code(a.waehrung)
            if a.kennung.trimmingCharacters(in: .whitespaces).isEmpty {
                kennung = "?" + a.name.trimmingCharacters(in: .whitespaces).lowercased()
            } else {
                kennung = Self.kennung(a.kennung)
            }
        }

        /// Kennung eines Paars mit gleichgesetzter Gegenwährung als die ihres Ziels: „ETH/USDT“ wird „ETH/USD“.
        static func kennung(_ kennung: String) -> String {
            for (von, nach) in Referenzkurse.gleichgesetzt where kennung.hasSuffix("/" + von) {
                return String(kennung.dropLast(von.count)) + nach
            }
            return kennung
        }
    }

    /// Bestand einer Ausführung als Text, Kennung und Währung: für den Positionsschlüssel (`Trade.bestandskennung`).
    static func bestandskennung(_ a: Ausfuehrung) -> String { "\(Bestand(a).kennung)|\(Bestand(a).waehrung)" }

    /// - Parameter rest: Restschwelle; `.keine` lässt eine Position erst mit leerem Bestand enden.
    public static func bilde(_ ausfuehrungen: [Ausfuehrung], kapitalmassnahmen: [Kapitalmassnahme] = [],
                             rest regel: Restregel = .standard) -> Ergebnis {
        let splits = kapitalmassnahmen.filter { $0.art == .split }.map { Ereignis.split($0) }
        let handel = ausfuehrungen.map { $0.seite == .buy ? Ereignis.kauf($0) : Ereignis.verkauf($0) }
        // Innerhalb einer Sekunde gilt zuerst der Bruchteil der Quelle, dann die Stufe (Kauf vor Verkauf), dann die
        // Reihenfolge der Eingabe. Nennt die Quelle keinen Bruchteil, sind alle null und es bleibt bei Stufe und
        // Eingabe wie zuvor (siebte ChatGPT-Prüfung 28.12.2026, HÜ1).
        let ereignisse = (splits + handel).enumerated()
            .map { (stelle: $0.element.stelle, bruchteil: $0.element.bruchteil, offset: $0.offset, ereignis: $0.element) }
            .sorted {
                ($0.stelle.zeit, $0.bruchteil, $0.stelle.stufe, $0.offset)
                    < ($1.stelle.zeit, $1.bruchteil, $1.stelle.stufe, $1.offset)
            }
            .map(\.ereignis)
        // Gebuchter Betrag je Kauf: Ein Los trägt davon seinen Anteil (`Einstiegslos.buchungen`).
        let gebucht = Dictionary(ausfuehrungen.filter { $0.seite == .buy }.map { ($0.id, $0.betrag) }, uniquingKeysWith: +)
        var bestand: [Bestand: [Ausfuehrung]] = [:]
        // Je Bestand: So viele der ältesten Käufe sind Rest einer unter der Schwelle geschlossenen Position.
        var restlose: [Bestand: Int] = [:]
        var phasen: [Bestand: Haltephase] = [:]
        var trades: [Trade] = []
        var ohneBestand: [Ausfuehrung] = []
        for ereignis in ereignisse {
            switch ereignis {
            case .split(let m):
                // Der Split gilt für alle Käufe der Kennung, gleich in welcher Währung. Die Bestände stehen in
                // fester Folge (nach Währung): Wer den Ausgleich der Rundung trägt, hängt so nicht am Zufall.
                let kennung = Bestand.kennung(m.kennung)
                let schluessel = bestand.keys.filter { $0.kennung == kennung }.sorted { $0.waehrung < $1.waehrung }
                let vorher = schluessel.map { bestand[$0] ?? [] }
                for (s, kaeufe) in zip(schluessel, teile(vorher, zusatz: m.menge)) {
                    restlose[s] = kaeufe.prefix(restlose[s] ?? 0).filter { $0.menge > 0 }.count
                    bestand[s] = ohneNullstuecke(kaeufe)
                }
                // Die schon verkauften Teile der laufenden Positionen zählen ab jetzt in neuen Stücken (N6).
                if let faktor = splitfaktor(vorher.flatMap { $0 }, zusatz: m.menge), faktor > 0 {
                    for i in schluessel.flatMap({ phasen[$0]?.verkaeufe ?? [] }) {
                        trades[i].splitfaktor = (trades[i].splitfaktor ?? 1) * faktor
                    }
                    for s in schluessel { phasen[s]?.groesster *= faktor }
                }
                // Die Buchung nahm alle Stücke: Die Position ist zu, der nächste Kauf beginnt eine neue.
                for s in schluessel where bestand[s]?.isEmpty == true { phasen[s] = nil }
            case .kauf(let a):
                let s = Bestand(a)
                kaufe(a, in: &bestand[s, default: []], phase: &phasen[s], reste: &restlose[s, default: 0], regel: regel)
            case .verkauf(let a):
                let s = Bestand(a)
                var rest = a.menge
                var lose: [(kauf: Ausfuehrung, menge: Decimal)] = []
                var kaeufe = bestand[s] ?? []
                while rest > 0, let kauf = kaeufe.first {
                    let menge = min(rest, kauf.menge)
                    lose.append((kauf: kauf, menge: menge))
                    rest -= menge
                    if menge == kauf.menge { kaeufe.removeFirst() } else { kaeufe[0] = anteil(kauf, kauf.menge - menge) }
                }
                // Der Verkauf braucht die ältesten Käufe zuerst auf, also zuerst die Reste.
                restlose[s] = max(0, (restlose[s] ?? 0) - ((bestand[s]?.count ?? 0) - kaeufe.count))
                bestand[s] = kaeufe
                var verkauft: Int?
                if rest < a.menge {
                    let verkauf = rest == 0 ? a : anteil(a, a.menge - rest)
                    trades.append(trade(verkauf: verkauf, lose: lose, phase: phasen[s], gebucht: gebucht))
                    phasen[s]?.verkaeufe.append(trades.count - 1)
                    verkauft = trades.count - 1
                }
                // Bestand leer: Die Position ist zu, der nächste Kauf beginnt eine neue.
                if kaeufe.isEmpty {
                    phasen[s] = nil
                } else if let phase = phasen[s], !phase.zu, a.menge > 0,
                          regel.istRest(menge: kaeufe.map(\.menge).reduce(0, +), kurs: a.betrag / a.menge,
                                        groesster: phase.groesster) {
                    // Nur noch ein Rest unter der Schwelle: Die Position ist zu, der Rest bleibt im Bestand liegen.
                    // Welche Stücke es sind, steht ab jetzt an diesem Verkauf und ändert sich nicht mehr (E2).
                    phasen[s]?.zu = true
                    restlose[s] = kaeufe.count
                    if let verkauft {
                        trades[verkauft].rest = einstiegslose(kaeufe, imTrade: trades[verkauft].nurDatum, gebucht: gebucht)
                    }
                }
                if rest > 0 { ohneBestand.append(anteil(a, rest)) }
            }
        }
        let offen = bestand.flatMap { s, kaeufe -> [OffenerKauf] in
            let anzahlReste = restlose[s] ?? 0
            // Läuft über dem Rest eine neue Position, gehören die Reststücke für die Regeln zu dem Kauf, der sie
            // begann: Er steht gleich hinter ihnen (`kaufe`), und ein Verkauf braucht sie vor ihm auf.
            let reststuecke = phasen[s]?.zu == false ? kaeufe.prefix(anzahlReste).map(\.menge).reduce(0, +) : 0
            return kaeufe.dropFirst(anzahlReste).enumerated().map { stelle, kauf in
                OffenerKauf(kauf: kauf, positionsbeginn: phasen[s]?.beginn ?? kauf.zeit,
                            symbol: kauf.name.isEmpty ? phasen[s]?.symbol ?? kauf.kennung : kauf.name,
                            reststuecke: stelle == 0 ? reststuecke : 0)
            }
        }.sorted { ($0.kauf.zeit, $0.kauf.bruchteil, $0.kauf.id) < ($1.kauf.zeit, $1.kauf.bruchteil, $1.kauf.id) }
        let reste = bestand.flatMap { s, kaeufe in kaeufe.prefix(restlose[s] ?? 0) }
            .sorted { ($0.zeit, $0.id) < ($1.zeit, $1.id) }
        return Ergebnis(trades: trades, offeneKaeufe: offen, ohneBestand: ohneBestand, reste: reste)
    }

    /// Bucht den Kauf `a` in seinen Bestand: Er beginnt eine Position, läuft in der offenen mit oder bleibt beim Rest
    /// einer geschlossenen. `reste` zählt die ältesten Käufe, die Rest sind.
    private static func kaufe(_ a: Ausfuehrung, in kaeufe: inout [Ausfuehrung], phase: inout Haltephase?,
                              reste: inout Int, regel: Restregel) {
        let neu = Haltephase(beginn: a.zeit, symbol: a.name.isEmpty ? a.kennung : a.name)
        var kauf = a
        if kaeufe.isEmpty {
            phase = neu
        } else if phase?.zu == true, let letzter = kaeufe.last, bleibtRest(kaeufe, mit: a, regel: regel) {
            // Kleine Gutschrift auf den Rest: Die Position bleibt zu. Die Gutschrift gehört zum Rest und trägt seine
            // Kaufzeit; sonst wäre sie beim Verkauf des Rests nachträglich ein Einstieg in die geschlossene Position.
            reste = kaeufe.count + 1
            kauf = alsKauf(kauf, wie: letzter)
        } else if phase?.zu == true {
            // Der Kauf hebt den Bestand wieder über die Schwelle: Hier beginnt eine neue Position. Der Rest bleibt
            // Rest und trägt ab jetzt die Zeit dieses Kaufs; sein Einstand bleibt. Sonst trüge der Verkauf, der ihn
            // aufbraucht, die Kaufzeit der alten Position und zählte als Teil von ihr.
            phase = neu
            kaeufe = kaeufe.map { alsKauf($0, wie: a) }
        }
        kaeufe.append(kauf)
        let bisher = phase?.groesster ?? 0
        phase?.groesster = max(bisher, kaeufe.map(\.menge).reduce(0, +))
    }

    /// `a` als Teil des Kaufs `b`: mit dessen Zeit und Genauigkeit und mit dessen Art (Sparplan, Gutschrift). Stück
    /// und Einstand bleiben. Ein Rest, den eine Sparplan-Ausführung über die Schwelle hebt, ist so kein Einstieg an
    /// ihrem Tag, und eine kleine Gutschrift auf den Rest eines gewöhnlichen Kaufs bleibt Teil dieses Kaufs (Doc 02
    /// Nr. 88).
    private static func alsKauf(_ a: Ausfuehrung, wie b: Ausfuehrung) -> Ausfuehrung {
        var teil = a
        teil.zeit = b.zeit
        teil.nurDatum = b.nurDatum
        teil.sparplan = b.sparplan
        teil.ertrag = b.ertrag
        return teil
    }

    /// Bleibt der Bestand einer unter der Restschwelle geschlossenen Position mit dem Kauf `a` ein Rest? Bewertet
    /// zum Kurs dieses Kaufs. Kleine Gutschriften (Staking) öffnen die Position so nicht neu. Ein Kauf ohne Kurs
    /// lässt sich nicht bewerten und beginnt eine neue Position.
    private static func bleibtRest(_ bestand: [Ausfuehrung], mit a: Ausfuehrung, regel: Restregel) -> Bool {
        let kurs = a.menge > 0 ? max(-a.betrag / a.menge, a.preis) : a.preis
        return regel.unterWert(menge: bestand.map(\.menge).reduce(0, +) + a.menge, kurs: kurs)
    }

    /// Ausführung mit kleinerer Menge; Betrag, Gebühr und Steuer im gleichen Verhältnis.
    static func anteil(_ a: Ausfuehrung, _ menge: Decimal) -> Ausfuehrung {
        var teil = a
        let faktor = menge / a.menge
        teil.menge = menge
        teil.betrag = a.betrag * faktor
        teil.gebuehr = a.gebuehr * faktor
        teil.steuer = a.steuer * faktor
        return teil
    }

    private static func trade(verkauf v: Ausfuehrung, lose: [(kauf: Ausfuehrung, menge: Decimal)],
                              phase: Haltephase?, gebucht: [String: Decimal]) -> Trade {
        let anteile = lose.map { anteil($0.kauf, $0.menge) }
        let einstand = anteile.map(\.betrag).reduce(0, +)
        let art = v.produktart != .unbekannt ? v.produktart : anteile.first?.produktart ?? .unbekannt
        // Hebelprodukt: Symbol bleibt der volle Name, damit jeder Schein eine eigene Position ist
        // (nötig für Fehlermuster wie Verbilligen); Basiswert und Markterwartung kommen dazu.
        let hebel = Hebelprodukt.erkenne(v.name)
        // Ohne Namen heißt der Trade wie der erste Kauf seiner Position: Nach Käufen über ETH/USD und ETH/USDT
        // gehören alle Verkäufe und der offene Rest (`OffenerKauf.symbol`) so zur selben Position.
        let ohneNamen = phase?.symbol ?? anteile.first.map { $0.name.isEmpty ? $0.kennung : $0.name } ?? v.kennung
        var trade = Trade(id: v.id, symbol: v.name.isEmpty ? ohneNamen : v.name, side: .buy, lots: v.menge,
                          openTime: anteile.map(\.zeit).min() ?? v.zeit, closeTime: v.zeit,
                          openPrice: -einstand / v.menge, closePrice: v.betrag / v.menge,
                          commission: anteile.map(\.gebuehr).reduce(0, +) + v.gebuehr,
                          profit: v.betrag + einstand,
                          taxes: anteile.map(\.steuer).reduce(0, +) + v.steuer,
                          produktart: art == .unbekannt && hebel != nil ? .derivat : art,
                          nurDatum: v.nurDatum || anteile.contains(where: \.nurDatum), waehrung: v.waehrung,
                          basiswert: hebel?.basiswert, markterwartung: hebel?.markterwartung)
        // Der Trade gilt als „nur Datum“, sobald eine Buchung dahinter keine Uhrzeit hat. Für die Regelprüfung
        // bleibt ein Verkauf mit Uhrzeit zeitgenau, ebenso jeder Kauf mit Uhrzeit (D7).
        if trade.nurDatum, !v.nurDatum { trade.schlussNurDatum = false }
        // Ein Stück bewegt das Ergebnis um einen Kurspunkt: Das Risiko aus dem Stop ist damit auch dann bekannt,
        // wenn der Verkauf genau auf dem Einstand liegt (ChatGPT-Gegenprüfung 22.12.2026, Befund 04).
        trade.wertJePunkt = v.menge
        // Nur wenn die Position vor dem ersten Kauf dieses Verkaufs begann (Nachkauf, späterer Teilverkauf).
        if let phase, phase.beginn != trade.openTime { trade.positionsbeginn = phase.beginn }
        // Die Position war schon unter der Restschwelle zu: Dieser Verkauf nimmt nur aus ihrem Rest.
        if phase?.zu == true { trade.ausRest = true }
        // Der Name trennt zwei Wertpapiere nicht: je Bestand eine Position (siebte ChatGPT-Prüfung 28.12.2026, H5).
        trade.bestandskennung = bestandskennung(v)
        trade.lose = einstiegslose(anteile, imTrade: trade.nurDatum, gebucht: gebucht)
        return trade
    }

    /// Die Käufe hinter `stuecke`: je Kauf (Zeit, Genauigkeit, Art) die Stückzahl und der Einstand je Stück. So
    /// stehen sie am Trade, für die Stücke, die ein Verkauf nahm (`Trade.lose`), und für die, die nach ihm als Rest
    /// blieben (`Trade.rest`). Ein Kauf nur mit Datum und einer mit Uhrzeit zur selben Zeit bleiben zwei Käufe,
    /// ebenso eine Sparplan-Ausführung oder Gutschrift neben einem gewöhnlichen Kauf: Nur der gewöhnliche ist ein
    /// Einstieg.
    ///
    /// Jedes Los trägt, wie viele gebuchte Kaufbeträge anteilig hinter seinem Einstand stehen
    /// (`Einstiegslos.buchungen`): der Betrag seiner Stücke durch den gebuchten Betrag ihres Kaufs. Der Betrag teilt
    /// sich mit den Stücken und bleibt bei einem Split, wie er ist; der Anteil hängt so nicht daran, wie die Verkäufe
    /// den Kauf später unter sich aufteilen. Fällt ein Kauf bei einer Zusammenlegung auf null Stück, trägt ein anderer
    /// seinen Betrag (`ohneNullstuecke`) und mit ihm dessen Anteil im Verhältnis der Beträge: eine Näherung.
    /// - Parameters:
    ///   - nurDatum: `Trade.nurDatum` des Trades, an dem die Käufe stehen.
    ///   - gebucht: gebuchter Betrag je Kauf nach `Ausfuehrung.id`.
    private static func einstiegslose(_ stuecke: [Ausfuehrung], imTrade nurDatum: Bool,
                                      gebucht: [String: Decimal]) -> [Einstiegslos] {
        var jeKauf: [Kaufstelle: (menge: Decimal, einstand: Decimal, buchungen: Decimal)] = [:]
        for teil in stuecke {
            let stelle = Kaufstelle(zeit: teil.zeit, nurDatum: teil.nurDatum, automatisch: teil.automatisch)
            let bisher = jeKauf[stelle] ?? (menge: 0, einstand: 0, buchungen: 0)
            // Ohne gebuchten Betrag (Gutschrift zu 0) gibt es nichts, was gerundet sein könnte.
            let ganz = gebucht[teil.id] ?? 0
            jeKauf[stelle] = (menge: bisher.menge + teil.menge, einstand: bisher.einstand - teil.betrag,
                              buchungen: bisher.buchungen + (ganz != 0 ? teil.betrag / ganz : 0))
        }
        let nachZeit = jeKauf.sorted { ($0.key.zeit, $0.key.stufe) < ($1.key.zeit, $1.key.stufe) }
        return nachZeit.map { stelle, kauf in
            // Die Genauigkeit steht nur dabei, wo die Regel ohne Angabe (`Trade.ohneUhrzeit`) nicht stimmt.
            let nachRegel = Trade.ohneUhrzeit(stelle.zeit, imTrade: nurDatum)
            return Einstiegslos(zeit: stelle.zeit, menge: kauf.menge,
                                preis: kauf.menge > 0 ? kauf.einstand / kauf.menge : nil,
                                nurDatum: stelle.nurDatum == nachRegel ? nil : stelle.nurDatum,
                                automatisch: stelle.automatisch ? true : nil,
                                buchungen: kauf.buchungen == 1 ? nil : kauf.buchungen)
        }
    }

    /// Ein Kauf hinter einem Trade: seine Zeit, ob sie nur ein Datum ist und ob er ohne eigene Entscheidung kam
    /// (`Ausfuehrung.automatisch`).
    private struct Kaufstelle: Hashable {
        var zeit: Date
        var nurDatum: Bool
        var automatisch: Bool

        var stufe: Int { Einstiegslos.stufe(nurDatum: nurDatum, automatisch: automatisch) }
    }
}

extension Ausfuehrung {
    /// Stelle in der Reihenfolge für den Bestandsabgleich (FIFO): Zeitpunkt und Stufe bei gleichem Zeitpunkt (Kauf
    /// vor Verkauf). Ein Verkauf nur mit Datum zählt am Ende seines Buchungstags (`Positionsbildung.tagesende`): Am
    /// selben Tag zählt so der Kauf vor dem Verkauf, auch ein Kauf mit Uhrzeit. Vorher stand der Verkauf auf 00:00
    /// UTC vor dem Kauf um 09:00, fand keinen Bestand und ergab keinen Trade (ChatGPT-Prüfung 23.12.2026, D3). Er
    /// bleibt vor allem, was am Folgetag beginnt (Stufe −1): Sonst nähme er sich die Käufe des nächsten Tags.
    /// Käufe bleiben an ihrer Zeit; ein Kauf nur mit Datum steht damit am Beginn seines Buchungstags.
    var stelle: (zeit: Date, stufe: Int) {
        guard nurDatum, seite == .sell, let ende = Positionsbildung.tagesende(zeit) else {
            return (zeit, seite == .buy ? 1 : 2)
        }
        return (ende, -1)
    }
}
