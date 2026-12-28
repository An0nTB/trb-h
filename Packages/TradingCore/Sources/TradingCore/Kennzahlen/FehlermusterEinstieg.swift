import Foundation

/// Die Muster, die einen Einstieg beurteilen: „Revanche“, „Verbilligen“ und „Größe nach Gewinnserie“. Sie sehen
/// jeden Trade des Kontos wie die Regelprüfung (`Regelposition.Teil`): mit seinen Käufen und seinem Schluss im
/// Kalender des Nutzers und mit der Genauigkeit je Kauf und je Schluss (vierte ChatGPT-Prüfung 24.12.2026):
/// - E9: Ob eine Uhrzeit bekannt ist, sagt der Kauf zur Eröffnung und der Schluss, nicht der ganze Trade
///   (`Trade.nurDatum` gilt, sobald eine Seite nur ein Datum trägt). Vorher fiel ein Verlust mit Uhrzeit am Schluss
///   heraus, wenn sein Kauf nur ein Datum hatte, und ein Einstieg mit Uhrzeit, wenn sein Verkauf nur ein Datum hatte.
/// - E10: Ein Verkauf nur mit Datum steht für die eigene Position am Ende seines Buchungstags, für andere
///   Positionen an dessen Beginn im Kalender des Nutzers (`Regelposition.Teil.offen`). Vorher verglich die App die
///   gespeicherte Zeit 00:00 UTC und die Erweiterung die gerückte; beide nannten verschiedene Treffer.
/// - E11: Kurse werden nur in einer Währung verglichen. ETH gegen Dollar und ETH gegen Euro heißen beide „ETH“.
/// - E2: Ein Verkauf nur aus dem Rest (`Trade.ausRest`) ist kein Einstieg und keine offene erste Position.
/// „Verbilligen“ beurteilt seit Kern 0.66.0 jeden Kauf aus eigener Entscheidung, nicht nur die Eröffnung eines Trades
/// (Tim 27.12.2026, Doc 02 Nr. 106), gegen den Durchschnitt des Bestands (Tim 28.12.2026, Doc 02 Nr. 119).
extension Fehlermuster {
    struct Einstiege {
        /// Ein Trade des Kontos mit dem, was die Muster zum Einstieg von ihm brauchen.
        struct Sicht {
            var trade: Trade
            /// Käufe und Schluss im Kalender des Nutzers.
            var teil: Regelposition.Teil
            var position: String
            /// Währung seiner Kurse (`Referenzkurse.code`, USDT wie USD); `nil`, wenn sie nicht bekannt ist.
            var kurswaehrung: String?
            /// Erster Kauf im Kalender des Nutzers, bei Tickets und Hand-Trades die Eröffnung. Nur ein Datum trägt
            /// sie, wenn dieser Kauf nur ein Datum trägt. Derselbe Kauf entscheidet, ob der Einstieg ein eigener
            /// ist (`Regelposition.Teil.automatischEroeffnet`).
            var eroeffnung: Regelposition.Kaufstelle { teil.beginn }

            /// Der Kauf aus eigener Entscheidung an `stelle`, soweit er hinter diesem Trade steht; `nil`, wenn dort
            /// keiner steht. Ohne Einstand je Kauf (Ticket, Hand-Trade, Datei einer App vor 0.36.0) steht für die
            /// Eröffnung der Einstiegskurs des Trades; ein späterer Kauf lässt sich dann nicht beurteilen (`nil`).
            func kauf(an stelle: Regelposition.Kaufstelle) -> Posten? {
                let kaeufe = teil.lose.filter { Regelposition.Teil.stelle($0) == stelle && $0.automatisch != true }
                guard teil.lose.isEmpty || !kaeufe.isEmpty else { return nil }
                if let posten = Posten(kaeufe, faktor: trade.splitfaktor) { return posten }
                guard stelle == teil.beginn else { return nil }
                let stueck = kaeufe.isEmpty ? trade.lots : kaeufe.map(\.menge).reduce(0, +)
                return Posten(kurs: trade.openPrice, stueck: stueck, faktor: trade.splitfaktor)
            }

