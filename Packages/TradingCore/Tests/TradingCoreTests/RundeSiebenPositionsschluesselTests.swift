import Foundation
import Testing
@testable import TradingCore

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (main 9ca0096), H5: Zwei Wertpapiere mit gleichem Namen, deren Positionen
/// in derselben Sekunde beginnen, sind zwei Positionen. Trades aus Ausführungen tragen dafür ihren Bestand
/// (`Trade.bestandskennung`, Kennung und Währung wie in der Positionsbildung), und der Positionsschlüssel nimmt ihn
/// auf, an den verkauften Teilen wie an den offenen Käufen. Ohne das Feld (Ticket, Hand-Trade, Datei einer App vor
/// 0.69.0) bleibt der Schlüssel, wie er war. Kontrollen (Name endet auf „Kontrolle“) prüfen den Fall daneben, der
/// schon vorher stimmte. Nur erfundene Daten.

private func musterZeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let musterUTC = TimeZone(secondsFromGMT: 0)!
private let musterBerlin = TimeZone(identifier: "Europe/Berlin")!
private func musterDezimal(_ text: String) -> Decimal { Decimal(string: text)! }
private let musterA = "DE000TEST0A1"
private let musterB = "DE000TEST0B2"

/// Ausführung eines Werts mit dem Namen „Beispielfonds X“; der gebuchte Betrag ist Stückzahl mal Kurs.
private func musterBuchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                           kennung: String = musterA, name: String = "Beispielfonds X",
                           waehrung: String = "EUR") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: musterZeit(iso), nurDatum: false, kennung: kennung, name: name, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: waehrung, sparplan: false, produktart: .aktie)
}

private func musterVerbilligt(_ trades: [Trade], zeitzone: TimeZone = musterUTC) -> [Trade.ID]? {
    Fehlermuster.pruefe(trades, zeitzone: zeitzone, kontowaehrung: "EUR").first { $0.muster == .verbilligen }?.trades
}

private func musterOffene(_ bildung: Positionsbildung.Ergebnis) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in nil })
}

private func musterKurz(_ verstoesse: [Regelverstoss]) -> [String] {
    verstoesse.map { "\($0.trade) \($0.art.rawValue)" }.sorted()
}

private let musterScalableKopf =
    "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

/// Eine Zeile des Scalable-Exports vom 15.10.2026, Zahlen im deutschen Format wie in der Datei.
private func musterScalableZeile(_ uhrzeit: String, _ id: String, _ typ: String, isin: String,
                                 name: String = "Beispielfonds X", stueck: String, kurs: String,
                                 betrag: String) -> String {
    "2026-10-15;\(uhrzeit);Executed;\(id);\(name);Security;\(typ);\(isin);\(stueck);\(kurs);\(betrag);0,00;0,00;EUR"
}

/// Der Weg des Nutzers: Scalable-Datei lesen, Positionen bilden.
private func musterScalableTrades(_ zeilen: [String]) throws -> [Trade] {
    let text = ([musterScalableKopf] + zeilen + [""]).joined(separator: "\n")
    let gelesen = try ScalableCSV.lies(text, zeitzone: musterBerlin)
    return Positionsbildung.bilde(gelesen.ausfuehrungen).trades
}

// MARK: H5 Zwei Kennungen mit gleichem Namen

