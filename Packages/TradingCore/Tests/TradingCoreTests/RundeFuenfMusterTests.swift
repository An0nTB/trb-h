import Foundation
import Testing
@testable import TradingCore

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Fehlermuster und Gruppen“: F3 („Verbilligen“
/// vergleicht den Mischkurs des Verkaufs), FÜ2 („Stärken und Schwächen“ lässt Trades ohne Setup weg) und, aus der
/// Durchsicht zu F1, die Stellen, die für den Einstieg noch das Merkmal des ganzen Trades nahmen (Stunde,
/// Trade-Nummer am Tag, Heatmap, „Plan vor dem ersten Trade“). Kontrollen (Name endet auf „Kontrolle“) zeigen den
/// Fall daneben, der schon stimmte. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!

/// - Parameter bestand: zweiter Bestand desselben Namens „X“ in derselben Währung, wenn gesetzt.
private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     nurDatum: Bool = false, sparplan: Bool = false, bestand: String = "") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-X\(bestand)/EUR", name: "X",
                seite: seite, menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", sparplan: sparplan, produktart: .aktie)
}

/// Hand-Trade wie aus „Trade eintragen“: ein Stück Long. Ohne `zu` ist „Ausstiegszeit bekannt“ ausgeschaltet.
private func hand(_ id: String, _ symbol: String, auf: String, zu: String?, von: Decimal, nach: Decimal) -> Trade {
    Trade(ManuellerTrade(symbol: symbol, einstieg: zeit(auf), ausstieg: zu.map(zeit), markterwartung: .buy,
                         groesse: 1, einstiegskurs: von, ausstiegskurs: nach, produktart: .aktie).position(ticket: id))
}

private func verbilligt(_ buchungen: [Ausfuehrung], in zone: TimeZone = utc) -> [Trade.ID]? {
    Fehlermuster.pruefe(Positionsbildung.bilde(buchungen).trades, zeitzone: zone, kontowaehrung: "EUR")
        .first { $0.muster == .verbilligen }?.trades
}

// MARK: F3 Verbilligen vergleicht den Kurs der Eröffnung

/// K1 zu 100, K2 zu 110, S1 verkauft K1. Die Sparplan-Ausführung K3 zu 80 kommt nach S1 dazu, S2 verkauft K2 und K3.
/// K2 hat die Position bei offenem K1 zu 110 erhöht: teurer, kein Verbilligen. Der Mischkurs 95 von S2 sagt nichts
/// über den Einstieg K2.
@Test func r5F3VerbilligenNimmtDenKursDesEroeffnendenKaufs() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 110),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 105),
        buchung("K3", "2026-10-15T12:00:00", .buy, 1, zu: 80, sparplan: true),
        buchung("S2", "2026-10-15T13:00:00", .sell, 2, zu: 100)]
    let trades = Positionsbildung.bilde(buchungen).trades
    #expect(trades.map(\.id) == ["S1", "S2"])
    #expect(trades.map(\.openPrice) == [100, 95])
    #expect(verbilligt(buchungen) == nil)
}

/// Umgekehrt: K2 zu 90 unter dem Einstand 100 der offenen ersten Position, danach eine Sparplan-Ausführung zu 120.
/// S2 trägt den Mischkurs 105, der Einstieg K2 war trotzdem ein Nachkauf unter Einstand. Vorher verdeckte der
/// spätere Kauf den Treffer.
@Test func r5F3SpaetererTeurerKaufVerdecktDasVerbilligenNicht() {
    let buchungen = [
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 105),
        buchung("K3", "2026-10-15T12:00:00", .buy, 1, zu: 120, sparplan: true),
        buchung("S2", "2026-10-15T13:00:00", .sell, 2, zu: 100)]
    #expect(Positionsbildung.bilde(buchungen).trades.map(\.openPrice) == [100, 105])
    #expect(verbilligt(buchungen) == ["S2"])
}

