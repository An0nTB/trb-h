import Foundation
import Testing
@testable import TradingCore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D3 und D7 bis D10 am Rechenkern: Buchungen nur
/// mit Datum neben Buchungen mit Uhrzeit. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private let atlantik = TimeZone(secondsFromGMT: -4 * 3600)!
private func kurz(_ v: [Regelverstoss]) -> Set<String> { Set(v.map { "\($0.trade) \($0.art.rawValue)" }) }

private func kauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X",
                  nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-" + name, name: name, seite: .buy,
                menge: menge, preis: preis, betrag: -menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func verkauf(_ id: String, _ iso: String, menge: Decimal, preis: Decimal, name: String = "X",
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-" + name, name: name, seite: .sell,
                menge: menge, preis: preis, betrag: menge * preis, gebuehr: 0, waehrung: "EUR")
}

private func offene(_ bildung: Positionsbildung.Ergebnis,
                    geplant: (String) -> Decimal? = { _ in nil }) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: geplant)
}

// MARK: D3 Verkauf nur mit Datum und Kauf mit Uhrzeit am selben Tag

@Test func d3VerkaufOhneUhrzeitTrifftDenKaufDesselbenTags() throws {
    let bildung = Positionsbildung.bilde([kauf("K", "2026-10-15T09:00:00Z", menge: 1, preis: 100),
                                          verkauf("S", "2026-10-15T00:00:00Z", menge: 1, preis: 110, nurDatum: true)])
    #expect(bildung.trades.map(\.profit) == [10])
    #expect(bildung.ohneBestand.isEmpty)
    #expect(bildung.offeneKaeufe.isEmpty)
    // Der Trade trägt „nur Datum“ wegen des Verkaufs; sein Kauf behält die Uhrzeit, ohne eigenes Feld in der Datei.
    let trade = try #require(bildung.trades.first)
    #expect(trade.nurDatum && trade.schlussOhneUhrzeit)
    #expect(trade.kaufzeiten.map(\.nurDatum) == [false])
    #expect(trade.lose?.allSatisfy { $0.nurDatum == nil } == true)
}