/// Scalable: zwei ISINs mit derselben Beschreibung, beide Sparpläne um 09:00:00 (A ein Stück zu 100, B ein Stück zu
/// 50), eigener Kauf in B um 10:00 zu 80. Zwei Positionen: Der Kauf liegt über dem eigenen Bestand (50), aber unter
/// der anderen, noch offenen Position gleichen Namens (100): Treffer am Verkauf von B. Vorher trugen beide Verkäufe
/// denselben Positionsschlüssel: „Verbilligen“ mittelte 100 und 50 zu 75 und schloss A als andere Position aus.
@Test func r7H5ZweiKennungenGleicherNameSindZweiPositionen() throws {
    let trades = try musterScalableTrades([
        musterScalableZeile("09:00:00", "TEST-H5-PA", "Savings plan", isin: musterA, stueck: "1",
                            kurs: "100,00", betrag: "-100,00"),
        musterScalableZeile("09:00:00", "TEST-H5-PB", "Savings plan", isin: musterB, stueck: "1",
                            kurs: "50,00", betrag: "-50,00"),
        musterScalableZeile("10:00:00", "TEST-H5-KB", "Buy", isin: musterB, stueck: "1", kurs: "80,00",
                            betrag: "-80,00"),
        musterScalableZeile("11:00:00", "TEST-H5-SA", "Sell", isin: musterA, stueck: "1", kurs: "105,00",
                            betrag: "105,00"),
        musterScalableZeile("12:00:00", "TEST-H5-SB", "Sell", isin: musterB, stueck: "2", kurs: "85,00",
                            betrag: "170,00")])
    let ids: [String] = trades.map(\.id)
    #expect(ids == ["TEST-H5-SA", "TEST-H5-SB"])
    let netto: [Decimal] = trades.map(\.netProfit)
    #expect(netto == [5, 40])
    let bestaende: [String?] = trades.map(\.bestandskennung)
    #expect(bestaende == ["DE000TEST0A1|EUR", "DE000TEST0B2|EUR"])
    let schluessel: [String] = trades.map(\.positionsschluessel)
    let positionen = Set(schluessel).count
    #expect(positionen == 2, "Positionsschlüssel: \(schluessel)")
    let treffer = musterVerbilligt(trades, zeitzone: musterBerlin)
    #expect(treffer == ["TEST-H5-SB"], "Verbilligen meldet \(treffer ?? [])")
}

/// Derselbe Zusammenfall verdeckte ein Verbilligen im eigenen Bestand: A ein Stück zu 20, B ein Stück zu 100, eigener
/// Kauf in B zu 70. 70 liegt unter 100: Treffer am Verkauf von B. Vorher mittelte die Prüfung 20 und 100 zu 60 und
/// meldete nichts.
@Test func r7H5VerbilligenImEigenenBestandNebenGleichnamigerKennung() throws {
    let trades = try musterScalableTrades([
        musterScalableZeile("09:00:00", "TEST-H5-PA", "Savings plan", isin: musterA, stueck: "1",
                            kurs: "20,00", betrag: "-20,00"),
        musterScalableZeile("09:00:00", "TEST-H5-PB", "Savings plan", isin: musterB, stueck: "1",
                            kurs: "100,00", betrag: "-100,00"),
        musterScalableZeile("10:00:00", "TEST-H5-KB", "Buy", isin: musterB, stueck: "1", kurs: "70,00",
                            betrag: "-70,00"),
        musterScalableZeile("11:00:00", "TEST-H5-SA", "Sell", isin: musterA, stueck: "1", kurs: "105,00",
                            betrag: "105,00"),
        musterScalableZeile("12:00:00", "TEST-H5-SB", "Sell", isin: musterB, stueck: "2", kurs: "85,00",
                            betrag: "170,00")])
    let treffer = musterVerbilligt(trades, zeitzone: musterBerlin)
    #expect(treffer == ["TEST-H5-SB"], "Verbilligen meldet \(treffer ?? [])")
}

