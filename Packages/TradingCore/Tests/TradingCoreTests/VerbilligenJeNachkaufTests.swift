import Foundation
import Testing
@testable import TradingCore

/// Paket „Verbilligen je Nachkauf“ (Kern 0.66.0): Jeder Kauf aus eigener Entscheidung wird beurteilt, auch der, der
/// mit dem ersten Kauf zusammen verkauft wird (Doc 02 Nr. 106). Er steht gegen den Durchschnitt des Bestands seiner
/// Position (Nr. 119), und Kurse, die sich nur durch die Cent-Rundung der Kaufbeträge unterscheiden, gelten als
/// gleich (Nr. 114). Kontrollen (Name endet auf „Kontrolle“) zeigen den Fall daneben, der schon stimmte. Nur
/// erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private func dezimal(_ text: String) -> Decimal { Decimal(string: text)! }

/// - Parameter betrag: gebuchter Betrag ohne Vorzeichen, wenn er nicht Stückzahl mal Kurs ist (Cent-Rundung).
private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     betrag: Decimal? = nil, nurDatum: Bool = false, sparplan: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-X", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * (betrag ?? menge * preis), gebuehr: 0,
                waehrung: "EUR", sparplan: sparplan, produktart: .aktie)
}

private func split(_ iso: String, zusatz: Decimal) -> Kapitalmassnahme {
    Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit(iso), art: .split, vorgang: "SPLIT", kennung: "KENNUNG-X",
                     menge: zusatz)
}

/// Hand-Trade wie aus „Trade eintragen“: ein Stück Long.
private func hand(_ id: String, auf: String, zu: String, von: Decimal) -> Trade {
    Trade(ManuellerTrade(symbol: "X", einstieg: zeit(auf), ausstieg: zeit(zu), markterwartung: .buy, groesse: 1,
                         einstiegskurs: von, ausstiegskurs: von + 5, produktart: .aktie).position(ticket: id))
}

private func befund(_ trades: [Trade], in zone: TimeZone = utc) -> Befund? {
    Fehlermuster.pruefe(trades, zeitzone: zone, kontowaehrung: "EUR").first { $0.muster == .verbilligen }
}

private func verbilligt(_ buchungen: [Ausfuehrung], in zone: TimeZone = utc) -> [Trade.ID]? {
    befund(Positionsbildung.bilde(buchungen).trades, in: zone)?.trades
}

/// Drei Käufe zu je `stueck` Stück um 09:00, 10:00 und 11:00, danach die Verkäufe ab 12:00 mit den Stückzahlen
/// `verkaeufe` als S1, S2, …
private func dreiKaeufe(_ kurse: [Decimal], je stueck: Decimal = 1, verkaeufe: [Decimal]) -> [Ausfuehrung] {
    let kaeufe = kurse.enumerated().map { n, kurs in
        buchung("K\(n + 1)", "2026-10-15T\(n == 0 ? "09" : "\(n + 9)"):00:00", .buy, stueck, zu: kurs)
    }
    let raus = verkaeufe.enumerated().map { n, menge in
        buchung("S\(n + 1)", "2026-10-15T\(n + 12):00:00", .sell, menge, zu: 105)
    }
    return kaeufe + raus
}

// MARK: Nr. 106 Jeder Kauf wird beurteilt

/// Der Fall der Entscheidung: Kauf zu 100, Nachkauf zu 90, beide in einem Verkauf. Vorher kein Treffer, weil nur die
/// Eröffnung des Trades zählte.
@Test func vbNachkaufMitDemErstenKaufVerkauft() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 2, zu: 95)]
    #expect(verbilligt(buchungen) == ["S1"])
}

@Test func vbTeurerOderGleicherNachkaufKontrolle() {
    for kurs: Decimal in [110, 100] {
        let buchungen = [
            buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: kurs),
            buchung("S1", "2026-10-15T11:00:00", .sell, 2, zu: 95)]
        #expect(verbilligt(buchungen) == nil, "Nachkauf zu \(kurs)")
    }
}

/// Der Bestand ist, was beim Kauf noch offen war: K1 zu 100 ist schon verkauft, als K3 zu 110 dazukommt; im Bestand
/// liegt nur K2 zu 120. Treffer an S2. Kommt K3 vor dem Verkauf von K1, kostet der Bestand im Schnitt 110: keiner.
@Test func vbBestandOhneSchonVerkaufteStuecke() {
    func faelle(k3 um: String) -> [Ausfuehrung] {
        [buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 120),
         buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 105), buchung("K3", um, .buy, 1, zu: 110),
         buchung("S2", "2026-10-15T13:00:00", .sell, 2, zu: 105)]
    }
    #expect(verbilligt(faelle(k3: "2026-10-15T12:00:00")) == ["S2"])
    #expect(verbilligt(faelle(k3: "2026-10-15T10:30:00")) == nil)
}