@Test func r5F3EchterNachkaufZuTieferemKursKontrolle() {
    #expect(verbilligt([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 105),
        buchung("S2", "2026-10-15T13:00:00", .sell, 1, zu: 100)]) == ["S2"])
}

/// Dieselbe Trennung an der ersten Position: Ihr Einstand ist, was bis zum Nachkauf gekauft war. Zwei Bestände
/// desselben Namens. Bestand A: 1 Stück zu 100 am 01.09., 1 Stück zu 300 am 03.09., beide am 10.09. verkauft
/// (Mischkurs 200). Bestand B kauft am 02.09. zu 150: Da lag in A nur das Stück zu 100, B ist teurer, kein
/// Verbilligen. Vorher 150 < 200: Treffer. Umgekehrt mit dem zweiten Kauf in A zu 20 (Mischkurs 60) und B zu 90:
/// unter den 100, Treffer; vorher 90 > 60, keiner. Seit Kern 0.66.0 wird jeder Kauf beurteilt (Doc 02 Nr. 106):
/// Der zweite Kauf in A zu 20 liegt unter den 100 des eigenen Bestands, auch SA ist ein Treffer.
@Test func r5F3ErstePositionZaehltNurWasSchonGekauftWar() {
    func faelle(zweiterKaufA: Decimal, kaufB: Decimal) -> [Ausfuehrung] {
        [buchung("KA1", "2026-09-01T09:00:00", .buy, 1, zu: 100),
         buchung("KB1", "2026-09-02T09:00:00", .buy, 1, zu: kaufB, bestand: "2"),
         buchung("KA2", "2026-09-03T09:00:00", .buy, 1, zu: zweiterKaufA),
         buchung("SB", "2026-09-05T09:00:00", .sell, 1, zu: 100, bestand: "2"),
         buchung("SA", "2026-09-10T09:00:00", .sell, 2, zu: 100)]
    }
    let trades = Positionsbildung.bilde(faelle(zweiterKaufA: 300, kaufB: 150)).trades
    #expect(trades.map { "\($0.id) \($0.symbol) \($0.openPrice)" }.sorted() == ["SA X 200", "SB X 150"])
    #expect(verbilligt(faelle(zweiterKaufA: 300, kaufB: 150)) == nil)
    #expect(verbilligt(faelle(zweiterKaufA: 20, kaufB: 90)) == ["SA", "SB"])
}

/// Westlich von UTC kann der Kauf nur mit Datum im Kalender des Nutzers hinter einem Kauf mit Uhrzeit stehen, den
/// FIFO erst nach ihm verkauft. UTC−7: Kauf nur mit Datum am 15.10. zu 120 (dort ab 07:00 UTC), Kauf um 06:30 UTC zu
/// 100 (dort der 14.10. um 23:30), Kauf am 16.10. zu 200. S1 verkauft das Stück zu 120, S2 die anderen beiden
/// (Mischkurs 150). Als der Kauf zu 120 dazukam, lag nur das Stück zu 100 im Bestand: teurer, kein Verbilligen.
/// Vorher 120 < 150: Treffer an S1.
@Test func r5F3SpaetererKaufDerErstenPositionWestlichVonUTC() {
    let buchungen = [
        buchung("KD", "2026-10-15T00:00:00", .buy, 1, zu: 120, nurDatum: true),
        buchung("KT", "2026-10-15T06:30:00", .buy, 1, zu: 100),
        buchung("K3", "2026-10-16T12:00:00", .buy, 1, zu: 200),
        buchung("S1", "2026-10-17T12:00:00", .sell, 1, zu: 150),
        buchung("S2", "2026-10-18T12:00:00", .sell, 2, zu: 150)]
    #expect(Positionsbildung.bilde(buchungen).trades.map { "\($0.id) \($0.openPrice)" } == ["S1 120", "S2 150"])
    #expect(verbilligt(buchungen, in: phoenix) == nil)
}