/// Kontrolle: Beginnt der Sparplan von B eine halbe Stunde später, trugen die Verkäufe schon vorher zwei
/// Positionsschlüssel, und beide Fälle oben melden den Verkauf von B: gegen die andere Position (80 unter 100) und im
/// eigenen Bestand (70 unter 100).
@Test func r7H5GleicherNameAndereSekundeKontrolle() throws {
    func fall(a: String, b: String, kauf: String) throws -> [Trade] {
        try musterScalableTrades([
            musterScalableZeile("09:00:00", "TEST-H5-PA", "Savings plan", isin: musterA, stueck: "1",
                                kurs: "\(a),00", betrag: "-\(a),00"),
            musterScalableZeile("09:30:00", "TEST-H5-PB", "Savings plan", isin: musterB, stueck: "1",
                                kurs: "\(b),00", betrag: "-\(b),00"),
            musterScalableZeile("10:00:00", "TEST-H5-KB", "Buy", isin: musterB, stueck: "1",
                                kurs: "\(kauf),00", betrag: "-\(kauf),00"),
            musterScalableZeile("11:00:00", "TEST-H5-SA", "Sell", isin: musterA, stueck: "1", kurs: "105,00",
                                betrag: "105,00"),
            musterScalableZeile("12:00:00", "TEST-H5-SB", "Sell", isin: musterB, stueck: "2", kurs: "85,00",
                                betrag: "170,00")])
    }
    let gegenAndere = try fall(a: "100", b: "50", kauf: "80")
    let schluessel: [String] = gegenAndere.map(\.positionsschluessel)
    let positionen = Set(schluessel).count
    #expect(positionen == 2)
    let trefferAndere = musterVerbilligt(gegenAndere, zeitzone: musterBerlin)
    #expect(trefferAndere == ["TEST-H5-SB"])

    let imEigenen = try fall(a: "20", b: "100", kauf: "70")
    let trefferEigen = musterVerbilligt(imEigenen, zeitzone: musterBerlin)
    #expect(trefferEigen == ["TEST-H5-SB"])
}

// MARK: Die Regelprüfung sieht zwei Positionen

/// A und B heißen gleich, je zwei Stück um 09:00:00 gekauft. Ein Stück A geht um 10:00 mit +20 weg, ein Stück B um
/// 10:30 mit −10; um 11:00 ein Kauf in einem dritten Wert. Höchstens zwei Trades je Tag, Stopp nach einem Verlust,
/// höchstens zwei offene Positionen: Der dritte Kauf ist der dritte Einstieg, folgt auf den Verlust in B und trifft
/// auf zwei offene Positionen. Vorher waren A und B eine Position: ein Einstieg, zusammen +10, eine offene Position,
/// kein Verstoß. Verkaufter Teil und offener Rest jedes Werts bleiben ein Einstieg und eine Position.
@Test func r7H5RegelpruefungSiehtZweiPositionen() {
    let bildung = Positionsbildung.bilde([
        musterBuchung("TEST-H5-KA", "2026-10-15T09:00:00", .buy, 2, zu: 100),
        musterBuchung("TEST-H5-KB", "2026-10-15T09:00:00", .buy, 2, zu: 100, kennung: musterB),
        musterBuchung("TEST-H5-SA", "2026-10-15T10:00:00", .sell, 1, zu: 120),
        musterBuchung("TEST-H5-SB", "2026-10-15T10:30:00", .sell, 1, zu: 90, kennung: musterB),
        musterBuchung("TEST-H5-KC", "2026-10-15T11:00:00", .buy, 1, zu: 50, kennung: "DE000TEST0C3",
                      name: "Beispielfonds Y")])
    let offen = musterOffene(bildung)
    let offenIDs: [String] = offen.map(\.id)
    #expect(offenIDs == ["TEST-H5-KA", "TEST-H5-KB", "TEST-H5-KC"])
    #expect(OffenerTrade.positionen(offen) == 3)
    let verkauft: [String] = bildung.trades.map(\.positionsschluessel)
    let offeneSchluessel: [String] = offen.prefix(2).compactMap(\.positionsschluessel)
    #expect(offeneSchluessel == verkauft)
    #expect(Set(verkauft).count == 2)
    let regeln = Handelsregeln(maxTradesJeTag: 2, stoppNachVerlusten: 1, maxOffenePositionen: 2)
    let gemeldet = musterKurz(Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: musterUTC,
                                                   offene: offen, jetzt: musterZeit("2026-10-16T00:00:00")))
    #expect(gemeldet == ["TEST-H5-KC offenePositionen", "TEST-H5-KC stoppNachVerlusten", "TEST-H5-KC tradesJeTag"])
}

