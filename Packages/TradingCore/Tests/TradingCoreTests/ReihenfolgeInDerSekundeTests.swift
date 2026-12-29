import Foundation
import Testing
@testable import TradingCore

/// Siebte ChatGPT-Prüfung vom 28.12.2026, Befund HÜ1: Die Importer lasen nur ganze Sekunden. Zwei Käufe derselben
/// Sekunde standen damit gleichauf, und beim Laden des Journals entschied die Kennung des Vorgangs statt der
/// Börsenzeit, welcher Kauf zuerst abgeht (FIFO). Korrektur: Der Sekundenbruchteil steht als eigenes Merkmal an der
/// Ausführung (`Ausfuehrung.bruchteil`), `zeit` bleibt auf der ganzen Sekunde; Positionsbildung und Haltefrist
/// ordnen gleiche Sekunden danach. Jeder Test `hue1…` ohne „Kontrolle“ war vor der Korrektur rot. Nur erfundene
/// Daten, Zeiten in UTC.

private func folgeZeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private let folgeKrakenKopf =
    "\"txid\",\"ordertxid\",\"pair\",\"time\",\"type\",\"ordertype\",\"price\",\"cost\",\"fee\",\"vol\",\"margin\""

/// Eine Zeile des Kraken-Exports: ein Stück SOL gegen Euro, ohne Gebühr und ohne Margin.
private func folgeKrakenZeile(_ txid: String, _ zeit: String, _ typ: String, kurs: String) -> String {
    let felder = [txid, "O-" + txid, "SOL/EUR", zeit, typ, "limit", kurs, kurs, "0.00000", "1.00000000", "0.00000"]
    return felder.map { "\"" + $0 + "\"" }.joined(separator: ",")
}

/// Kraken-Datei lesen und die Ausführungen so reichen, wie der Speicher sie vor der Korrektur lieferte: nach Zeit,
/// dann nach Kennung des Vorgangs. Die Positionsbildung darf sich darauf nicht verlassen.
private func folgeKrakenNachKennung(_ zeilen: [String]) throws -> [Ausfuehrung] {
    let text = ([folgeKrakenKopf] + zeilen + [""]).joined(separator: "\n")
    return try KrakenCSV.lies(text).ausfuehrungen.sorted { ($0.zeit, $0.id) < ($1.zeit, $1.id) }
}

// MARK: Bruchteil lesen

@Test func hue1BruchteilAusUhrzeitUndZeitpunkt() {
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15.1234") == 123_400_000)
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15,5") == 500_000_000)
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15") == 0)
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15.000") == 0)
    // Mehr als neun Stellen: Der Rest fällt weg.
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15.1234567891234") == 123_456_789)
    // Kein Bruchteil hinter den Sekunden: Zeitzone oder Text zählen nicht.
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15Z") == 0)
    #expect(CSVWerte.bruchteil(uhrzeit: "10:01:15.x") == 0)
    #expect(CSVWerte.bruchteil(zeitpunkt: "2026-03-02 09:05:00.1234") == 123_400_000)
    #expect(CSVWerte.bruchteil(zeitpunkt: "2026-03-02T09:15:12.120Z") == 120_000_000)
    #expect(CSVWerte.bruchteil(zeitpunkt: "2026-03-30T10:00:00.25+02:00") == 250_000_000)
    #expect(CSVWerte.bruchteil(zeitpunkt: "2026-03-02 09:00:00 UTC") == 0)
    #expect(CSVWerte.bruchteil(zeitpunkt: "") == 0)
}