            /// Was vor `stelle` zu diesem Trade gekauft war: sein Teil des Bestands, auf den ein Kauf an `stelle`
            /// traf. Sparplan-Ausführungen und Stücke im Rest zählen mit, sie liegen im Bestand wie jedes andere
            /// Stück. `nil` ohne Kauf davor. Ohne Einstand je Kauf steht der Einstiegskurs des Trades.
            func bestand(vor stelle: Regelposition.Kaufstelle) -> Posten? {
                guard teil.beginn < stelle else { return nil }
                let kaeufe = teil.lose.filter { Regelposition.Teil.stelle($0) < stelle }
                if let posten = Posten(kaeufe, faktor: trade.splitfaktor) { return posten }
                let stueck = kaeufe.isEmpty ? trade.lots : kaeufe.map(\.menge).reduce(0, +)
                return Posten(kurs: trade.openPrice, stueck: stueck, faktor: trade.splitfaktor)
            }
        }

        /// Stücke mit ihrem Einstand: ein Kauf oder der Bestand, auf den er traf, soweit er hinter einem Trade steht.
        struct Posten: Equatable {
            /// Stückzahl in den Stücken zur Zeit des Verkaufs hinter dem Trade.
            var stueck: Decimal
            /// Summe der Einstände dieser Stücke.
            var einstand: Decimal
            /// So viele gebuchte Kaufbeträge stehen anteilig hinter dem Einstand (`Einstiegslos.buchungen`): Jeder
            /// kann um einen halben Cent gerundet sein (`centrundung`). Ein Kauf, den mehrere Verkäufe unter sich
            /// teilen, steht mit seinen Anteilen hinter mehreren Posten; zusammen ergeben sie einen. Null bei einem
            /// Kurs laut Ticket, Hand-Trade oder Datei ohne Einstand je Kauf: Er ist nicht gerundet.
            var buchungen: Decimal
            /// `Trade.splitfaktor` des Trades: die Splits nach seinem Verkauf, solange die Position gehalten wurde.
            /// `nil` ohne Split und beim Vergleich mit einer anderen Position (`roh`).
            var faktor: Decimal?

            /// Derselbe Posten ohne Aussage über Splits: Der Split eines anderen Bestands gleichen Namens sagt
            /// nichts über die eigenen Stücke.
            var roh: Posten { Posten(stueck: stueck, einstand: einstand, buchungen: buchungen, faktor: nil) }
        }

        /// Geprüfte Trades nach Eröffnung im Kalender des Nutzers, an derselben Stelle nach ID. So stehen sie in
        /// den Befunden. Die Stelle hängt nicht davon ab, ob die Erweiterung ein Datum schon gerückt hat.
        var nachEroeffnung: [Trade]
        /// Davon die mit einem Einstieg aus eigener Entscheidung. Sparplan-Ausführungen und Gutschriften sind keine
        /// (Tim 23.12.2026, Doc 02 Nr. 88), ein Verkauf nur aus dem Rest auch nicht: Sein Einstieg steht an dem
        /// Verkauf, der die Position schloss (`Trade.kaufzeitenMitRest`).
        var eigene: [Trade]
        /// Geprüfte Trades mit einem Kauf aus eigener Entscheidung, auch einem Nachkauf hinter einer
        /// Sparplan-Ausführung oder Gutschrift (`Regelposition.Teil.eigeneKaeufe`), ohne die Verkäufe nur aus dem
        /// Rest. Aus ihnen kommt „Verbilligen“; sie sind seine Stichprobe.
        var mitEigenemKauf: [Trade]
        private var sicht: [String: Sicht] = [:]
        /// Alle Trades des Kontos nach Schluss im Kalender des Nutzers (`Trade.nachSchluss`).
        private var konto: [Trade]
        private var kalender: Calendar

