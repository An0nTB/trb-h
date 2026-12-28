import Foundation
import Testing
@testable import TradingCore

/// Rundungsmaß zu „Verbilligen“ (Kern 0.66.0, Doc 02 Nr. 114): Ein gebuchter Kaufbetrag kann um einen halben Cent
/// gerundet sein. Jedes Los trägt seinen Anteil an den gebuchten Beträgen dahinter (`Einstiegslos.buchungen`); so
/// hängt das Maß am Kauf und nicht daran, wie die Verkäufe ihn später unter sich aufteilen. Die Fälle stammen aus der
/// Durchsicht zum Paket (28.12.2026): Vorher zählte je Los ein ganzer halber Cent, geteilt durch die Stücke, die
/// gerade sichtbar waren. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
private func dezimal(_ text: String) -> Decimal { Decimal(string: text)! }

/// - Parameter betrag: gebuchter Betrag ohne Vorzeichen, wenn er nicht Stückzahl mal Kurs ist (Cent-Rundung).
private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     betrag: Decimal? = nil, nurDatum: Bool = false, ertrag: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-X", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * (betrag ?? menge * preis), gebuehr: 0,
                waehrung: "EUR", ertrag: ertrag, produktart: .aktie)
}

private func split(_ iso: String, zusatz: Decimal) -> Kapitalmassnahme {
    Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit(iso), art: .split, vorgang: "SPLIT", kennung: "KENNUNG-X",
                     menge: zusatz)
}

private func befund(_ trades: [Trade]) -> Befund? {
    Fehlermuster.pruefe(trades, zeitzone: utc, kontowaehrung: "EUR").first { $0.muster == .verbilligen }
}

private func verbilligt(_ buchungen: [Ausfuehrung]) -> [Trade.ID]? {
    befund(Positionsbildung.bilde(buchungen).trades)?.trades
}

/// Abweichung von `soll` höchstens ein Billionstel: Ein Drittel ist keine endliche Dezimalzahl.
private func nah(_ wert: Decimal?, _ soll: String) -> Bool {
    guard let wert else { return false }
    return abs(wert - dezimal(soll)) < dezimal("0.000000000001")
}

// MARK: Der Anteil am Los

/// Ein ganzer Kauf hinter einem Trade ist ein gebuchter Betrag (ohne Angabe). Teilen zwei Verkäufe ihn, trägt jeder
/// Teil seinen Anteil: ein Viertel und drei Viertel.
@Test func vbrLosTraegtSeinenAnteilAmGebuchtenBetrag() {
    let ganz = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 4, zu: 100), buchung("S1", "2026-10-15T10:00:00", .sell, 4, zu: 105)])
    #expect(ganz.trades.first?.lose?.map(\.buchungen) == [nil])
    let geteilt = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 4, zu: 100), buchung("S1", "2026-10-15T10:00:00", .sell, 1, zu: 105),
        buchung("S2", "2026-10-15T11:00:00", .sell, 3, zu: 105)]).trades
    #expect(geteilt.flatMap { $0.lose ?? [] }.map(\.buchungen) == [dezimal("0.25"), dezimal("0.75")])
}

/// Zwei Käufe zur selben Zeit stehen als ein Los am Trade und sind zwei gebuchte Beträge. Eine Gutschrift ohne
/// Betrag hat nichts, was gerundet sein könnte.
@Test func vbrZweiKaeufeEinLosUndGutschriftOhneBetrag() {
    let zwei = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 90, nurDatum: true),
        buchung("S1", "2026-10-16T10:00:00", .sell, 2, zu: 105)]).trades
    #expect(zwei.first?.lose?.map(\.menge) == [2])
    #expect(zwei.first?.lose?.map(\.buchungen) == [2])
    let gutschrift = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100),
        buchung("G1", "2026-10-15T10:00:00", .buy, dezimal("0.1"), zu: 0, ertrag: true),
        buchung("S1", "2026-10-16T10:00:00", .sell, dezimal("1.1"), zu: 105)]).trades
    #expect(gutschrift.first?.lose?.map(\.buchungen) == [nil, 0])
}

