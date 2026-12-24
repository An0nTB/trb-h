import Foundation
import Testing
@testable import TradingCore

/// Das Merkmal „Kauf ohne eigene Entscheidung“ (Doc 02 Nr. 88, 23.12.2026): an der Ausführung, am Kauf hinter
/// einem Trade, an der offenen Position und im Export. Erfundene Buchungen; die Krypto-Dateien sind die
/// synthetischen aus `Fixtures/Krypto`.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal = 1, preis: Decimal = 50, name: String,
                  sparplan: Bool = false, ertrag: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .buy, menge: menge,
                preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR", sparplan: sparplan, ertrag: ertrag)
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal = 1, preis: Decimal = 50, name: String) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-" + name, name: name, seite: .sell, menge: menge,
                preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func offene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

private func fixture(_ pfad: String) throws -> String {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Krypto/\(pfad)")
    return try String(contentsOf: url, encoding: .utf8)
}

// MARK: Merkmal an der Ausführung

@Test func nr88SparplanUndErtragSindAutomatisch() {
    #expect(!kauf("A", "2026-09-01T09:00:00Z", name: "A").automatisch)
    #expect(kauf("A", "2026-09-01T09:00:00Z", name: "A", sparplan: true).automatisch)
    #expect(kauf("A", "2026-09-01T09:00:00Z", name: "A", ertrag: true).automatisch)
}

@Test func nr88CoinbaseUndBitpandaKennzeichnenErtraege() throws {
    // Coinbase: Staking Income, Rewards Income und Learning Reward sind Käufe zum Marktwert mit Gutschrift daneben.
    let coinbase = try CoinbaseCSV.lies(fixture("Coinbase/coinbase_v4.csv"))
    #expect(coinbase.ausfuehrungen.filter(\.ertrag).map { String($0.id.suffix(7)) } == ["0000008", "0000009", "0000010"])
    #expect(coinbase.ausfuehrungen.filter(\.ertrag).allSatisfy { kauf in
        kauf.seite == .buy && coinbase.geldbewegungen.contains { $0.id == Kontobewegungen.ertragskennung(kauf.id) }
    })
    // Bitpanda: „rewards“.
    let bitpanda = try BitpandaCSV.lies(fixture("Bitpanda/bitpanda_neu.csv"))
    #expect(bitpanda.ausfuehrungen.filter(\.ertrag).map(\.id) == ["SYN-BP-0004"])
    #expect(bitpanda.geldbewegungen.contains { $0.id == "SYN-BP-0004-ertrag" })
}

@Test func nr88ErtragKommtAusDerGeldbewegungDaneben() {
    // So erkennt der Speicher Erträge, die eine ältere App importiert hat: an der Gutschrift mit der Kennung des Kaufs.
    var bewegungen = Kontobewegungen()
    bewegungen.ausfuehrungen = [kauf("C1", "2026-09-01T09:00:00Z", name: "ETH"),
                                kauf("C2", "2026-09-01T10:00:00Z", name: "ETH"),
                                verkauf("C3", "2026-09-02T10:00:00Z", name: "ETH")]
    bewegungen.geldbewegungen = [
        Geldbewegung(id: Kontobewegungen.ertragskennung("C1"), zeit: zeit("2026-09-01T09:00:00Z"), art: .zinsen,
                     betrag: 50, waehrung: "EUR"),
        Geldbewegung(id: Kontobewegungen.ertragskennung("C3"), zeit: zeit("2026-09-02T10:00:00Z"), art: .zinsen,
                     betrag: 50, waehrung: "EUR"),
        Geldbewegung(id: "EINZAHLUNG-TEST", zeit: zeit("2026-09-01T08:00:00Z"), art: .einzahlung, betrag: 500,
                     waehrung: "EUR")]
    bewegungen.kennzeichneErtraege()
    // Nur der Kauf mit Gutschrift daneben; ein Verkauf ist nie ein Ertrag.
    #expect(bewegungen.ausfuehrungen.map(\.ertrag) == [true, false, false])
}

// MARK: Regelprüfung mit Gutschriften

@Test func nr88GutschriftenSindKeineEinstiege() {
    // Grenze zwei. Drei Gutschriften am Morgen, danach drei eigene Käufe.
    let bildung = Positionsbildung.bilde([
        kauf("G1", "2026-09-01T08:00:00Z", name: "A", ertrag: true),
        kauf("G2", "2026-09-01T08:10:00Z", name: "B", ertrag: true),
        kauf("G3", "2026-09-01T08:20:00Z", name: "C", ertrag: true),
        kauf("M1", "2026-09-01T10:00:00Z", name: "D"),
        kauf("M2", "2026-09-01T11:00:00Z", name: "E"),
        kauf("M3", "2026-09-01T12:00:00Z", name: "F")])
    let offen = offene(bildung)
    #expect(offen.map(\.automatisch) == [true, true, true, nil, nil, nil])
    let regeln = Handelsregeln(maxTradesJeTag: 2)
    let jetzt = zeit("2026-09-01T13:00:00Z")
    #expect(kurz(Regelpruefung.pruefe([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt))
            == ["M3 tradesJeTag"])
    // Der Tagesstand zählt die drei eigenen Käufe und nennt daneben die drei, die keine Einstiege sind.
    let staende = Regelpruefung.tagesstaende([], regeln: regeln, zeitzone: utc, offene: offen, jetzt: jetzt)
    #expect(staende.map(\.trades) == [3])
    #expect(staende.map(\.ohneEinstieg) == [3])
}