        /// - Parameters:
        ///   - konto: alle Trades des Kontos samt der geprüften (`Fehlermuster.mitGeprueften`). Steht ein Trade
        ///     zweimal darin, gilt die erste Fassung.
        ///   - kontowaehrung: Währung der Trades ohne eigene Angabe; `nil`: nicht bekannt.
        init(_ trades: [Trade], konto: [Trade], kontowaehrung: String?, kalender: Calendar) {
            self.kalender = kalender
            self.konto = Trade.nachSchluss(konto, kalender: kalender)
            var sicht: [String: Sicht] = [:]
            for t in konto where sicht[t.id] == nil {
                // Nach dem Angleich bleiben die Kurse in ihrer Währung (`Trade.kurswaehrung`).
                let waehrung = t.kurswaehrung ?? t.waehrung ?? kontowaehrung
                sicht[t.id] = Sicht(trade: t, teil: Regelposition.Teil(t, ohneBetrag: true, kalender: kalender),
                                    position: t.positionsschluessel, kurswaehrung: waehrung.map(Referenzkurse.code))
            }
            self.sicht = sicht
            nachEroeffnung = trades
                .map { (stelle: sicht[$0.id]?.eroeffnung ?? Regelposition.Kaufstelle($0.openTime), trade: $0) }
                .sorted { ($0.stelle, $0.trade.id) < ($1.stelle, $1.trade.id) }
                .map(\.trade)
            eigene = nachEroeffnung.filter { sicht[$0.id]?.teil.automatischEroeffnet != true && $0.ausRest != true }
            mitEigenemKauf = nachEroeffnung.filter { sicht[$0.id]?.teil.eigeneKaeufe.isEmpty != true && $0.ausRest != true }
        }

        /// Einstiege mit Uhrzeit: Nur für sie ist ein Abstand in Minuten bekannt.
        var mitUhrzeit: [Trade] { eigene.filter { sicht[$0.id]?.eroeffnung.nurDatum == false } }

        /// Revanche: höchstens `revancheMinuten` nach einem Verlust eröffnet und größer als üblich. Der Verlust
        /// braucht eine Uhrzeit am Schluss, der Einstieg eine am Kauf. Ein Verlust aus einem Restverkauf zählt wie
        /// jeder andere Schluss.
        /// - Parameter ueblich: Median der Größe je Messart (`Fehlermuster.misstEinsatz`).
        func revanche(_ s: Schwellen, ueblich: [Bool: Decimal]) -> [Trade] {
            mitUhrzeit.filter { t in
                guard let m = ueblich[Fehlermuster.misstEinsatz(t)], Fehlermuster.groessenmass(t) > m,
                      let beginn = sicht[t.id]?.eroeffnung.zeit else { return false }
                return konto.contains { v in
                    v.outcome == .loss && !v.schlussOhneUhrzeit && v.id != t.id && v.closeTime <= beginn
                        && beginn.timeIntervalSince(v.closeTime) <= s.revancheMinuten * 60
                }
            }
        }