/// Ein gewöhnlicher Kauf und eine Sparplan-Ausführung am selben Tag, beide nur mit Datum: Der Einstieg ist der
/// gewöhnliche Kauf zu 90, unter den 100 der offenen ersten Position. Vorher der Mischkurs 110 mit der
/// Sparplan-Ausführung zu 130: kein Treffer.
@Test func r5F3GewoehnlicherKaufNebenSparplanAmSelbenTag() {
    let buchungen = [
        buchung("K1", "2026-10-14T09:00:00", .buy, 1, zu: 100),
        buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 90, nurDatum: true),
        buchung("K3", "2026-10-15T00:00:00", .buy, 1, zu: 130, nurDatum: true, sparplan: true),
        buchung("S1", "2026-10-16T09:00:00", .sell, 1, zu: 105),
        buchung("S2", "2026-10-17T09:00:00", .sell, 2, zu: 105)]
    #expect(Positionsbildung.bilde(buchungen).trades.map(\.openPrice) == [100, 110])
    #expect(verbilligt(buchungen) == ["S2"])
}

/// Ein Kauf, den zwei Verkäufe unter sich teilen: K1 zu 100, K2 zwei Stück zu 90, S1 verkauft K1 und ein Stück aus
/// K2, S2 das andere. K2 lag unter den 100 von K1: Treffer an S2, vorher wie nachher. Seit Kern 0.66.0 trägt ihn
/// auch S1: Hinter ihm steht das andere Stück desselben Nachkaufs (Doc 02 Nr. 106).
@Test func r5F3GeteilterKaufKontrolle() {
    #expect(verbilligt([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 2, zu: 90),
        buchung("S1", "2026-10-15T11:00:00", .sell, 2, zu: 105),
        buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 105)]) == ["S1", "S2"])
}

/// Bis Kern 0.65.0 eine bekannte Grenze: Beurteilt wurde nur die Eröffnung eines Trades. Der gewöhnliche Kauf K3 zu
/// 80 kommt nach S1 zu K2 (110) dazu und wird mit ihm verkauft. Seit Kern 0.66.0 wird er beurteilt (Doc 02
/// Nr. 106): 80 liegt unter den 110 des Bestands, Treffer an S2. K2 selbst war teurer als der offene Bestand.
/// Noch früher meldete der Mischkurs 95 den Trade aus dem falschen Grund: gegen K1, das bei K3 schon verkauft war.
/// Mit K3 zu 115 ist es keiner.
@Test func r5F3SpaetererKaufImSelbenTradeWirdBeurteilt() {
    func faelle(k3: Decimal) -> [Ausfuehrung] {
        [buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 100), buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 110),
         buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 105),
         buchung("K3", "2026-10-15T12:00:00", .buy, 1, zu: k3),
         buchung("S2", "2026-10-15T13:00:00", .sell, 2, zu: 100)]
    }
    #expect(verbilligt(faelle(k3: 80)) == ["S2"])
    #expect(verbilligt(faelle(k3: 115)) == nil)
}