/// Ein Nachkauf nur mit Datum am Folgetag, mit dem ersten Kauf verkauft: Treffer, auch westlich von UTC.
@Test func vbNachkaufNurMitDatum() {
    let buchungen = [
        buchung("K1", "2026-10-14T09:00:00", .buy, 1, zu: 100),
        buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 90, nurDatum: true),
        buchung("S1", "2026-10-16T12:00:00", .sell, 2, zu: 95)]
    #expect(verbilligt(buchungen) == ["S1"])
    #expect(verbilligt(buchungen, in: phoenix) == ["S1"])
}

// MARK: Nr. 119 Durchschnitt des Bestands

/// Das Beispiel der Karte: Käufe zu 100 und 120, Nachkauf zu 110. Der Bestand kostet im Schnitt 110: kein
/// Verbilligen, gleich wie später verkauft wird. Vorher in drei Verkäufen ein Treffer an S3 (110 unter den 120 des
/// zweiten Trades), in einem Verkauf keiner.
@Test func vbNachkaufZumDurchschnittIstKeinVerbilligen() {
    for verkaeufe: [Decimal] in [[3], [1, 1, 1], [2, 1], [1, 2]] {
        let treffer = verbilligt(dreiKaeufe([100, 120, 110], verkaeufe: verkaeufe))
        #expect(treffer == nil, "Verkäufe \(verkaeufe): \(treffer ?? [])")
    }
}

/// Derselbe Ablauf mit dem Nachkauf zu 109, unter dem Durchschnitt: Treffer an jedem Trade, hinter dem er steht.
@Test func vbNachkaufUnterDemDurchschnitt() {
    #expect(verbilligt(dreiKaeufe([100, 120, 109], verkaeufe: [3])) == ["S1"])
    #expect(verbilligt(dreiKaeufe([100, 120, 109], verkaeufe: [1, 1, 1])) == ["S3"])
    #expect(verbilligt(dreiKaeufe([100, 120, 109], verkaeufe: [2, 1])) == ["S2"])
}

/// Der Durchschnitt wiegt nach Stückzahl: Ein Stück zu 100 und drei zu 120 kosten im Schnitt 115, der Nachkauf zu
/// 112 liegt darunter. Umgekehrt drei Stück zu 100 und eines zu 120: Schnitt 105, der Nachkauf zu 108 liegt darüber.
/// Das Mittel der beiden Kurse wäre beide Male 110 und gäbe je das falsche Urteil. Zusammen verkauft oder Kauf für
/// Kauf.
@Test func vbDurchschnittWiegtNachStueckzahl() {
    func faelle(_ kaeufe: [(stueck: Decimal, kurs: Decimal)], einzeln: Bool) -> [Ausfuehrung] {
        let rein = kaeufe.enumerated().map { n, kauf in
            buchung("K\(n + 1)", "2026-10-15T\(n == 0 ? "09" : "\(n + 9)"):00:00", .buy, kauf.stueck, zu: kauf.kurs)
        }
        let alle = kaeufe.map { $0.stueck }
        let mengen = einzeln ? alle : [alle.reduce(0, +)]
        let raus = mengen.enumerated().map { n, menge in
            buchung("S\(n + 1)", "2026-10-15T\(n + 12):00:00", .sell, menge, zu: 115)
        }
        return rein + raus
    }
    let unter: [(stueck: Decimal, kurs: Decimal)] = [(1, 100), (3, 120), (1, 112)]
    #expect(verbilligt(faelle(unter, einzeln: false)) == ["S1"])
    #expect(verbilligt(faelle(unter, einzeln: true)) == ["S3"])
    let ueber: [(stueck: Decimal, kurs: Decimal)] = [(3, 100), (1, 120), (1, 108)]
    #expect(verbilligt(faelle(ueber, einzeln: false)) == nil)
    #expect(verbilligt(faelle(ueber, einzeln: true)) == nil)
}