        /// Verbilligen: Kauf in gleicher Richtung zu schlechterem Kurs als der Einstand dessen, was schon gekauft
        /// und noch offen war. Beurteilt wird jeder Kauf aus eigener Entscheidung (`mitEigenemKauf`), auch der
        /// spätere Kauf, der mit dem ersten zusammen verkauft wird (Tim 27.12.2026, Doc 02 Nr. 106). Vorher zählte
        /// nur die Eröffnung eines Trades: Kauf zu 100, Nachkauf zu 90, beide in einem Verkauf, blieb ohne Treffer.
        /// Gemeldet wird jeder geprüfte Trade, hinter dem ein solcher Kauf steht.
        ///
        /// In der eigenen Position steht der Kauf als Ganzes gegen den Durchschnitt des Bestands, auf den er traf:
        /// alle Stücke der Position, die vor ihm gekauft und bei ihm noch nicht verkauft waren, nach Stückzahl
        /// gemittelt (Tim 28.12.2026, Doc 02 Nr. 119). Wie die Verkäufe die Käufe später unter sich aufteilen, ändert
        /// daran nichts. Vorher stand der Kauf gegen jeden Trade der Position einzeln: Käufe zu 100 und 120, Nachkauf
        /// zu 110 (Durchschnitt 110) waren in einem Verkauf kein Treffer, in drei Verkäufen einer.
        /// Eine andere Position gleichen Namens (ein weiteres Ticket, ein zweiter Bestand) wird wie bisher je Trade
        /// verglichen: Jedes Ticket ist eine eigene erste Position.
        ///
        /// Beide Kurse stehen in derselben Währung. Ist eine nicht bekannt (Trade ohne Angabe, Kontowährung nicht
        /// übergeben), gilt sie nur neben einem Trade, dem sie ebenso fehlt: im Zweifel kein Treffer.
        /// Was nach dem Kauf dazukam, zählt auf keiner Seite (fünfte ChatGPT-Prüfung 24.12.2026, F3): Der Kurs eines
        /// Kaufs ist sein eigener Einstand, und im Bestand liegt nur, was vor ihm gekauft war. Sparplan-Ausführungen
        /// und Gutschriften werden nicht beurteilt, liegen aber im Bestand.
        /// Ohne Einstand je Kauf (Ticket, Hand-Trade, Datei einer App vor 0.36.0) steht auf der jeweiligen Seite der
        /// Einstiegskurs des Trades (`Sicht.kauf`, `Sicht.bestand`).
        /// Innerhalb einer Position gelten beide Kurse für Stücke derselben Größe (`schlechter`): Liegt ein Split
        /// zwischen den Verkäufen, stehen die Käufe des früheren Trades in alten, die des späteren in neuen Stücken.
        func verbilligt() -> [Trade] {
            // Feste Reihenfolge: Die Summen über einen Bestand hängen so nicht an der Reihenfolge eines Dictionary.
            let bestand = sicht.values.filter { $0.trade.ausRest != true }
                .sorted { ($0.teil.beginn, $0.trade.id) < ($1.teil.beginn, $1.trade.id) }
            let jeName = Dictionary(grouping: bestand) { $0.trade.symbol }
            let jePosition = Dictionary(grouping: bestand) { $0.position }
            // Das Urteil über einen Kauf gegen den Bestand seiner Position gilt für jeden Trade, hinter dem er steht:
            // einmal je Position und Stelle gerechnet, nicht je Trade. Eine Position, die über viele Verkäufe nie
            // glatt wird, kostete sonst das Quadrat ihrer Trades.
            struct Stelle: Hashable {
                var position: String
                var waehrung: String?
                var kauf: Regelposition.Kaufstelle
            }
            var gemerkt: [Stelle: Bool] = [:]
            return mitEigenemKauf.filter { trade in
                guard let t = sicht[trade.id] else { return false }
                let neben = jeName[trade.symbol] ?? []
                return t.teil.eigeneKaeufe.contains { stelle in
                    let schluessel = Stelle(position: t.position, waehrung: t.kurswaehrung, kauf: stelle)
                    if gemerkt[schluessel] == nil {
                        let position = (jePosition[t.position] ?? []).filter { $0.kurswaehrung == t.kurswaehrung }
                        gemerkt[schluessel] = Self.unterEigenemBestand(seite: t.trade.side, an: stelle, position: position)
                    }
                    return gemerkt[schluessel] == true || Self.unterAndererPosition(t, an: stelle, neben: neben)
                }
            }
        }

        /// Liegt der Kauf an `stelle` unter dem Einstand des Bestands seiner eigenen Position? Der Kauf mit allen
        /// Stücken, auch denen hinter anderen Verkäufen: So hängt das Urteil nicht daran, wie klein der Teil ist,
        /// den ein Verkauf von ihm nimmt. Offen ist ein Teil auch, wenn er zur selben Zeit oder nur mit Datum am
        /// selben Tag schließt (`Regelposition.Teil.offen`).
        /// - Parameter position: die Trades der Position in der Währung des Kaufs.
        private static func unterEigenemBestand(seite: Side, an stelle: Regelposition.Kaufstelle,
                                                position: [Sicht]) -> Bool {
            // Ein Trade, hinter dem ein Kauf an `stelle` steht, ist dort auch offen.
            let offen = position.filter { $0.teil.offen(bei: stelle, eigene: true) }
            return schlechter(offen.compactMap { $0.kauf(an: stelle) }, als: offen.compactMap { $0.bestand(vor: stelle) },
                              seite: seite)
        }