/// Der Anteil hängt am Betrag, nicht an der Stückzahl: Nach einem Split 1 zu 2 sind aus dem einen verbliebenen von
/// drei Stück zwei geworden, hinter ihnen steht weiter ein Drittel des gebuchten Betrags.
@Test func vbrAnteilBleibtUeberEinenSplit() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-12T09:00:00", .buy, 3, zu: 100), buchung("S1", "2026-10-12T10:00:00", .sell, 2, zu: 105),
        buchung("S2", "2026-10-14T10:00:00", .sell, 2, zu: 53)],
        kapitalmassnahmen: [Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit("2026-10-13T00:00:00"), art: .split,
                                             vorgang: "SPLIT", kennung: "KENNUNG-X", menge: 1)]).trades
    #expect(trades.map(\.lots) == [2, 2])
    #expect(nah(trades.first?.lose?.first?.buchungen, "0.666666666666"))
    #expect(nah(trades.last?.lose?.first?.buchungen, "0.333333333333"))
}

/// Der Rest einer geschlossenen Position trägt die Zeit des Kaufs, der die neue beginnt, und steht mit ihm in einem
/// Los: der ganze neue Kauf und dazu der Anteil des Rests an seinem alten Kauf (0,04 von einem Stück). Am Verkauf,
/// der die alte Position schloss, stehen die verkauften Stücke und der Rest mit ihren Anteilen.
@Test func vbrRestUndNeuerKaufInEinemLos() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100),
        buchung("S1", "2026-10-12T10:00:00", .sell, dezimal("0.96"), zu: 100),
        buchung("K2", "2026-10-13T09:00:00", .buy, 10, zu: 50),
        buchung("S2", "2026-10-13T11:00:00", .sell, dezimal("10.04"), zu: 60)]).trades
    #expect(trades.first?.lose?.map(\.buchungen) == [dezimal("0.96")])
    #expect(trades.first?.rest?.map(\.buchungen) == [dezimal("0.04")])
    #expect(trades.last?.lose?.map(\.menge) == [dezimal("10.04")])
    #expect(trades.last?.lose?.map(\.buchungen) == [dezimal("1.04")])
}

/// Der Anteil steht im Export nur, wo er nicht eins ist, und kommt gleich wieder heraus. Eine Datei ohne das Feld
/// (App vor 0.66.0) liest sich ohne Angabe, ein unlesbarer oder negativer Wert kostet nur das Feld.
@Test func vbrAnteilImExport() throws {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 3, zu: 100), buchung("K2", "2026-10-15T09:30:00", .buy, 1, zu: 100),
        buchung("S1", "2026-10-15T10:00:00", .sell, 2, zu: 105), buchung("S2", "2026-10-15T11:00:00", .sell, 2, zu: 105)]).trades
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let daten = try encoder.encode(trades)
    let text = String(decoding: daten, as: UTF8.self)
    // Drei Lose: zwei Drittel von K1 hinter S1, ein Drittel hinter S2, dazu K2 ganz (ohne Feld).
    #expect(text.components(separatedBy: "\"buchungen\":").count == 3)
    let gelesen = try decoder.decode([Trade].self, from: daten)
    #expect(gelesen.map(\.lose) == trades.map(\.lose))
    #expect(gelesen.last?.lose?.map { $0.buchungen == nil } == [false, true])

    func los(_ feld: String) throws -> Einstiegslos {
        let json = "{\"zeit\":\"2026-10-15T09:00:00Z\",\"menge\":\"1\",\"preis\":\"100\"\(feld)}"
        return try decoder.decode(Einstiegslos.self, from: Data(json.utf8))
    }
    #expect(try los("").buchungen == nil)
    #expect(try los(",\"buchungen\":\"0.5\"").buchungen == dezimal("0.5"))
    #expect(try los(",\"buchungen\":\"kaputt\"").buchungen == nil)
    #expect(try los(",\"buchungen\":\"-1\"").buchungen == nil)
    #expect(try los(",\"buchungen\":\"kaputt\"").preis == 100)
}

// MARK: Das Urteil mit dem Anteil

/// Vom Bestand liegt nur noch ein Zehntel Stück des ersten Kaufs: K1 zehn Stück zu 100,00, S1 verkauft 9,9, dann K2
/// ein Stück zu 99,96. Zehn Stück für 1000,00 sind auf ein Zwanzigstel Cent je Stück genau, auch das Zehntel, das
/// noch liegt. Die vier Cent sind echt: Treffer an S2. An den sichtbaren 0,1 Stück gemessen (fünf Cent) fehlte er.
@Test func vbrRestEinesKaufsImBestand() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 10, zu: 100),
        buchung("S1", "2026-10-15T10:00:00", .sell, dezimal("9.9"), zu: 105),
        buchung("K2", "2026-10-15T11:00:00", .buy, 1, zu: dezimal("99.96")),
        buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("1.1"), zu: 105)]
    #expect(Positionsbildung.bilde(buchungen).trades.map { $0.rest == nil } == [true, true])
    #expect(verbilligt(buchungen) == ["S2"])
}