/// ETH/USD und ETH/GBP heißen beide „ETH“ und beginnen in derselben Sekunde, für beide fehlt der Wechselkurs. Es sind
/// zwei Bestände, also zwei Positionen: Der Gewinn in USD um 10:00 und der Verlust in GBP um 10:30 stehen je für
/// sich, und der Kauf um 11:00 folgt auf einen Verlust. Vorher trugen beide einen Schlüssel mit zwei Währungen ohne
/// Kurs, und die Position zählte 0 (`Regelpruefung.folgeergebnis`, F6): kein Stopp.
@Test func r7H5ZweiWaehrungspaareZaehlenBeiVerlustenInFolgeJeFuerSich() {
    func eth(_ id: String, _ iso: String, _ seite: Side, zu preis: Decimal, in waehrung: String) -> Ausfuehrung {
        musterBuchung(id, iso, seite, 1, zu: preis, kennung: "ETH/" + waehrung, name: "ETH", waehrung: waehrung)
    }
    let bildung = Positionsbildung.bilde([
        eth("TEST-H5-KU", "2026-10-15T09:00:00", .buy, zu: 2000, in: "USD"),
        eth("TEST-H5-KG", "2026-10-15T09:00:00", .buy, zu: 1700, in: "GBP"),
        eth("TEST-H5-SU", "2026-10-15T10:00:00", .sell, zu: 2100, in: "USD"),
        eth("TEST-H5-SG", "2026-10-15T10:30:00", .sell, zu: 1590, in: "GBP"),
        musterBuchung("TEST-H5-KC", "2026-10-15T11:00:00", .buy, 1, zu: 50, kennung: "DE000TEST0C3",
                      name: "Beispielfonds Y")])
    let schluessel: [String] = bildung.trades.map(\.positionsschluessel)
    #expect(Set(schluessel).count == 2)
    let angleich = Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: Referenzkurse(kurse: [:]),
                                     zeitzone: musterUTC)
    #expect(angleich.ohneKursIDs == ["TEST-H5-SG", "TEST-H5-SU"])
    let gemeldet = musterKurz(Regelpruefung.pruefe(angleich, regeln: Handelsregeln(stoppNachVerlusten: 1),
                                                   zeitzone: musterUTC, offene: musterOffene(bildung),
                                                   jetzt: musterZeit("2026-10-15T12:00:00")))
    #expect(gemeldet == ["TEST-H5-KC stoppNachVerlusten"])
}

// MARK: Dieselbe Position bleibt eine