        /// Liegt der Kauf an `stelle` unter dem Einstand einer anderen, noch offenen Position gleichen Namens,
        /// gleicher Richtung und Währung? Je Trade und ohne Blick auf Splits (`Posten.roh`).
        /// - Parameter neben: die Trades des Kontos mit demselben Namen.
        private static func unterAndererPosition(_ t: Sicht, an stelle: Regelposition.Kaufstelle,
                                                 neben: [Sicht]) -> Bool {
            guard let kauf = t.kauf(an: stelle)?.roh else { return false }
            return neben.contains { e in
                guard e.teil.beginn < stelle, e.teil.offen(bei: stelle, eigene: false), e.trade.side == t.trade.side,
                      e.kurswaehrung == t.kurswaehrung, e.position != t.position,
                      let erster = e.bestand(vor: stelle)?.roh else { return false }
                return schlechter([kauf], als: [erster], seite: t.trade.side)
            }
        }

        /// Ab diesem Anteil am Kurs ist ein Unterschied einer: ein Hundertmillionstel. Darunter liegt nur, was die
        /// Rechnung selbst erzeugt (`schlechter`); zwei echte Kurse liegen mindestens einen Tick auseinander.
        static let kursgleich = Decimal(sign: .plus, exponent: -8, significand: 1)

        /// Ein halber Cent: So weit kann ein gebuchter Kaufbetrag von Stückzahl mal Kurs abweichen, wenn der Broker
        /// ihn auf ganze Cent rundet. Der Kurs eines Kaufs ist sein Betrag durch seine Stückzahl; bei Bruchstücken
        /// steht derselbe Börsenkurs deshalb mit verschiedenen Kursen da: 0,7 Stück zu 117,01 kosten 81,91
        /// (117,0143 je Stück), 0,3 Stück 35,10 (117,00). Solche Kurse gelten als gleich (Tim 28.12.2026, Doc 02
        /// Nr. 114). In Währungen ohne Cent und bei Börsen mit feineren Beträgen ist das Maß nur eine Näherung.
        static let centrundung = Decimal(sign: .plus, exponent: -3, significand: 5)