@Test func d3VerkaufOhneUhrzeitNimmtKeinenKaufVomFolgetag() {
    // Verkauf am 15.10. nur mit Datum; am 16.10. ein Kauf nur mit Datum und einer um 00:00:00 mit Uhrzeit.
    let bildung = Positionsbildung.bilde([verkauf("S", "2026-10-15T00:00:00Z", menge: 1, preis: 110, nurDatum: true),
                                          kauf("K1", "2026-10-16T00:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                          kauf("K2", "2026-10-16T00:00:00Z", menge: 1, preis: 100)])
    #expect(bildung.trades.isEmpty)
    #expect(bildung.ohneBestand.map(\.id) == ["S"])
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["K1", "K2"])
}

@Test func d3VerkaufAufDeutscherMitternachtZaehltMitSeinemDeutschenTag() {
    // Scalable schreibt ein Datum auch als 00:00:00 deutscher Zeit: Der 15.10. steht dann auf 14.10. 22:00 UTC.
    let bildung = Positionsbildung.bilde([kauf("K", "2026-10-15T07:00:00Z", menge: 1, preis: 100),
                                          verkauf("S", "2026-10-14T22:00:00Z", menge: 1, preis: 110, nurDatum: true)])
    #expect(bildung.trades.map(\.profit) == [10])
    #expect(bildung.ohneBestand.isEmpty)
}

@Test func d3BuchungenAufDeutscherMitternachtBleibenBeiIhremDeutschenTag() {
    // Kauf am 15.10. nur mit Datum auf deutscher Mitternacht (14.10. 22:00 UTC), Verkauf um 00:30 deutscher Zeit am
    // selben Tag: Der Kauf bleibt an seiner Zeit und damit davor, wie vor 0.40.0.
    let frueh = Positionsbildung.bilde([kauf("K", "2026-10-14T22:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                        verkauf("S", "2026-10-14T22:30:00Z", menge: 1, preis: 110)])
    #expect(frueh.trades.map(\.profit) == [10])
    #expect(frueh.ohneBestand.isEmpty)
    // Verkauf am 15.10. nur mit Datum auf deutscher Mitternacht: Sein Tag endet um 22:00 UTC. Der Kauf um 00:30
    // deutscher Zeit am 16.10. (15.10. 22:30 UTC) gehört nicht mehr dazu.
    let spaet = Positionsbildung.bilde([verkauf("S", "2026-10-14T22:00:00Z", menge: 1, preis: 110, nurDatum: true),
                                        kauf("K", "2026-10-15T22:30:00Z", menge: 1, preis: 100)])
    #expect(spaet.trades.isEmpty)
    #expect(spaet.ohneBestand.map(\.id) == ["S"])
}

@Test func d3VerkaufMitUhrzeitGehtAmSelbenTagVorDemVerkaufOhneUhrzeit() {
    // Der Verkauf nur mit Datum steht am Ende seines Tags: Der Verkauf um 10:00 nimmt den älteren Kauf.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-14T09:00:00Z", menge: 1, preis: 100),
                                          kauf("K2", "2026-10-15T09:00:00Z", menge: 1, preis: 120),
                                          verkauf("S1", "2026-10-15T00:00:00Z", menge: 1, preis: 130, nurDatum: true),
                                          verkauf("S2", "2026-10-15T10:00:00Z", menge: 1, preis: 130)])
    let ergebnis = Dictionary(uniqueKeysWithValues: bildung.trades.map { ($0.id, $0.profit) })
    #expect(ergebnis == ["S2": 30, "S1": 10])
}

@Test func d3SplitAmFolgetagGiltNachDemVerkaufOhneUhrzeit() {
    // 10 Stück, am 15.10. gehen 5 nur mit Datum, am 16.10. verdoppelt ein Split den Rest.
    let split = Kapitalmassnahme(id: "SPLIT", zeit: zeit("2026-10-16T00:00:00Z"), art: .split, vorgang: "SPLIT",
                                 kennung: "KENNUNG-X", menge: 5)
    let bildung = Positionsbildung.bilde([kauf("K", "2026-10-14T09:00:00Z", menge: 10, preis: 100),
                                          verkauf("S", "2026-10-15T00:00:00Z", menge: 5, preis: 110, nurDatum: true)],
                                         kapitalmassnahmen: [split])
    #expect(bildung.trades.map(\.lots) == [5])
    #expect(bildung.trades.map(\.splitfaktor) == [2])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [10])
}

@Test func d3HaltefristFindetDenKaufDesselbenTags() {
    let kauf = Ausfuehrung(id: "K", zeit: zeit("2026-10-15T09:00:00Z"), kennung: "BTC/EUR", name: "BTC", seite: .buy,
                           menge: 1, preis: 100, betrag: -100, waehrung: "EUR", produktart: .krypto)
    let verkauf = Ausfuehrung(id: "S", zeit: zeit("2026-10-15T00:00:00Z"), nurDatum: true, kennung: "BTC/EUR",
                              name: "BTC", seite: .sell, menge: 1, preis: 110, betrag: 110, waehrung: "EUR",
                              produktart: .krypto)
    let jahr = KryptoHaltefrist.jahr(2026, ausfuehrungen: [verkauf, kauf])
    #expect(jahr.lose.map(\.gewinn) == [10])
    #expect(jahr.ohneAnschaffung.isEmpty && jahr.offen.isEmpty)
}

@Test func d3NachkaufAmTagDesVerkaufsOhneUhrzeitZaehltDieVerkauftenStueckeNoch() {
    // 14.10. Kauf von 10, am 15.10. gehen 5 nur mit Datum, um 14:00 kommen 5 dazu. Wie beim Bilden der Positionen
    // steht der Verkauf am Ende seines Tags: Beim Nachkauf sind 15 Stück offen.
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-14T09:00:00Z", menge: 10, preis: 100),
                                          verkauf("S", "2026-10-15T00:00:00Z", menge: 5, preis: 110, nurDatum: true),
                                          kauf("K2", "2026-10-15T14:00:00Z", menge: 5, preis: 100)])
    let trades = bildung.trades.map { t in
        var kopie = t
        kopie.stopLoss = 90
        return kopie
    }
    // Verkaufter Teil: 5 × (100 − 90) = 50 aus dem Stop. Plan 30 für den größten Bestand von 15: je offenem Teil 10.
    // 09:00: 50 + 10 = 60. Nachkauf: 50 + 10 + 10 = 70, über der Grenze 65.
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(maxOffenesRisiko: 65), zeitzone: utc,
                                          offene: offene(bildung) { $0 == "K2" ? 30 : nil },
                                          jetzt: zeit("2026-10-15T15:00:00Z"))
    #expect(kurz(verstoesse) == ["K2 offenesRisiko"])
}