/// Der Kurs eines Kaufs und der Bestand davor je Trade: Der Kauf am Beginn steht mit seinem eigenen Einstand da,
/// nicht mit dem Mischkurs des Verkaufs, und im Bestand liegt nur, was vor der Stelle gekauft war. Ohne Einstand je
/// Kauf (Hand-Trade) steht für die Eröffnung der Einstiegskurs des Trades. Seit Kern 0.66.0 über `Sicht.kauf` und
/// `Sicht.bestand` statt über `Teil.einstiegskurs` und `Teil.einstand(vor:)`; die Zahlen sind dieselben.
@Test func r5F3EinstiegskursIstDerKaufAmBeginn() throws {
    typealias Stelle = Regelposition.Kaufstelle
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 110),
        buchung("K2", "2026-10-15T12:00:00", .buy, 3, zu: 70),
        buchung("S1", "2026-10-15T13:00:00", .sell, 4, zu: 100)]).trades
    let kalender = Tiefenanalyse.kalender(utc)
    let trade = try #require(trades.first)
    #expect(trade.openPrice == 80)
    let teil = Regelposition.Teil(trade, ohneBetrag: true, kalender: kalender)
    let sicht = Fehlermuster.Einstiege.Sicht(trade: trade, teil: teil, position: trade.positionsschluessel)
    let beginn = sicht.kauf(an: teil.beginn)
    #expect(beginn?.einstand == 110)
    #expect(beginn?.stueck == 1)
    #expect(beginn?.buchungen == 1)
    #expect(teil.eigeneKaeufe == [Stelle(zeit("2026-10-15T09:00:00")), Stelle(zeit("2026-10-15T12:00:00"))])
    // Was vor 12:00 gekauft war: nur K1. Vor 09:00 nichts, nach 12:00 beide Käufe.
    let vorZwoelf = sicht.bestand(vor: Stelle(zeit("2026-10-15T12:00:00")))
    #expect(vorZwoelf == beginn)
    #expect(sicht.bestand(vor: Stelle(zeit("2026-10-15T09:00:00"))) == nil)
    let danach = sicht.bestand(vor: Stelle(zeit("2026-10-15T12:30:00")))
    #expect(danach?.einstand == 320)
    #expect(danach?.stueck == 4)
    #expect(danach?.buchungen == 2)
    // Hand-Trade: kein Einstand je Kauf, der Einstiegskurs des Trades steht für die Eröffnung.
    let ticket = hand("TEST-H1", "X", auf: "2026-10-15T09:00:00", zu: "2026-10-15T10:00:00", von: 100, nach: 110)
    let ticketTeil = Regelposition.Teil(ticket, ohneBetrag: true, kalender: kalender)
    let ticketSicht = Fehlermuster.Einstiege.Sicht(trade: ticket, teil: ticketTeil, position: ticket.positionsschluessel)
    let eroeffnung = ticketSicht.kauf(an: ticketTeil.beginn)
    #expect(eroeffnung == Fehlermuster.Einstiege.Posten(kurs: 100))
    #expect(ticketTeil.eigeneKaeufe == [ticketTeil.beginn])
}

// MARK: FÜ2 Stärken und Schwächen: Trades ohne Setup sind eine Gruppe

/// Zwanzig Hand-Trades, je eigenes Symbol, 09:00 bis 09:30: die ersten zehn gewinnen je 10, die anderen verlieren
/// je 10. Wochentag, Stunde, Haltedauer und Monat stehen damit bei 0, jedes Symbol hat einen Trade.
private func fue2Trades() -> [Trade] {
    (1...20).map { n in
        let name = n < 10 ? "X0\(n)" : "X\(n)"
        return hand("TEST-\(name)", name, auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 100,
                    nach: n <= 10 ? 110 : 90)
    }
}

private func fue2Setups(_ karte: String) -> [Trade.ID: String] {
    Dictionary(uniqueKeysWithValues: fue2Trades().prefix(10).map { ($0.id, karte) })
}

private func kurz(_ gruppen: [Tiefenanalyse.Gruppenbefund]) -> [String] {
    gruppen.map { "\($0.dimension) \($0.schluessel)|\($0.anzahl) \($0.netto)" }
}

/// Zehn Trades mit der Karte „Day“ gewinnen je 10, zehn ohne Setup verlieren je 10. Die Karte ist die Stärke, die
/// Trades ohne Setup sind die Schwäche: in jeder Gruppierung eine eigene Gruppe.
@Test func r5FUE2TradesOhneSetupSindEineGruppe() {
    let s = Tiefenanalyse.staerkenUndSchwaechen(fue2Trades(), zeitzone: utc, setups: fue2Setups("Day"))
    #expect(kurz(s.staerkste) == ["setup Day|10 100"])
    #expect(kurz(s.schwaechste) == ["setup |10 -100"])
    #expect(s.schwaechste.first?.schluessel == Tiefenanalyse.Gruppenbefund.ohneSetup)
    #expect(s.schwaechste.first?.tradeIDs.sorted() == (11...20).map { "TEST-X\($0)" })
}