        /// Ist der Kurs des Kaufs schlechter als der Einstand des Bestands: beim Kauf tiefer, beim Verkauf höher?
        /// Beide Seiten sind Posten, nach Stückzahl gemittelt.
        ///
        /// Die Käufe eines Trades stehen in den Stücken zur Zeit seines Verkaufs. `Trade.splitfaktor` trägt die
        /// Splits danach, solange die Position gehalten wurde: Stückzahl mal Faktor ist die Stückzahl von heute.
        /// Bei gleichem Faktor (ohne Split der Regelfall) stehen alle Posten schon in gleichen Stücken und bleiben,
        /// wie sie sind; ein Faktor ohne Aussage (null) lässt den Vergleich ebenso roh.
        /// Vorher wurde immer roh verglichen: K1 zu 100, K2 zu 110, K1 verkauft, Split 1 zu 2, dann der Verkauf der
        /// zwei neuen Stücke. Der Nachkauf stand mit 55 gegen 100 und galt als billiger, obwohl er in gleichen
        /// Stücken 55 gegen 50 kostete (sechste ChatGPT-Prüfung 27.12.2026, G5). Bei einer Zusammenlegung fehlte
        /// umgekehrt ein echter Treffer.
        ///
        /// Schlechter ist der Kurs erst ab zwei Abständen:
        /// - `kursgleich` des Kurses, das Rauschen der Rechnung: Nach einem Teilverkauf trägt der Rest einen Anteil
        ///   wie ein Drittel, das keine endliche Dezimalzahl ist, und nach einem Split ist die Stückzahl auf zehn
        ///   Stellen gerundet. Ohne die Schwelle galt ein Nachkauf zum selben Kurs als billiger, auch ohne Split:
        ///   zwei Käufe zu je drei Stück zu 100, fünf verkauft, dann das letzte (Durchsicht 27.12.2026).
        /// - dem, was die Rundung der Kaufbeträge ausmachen kann: je gebuchtem Kauf ein halber Cent (`centrundung`),
        ///   geteilt durch die Stückzahl seiner Seite. Steht von einem Kauf nur ein Teil auf einer Seite, trägt er
        ///   nur diesen Anteil an seinem halben Cent (`Posten.buchungen`): Zehn Stück zu 100,00, von denen noch ein
        ///   Zehntel im Bestand liegt, sind auf ein Zwanzigstel Cent je Stück genau, nicht auf fünf Cent. Ein Abstand
        ///   genau an der Grenze ist echt: Ein Stück zu 100,00 und eines zu 99,99 sind ohne Rundung gebucht und
        ///   einen Cent auseinander. Das Rauschen der Rechnung kippt das nicht, es zählt an der Grenze für den
        ///   Treffer.
        static func schlechter(_ kauf: [Posten], als bestand: [Posten], seite: Side) -> Bool {
            let faktoren = (kauf + bestand).map { $0.faktor ?? 1 }
            let umrechnen = Set(faktoren).count > 1 && faktoren.allSatisfy { $0 > 0 }
            func summe(_ posten: [Posten]) -> Posten {
                var alle = Posten(stueck: 0, einstand: 0, buchungen: 0, faktor: nil)
                for p in posten {
                    alle.stueck += umrechnen ? p.stueck * (p.faktor ?? 1) : p.stueck
                    alle.einstand += p.einstand
                    alle.buchungen += p.buchungen
                }
                return alle
            }
            let k = summe(kauf), b = summe(bestand)
            guard k.stueck > 0, b.stueck > 0 else { return false }
            let links = k.einstand / k.stueck, rechts = b.einstand / b.stueck
            let abstand = seite == .buy ? rechts - links : links - rechts
            let rauschen = max(abs(links), abs(rechts)) * kursgleich
            let rundung = centrundung * (k.buchungen / k.stueck + b.buchungen / b.stueck)
            return abstand > rauschen && abstand + rauschen >= rundung
        }

        /// Trades des Kontos, die sicher geschlossen waren, bevor `t` eröffnet wurde, nach Schluss
        /// (`Trade.sicherGeschlossen`).
        func sicherDavor(_ t: Trade) -> [Trade] {
            guard let beginn = sicht[t.id]?.eroeffnung else { return [] }
            return konto.filter {
                $0.sicherGeschlossen(vor: beginn.zeit, nurDatum: beginn.nurDatum, id: t.id, kalender: kalender)
            }
        }
    }
}

extension Fehlermuster.Einstiege.Posten {
    /// Käufe mit ihrem Einstand je Kauf. `nil` ohne Käufe, ohne Stücke oder wenn einem Kauf der Einstand fehlt
    /// (Datei einer App vor 0.36.0, Kauf mit null Stück). Ein Los ohne Angabe steht für einen gebuchten Betrag
    /// (`Einstiegslos.buchungen`); in einer Datei einer App vor 0.66.0 gilt das auch für den Teil eines Kaufs, der
    /// dort deshalb mit einem zu großen Rundungsmaß dasteht, bis die App neu exportiert.
    init?(_ kaeufe: [Einstiegslos], faktor: Decimal?) {
        var stueck: Decimal = 0
        var einstand: Decimal = 0
        var buchungen: Decimal = 0
        for kauf in kaeufe {
            guard let preis = kauf.preis else { return nil }
            stueck += kauf.menge
            einstand += preis * kauf.menge
            buchungen += kauf.buchungen ?? 1
        }
        guard stueck > 0 else { return nil }
        self.init(stueck: stueck, einstand: einstand, buchungen: buchungen, faktor: faktor)
    }

    /// Stücke zu einem Kurs, der nicht aus einem Kaufbetrag stammt (Ticket, Hand-Trade, Einstiegskurs des Trades).
    init(kurs: Decimal, stueck: Decimal = 1, faktor: Decimal? = nil) {
        let menge = stueck > 0 ? stueck : 1
        self.init(stueck: menge, einstand: kurs * menge, buchungen: 0, faktor: faktor)
    }
}