/// Das Urteil über einen Kauf steht mit seinem ersten verkauften Stück: K1 zu 1000, K2 zu 999,80, S1 verkauft 1,01
/// Stück (K1 und ein Hundertstel von K2). Treffer an S1, solange der Rest von K2 noch offen ist, und unverändert,
/// wenn S2 ihn verkauft. Vorher kam der Treffer an S1 erst mit S2.
@Test func vbrUrteilStehtMitDemErstenVerkauftenStueck() {
    let kaeufe = [buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 1000),
                  buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: dezimal("999.80"))]
    let erster = buchung("S1", "2026-10-15T11:00:00", .sell, dezimal("1.01"), zu: 1010)
    let zweiter = buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("0.99"), zu: 1010)
    #expect(verbilligt(kaeufe + [erster]) == ["S1"])
    #expect(verbilligt(kaeufe + [erster, zweiter]) == ["S1", "S2"])
}

/// Gegen eine andere Position zählt derselbe Anteil: Ein Hand-Trade zu 1000 ist offen, der Kauf zu 999,80 wird in
/// zwei Teilen verkauft, 0,99 und 0,01 Stück. Beide Trades tragen den Treffer. Vorher nur der große Teil: Am
/// Hundertstel Stück gemessen lagen die 0,20 unter der Rundung.
@Test func vbrAnderePositionMitKleinemTeilDesKaufs() {
    let offen = Trade(ManuellerTrade(symbol: "X", einstieg: zeit("2026-10-15T09:00:00"), ausstieg: zeit("2026-10-15T13:00:00"),
                                     markterwartung: .buy, groesse: 1, einstiegskurs: 1000, ausstiegskurs: 1005,
                                     produktart: .aktie).position(ticket: "TEST-H1"))
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T10:00:00", .buy, 1, zu: dezimal("999.80")),
        buchung("S1", "2026-10-15T11:00:00", .sell, dezimal("0.99"), zu: 1010),
        buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("0.01"), zu: 1010)]).trades
    #expect(trades.map { $0.rest == nil } == [true, true])
    #expect(befund([offen] + trades)?.trades == ["S1", "S2"])
}

/// Zwei Käufe am selben Buchungstag ohne Uhrzeit sind zwei gebuchte Beträge: K1 zehn Stück zu 117,01, am Folgetag
/// zweimal 0,45 Stück zum selben Börsenkurs, gebucht je 52,65 (genau 52,6545). Zusammen stehen 0,9 Stück zu 117,00
/// da: kein Verbilligen. Als ein Betrag gezählt, läge der Cent über der Rundung. Kontrolle: zum Börsenkurs 116,90
/// (gebucht je 52,61) ist es eines.
@Test func vbrZweiKaeufeAmSelbenTagSindZweiGebuchteBetraege() {
    func faelle(betrag: String) -> [Ausfuehrung] {
        [buchung("K1", "2026-10-14T09:00:00", .buy, 10, zu: dezimal("117.01")),
         buchung("K2", "2026-10-15T00:00:00", .buy, dezimal("0.45"), zu: dezimal("117.01"), betrag: dezimal(betrag),
                 nurDatum: true),
         buchung("K3", "2026-10-15T00:00:00", .buy, dezimal("0.45"), zu: dezimal("117.01"), betrag: dezimal(betrag),
                 nurDatum: true),
         buchung("S1", "2026-10-16T12:00:00", .sell, dezimal("10.9"), zu: 120)]
    }
    #expect(verbilligt(faelle(betrag: "52.65")) == nil)
    #expect(verbilligt(faelle(betrag: "52.61")) == ["S1"])
}

/// Datei einer App vor 0.66.0: Die Lose tragen keinen Anteil, jedes zählt als ein gebuchter Betrag. Der Teil eines
/// Kaufs steht dort mit einem zu großen Rundungsmaß, bis die App neu exportiert: Der Treffer aus
/// `vbrRestEinesKaufsImBestand` fehlt, ein Abstand über dem Maß bleibt einer.
@Test func vbrDateiOhneAnteilZaehltJedesLosAlsEinenBetrag() {
    func ohneAnteil(k2: String) -> [Trade] {
        Positionsbildung.bilde([
            buchung("K1", "2026-10-15T09:00:00", .buy, 10, zu: 100),
            buchung("S1", "2026-10-15T10:00:00", .sell, dezimal("9.9"), zu: 105),
            buchung("K2", "2026-10-15T11:00:00", .buy, 1, zu: dezimal(k2)),
            buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("1.1"), zu: 105)]).trades.map { trade in
                var alt = trade
                alt.lose = trade.lose?.map { los in
                    var ohne = los
                    ohne.buchungen = nil
                    return ohne
                }
                return alt
            }
    }
    #expect(befund(ohneAnteil(k2: "99.96")) == nil)
    #expect(befund(ohneAnteil(k2: "99.90"))?.trades == ["S2"])
}

