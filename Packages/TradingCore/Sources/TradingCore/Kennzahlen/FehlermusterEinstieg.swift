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
        }

        /// Geprüfte Trades nach Eröffnung im Kalender des Nutzers, an derselben Stelle nach ID. So stehen sie in
        /// den Befunden. Die Stelle hängt nicht davon ab, ob die Erweiterung ein Datum schon gerückt hat.
        var nachEroeffnung: [Trade]
        /// Davon die mit einem Einstieg aus eigener Entscheidung. Sparplan-Ausführungen und Gutschriften sind keine
        /// (Tim 23.12.2026, Doc 02 Nr. 88), ein Verkauf nur aus dem Rest auch nicht: Sein Einstieg steht an dem
        /// Verkauf, der die Position schloss (`Trade.kaufzeitenMitRest`).
        var eigene: [Trade]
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

        /// Verbilligen: Einstieg in gleicher Richtung zu schlechterem Kurs, während die erste Position offen ist.
        /// Beide Kurse stehen in derselben Währung. Ist eine nicht bekannt (Trade ohne Angabe, Kontowährung nicht
        /// übergeben), gilt sie nur neben einem Trade, dem sie ebenso fehlt: im Zweifel kein Treffer.
        /// Verglichen wird der Kurs der Käufe am Beginn des Trades (`Regelposition.Teil.einstiegskurs`) mit dem
        /// Einstand dessen, was von der ersten Position bis dahin gekauft war (`Teil.einstand(vor:)`). Vorher
        /// standen auf beiden Seiten die Mischkurse aller Käufe hinter dem Verkauf: Eine spätere Sparplan-Ausführung
        /// zu 80 machte aus dem eigenen Kauf zu 110 einen Einstieg zu 95, unter den 100 der ersten Position, und ein
        /// späterer teurer Kauf verdeckte umgekehrt einen echten Nachkauf unter Einstand (fünfte ChatGPT-Prüfung
        /// 24.12.2026, F3). Ebenso bei der ersten Position: Ein Kauf nach dem Nachkauf verschob ihren Einstand, bei
        /// zwei Beständen eines Namens und westlich von UTC, wo ein Kauf nur mit Datum im Kalender des Nutzers
        /// hinter einem Kauf mit Uhrzeit steht, den FIFO erst danach verkauft.
        /// Beurteilt wird die Eröffnung eines Trades. Ein späterer Kauf, der mit ihr zusammen verkauft wird, wird
        /// nicht gemeldet (bekannte Grenze). Ohne Einstand je Kauf (Ticket, Hand-Trade, Datei einer App vor 0.36.0)
        /// steht auf der jeweiligen Seite der Einstiegskurs des Trades.
        /// Beide Kurse gelten für Stücke derselben Größe (`schlechter`): Liegt ein Split zwischen den Verkäufen,
        /// stehen die Käufe des früheren Trades in alten, die des späteren in neuen Stücken. Das gilt innerhalb
        /// einer Position; der Split eines anderen Bestands gleichen Namens sagt nichts über die eigenen Stücke.
        func verbilligt() -> [Trade] {
            let erste = Dictionary(grouping: sicht.values.filter { $0.trade.ausRest != true }) { $0.trade.symbol }
            return eigene.filter { trade in
                guard let t = sicht[trade.id] else { return false }
                return (erste[trade.symbol] ?? []).contains { e in
                    guard e.trade.id != trade.id, e.trade.side == trade.side, e.kurswaehrung == t.kurswaehrung,
                          e.eroeffnung < t.eroeffnung,
                          e.teil.offen(bei: t.eroeffnung, eigene: e.position == t.position) else { return false }
                    let erster = e.teil.einstand(vor: t.eroeffnung) ?? e.trade.openPrice
                    let nachkauf = t.teil.einstiegskurs ?? t.trade.openPrice
                    let einePosition = e.position == t.position
                    return Self.schlechter(nachkauf, split: einePosition ? t.trade.splitfaktor : nil, als: erster,
                                           split: einePosition ? e.trade.splitfaktor : nil, seite: trade.side)
                }
            }
        }

        /// Ab diesem Anteil am Kurs ist ein Unterschied einer: ein Hundertmillionstel. Darunter liegt nur, was die
        /// Rechnung selbst erzeugt (`schlechter`); zwei echte Kurse liegen mindestens einen Tick auseinander.
        static let kursgleich = Decimal(sign: .plus, exponent: -8, significand: 1)

        /// Ist der Kurs des Nachkaufs schlechter als der des ersten Einstiegs: beim Kauf tiefer, beim Verkauf höher?
        ///
        /// Die Käufe eines Trades stehen in den Stücken zur Zeit seines Verkaufs. `Trade.splitfaktor` trägt die
        /// Splits danach, solange die Position gehalten wurde: Kurs durch Faktor ist der Kurs in den Stücken von
        /// heute. Bei gleichem Faktor (ohne Split der Regelfall) stehen beide Kurse schon in gleichen Stücken.
        /// Vorher wurde immer roh verglichen: K1 zu 100, K2 zu 110, K1 verkauft, Split 1 zu 2, dann der Verkauf der
        /// zwei neuen Stücke. Der Nachkauf stand mit 55 gegen 100 und galt als billiger, obwohl er in gleichen
        /// Stücken 55 gegen 50 kostete (sechste ChatGPT-Prüfung 27.12.2026, G5). Bei einer Zusammenlegung fehlte
        /// umgekehrt ein echter Treffer.
        ///
        /// Schlechter ist der Kurs erst ab einem Abstand von `kursgleich` des Kurses. Der Kurs eines Kaufs ist sein
        /// Einstand durch seine Stückzahl: Nach einem Teilverkauf trägt der Rest einen Anteil wie ein Drittel, das
        /// keine endliche Dezimalzahl ist, und nach einem Split ist die Stückzahl auf zehn Stellen gerundet. Ohne
        /// die Schwelle galt ein Nachkauf zum selben Kurs als billiger, auch ohne Split: zwei Käufe zu je drei
        /// Stück zu 100, fünf verkauft, dann das letzte (Durchsicht zum Paket, 27.12.2026).
        static func schlechter(_ nachkauf: Decimal, split faktorNachkauf: Decimal?, als erster: Decimal,
                               split faktorErster: Decimal?, seite: Side) -> Bool {
            var links = nachkauf, rechts = erster
            let fn = faktorNachkauf ?? 1, fe = faktorErster ?? 1
            if fn != fe, fn > 0, fe > 0 {
                links = nachkauf / fn
                rechts = erster / fe
            }
            let abstand = seite == .buy ? rechts - links : links - rechts
            return abstand > max(abs(links), abs(rechts)) * kursgleich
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