/// Eine Karte, die wie der Platzhalter der Zeitgruppen heißt, bleibt eine Setup-Gruppe. Ebenso ein Symbol.
@Test func r5FUE2KarteNamensOhneUhrzeitBleibt() {
    let s = Tiefenanalyse.staerkenUndSchwaechen(fue2Trades(), zeitzone: utc, setups: fue2Setups("ohneUhrzeit"))
    #expect(kurz(s.staerkste) == ["setup ohneUhrzeit|10 100"])
    let einSymbol = (1...10).map {
        hand("TEST-S\($0)", "ohneUhrzeit", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", von: 100, nach: 110)
    }
    let gruppen = Tiefenanalyse.gruppenbefunde(einSymbol, zeitzone: utc, setups: [:])
    #expect(kurz(gruppen.filter { $0.dimension == .symbol }) == ["symbol ohneUhrzeit|10 100"])
}

/// Ohne jedes Setup gibt es die Dimension Setup nicht: Die Gruppe „ohne Setup“ wäre das ganze Konto. Und bei Stunde
/// und Haltedauer bleibt „ohne Uhrzeit“ keine Gruppe.
@Test func r5FUE2OhneJedesSetupKeineSetupGruppeKontrolle() {
    let ohneSetups = Tiefenanalyse.gruppenbefunde(fue2Trades(), zeitzone: utc, setups: [:])
    #expect(ohneSetups.filter { $0.dimension == .setup }.isEmpty)
    let nurDatum = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("S1", "2026-10-16T00:00:00", .sell, 1, zu: 110, nurDatum: true)]).trades
    let gruppen = Tiefenanalyse.gruppenbefunde(nurDatum, zeitzone: utc, setups: [:])
    #expect(gruppen.filter { $0.dimension == .stunde || $0.dimension == .haltedauer }.isEmpty)
    #expect(gruppen.map(\.dimension) == [.wochentag, .symbol, .monat])
}

/// Die App reicht die Setups des ganzen Kontos herein, die Trades nach Monat und Wert gefiltert. Trägt keiner der
/// Trades ein Setup, gibt es die Dimension nicht: Die Gruppe „ohne Setup“ wäre die ganze Auswahl.
@Test func r5FUE2SetupsNurAusserhalbDerAuswahlKeineSetupGruppeKontrolle() {
    let gruppen = Tiefenanalyse.gruppenbefunde(fue2Trades(), zeitzone: utc, setups: ["TEST-ANDERER": "Day"])
    #expect(gruppen.filter { $0.dimension == .setup }.isEmpty)
    let s = Tiefenanalyse.staerkenUndSchwaechen(fue2Trades(), zeitzone: utc, setups: ["TEST-ANDERER": "Day"])
    #expect(s.staerkste.isEmpty && s.schwaechste.isEmpty)
}

/// Auch bei den Mustern ist ein Symbol, das wie der Platzhalter heißt, eine Gruppe wie jede andere. Vorher galt es
/// in jeder Aufteilung als „ohne Uhrzeit“: Es fiel aus den Mustern und aus dem Vergleichsrest der anderen Gruppen.
@Test func r5FUE2SymbolNamensOhneUhrzeitIstEinMuster() {
    let trades = (1...4).map { n in
        hand("TEST-A\(n)", n <= 2 ? "ohneUhrzeit" : "X", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00",
             von: 100, nach: n <= 2 ? 110 : 90)
    }
    let muster = MusterFinder.finde(trades, zeitzone: utc, aufteilungen: [.symbol], mindestanzahl: 2)
    #expect(muster.map { "\($0.schluessel) \($0.anzahl) \($0.anzahlRest) \($0.effekt)" }.sorted()
        == ["X 2 2 -20", "ohneUhrzeit 2 2 20"])
    #expect(Aufteilung.allCases.filter(\.hatZeitplatzhalter) == [.stunde, .tradeNummerAmTag, .haltedauer])
}

// MARK: Uhrzeit des Einstiegs statt Merkmal des Trades (Durchsicht zu F1)