// MARK: Käufe hinter einem Trade

@Test func nr88GemischterVerkaufTrenntSparplanUndEigenenKauf() throws {
    // 1.9.: Sparplan in X und ein eigener Trade Y. 2.9.: eigener Nachkauf in X und ein eigener Trade Z.
    // 3.9.: X ganz verkauft.
    let bildung = Positionsbildung.bilde([
        kauf("KP", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "X", sparplan: true),
        kauf("KY", "2026-09-01T10:00:00Z", name: "Y"),
        verkauf("SY", "2026-09-01T11:00:00Z", name: "Y"),
        kauf("K2", "2026-09-02T09:00:00Z", menge: 10, preis: 110, name: "X"),
        kauf("KZ", "2026-09-02T10:00:00Z", name: "Z"),
        verkauf("SZ", "2026-09-02T10:30:00Z", name: "Z"),
        verkauf("SX", "2026-09-03T09:00:00Z", menge: 20, preis: 120, name: "X")])
    let x = try #require(bildung.trades.first { $0.id == "SX" })
    #expect(x.lose?.map(\.automatisch) == [true, nil])
    #expect(x.kaufzeiten.map(\.automatisch) == [true, false])
    #expect(Regelposition.Teil(x, ohneBetrag: true, kalender: Tiefenanalyse.kalender(utc)).automatischEroeffnet)
    // Grenze ein Trade je Tag: Am 1.9. ist Y der erste Einstieg. Am 2.9. ist es der Nachkauf in X, Z der zweite.
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc)) == ["SZ tradesJeTag"])
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc)
    #expect(staende.map(\.trades) == [1, 2, 0])
    #expect(staende.map(\.ohneEinstieg) == [1, 0, 0])
}

@Test func nr88SparplanUndEigenerKaufZurSelbenZeitSindZweiKaeufe() throws {
    let bildung = Positionsbildung.bilde([
        kauf("KP", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "X", sparplan: true),
        kauf("KE", "2026-09-01T09:00:00Z", menge: 5, preis: 100, name: "X"),
        kauf("KY", "2026-09-01T10:00:00Z", name: "Y"),
        verkauf("SY", "2026-09-01T11:00:00Z", name: "Y"),
        verkauf("SX", "2026-09-01T15:00:00Z", menge: 15, preis: 101, name: "X")])
    let x = try #require(bildung.trades.first { $0.id == "SX" })
    #expect(x.lose?.map(\.menge) == [10, 5])
    #expect(x.kaufzeiten.map(\.automatisch) == [true, false])
    // Neben dem Sparplan steht ein eigener Kauf: Die Eröffnung ist ein Einstieg, der erste des Tages. Y ist der zweite.
    #expect(!Regelposition.Teil(x, ohneBetrag: true, kalender: Tiefenanalyse.kalender(utc)).automatischEroeffnet)
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    #expect(kurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc)) == ["SY tradesJeTag"])
    // Zwei Einstiege (X und Y), daneben ein Kauf ohne Einstieg: der Sparplan-Teil von X.
    let staende = Regelpruefung.tagesstaende(bildung.trades, regeln: regeln, zeitzone: utc)
    #expect(staende.map(\.trades) == [2])
    #expect(staende.map(\.ohneEinstieg) == [1])
}

@Test func nr88KleineGutschriftAufDenRestBleibtTeilDesKaufs() throws {
    // 100 Stück gekauft, 99 verkauft: Der Rest von 1 liegt unter der Restschwelle. Eine Gutschrift über 2 Stück
    // lässt den Bestand unter der Schwelle; sie gehört zum Rest und trägt Zeit und Art seines Kaufs.
    let bildung = Positionsbildung.bilde([
        kauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1, name: "R"),
        verkauf("S1", "2026-09-01T10:00:00Z", menge: 99, preis: 1, name: "R"),
        kauf("G", "2026-09-05T09:00:00Z", menge: 2, preis: 1, name: "R", ertrag: true),
        verkauf("S2", "2026-09-06T09:00:00Z", menge: 3, preis: 1, name: "R")])
    let rest = try #require(bildung.trades.first { $0.id == "S2" })
    #expect(rest.lose?.map(\.zeit) == [zeit("2026-09-01T09:00:00Z")])
    #expect(rest.lose?.map(\.automatisch) == [nil])
    // Umgekehrt: Der Rest stammt aus einem Sparplan, ein kleiner eigener Kauf kommt dazu. Auch er wird Teil des
    // Rests und ist kein eigener Einstieg.
    let umgekehrt = Positionsbildung.bilde([
        kauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1, name: "R", sparplan: true),
        verkauf("S1", "2026-09-01T10:00:00Z", menge: 99, preis: 1, name: "R"),
        kauf("K2", "2026-09-05T09:00:00Z", menge: 2, preis: 1, name: "R"),
        verkauf("S2", "2026-09-06T09:00:00Z", menge: 3, preis: 1, name: "R")])
    #expect(umgekehrt.trades.first { $0.id == "S2" }?.lose?.map(\.automatisch) == [true])
    #expect(Regelpruefung.tagesstaende(umgekehrt.trades, regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: utc)
        .map(\.trades) == [0, 0])
}