/// Die Zeit bleibt auf der ganzen Sekunde: Zwei Käufe derselben Sekunde sind weiter ein Zeitpunkt.
@Test func hue1KrakenZeitBleibtGanzeSekundeMitBruchteilDaneben() throws {
    let gelesen = try folgeKrakenNachKennung([
        folgeKrakenZeile("TZ-TEST-0001", "2026-10-15 09:00:00.1000", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TA-TEST-0002", "2026-10-15 09:00:00.9000", "buy", kurs: "101.00000")])
    let zeiten: [Date] = gelesen.map(\.zeit)
    #expect(zeiten == [folgeZeit("2026-10-15T09:00:00"), folgeZeit("2026-10-15T09:00:00")])
    let bruchteile: [String: Int] = Dictionary(uniqueKeysWithValues: gelesen.map { ($0.id, $0.bruchteil) })
    #expect(bruchteile == ["TZ-TEST-0001": 100_000_000, "TA-TEST-0002": 900_000_000])
    // Auch die Liste der offenen Käufe steht in der Reihenfolge der Börse, nicht der Kennung.
    let offen: [String] = Positionsbildung.bilde(gelesen).offen.map(\.id)
    #expect(offen == ["TZ-TEST-0001", "TA-TEST-0002"], "offen: \(offen)")
}

@Test func hue1TradeRepublicReichtMillisekundenDurch() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/R2/trade_republic_2026_komma.csv")
    let gelesen = try TradeRepublicCSV.lies(try String(contentsOf: url, encoding: .utf8))
    let kauf = try #require(gelesen.ausfuehrungen.first)
    #expect(kauf.zeit == folgeZeit("2026-03-02T09:15:12"))
    #expect(kauf.bruchteil == 120_000_000)
}

// MARK: Positionsbildung

/// Kraken: Kauf TZ um 09:00:00,1 zu 100, Kauf TA um 09:00:00,9 zu 101, Verkauf eines Stücks zu 105. Soll (FIFO): TZ
/// geht zuerst ab, Ergebnis +5, TA bleibt offen. Vorher ging TA ab (Kennung vor TZ): +4, TZ blieb offen.
@Test func hue1KrakenKaeufeDerselbenSekundeGehenNachBoersenzeitAb() throws {
    let bildung = Positionsbildung.bilde(try folgeKrakenNachKennung([
        folgeKrakenZeile("TZ-TEST-0001", "2026-10-15 09:00:00.1000", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TA-TEST-0002", "2026-10-15 09:00:00.9000", "buy", kurs: "101.00000"),
        folgeKrakenZeile("TS-TEST-0003", "2026-10-15 11:00:00.0000", "sell", kurs: "105.00000")]))
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(netto == [5], "Ergebnis: \(netto)")
    let offen: [String] = bildung.offen.map(\.id)
    #expect(offen == ["TA-TEST-0002"], "offen: \(offen)")
}

/// Kontrolle: Liegen die Käufe in verschiedenen Sekunden, geht TZ zuerst ab, mit und ohne Korrektur.
@Test func hue1KrakenKaeufeInVerschiedenenSekundenKontrolle() throws {
    let bildung = Positionsbildung.bilde(try folgeKrakenNachKennung([
        folgeKrakenZeile("TZ-TEST-0001", "2026-10-15 09:00:00.1000", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TA-TEST-0002", "2026-10-15 09:00:01.9000", "buy", kurs: "101.00000"),
        folgeKrakenZeile("TS-TEST-0003", "2026-10-15 11:00:00.0000", "sell", kurs: "105.00000")]))
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(netto == [5])
    let offen: [String] = bildung.offen.map(\.id)
    #expect(offen == ["TA-TEST-0002"])
}

/// Kontrolle: Nennt die Quelle keinen Bruchteil, bleibt es bei der Reihenfolge der Eingabe wie zuvor.
@Test func hue1OhneBruchteilGiltDieReihenfolgeDerEingabeKontrolle() throws {
    let bildung = Positionsbildung.bilde(try folgeKrakenNachKennung([
        folgeKrakenZeile("TZ-TEST-0001", "2026-10-15 09:00:00", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TA-TEST-0002", "2026-10-15 09:00:00", "buy", kurs: "101.00000"),
        folgeKrakenZeile("TS-TEST-0003", "2026-10-15 11:00:00", "sell", kurs: "105.00000")]))
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(netto == [4])
}

/// Verkauf um 09:00:00,1 und neuer Kauf um 09:00:00,9: Der Verkauf leert den Bestand, der Kauf beginnt eine neue
/// Position. Vorher stand der Kauf der Sekunde vor dem Verkauf (Stufe), der Bestand wurde nie leer, und der zweite
/// Trade hing an der Position von 08:00.
@Test func hue1VerkaufVorKaufInDerselbenSekundeSchliesstDiePosition() throws {
    let bildung = Positionsbildung.bilde(try folgeKrakenNachKennung([
        folgeKrakenZeile("TA-TEST-0001", "2026-10-15 08:00:00.0000", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TB-TEST-0002", "2026-10-15 09:00:00.1000", "sell", kurs: "105.00000"),
        folgeKrakenZeile("TC-TEST-0003", "2026-10-15 09:00:00.9000", "buy", kurs: "106.00000"),
        folgeKrakenZeile("TD-TEST-0004", "2026-10-15 10:00:00.0000", "sell", kurs: "110.00000")]))
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(netto == [5, 4])
    let zweiter = try #require(bildung.trades.last)
    #expect(zweiter.openTime == folgeZeit("2026-10-15T09:00:00"))
    #expect(zweiter.positionsbeginn == nil, "Beginn: \(String(describing: zweiter.positionsbeginn))")
}

/// Kontrolle: Ohne Bruchteile zählt in derselben Sekunde der Kauf vor dem Verkauf, der zweite Trade gehört zur
/// Position von 08:00.
@Test func hue1OhneBruchteilZaehltKaufVorVerkaufKontrolle() throws {
    let bildung = Positionsbildung.bilde(try folgeKrakenNachKennung([
        folgeKrakenZeile("TA-TEST-0001", "2026-10-15 08:00:00", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TB-TEST-0002", "2026-10-15 09:00:00", "sell", kurs: "105.00000"),
        folgeKrakenZeile("TC-TEST-0003", "2026-10-15 09:00:00", "buy", kurs: "106.00000"),
        folgeKrakenZeile("TD-TEST-0004", "2026-10-15 10:00:00", "sell", kurs: "110.00000")]))
    let netto: [Decimal] = bildung.trades.map(\.netProfit)
    #expect(netto == [5, 4])
    #expect(bildung.trades.last?.positionsbeginn == folgeZeit("2026-10-15T08:00:00"))
}

// MARK: Haltefrist

/// Die Steuer-Orientierung für Krypto nimmt denselben Kauf wie die Positionsbildung: den früheren der Sekunde.
@Test func hue1HaltefristNimmtDenFrueherenKaufDerSekunde() throws {
    let ausfuehrungen = try folgeKrakenNachKennung([
        folgeKrakenZeile("TZ-TEST-0001", "2026-10-15 09:00:00.1000", "buy", kurs: "100.00000"),
        folgeKrakenZeile("TA-TEST-0002", "2026-10-15 09:00:00.9000", "buy", kurs: "101.00000"),
        folgeKrakenZeile("TS-TEST-0003", "2026-10-16 11:00:00.0000", "sell", kurs: "105.00000")])
    let jahr = KryptoHaltefrist.jahr(2026, ausfuehrungen: ausfuehrungen, zeitzone: TimeZone(secondsFromGMT: 0)!)
    let einstand: [Decimal?] = jahr.lose.map(\.einstand)
    #expect(einstand == [100], "Einstand: \(einstand)")
}