// MARK: D7 Zeitgenauigkeit je Kauf und je Schluss

@Test func d7NachkaufMitUhrzeitWirdAuchNebenKaufOhneUhrzeitGeprueft() {
    let bildung = Positionsbildung.bilde([kauf("K0", "2026-09-30T00:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                          kauf("KY", "2026-10-15T09:00:00Z", menge: 10, preis: 100, name: "Y"),
                                          verkauf("SY", "2026-10-15T10:00:00Z", menge: 10, preis: 90, name: "Y"),
                                          kauf("K2", "2026-10-15T11:00:00Z", menge: 2, preis: 100),
                                          verkauf("S", "2026-10-15T12:00:00Z", menge: 2, preis: 105)])
    let regeln = Handelsregeln(maxTagesverlust: 100, stoppNachVerlusten: 1, maxMonatsverlust: 100)
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: regeln, zeitzone: utc, offene: offene(bildung),
                                          jetzt: zeit("2026-10-15T13:00:00Z"))
    // Y schließt um 10:00 mit −100. Der Nachkauf um 11:00 steht hinter S und hinter dem offenen Rest K2.
    #expect(kurz(verstoesse) == ["S tagesverlust", "S stoppNachVerlusten", "S monatsverlust",
                                 "K2 tagesverlust", "K2 stoppNachVerlusten", "K2 monatsverlust"])
    #expect(Set(verstoesse.map(\.tag)) == [zeit("2026-10-15T00:00:00Z")])
}

@Test func d7VerkaufMitUhrzeitBleibtZeitgenauHinterKaufOhneUhrzeit() throws {
    let bildung = Positionsbildung.bilde([kauf("K0", "2026-09-30T00:00:00Z", menge: 10, preis: 100, nurDatum: true),
                                          verkauf("S", "2026-10-15T10:00:00Z", menge: 10, preis: 90),
                                          kauf("KY", "2026-10-15T11:00:00Z", menge: 1, preis: 50, name: "Y")])
    let trade = try #require(bildung.trades.first)
    #expect(trade.nurDatum && !trade.schlussOhneUhrzeit)
    // S schließt um 10:00 mit −100, sicher vor dem Kauf um 11:00.
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxTagesverlust: 100), zeitzone: utc,
                                          offene: offene(bildung), jetzt: zeit("2026-10-15T12:00:00Z"))
    #expect(kurz(verstoesse) == ["KY tagesverlust"])
}