/// Hand-Trade ohne Ausstiegszeit: Der Trade trägt „nur Datum“ für seinen Schluss, sein Einstieg hat eine Uhrzeit.
private func ohneAusstiegszeit(_ id: String, auf iso: String) -> Trade {
    hand(id, "X", auf: iso, zu: nil, von: 100, nach: 110)
}

/// Kauf um 10:00 mit Uhrzeit, Verkauf nur mit Datum: Auch hier kennt der Einstieg seine Stunde.
private func kaufMitUhrzeitVerkaufNurDatum() -> [Trade] {
    Positionsbildung.bilde([buchung("K1", "2026-10-15T10:00:00", .buy, 1, zu: 100),
                            buchung("S1", "2026-10-16T00:00:00", .sell, 1, zu: 110, nurDatum: true)]).trades
}

private func schluessel(_ trades: [Trade], _ dimension: Aufteilung) -> [String] {
    Kennzahlen.aufschluesseln(trades, nach: dimension, zeitzone: utc).map(\.schluessel)
}

/// Einstieg um 11:00: Der Trade steht bei der Stunde unter 11. Vorher stand er unter „ohne Uhrzeit“, weil das
/// Merkmal des Trades auch für den Einstieg galt. Die Haltedauer braucht beide Seiten und bleibt unbekannt.
@Test func r5StundeNimmtDieUhrzeitDesEinstiegs() {
    let trade = ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T11:00:00")
    #expect(trade.nurDatum)
    #expect(!trade.einstiegOhneUhrzeit(im: Tiefenanalyse.kalender(utc)))
    #expect(schluessel([trade], .stunde) == ["11"])
    #expect(schluessel(kaufMitUhrzeitVerkaufNurDatum(), .stunde) == ["10"])
    #expect(schluessel([trade], .haltedauer) == [Gruppe.ohneUhrzeit])
    #expect(schluessel(kaufMitUhrzeitVerkaufNurDatum(), .haltedauer) == [Gruppe.ohneUhrzeit])
}

/// Zwei Einstiege um 09:00 und 11:00 sind am Tag der erste und der zweite Trade.
@Test func r5TradeNummerAmTagZaehltEinstiegeMitUhrzeit() {
    let trades = [ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T09:00:00"),
                  ohneAusstiegszeit("TEST-H2", auf: "2026-10-15T11:00:00")]
    #expect(schluessel(trades, .tradeNummerAmTag) == ["1", "2"])
}

/// Der 15.10.2026 ist ein Donnerstag: Der Trade steht in der Zelle Donnerstag, 11 Uhr.
@Test func r5HeatmapZeigtDenEinstiegMitUhrzeit() {
    let heatmap = Tiefenanalyse.heatmap([ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T11:00:00")], zeitzone: utc)
    #expect(heatmap.ohneUhrzeit == 0)
    #expect(heatmap.zellen.map { "\($0.wochentag) \($0.stunde) \($0.anzahl)" } == ["4 11 1"])
}

/// Plan um 10:00 geschrieben. Ein Einstieg um 11:00 liegt danach: Tag mit Plan. Ein Einstieg um 09:00 liegt davor:
/// Tag ohne Plan. Vorher waren beide Tage „unklar“, als hätte der Trade keine Uhrzeit.
@Test func r5PlanVorDemErstenTradeNimmtDenEinstiegMitUhrzeit() throws {
    let tag = try #require(Journaltag("2026-10-15"))
    let plan = Tagesnotiz(tag: tag, plan: "Nur Ausbrüche", planErstellt: zeit("2026-10-15T10:00:00"),
                          erstellt: zeit("2026-10-15T10:00:00"))
    func auswertung(_ einstieg: String) -> [Int] {
        let a = Planwirkung(trades: [ohneAusstiegszeit("TEST-H1", auf: einstieg)], notizen: [plan], zeitzone: utc)
        return [a.tageMitPlan, a.tageOhnePlan, a.tageUnklar]
    }
    #expect(auswertung("2026-10-15T11:00:00") == [1, 0, 0])
    #expect(auswertung("2026-10-15T09:00:00") == [0, 1, 0])
}

/// Kauf und Verkauf nur mit Datum: Stunde, Trade-Nummer und Heatmap kennen keine Uhrzeit, der Tag mit einem Plan
/// von 10:00 bleibt unklar.
@Test func r5KaufNurMitDatumBleibtOhneUhrzeitKontrolle() throws {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("S1", "2026-10-16T00:00:00", .sell, 1, zu: 110, nurDatum: true)]).trades
    #expect(trades.first?.einstiegOhneUhrzeit(im: Tiefenanalyse.kalender(utc)) == true)
    #expect(schluessel(trades, .stunde) == [Gruppe.ohneUhrzeit])
    #expect(schluessel(trades, .tradeNummerAmTag) == [Gruppe.ohneUhrzeit])
    #expect(Tiefenanalyse.heatmap(trades, zeitzone: utc).ohneUhrzeit == 1)
    let tag = try #require(Journaltag("2026-10-15"))
    let plan = Tagesnotiz(tag: tag, plan: "Nur Ausbrüche", planErstellt: zeit("2026-10-15T10:00:00"),
                          erstellt: zeit("2026-10-15T10:00:00"))
    #expect(Planwirkung(trades: trades, notizen: [plan], zeitzone: utc).tageUnklar == 1)
}