/// Kauf zu 100, Nachkauf zu 80 (Verbilligen), dann ein Kauf zu 95 über dem Durchschnitt 90: Er ist keines. Gemeldet
/// wird nur der Trade, hinter dem der Nachkauf zu 80 steht. Vorher trug in drei Verkäufen auch S3 den Treffer: 95
/// unter den 100 des ersten Trades.
@Test func vbUrteilHaengtNichtAnSpaeterenVerkaeufen() {
    #expect(verbilligt(dreiKaeufe([100, 80, 95], je: 2, verkaeufe: [6])) == ["S1"])
    #expect(verbilligt(dreiKaeufe([100, 80, 95], je: 2, verkaeufe: [2, 2, 2])) == ["S2"])
    // S1 nimmt K1 und ein Stück aus K2, S2 das andere Stück aus K2 und K3: Hinter beiden steht der Nachkauf zu 80.
    #expect(verbilligt(dreiKaeufe([100, 80, 95], je: 2, verkaeufe: [3, 3])) == ["S1", "S2"])
}

/// Der Kauf zählt als Ganzes, auch wenn ein Verkauf nur ein Hundertstel Stück von ihm nimmt: K1 zu 1000, K2 zu
/// 999,80, S1 verkauft 1,99 Stück, S2 den Rest von 0,01. Am kleinen Teil allein gemessen wäre der Abstand von 0,20
/// kleiner als die Cent-Rundung (ein halber Cent auf 0,01 Stück sind 0,50 je Stück).
@Test func vbKaufAlsGanzesBeiKleinemTeil() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 1000),
        buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: dezimal("999.80")),
        buchung("S1", "2026-10-15T11:00:00", .sell, dezimal("1.99"), zu: 1010),
        buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("0.01"), zu: 1010)]
    #expect(Positionsbildung.bilde(buchungen).trades.map(\.id) == ["S1", "S2"])
    #expect(verbilligt(buchungen) == ["S1", "S2"])
}

/// Tickets und Hand-Trades sind je eine eigene Position und bleiben je Ticket verglichen: Einstiege zu 100 und 120,
/// dann einer zu 110, alle offen. 110 liegt unter den 120 des zweiten: Treffer, obwohl der Schnitt 110 ist.
@Test func vbTicketsBleibenJeTicketKontrolle() {
    let trades = [
        hand("TEST-H1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100),
        hand("TEST-H2", auf: "2026-10-15T09:30:00", zu: "2026-10-15T12:00:00", von: 120),
        hand("TEST-H3", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 110)]
    #expect(befund(trades)?.trades == ["TEST-H3"])
}

// MARK: Sparplan und Gutschrift

/// Eine Sparplan-Ausführung unter Einstand ist kein Verbilligen, liegt aber im Bestand: Der eigene Kauf danach zu 95
/// steht gegen den Schnitt 90 aus 100 und 80 und ist keines, zu 85 ist er eines.
@Test func vbSparplanLiegtImBestandUndWirdNichtBeurteilt() {
    func faelle(k3: Decimal?) -> [Ausfuehrung] {
        let kaeufe = [buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100),
                      buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 80, sparplan: true)]
        let dritter = k3.map { [buchung("K3", "2026-10-15T11:00:00", .buy, 1, zu: $0)] } ?? []
        return kaeufe + dritter + [buchung("S1", "2026-10-15T12:00:00", .sell, k3 == nil ? 2 : 3, zu: 105)]
    }
    #expect(verbilligt(faelle(k3: nil)) == nil)
    #expect(verbilligt(faelle(k3: 95)) == nil)
    #expect(verbilligt(faelle(k3: 85)) == ["S1"])
}

/// Eine Sparplan-Ausführung eröffnet den Trade, der eigene Nachkauf zu 90 liegt unter ihren 100: Treffer, und der
/// Trade zählt zur Stichprobe. Vorher fiel er ganz heraus, weil seine Eröffnung keine eigene Entscheidung war.
@Test func vbEigenerNachkaufHinterSparplan() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100, sparplan: true),
        buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90), buchung("S1", "2026-10-15T11:00:00", .sell, 2, zu: 95)]
    let treffer = befund(Positionsbildung.bilde(buchungen).trades)
    #expect(treffer?.trades == ["S1"])
    #expect(treffer?.stichprobe == 1)
}

// MARK: Ohne Einstand je Kauf