// MARK: Nr. 114 Cent-Rundung im Vergleich

/// Derselbe Börsenkurs 117,01 mit Bruchstücken: 0,7 Stück kosten gebucht 81,91 (117,0143 je Stück), 0,3 Stück 35,10
/// (117,00). Der Unterschied kommt nur aus der Rundung der Beträge: kein Verbilligen, zusammen oder getrennt
/// verkauft. Vorher getrennt verkauft ein Treffer an S2.
@Test func vbGleicherBoersenkursMitBruchstuecken() {
    let kaeufe = [
        buchung("K1", "2026-10-15T09:00:00", .buy, dezimal("0.7"), zu: dezimal("117.01"), betrag: dezimal("81.91")),
        buchung("K2", "2026-10-15T10:00:00", .buy, dezimal("0.3"), zu: dezimal("117.01"), betrag: dezimal("35.10"))]
    let getrennt = kaeufe + [buchung("S1", "2026-10-15T11:00:00", .sell, dezimal("0.7"), zu: 120),
                             buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("0.3"), zu: 120)]
    #expect(Positionsbildung.bilde(getrennt).trades.map(\.id) == ["S1", "S2"])
    #expect(verbilligt(getrennt) == nil)
    #expect(verbilligt(kaeufe + [buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 120)]) == nil)
}

/// Kontrolle: Der Nachkauf zum Börsenkurs 116,90 (gebucht 35,07) liegt weiter unter dem ersten Kauf, als die Rundung
/// ausmachen kann: Treffer.
@Test func vbTiefererBoersenkursMitBruchstueckenKontrolle() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, dezimal("0.7"), zu: dezimal("117.01"), betrag: dezimal("81.91")),
        buchung("K2", "2026-10-15T10:00:00", .buy, dezimal("0.3"), zu: dezimal("116.90"), betrag: dezimal("35.07")),
        buchung("S1", "2026-10-15T11:00:00", .sell, dezimal("0.7"), zu: 120),
        buchung("S2", "2026-10-15T12:00:00", .sell, dezimal("0.3"), zu: 120)]
    #expect(verbilligt(buchungen) == ["S2"])
}

/// Kontrolle: Ein ganzes Stück zu 100,00 und eines zu 99,99 sind ohne Rundung gebucht. Der Cent ist echt und bleibt
/// ein Treffer, zusammen oder getrennt verkauft, auch über einen Split 1 zu 3 oder eine Zusammenlegung 3 zu 1
/// zwischen den Verkäufen, wo Stückzahl und Kurs Drittel tragen.
@Test func vbEinCentTieferBeiGanzenStueckenKontrolle() {
    let kaeufe = [buchung("K1", "2026-10-12T09:00:00", .buy, 1, zu: 100),
                  buchung("K2", "2026-10-12T10:00:00", .buy, 1, zu: dezimal("99.99"))]
    #expect(verbilligt(kaeufe + [buchung("S1", "2026-10-12T11:00:00", .sell, 2, zu: 105)]) == ["S1"])
    let erster = buchung("S1", "2026-10-12T11:00:00", .sell, 1, zu: 105)
    #expect(verbilligt(kaeufe + [erster, buchung("S2", "2026-10-14T10:00:00", .sell, 1, zu: 105)]) == ["S2"])
    let nachSplit = Positionsbildung.bilde(kaeufe + [erster, buchung("S2", "2026-10-14T10:00:00", .sell, 3, zu: 35)],
                                           kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: 2)]).trades
    #expect(nachSplit.map(\.lots) == [1, 3])
    #expect(befund(nachSplit)?.trades == ["S2"])
    let drittel = dezimal("0.3333333333")
    let zusammen = Positionsbildung.bilde(kaeufe + [erster, buchung("S2", "2026-10-14T10:00:00", .sell, drittel, zu: 315)],
                                          kapitalmassnahmen: [split("2026-10-13T00:00:00", zusatz: drittel - 1)]).trades
    #expect(zusammen.map(\.lots) == [1, drittel])
    #expect(befund(zusammen)?.trades == ["S2"])
}