/// Dieselbe Kennung in Euro und in Dollar, beide Käufe um 09:00:00: Die Positionsbildung führt je Kennung und
/// Währung einen Bestand, also sind es zwei Positionen. Der Teilverkauf und der offene Rest jeder Währung gehören
/// zusammen. USDT zählt wie USD: Der Verkauf über USDT nimmt aus dem Bestand in Dollar und bleibt in dessen
/// Position. Der Währungsangleich und das geplante Risiko kopieren den Trade; der Schlüssel bleibt.
@Test func r7H5GleicheKennungInZweiWaehrungenSindZweiPositionen() throws {
    let bildung = Positionsbildung.bilde([
        musterBuchung("TEST-H5-KE", "2026-10-15T09:00:00", .buy, 2, zu: 100),
        musterBuchung("TEST-H5-KU", "2026-10-15T09:00:00", .buy, 2, zu: 110, waehrung: "USD"),
        musterBuchung("TEST-H5-SE", "2026-10-15T10:00:00", .sell, 1, zu: 105),
        musterBuchung("TEST-H5-SU", "2026-10-15T11:00:00", .sell, 1, zu: 115, waehrung: "USDT")])
    let ids: [String] = bildung.trades.map(\.id)
    #expect(ids == ["TEST-H5-SE", "TEST-H5-SU"])
    #expect(bildung.ohneBestand.isEmpty)
    let bestaende: [String?] = bildung.trades.map(\.bestandskennung)
    #expect(bestaende == ["DE000TEST0A1|EUR", "DE000TEST0A1|USD"])
    let verkauft: [String] = bildung.trades.map(\.positionsschluessel)
    #expect(Set(verkauft).count == 2)
    let offen = musterOffene(bildung)
    let offenIDs: [String] = offen.map(\.id)
    #expect(offenIDs == ["TEST-H5-KE", "TEST-H5-KU"])
    let offeneSchluessel: [String] = offen.compactMap(\.positionsschluessel)
    #expect(offeneSchluessel == verkauft)
    #expect(OffenerTrade.positionen(offen) == 2)

    let kurstag = try #require(Journaltag("2026-10-15"))
    let kurse = Referenzkurse(kurse: [kurstag: ["USD": musterDezimal("1.25")]])
    let angleich = Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: kurse)
    #expect(angleich.umgerechnet == ["TEST-H5-SU"])
    let angeglichen: [String] = angleich.trades.map(\.positionsschluessel)
    #expect(angeglichen == verkauft)
    let mitPlan: [String] = angleich.trades.map { $0.mitGeplantemRisiko(100).positionsschluessel }
    #expect(mitPlan == verkauft)
}

/// Kauf, Teilverkauf, Nachkauf, zwei weitere Verkäufe und der offene Rest eines Werts tragen einen Schlüssel, auch
/// neben einem zweiten Wert gleichen Namens, der in derselben Sekunde beginnt: zwei Positionen. Der letzte Verkauf
/// nimmt nur aus dem Nachkauf und trägt den Beginn der Position (`Trade.positionsbeginn`).
@Test func r7H5TeilverkaufUndNachkaufBleibenEinePosition() {
    let bildung = Positionsbildung.bilde([
        musterBuchung("TEST-H5-KA1", "2026-10-15T09:00:00", .buy, 2, zu: 100),
        musterBuchung("TEST-H5-KB1", "2026-10-15T09:00:00", .buy, 2, zu: 50, kennung: musterB),
        musterBuchung("TEST-H5-SA1", "2026-10-15T10:00:00", .sell, 1, zu: 105),
        musterBuchung("TEST-H5-SB1", "2026-10-15T10:30:00", .sell, 1, zu: 55, kennung: musterB),
        musterBuchung("TEST-H5-KA2", "2026-10-15T11:00:00", .buy, 2, zu: 110),
        musterBuchung("TEST-H5-SA2", "2026-10-15T12:00:00", .sell, 1, zu: 115),
        musterBuchung("TEST-H5-SA3", "2026-10-15T13:00:00", .sell, 1, zu: 115)])
    let ids: [String] = bildung.trades.map(\.id)
    #expect(ids == ["TEST-H5-SA1", "TEST-H5-SB1", "TEST-H5-SA2", "TEST-H5-SA3"])
    let beginn: [Date?] = bildung.trades.map(\.positionsbeginn)
    #expect(beginn == [nil, nil, nil, musterZeit("2026-10-15T09:00:00")])
    let schluessel: [String] = bildung.trades.map(\.positionsschluessel)
    #expect(schluessel[0] == schluessel[2])
    #expect(schluessel[0] == schluessel[3])
    #expect(schluessel[0] != schluessel[1])
    // Offen: ein Stück B aus dem ersten Kauf, ein Stück A aus dem Nachkauf.
    let offen = musterOffene(bildung)
    let offenIDs: [String] = offen.map(\.id)
    #expect(offenIDs == ["TEST-H5-KB1", "TEST-H5-KA2"])
    let offeneSchluessel: [String] = offen.compactMap(\.positionsschluessel)
    #expect(offeneSchluessel == [schluessel[1], schluessel[0]])
    #expect(OffenerTrade.positionen(offen) == 2)
}