/// Datei einer App vor 0.36.0: Die Käufe tragen keinen Einstand. Für die Eröffnung steht der Einstiegskurs des
/// Trades wie bisher; ein späterer Kauf im selben Trade lässt sich nicht beurteilen und bleibt ohne Treffer.
@Test func vbOhneEinstandJeKaufBleibtDerSpaetereKaufOffen() {
    func ohneEinstand(_ buchungen: [Ausfuehrung]) -> [Trade] {
        Positionsbildung.bilde(buchungen).trades.map { trade in
            var alt = trade
            alt.lose = trade.lose?.map { Einstiegslos(zeit: $0.zeit, menge: $0.menge, nurDatum: $0.nurDatum) }
            return alt
        }
    }
    let kaeufe = [buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100),
                  buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90)]
    #expect(befund(ohneEinstand(kaeufe + [buchung("S1", "2026-10-15T11:00:00", .sell, 2, zu: 95)])) == nil)
    let getrennt = kaeufe + [buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 95),
                             buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 95)]
    #expect(befund(ohneEinstand(getrennt))?.trades == ["S2"])
}

/// Nur der erste Trade kommt ohne Einstand je Kauf: Für den Bestand aus K1 und K2 steht sein Einstiegskurs 95. Der
/// spätere Kauf K3 hinter dem zweiten Trade trägt seinen Einstand und wird dagegen beurteilt: zu 94 ein Treffer, zu
/// 96 keiner. K2 zu 90 hinter dem ersten Trade bleibt offen.
@Test func vbBestandOhneEinstandNebenKaufMitEinstand() {
    func faelle(k3: Decimal) -> [Trade] {
        Positionsbildung.bilde([
            buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
            buchung("K3", "2026-10-15T11:00:00", .buy, 1, zu: k3), buchung("S1", "2026-10-15T12:00:00", .sell, 2, zu: 95),
            buchung("S2", "2026-10-15T13:00:00", .sell, 1, zu: 95)]).trades.map { trade in
                guard trade.id == "S1" else { return trade }
                var alt = trade
                alt.lose = trade.lose?.map { Einstiegslos(zeit: $0.zeit, menge: $0.menge, nurDatum: $0.nurDatum) }
                return alt
            }
    }
    #expect(befund(faelle(k3: 94))?.trades == ["S2"])
    #expect(befund(faelle(k3: 96)) == nil)
}

// MARK: Bestand, Stelle und Stichprobe

/// Käufe an derselben Stelle liegen nicht im Bestand des anderen: Am selben Buchungstag ohne Uhrzeit ist die
/// Reihenfolge nicht bekannt, im Zweifel kein Treffer. K0 zu 85, am 15.10. eine Sparplan-Ausführung zu 100 und ein
/// eigener Kauf zu 90: 90 liegt über den 85 davor. Steht die Sparplan-Ausführung einen Tag früher, liegt sie im
/// Bestand (Schnitt 92,50), und der Kauf zu 90 ist ein Treffer.
@Test func vbSparplanAmSelbenTagLiegtNichtImBestand() {
    func faelle(sparplan tag: String) -> [Ausfuehrung] {
        [buchung("K0", "2026-10-13T09:00:00", .buy, 1, zu: 85),
         buchung("K1", tag, .buy, 1, zu: 100, nurDatum: true, sparplan: true),
         buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 90, nurDatum: true),
         buchung("S1", "2026-10-16T12:00:00", .sell, 3, zu: 95)]
    }
    #expect(verbilligt(faelle(sparplan: "2026-10-15T00:00:00")) == nil)
    #expect(verbilligt(faelle(sparplan: "2026-10-14T00:00:00")) == ["S1"])
}

/// Stücke im Rest liegen im Bestand wie jedes andere Stück: Von K1 zu 100 bleiben 0,04 Stück als Rest (4 EUR). K2
/// zehn Stück zu 50 beginnt die neue Position, der Rest trägt seitdem seine Zeit; zusammen 10,04 Stück zu 50,1992.
/// Der Nachkauf zu 50,15 liegt darunter (Treffer), zu 50,25 darüber.
@Test func vbRestLiegtImBestandDerNeuenPosition() {
    func faelle(k3: String) -> [Ausfuehrung] {
        [buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100),
         buchung("S1", "2026-10-12T10:00:00", .sell, dezimal("0.96"), zu: 100),
         buchung("K2", "2026-10-13T09:00:00", .buy, 10, zu: 50), buchung("K3", "2026-10-13T10:00:00", .buy, 5, zu: dezimal(k3)),
         buchung("S2", "2026-10-13T11:00:00", .sell, dezimal("15.04"), zu: 60)]
    }
    #expect(Positionsbildung.bilde(faelle(k3: "50.15")).trades.first?.rest?.map(\.menge) == [dezimal("0.04")])
    #expect(verbilligt(faelle(k3: "50.15")) == ["S2"])
    #expect(verbilligt(faelle(k3: "50.25")) == nil)
}