@Test func d7GenauigkeitJeSeiteUeberstehtDenExport() throws {
    // Kauf nur mit Datum, Kauf mit Uhrzeit genau um Mitternacht UTC, Verkauf mit Uhrzeit.
    let bildung = Positionsbildung.bilde([kauf("K0", "2026-09-30T00:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                          kauf("K1", "2026-10-15T00:00:00Z", menge: 1, preis: 100),
                                          verkauf("S", "2026-10-15T12:00:00Z", menge: 2, preis: 105)])
    let trade = try #require(bildung.trades.first)
    #expect(trade.kaufzeiten.map(\.nurDatum) == [true, false])
    // In der Datei steht nur, was von der Regel abweicht: der Kauf mit Uhrzeit auf Mitternacht.
    #expect(trade.lose?.map(\.nurDatum) == [nil, false])
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let gelesen = try decoder.decode(Trade.self, from: try encoder.encode(trade))
    #expect(gelesen.schlussNurDatum == false)
    #expect(gelesen.lose == trade.lose)
    #expect(gelesen.kaufzeiten.map(\.nurDatum) == [true, false])
    // Ohne gemischte Genauigkeit bleiben die neuen Felder aus der Datei.
    let einfach = Positionsbildung.bilde([kauf("K", "2026-10-15T09:00:00Z", menge: 1, preis: 100),
                                          verkauf("V", "2026-10-15T12:00:00Z", menge: 1, preis: 105)]).trades
    let text = String(decoding: try encoder.encode(einfach), as: UTF8.self)
    #expect(!text.contains("schlussNurDatum"))
    #expect(!text.contains("nurDatum"))
}

@Test func d7DateiVor040RechnetDenKaufMitUhrzeitZeitgenau() throws {
    // Datei einer App vor 0.40.0: Trade mit `nurDatum`, die Käufe ohne eigene Angabe. Der Kauf auf Mitternacht ist
    // das Datum, der um 11:00 hat eine Uhrzeit.
    let json = """
        {"id":"S","symbol":"X","side":"buy","lots":"2","openTime":"2026-09-30T00:00:00Z",
         "closeTime":"2026-10-15T12:00:00Z","openPrice":"100","closePrice":"105","commission":"0","swap":"0",
         "profit":"10","taxes":"0","nurDatum":true,
         "lose":[{"zeit":"2026-09-30T00:00:00Z","menge":"1","preis":"100"},
                 {"zeit":"2026-10-15T11:00:00Z","menge":"1","preis":"100"}]}
        """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let trade = try decoder.decode(Trade.self, from: Data(json.utf8))
    #expect(trade.kaufzeiten.map(\.nurDatum) == [true, false])
    // Ohne Angabe zum Schluss gilt er als so genau wie der Trade: nur Datum, wie vor 0.40.0.
    #expect(trade.schlussOhneUhrzeit)
}

// MARK: D8 Schluss und Einstieg in derselben Sekunde, verschiedene Millisekunden

@Test func d8SchlussInDerselbenSekundeIstNichtSicherVorher() {
    let a = Trade(id: "A", symbol: "A", side: .buy, lots: 10, openTime: zeit("2026-10-15T09:00:00Z"),
                  closeTime: zeit("2026-10-15T10:00:00Z"), openPrice: 100, closePrice: 90, profit: -100)
    let regeln = Handelsregeln(maxTagesverlust: 100, maxMonatsverlust: 100)
    let halbeSekunde = OffenerTrade(id: "B", openTime: zeit("2026-10-15T10:00:00Z").addingTimeInterval(0.5))
    #expect(kurz(Regelpruefung.pruefe([a], regeln: regeln, zeitzone: utc, offene: [halbeSekunde],
                                      jetzt: zeit("2026-10-15T11:00:00Z"))) == [])
    // Eine Sekunde später steht der Verlust sicher fest.
    let danach = OffenerTrade(id: "B", openTime: zeit("2026-10-15T10:00:01Z").addingTimeInterval(0.5))
    #expect(kurz(Regelpruefung.pruefe([a], regeln: regeln, zeitzone: utc, offene: [danach],
                                      jetzt: zeit("2026-10-15T11:00:00Z"))) == ["B tagesverlust", "B monatsverlust"])
}

// MARK: D9 Kauf nur mit Datum westlich von UTC

@Test func d9KaufOhneUhrzeitUeberlapptNichtMitDemVorabend() {
    // A: 14.10. 19:00 bis 21:00 Ortszeit. B: Kauf am 15.10. ohne Uhrzeit, gespeichert als 00:00 UTC.
    let a = Trade(id: "A", symbol: "A", side: .buy, lots: 1, openTime: zeit("2026-10-14T23:00:00Z"),
                  closeTime: zeit("2026-10-15T01:00:00Z"), openPrice: 100, closePrice: 101, profit: 1)
    let b = OffenerTrade(id: "B", openTime: zeit("2026-10-15T00:00:00Z"), nurDatum: true)
    let verstoesse = Regelpruefung.pruefe([a], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: atlantik,
                                          offene: [b], jetzt: zeit("2026-10-15T16:00:00Z"))
    #expect(kurz(verstoesse) == [])
}

@Test func d9KaufOhneUhrzeitZaehltAbDemTagesbeginnDesNutzers() {
    // A schließt um 01:00 Ortszeit am 15.10. (05:00 UTC): Zu Beginn des Buchungstags von B ist A noch offen.
    let a = Trade(id: "A", symbol: "A", side: .buy, lots: 1, openTime: zeit("2026-10-14T23:00:00Z"),
                  closeTime: zeit("2026-10-15T05:00:00Z"), openPrice: 100, closePrice: 101, profit: 1)
    let b = OffenerTrade(id: "B", openTime: zeit("2026-10-15T00:00:00Z"), nurDatum: true)
    let verstoesse = Regelpruefung.pruefe([a], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: atlantik,
                                          offene: [b], jetzt: zeit("2026-10-15T16:00:00Z"))
    #expect(kurz(verstoesse) == ["B offenePositionen"])
    #expect(verstoesse.map(\.tag) == [zeit("2026-10-15T04:00:00Z")])
}