/// Rest und Split bleiben bei ihrer Position. A: 100 Stück zu 1, 96 verkauft, 4 bleiben als Rest unter der Schwelle
/// und gehen später allein weg (`Trade.ausRest`): Der Restverkauf trägt den Schlüssel der alten Position. B, gleicher
/// Name, selbe Sekunde: zwei Stück, eines verkauft, Split 1 zu 2, noch eines verkauft, eines offen: ein Schlüssel,
/// ein anderer als bei A.
@Test func r7H5RestverkaufUndSplitBleibenBeiIhrerPosition() {
    let split = Kapitalmassnahme(id: "SPLIT-TEST-H5", zeit: musterZeit("2026-09-02T00:00:00"), art: .split,
                                 vorgang: "SPLIT", kennung: musterB, menge: 1)
    let bildung = Positionsbildung.bilde([
        musterBuchung("TEST-H5-KA", "2026-09-01T09:00:00", .buy, 100, zu: 1),
        musterBuchung("TEST-H5-KB", "2026-09-01T09:00:00", .buy, 2, zu: 100, kennung: musterB),
        musterBuchung("TEST-H5-SA1", "2026-09-01T10:00:00", .sell, 96, zu: 1),
        musterBuchung("TEST-H5-SB1", "2026-09-01T11:00:00", .sell, 1, zu: 100, kennung: musterB),
        musterBuchung("TEST-H5-SB2", "2026-09-03T09:00:00", .sell, 1, zu: 50, kennung: musterB),
        musterBuchung("TEST-H5-SA2", "2026-09-04T09:00:00", .sell, 4, zu: 1)], kapitalmassnahmen: [split])
    let ids: [String] = bildung.trades.map(\.id)
    #expect(ids == ["TEST-H5-SA1", "TEST-H5-SB1", "TEST-H5-SB2", "TEST-H5-SA2"])
    let ausRest: [Bool?] = bildung.trades.map(\.ausRest)
    #expect(ausRest == [nil, nil, nil, true])
    let faktoren: [Decimal?] = bildung.trades.map(\.splitfaktor)
    #expect(faktoren == [nil, 2, nil, nil])
    let schluessel: [String] = bildung.trades.map(\.positionsschluessel)
    #expect(schluessel[0] == schluessel[3])
    #expect(schluessel[1] == schluessel[2])
    #expect(schluessel[0] != schluessel[1])
    let offen = musterOffene(bildung)
    let offenIDs: [String] = offen.map(\.id)
    #expect(offenIDs == ["TEST-H5-KB"])
    let offeneSchluessel: [String] = offen.compactMap(\.positionsschluessel)
    #expect(offeneSchluessel == [schluessel[1]])
}

// MARK: Ohne das Feld und im Export

/// Ohne `bestandskennung` bleibt der Schlüssel, wie er war: Symbol, Richtung und Beginn, am Ticket dazu der
/// Einstiegskurs. Mit ihr hängt der Bestand an.
@Test func r7H5TradeOhneFeldBehaeltDenAltenSchluessel() throws {
    let beginn = musterZeit("2026-10-15T09:00:00")
    let alt = "Beispielfonds X|\(Side.buy)|\(beginn.timeIntervalSinceReferenceDate)"
    let bildung = Positionsbildung.bilde([musterBuchung("TEST-H5-K", "2026-10-15T09:00:00", .buy, 1, zu: 100),
                                          musterBuchung("TEST-H5-S", "2026-10-15T10:00:00", .sell, 1, zu: 105)])
    let trade = try #require(bildung.trades.first)
    #expect(trade.bestandskennung == "DE000TEST0A1|EUR")
    #expect(trade.positionsschluessel == alt + "|DE000TEST0A1|EUR")
    var ohne = trade
    ohne.bestandskennung = nil
    #expect(ohne.positionsschluessel == alt)
    #expect(Trade.positionsschluessel(symbol: "Beispielfonds X", side: .buy, openTime: beginn) == alt)

    let ticket = Trade(id: "TEST-H5-T", symbol: "Beispielfonds X", side: .buy, lots: 1, openTime: beginn,
                       closeTime: musterZeit("2026-10-15T10:00:00"), openPrice: 100, closePrice: 105, profit: 5)
    #expect(ticket.bestandskennung == nil)
    #expect(ticket.positionsschluessel == alt + "|100.0")
}