/// Leerverkauf: Schlechter ist der höhere Kurs. Der erste Hand-Trade short zu 100 ist noch offen; der zweite zu 105
/// ist ein Treffer, zu 95 nicht.
@Test func vbLeerverkaufUeberHandTrades() {
    func kurz(_ id: String, auf: String, zu: String, von: Decimal) -> Trade {
        Trade(ManuellerTrade(symbol: "X", einstieg: zeit(auf), ausstieg: zeit(zu), markterwartung: .sell, groesse: 1,
                             einstiegskurs: von, ausstiegskurs: von - 5, produktart: .aktie).position(ticket: id))
    }
    let erster = kurz("TEST-H1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100)
    let hoeher = kurz("TEST-H2", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 105)
    let tiefer = kurz("TEST-H2", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 95)
    #expect(befund([erster, hoeher])?.trades == ["TEST-H2"])
    #expect(befund([erster, tiefer]) == nil)
}

/// Der Bestand kommt aus dem ganzen Konto (`umfeld`), gemeldet und gezählt werden nur die geprüften Trades: K1 zu
/// 100 steht hinter S1, K2 zu 90 hinter S2. Geprüft wird nur S2. Ohne Umfeld kennt die Prüfung K1 nicht.
@Test func vbBestandAusDemUmfeld() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 95), buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 95)]).trades
    let nurS2 = trades.filter { $0.id == "S2" }
    let mitUmfeld = Fehlermuster.pruefe(nurS2, zeitzone: utc, umfeld: trades, kontowaehrung: "EUR")
        .first { $0.muster == .verbilligen }
    #expect(mitUmfeld?.trades == ["S2"])
    #expect(mitUmfeld?.stichprobe == 1)
    #expect(befund(nurS2) == nil)
}

/// Ein Kauf, dessen Stücke vor und nach einem Split verkauft werden: K1 ein Stück zu 100, K2 zwei Stück zu 99,99, S1
/// verkauft zwei (K1 und eines aus K2), Split 1 zu 2, S2 verkauft die zwei neuen Stücke. Der Nachkauf steht hinter
/// beiden Trades, in alten und in neuen Stücken, und liegt einen halben Cent je neuem Stück unter K1: Treffer an
/// beiden. Mit K2 zu 100 keiner.
@Test func vbKaufVorUndNachEinemSplitVerkauft() {
    func faelle(k2: String) -> [Trade] {
        Positionsbildung.bilde([
            buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100),
            buchung("K2", "2026-10-12T10:00:00", .buy, 2, zu: dezimal(k2)),
            buchung("S1", "2026-10-12T11:00:00", .sell, 2, zu: 105), buchung("S2", "2026-10-14T10:00:00", .sell, 2, zu: 53)],
            kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: 1)]).trades
    }
    #expect(faelle(k2: "99.99").map(\.splitfaktor) == [2, nil])
    #expect(befund(faelle(k2: "99.99"))?.trades == ["S1", "S2"])
    #expect(befund(faelle(k2: "100")) == nil)
}

/// Die Stichprobe sind die geprüften Trades mit einem Kauf aus eigener Entscheidung: der Trade mit dem Nachkauf zu
/// 90 (Treffer) und der mit einem einzelnen eigenen Kauf. Der Trade nur aus einer Sparplan-Ausführung zählt nicht.
@Test func vbStichprobeSindTradesMitEigenemKauf() {
    let treffer = befund(Positionsbildung.bilde([
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-12T10:00:00", .buy, 1, zu: 90),
        buchung("S1", "2026-10-12T11:00:00", .sell, 2, zu: 95),
        buchung("K3", "2026-10-13T09:00:00", .buy, 1, zu: 80, sparplan: true),
        buchung("S2", "2026-10-13T11:00:00", .sell, 1, zu: 95),
        buchung("K4", "2026-10-14T09:00:00", .buy, 1, zu: 70), buchung("S3", "2026-10-14T11:00:00", .sell, 1, zu: 95)]).trades)
    #expect(treffer?.trades == ["S1"])
    #expect(treffer?.stichprobe == 2)
}