/// Der Kauf zur Eröffnung entscheidet, auch wenn der Trade mehrere Käufe hat. Kauf um 11:00 mit Uhrzeit, Nachkauf
/// nur mit Datum, ein Verkauf: Stunde 11. Umgekehrt Kauf nur mit Datum, Nachkauf und Verkauf mit Uhrzeit: ohne
/// Uhrzeit, wie vorher.
@Test func r5StundeBeiMehrerenKaeufenNimmtDenErsten() {
    let mitUhrzeit = Positionsbildung.bilde([
        buchung("K1", "2026-10-14T11:00:00", .buy, 1, zu: 100),
        buchung("K2", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("S1", "2026-10-16T12:00:00", .sell, 2, zu: 110)]).trades
    #expect(mitUhrzeit.first?.nurDatum == true)
    #expect(schluessel(mitUhrzeit, .stunde) == ["11"])
    #expect(Tiefenanalyse.heatmap(mitUhrzeit, zeitzone: utc).ohneUhrzeit == 0)
    let nurDatum = Positionsbildung.bilde([
        buchung("K1", "2026-10-14T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T11:00:00", .buy, 1, zu: 100),
        buchung("S1", "2026-10-16T12:00:00", .sell, 2, zu: 110)]).trades
    #expect(schluessel(nurDatum, .stunde) == [Gruppe.ohneUhrzeit])
    #expect(schluessel(nurDatum, .tradeNummerAmTag) == [Gruppe.ohneUhrzeit])
    #expect(Tiefenanalyse.heatmap(nurDatum, zeitzone: utc).ohneUhrzeit == 1)
}

/// Der Bericht zählt beides: Trades ohne Uhrzeit an Kauf oder Schluss, und davon die ohne Uhrzeit des Einstiegs.
/// Ein Hand-Trade ohne Ausstiegszeit und ein Trade nur mit Datum: 2 und 1. Das PDF nennt damit nicht mehr die
/// Stunde als fehlend für einen Trade, der unter seiner Stunde steht.
@Test func r5BerichtZaehltTradesOhneUhrzeitDesEinstiegsGetrennt() throws {
    let datum = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("S1", "2026-10-16T00:00:00", .sell, 1, zu: 110, nurDatum: true)]).trades
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    let bericht = Zeitraumbericht(trades: datum + [ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T11:00:00")],
                                  zeitraum: oktober, zeitzone: utc, kontowaehrung: "EUR")
    #expect(bericht.auswertung.trades.count == 2)
    #expect(bericht.tradesOhneUhrzeit == 2)
    #expect(bericht.tradesOhneEinstiegszeit == 1)
}