/// Die Datei trägt das Feld nur an Trades aus Ausführungen; gelesen sind die Trades dieselben, und verkaufter Teil
/// und offener Rest passen in der Datei zusammen. Eine Datei ohne das Feld (App vor 0.69.0) wird gelesen wie bisher:
/// Die beiden Werte gleichen Namens tragen dort wieder einen Schlüssel.
@Test func r7H5BestandskennungUeberstehtDenExport() throws {
    let bildung = Positionsbildung.bilde([
        musterBuchung("TEST-H5-KA", "2026-10-15T09:00:00", .buy, 2, zu: 100),
        musterBuchung("TEST-H5-KB", "2026-10-15T09:00:00", .buy, 2, zu: 50, kennung: musterB),
        musterBuchung("TEST-H5-SA", "2026-10-15T10:00:00", .sell, 1, zu: 105),
        musterBuchung("TEST-H5-SB", "2026-10-15T10:30:00", .sell, 1, zu: 55, kennung: musterB)])
    let ticket = Trade(id: "TEST-H5-T", symbol: "Beispielfonds X", side: .buy, lots: 1,
                       openTime: musterZeit("2026-10-15T09:00:00"), closeTime: musterZeit("2026-10-15T10:00:00"),
                       openPrice: 100, closePrice: 105, profit: 5)
    let trades = bildung.trades + [ticket]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "TEST-0000", waehrung: "EUR",
                                         trades: trades, offen: musterOffene(bildung))
    let datei = JournalExport(konten: [konto], zeitzone: musterUTC, erstellt: musterZeit("2026-10-16T00:00:00"))
    let daten = try datei.json()
    let gelesen = try #require(try JournalExport.lese(daten).konten.first)
    #expect(gelesen.trades == trades)
    let bestaende: [String?] = gelesen.trades.map(\.bestandskennung)
    #expect(bestaende == ["DE000TEST0A1|EUR", "DE000TEST0B2|EUR", nil])
    let verkauft: [String] = gelesen.trades.prefix(2).map(\.positionsschluessel)
    let offeneSchluessel: [String] = (gelesen.offen ?? []).compactMap(\.positionsschluessel)
    #expect(offeneSchluessel == verkauft)
    #expect(Set(verkauft).count == 2)

    let wurzel = try #require(try JSONSerialization.jsonObject(with: daten) as? [String: Any])
    let konten = try #require(wurzel["konten"] as? [[String: Any]])
    let roh = try #require(konten.first?["trades"] as? [[String: Any]])
    let mitFeld: [Bool] = roh.map { $0["bestandskennung"] != nil }
    #expect(mitFeld == [true, true, false])

    let ohneFeld = roh.map { $0.filter { $0.key != "bestandskennung" } }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let alt = try decoder.decode([Trade].self, from: try JSONSerialization.data(withJSONObject: ohneFeld))
    let alteBestaende: [String?] = alt.map(\.bestandskennung)
    #expect(alteBestaende == [nil, nil, nil])
    let alteSchluessel: [String] = alt.prefix(2).map(\.positionsschluessel)
    #expect(Set(alteSchluessel).count == 1)
    let ohneBestand: [Trade] = bildung.trades.map { trade in
        var t = trade
        t.bestandskennung = nil
        return t
    }
    #expect(Array(alt.prefix(2)) == ohneBestand)
}