@Test func d9OestlichVonUTCBleibtDerKaufOhneUhrzeitAufMitternachtUTC() {
    // UTC+9: 00:00 UTC ist 09:00 Ortszeit am Buchungstag. A schloss um 05:00 Ortszeit und zählt nicht als offen,
    // wie vor 0.40.0.
    let tokio = TimeZone(secondsFromGMT: 9 * 3600)!
    let a = Trade(id: "A", symbol: "A", side: .buy, lots: 1, openTime: zeit("2026-10-14T10:00:00Z"),
                  closeTime: zeit("2026-10-14T20:00:00Z"), openPrice: 100, closePrice: 101, profit: 1)
    let b = OffenerTrade(id: "B", openTime: zeit("2026-10-15T00:00:00Z"), nurDatum: true)
    let verstoesse = Regelpruefung.pruefe([a], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: tokio,
                                          offene: [b], jetzt: zeit("2026-10-15T16:00:00Z"))
    #expect(kurz(verstoesse) == [])
}

@Test func d9SchlussOhneUhrzeitIstAmVorabendNochOffen() {
    // X schließt am 15.10. nur mit Datum. Y öffnet am 14.10. um 22:00 Ortszeit (02:00 UTC): X ist da noch offen.
    let x = Trade(id: "X", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-10T00:00:00Z"),
                  closeTime: zeit("2026-10-15T00:00:00Z"), openPrice: 100, closePrice: 101, profit: 1, nurDatum: true)
    let y = OffenerTrade(id: "Y", openTime: zeit("2026-10-15T02:00:00Z"))
    let verstoesse = Regelpruefung.pruefe([x], regeln: Handelsregeln(maxOffenePositionen: 1), zeitzone: atlantik,
                                          offene: [y], jetzt: zeit("2026-10-15T16:00:00Z"))
    #expect(kurz(verstoesse) == ["Y offenePositionen"])
}

// MARK: D10 Kauf nur mit Datum und Kauf mit Uhrzeit zur selben Zeit

@Test func d10KaufOhneUhrzeitUndKaufMitUhrzeitZurSelbenZeitSindZweiEinstiege() {
    let bildung = Positionsbildung.bilde([kauf("K1", "2026-10-15T00:00:00Z", menge: 1, preis: 100, nurDatum: true),
                                          kauf("K2", "2026-10-15T00:00:00Z", menge: 1, preis: 110),
                                          verkauf("S", "2026-10-15T15:00:00Z", menge: 2, preis: 120)])
    #expect(bildung.trades.first?.kaufzeiten.map(\.nurDatum) == [true, false])
    let verstoesse = Regelpruefung.pruefe(bildung.trades, regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: utc)
    #expect(kurz(verstoesse) == ["S tradesJeTag"])
}

// MARK: Je Trade einmal geprüft

@Test func zweiTradesGleicherKennungWerdenBeideJeTradeGeprueft() {
    // Was je Trade gilt, hängt an der Stelle in der Liste, nicht an der Kennung: Der zweite Trade verliert 40 bei
    // höchstens 30 Risiko je Trade.
    let erster = Trade(id: "X", symbol: "A", side: .buy, lots: 1, openTime: zeit("2026-10-14T09:00:00Z"),
                       closeTime: zeit("2026-10-14T10:00:00Z"), openPrice: 100, closePrice: 101, profit: 1)
    let zweiter = Trade(id: "X", symbol: "B", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00Z"),
                        closeTime: zeit("2026-10-15T10:00:00Z"), openPrice: 100, closePrice: 60, profit: -40)
    let verstoesse = Regelpruefung.pruefe([erster, zweiter], regeln: Handelsregeln(maxRisikoJeTrade: 30), zeitzone: utc)
    #expect(kurz(verstoesse) == ["X risikoJeTrade"])
    #expect(verstoesse.map(\.tag) == [zeit("2026-10-15T00:00:00Z")])
}