@Test func nr88RestNachSparplanTraegtDessenArt() throws {
    // Der Rest eines eigenen Kaufs; eine Sparplan-Ausführung hebt den Bestand wieder über die Schwelle.
    let bildung = Positionsbildung.bilde([
        kauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1, name: "R"),
        verkauf("S1", "2026-09-01T10:00:00Z", menge: 99, preis: 1, name: "R"),
        kauf("KP", "2026-09-02T09:00:00Z", menge: 50, preis: 1, name: "R", sparplan: true),
        verkauf("S2", "2026-09-03T09:00:00Z", menge: 51, preis: 1, name: "R")])
    let trade = try #require(bildung.trades.first { $0.id == "S2" })
    #expect(trade.lose?.map(\.menge) == [51])
    #expect(trade.lose?.map(\.automatisch) == [true])
    // Umgekehrt: Der Rest eines Sparplans, ein eigener Kauf beginnt die neue Position. Der Rest zählt wie dieser
    // Kauf: ein Einstieg an dessen Tag.
    let umgekehrt = Positionsbildung.bilde([
        kauf("K1", "2026-09-01T09:00:00Z", menge: 100, preis: 1, name: "R", sparplan: true),
        verkauf("S1", "2026-09-01T10:00:00Z", menge: 99, preis: 1, name: "R"),
        kauf("KE", "2026-09-02T09:00:00Z", menge: 50, preis: 1, name: "R"),
        verkauf("S2", "2026-09-03T09:00:00Z", menge: 51, preis: 1, name: "R")])
    #expect(umgekehrt.trades.first { $0.id == "S2" }?.lose?.map(\.automatisch) == [nil])
    #expect(Regelpruefung.tagesstaende(umgekehrt.trades, regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: utc)
        .map(\.trades) == [0, 1, 0])
}

// MARK: Export

@Test func nr88ExportTraegtDasMerkmalNurWoEsGilt() throws {
    let bildung = Positionsbildung.bilde([
        kauf("KP", "2026-09-01T09:00:00Z", menge: 10, preis: 100, name: "X", sparplan: true),
        kauf("K2", "2026-09-02T09:00:00Z", menge: 10, preis: 110, name: "X"),
        verkauf("SX", "2026-09-03T09:00:00Z", menge: 20, preis: 120, name: "X"),
        kauf("KQ", "2026-09-04T09:00:00Z", name: "Q", sparplan: true),
        kauf("KE", "2026-09-04T10:00:00Z", name: "E")])
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    // Trade: das Feld steht einmal dabei, am Sparplan-Kauf, und kommt gleich wieder heraus.
    let daten = try encoder.encode(bildung.trades)
    let text = String(decoding: daten, as: UTF8.self)
    #expect(text.components(separatedBy: "\"automatisch\":true").count == 2)
    #expect(!text.contains("\"automatisch\":false"))
    let gelesen = try decoder.decode([Trade].self, from: daten)
    #expect(gelesen.first?.lose == bildung.trades.first?.lose)
    #expect(gelesen.first?.kaufzeiten.map(\.automatisch) == [true, false])

    // Offene Positionen: nur am Sparplan-Kauf.
    let offen = offene(bildung)
    let offenDaten = try encoder.encode(offen)
    #expect(String(decoding: offenDaten, as: UTF8.self).components(separatedBy: "\"automatisch\":true").count == 2)
    let offenGelesen = try decoder.decode([OffenerTrade].self, from: offenDaten)
    #expect(offenGelesen == offen)
    #expect(offenGelesen.map(\.automatisch) == [true, nil])

    // Datei einer App vor 0.43.0: ohne das Feld zählt jeder Kauf wie bisher.
    let ohne = Positionsbildung.bilde([kauf("K", "2026-09-01T09:00:00Z", name: "X"),
                                       verkauf("V", "2026-09-01T12:00:00Z", name: "X")]).trades
    let ohneDaten = try encoder.encode(ohne)
    #expect(!String(decoding: ohneDaten, as: UTF8.self).contains("automatisch"))
    let ohneGelesen = try decoder.decode([Trade].self, from: ohneDaten)
    #expect(ohneGelesen.first?.kaufzeiten.map(\.automatisch) == [false])
    let alt = Data(#"[{"id":"KQ","openTime":"2026-09-04T09:00:00Z","nurDatum":false}]"#.utf8)
    let altGelesen = try decoder.decode([OffenerTrade].self, from: alt)
    #expect(altGelesen.map(\.automatisch) == [nil])
}