/// Der Vergleich selbst mit gebuchten Beträgen: je Kauf ein halber Cent durch die Stückzahl seiner Seite.
@Test func vbVergleichMitCentRundung() {
    typealias Posten = Fehlermuster.Einstiege.Posten
    let pruefe = Fehlermuster.Einstiege.schlechter
    /// Stücke mit gebuchtem Betrag; `anteil`: so viel vom gebuchten Betrag ihres Kaufs steht hinter ihnen.
    func gebucht(_ stueck: String, _ betrag: String, faktor: Decimal? = nil, anteil: String = "1") -> Posten {
        Posten(stueck: dezimal(stueck), einstand: dezimal(betrag), buchungen: dezimal(anteil), faktor: faktor)
    }
    // Ganze Stücke, ein Cent Abstand: genau an der Grenze, und die zählt als Treffer.
    #expect(pruefe([gebucht("1", "99.99")], [gebucht("1", "100")], .buy))
    #expect(!pruefe([gebucht("1", "100")], [gebucht("1", "100")], .buy))
    // Bruchstücke: 117,00 gegen 117,0143 liegt innerhalb der Rundung (0,0238), 116,90 nicht.
    #expect(!pruefe([gebucht("0.3", "35.10")], [gebucht("0.7", "81.91")], .buy))
    #expect(pruefe([gebucht("0.3", "35.07")], [gebucht("0.7", "81.91")], .buy))
    // Leerverkauf: Schlechter ist der höhere Kurs, mit derselben Rundung.
    #expect(!pruefe([gebucht("0.7", "81.91")], [gebucht("0.3", "35.10")], .sell))
    #expect(pruefe([gebucht("0.7", "82.00")], [gebucht("0.3", "35.10")], .sell))
    // Ein Kurs laut Ticket ist nicht gerundet: Ein halber Pip Abstand ist echt.
    #expect(pruefe([Posten(kurs: dezimal("1.09995"))], [Posten(kurs: dezimal("1.1"))], .buy))
    // Bestand aus zwei Käufen zu 100 und 120: Der Schnitt 110 zählt, mit einem halben Cent je Kauf.
    let bestand = [gebucht("1", "100"), gebucht("1", "120")]
    #expect(!pruefe([gebucht("1", "110")], bestand, .buy))
    #expect(!pruefe([gebucht("1", "109.995")], bestand, .buy))
    #expect(pruefe([gebucht("1", "109.99")], bestand, .buy))
    // Über einen Split 1 zu 3: 99,99 für drei neue Stücke gegen 100 für ein altes. Abstand und Rundung sind beide
    // ein Drittel Cent; das Rauschen der Rechnung kippt den Treffer nicht.
    #expect(pruefe([gebucht("3", "99.99")], [gebucht("1", "100", faktor: 3)], .buy))
    #expect(!pruefe([gebucht("3", "100")], [gebucht("1", "100", faktor: 3)], .buy))
    // Ein Kauf, den zwei Verkäufe unter sich teilen, ist ein gebuchter Betrag: Jede Hälfte trägt ihren halben
    // Anteil, derselbe Cent Abstand bleibt ein Treffer. Als zwei Beträge gezählt, läge er unter der Rundung.
    let haelften = [gebucht("0.5", "49.995", anteil: "0.5"), gebucht("0.5", "49.995", anteil: "0.5")]
    #expect(pruefe(haelften, [gebucht("1", "100")], .buy))
    #expect(!pruefe([gebucht("0.5", "49.995"), gebucht("0.5", "49.995")], [gebucht("1", "100")], .buy))
    // Vom Bestand liegt noch ein Zehntel Stück eines Kaufs über zehn Stück: Es trägt ein Hundertstel seines halben
    // Cents. Vier Cent Abstand sind echt. Als ganzer Betrag gezählt (fünf Cent auf 0,1 Stück), fehlte der Treffer.
    #expect(pruefe([gebucht("1", "99.96")], [gebucht("0.1", "10", anteil: "0.01")], .buy))
    #expect(!pruefe([gebucht("1", "99.96")], [gebucht("0.1", "10")], .buy))
    // Ohne Stücke auf einer Seite gibt es nichts zu vergleichen.
    #expect(!pruefe([], bestand, .buy))
    #expect(!pruefe(bestand, [], .buy))
}
