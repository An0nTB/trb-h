import Foundation
import Testing
@testable import TradingCore

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Rest und Währung der Position“: F4 (ein späterer
/// Restverkauf ohne Kurs ändert das Urteil davor), F5 (Reststücke fehlen der Regelmenge, solange die neue Position
/// offen ist) und F6 (zwei Währungen ohne Kurs unter einem Positionsschlüssel werden addiert). Kontrollen (Name
/// endet auf „Kontrolle“) zeigen den Fall daneben, der schon stimmte. Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     name: String = "X", waehrung: String = "EUR") -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), kennung: "KENNUNG-\(name)/\(waehrung)", name: name, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: waehrung, produktart: .krypto)
}

private func offene(_ bildung: Positionsbildung.Ergebnis, plan: Decimal? = nil) -> [OffenerTrade] {
    OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [], geplant: { _ in plan })
}

// MARK: F4 Ein späterer Restverkauf ohne Kurs ändert das Urteil davor nicht

private func f4Kurse() throws -> Referenzkurse {
    Referenzkurse(kurse: [try #require(Journaltag("2026-04-01")): ["USD": zahl("1.25")],
                          try #require(Journaltag("2026-04-08")): ["USD": zahl("1.20")]])
}

/// ETH/USD: zwei Stück und 0,002 gekauft, +100 USD am 01.04. (80 EUR), −99 USD am 08.04. (−82,50 EUR), Rest
/// 0,002 ETH unter der Schwelle.
private func f4Eth() -> [Ausfuehrung] {
    [buchung("KE1", "2026-04-01T09:00:00", .buy, 2, zu: 2000, name: "ETH", waehrung: "USD"),
     buchung("KE2", "2026-04-01T09:05:00", .buy, zahl("0.002"), zu: 2000, name: "ETH", waehrung: "USD"),
     buchung("SE1", "2026-04-01T10:00:00", .sell, 1, zu: 2100, name: "ETH", waehrung: "USD"),
     buchung("SE2", "2026-04-08T10:00:00", .sell, 1, zu: 1901, name: "ETH", waehrung: "USD")]
}

/// Danach am 08.04. ein BTC-Trade in Kontowährung: Kauf um 11:00, Verkauf um 12:00.
private func f4Btc() -> [Ausfuehrung] {
    [buchung("KB", "2026-04-08T11:00:00", .buy, zahl("0.01"), zu: 60000, name: "BTC"),
     buchung("SB", "2026-04-08T12:00:00", .sell, zahl("0.01"), zu: 60000, name: "BTC")]
}

/// Der Rest geht am 15.04. weg. Der letzte Kurs ist sieben Tage alt, der Restverkauf hat keinen.
private func f4Restverkauf() -> Ausfuehrung {
    buchung("SE3", "2026-04-15T10:00:00", .sell, zahl("0.002"), zu: 3000, name: "ETH", waehrung: "USD")
}

private func f4Angleich(_ buchungen: [Ausfuehrung]) throws -> (Waehrungsangleich, [OffenerTrade]) {
    let bildung = Positionsbildung.bilde(buchungen)
    return (Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: try f4Kurse(), zeitzone: utc),
            offene(bildung))
}

private func f4Pruefe(_ buchungen: [Ausfuehrung], nach verluste: Int = 1) throws -> [String] {
    let (angleich, offen) = try f4Angleich(buchungen)
    return kurz(Regelpruefung.pruefe(angleich, regeln: Handelsregeln(stoppNachVerlusten: verluste), zeitzone: utc,
                                     offene: offen, jetzt: zeit("2026-04-20T00:00:00")))
}

/// „Verluste in Folge“ am Ende jedes Handelstags, nach Tag.
private func f4Tagesstaende(_ buchungen: [Ausfuehrung]) throws -> [String: Int] {
    let (angleich, offen) = try f4Angleich(buchungen)
    let staende = Regelpruefung.tagesstaende(angleich, regeln: Handelsregeln(stoppNachVerlusten: 1), zeitzone: utc,
                                             offene: offen, jetzt: zeit("2026-04-20T00:00:00"))
    return Dictionary(uniqueKeysWithValues: staende.map {
        (ISO8601DateFormatter().string(from: $0.tag).prefix(10).description, $0.verlusteInFolge)
    })
}

/// Die Position steht am 08.04. bei −2,50 EUR: Verlust, also Stopp am BTC-Einstieg um 11:00.
@Test func r5F4StoppNachVerlustVorDemRestverkaufKontrolle() throws {
    #expect(try f4Pruefe(f4Eth() + f4Btc()) == ["SB stoppNachVerlusten"])
}

/// Mit dem Restverkauf vom 15.04. bleibt das Urteil vom 08.04. Vorher stellte er die ganze Position auf USD um:
/// +100 − 99 = +1 USD, kein Verlust, und der Stopp am BTC-Einstieg verschwand eine Woche später.
@Test func r5F4RestverkaufOhneKursLaesstDenStoppStehen() throws {
    #expect(try f4Pruefe(f4Eth() + f4Btc() + [f4Restverkauf()]) == ["SB stoppNachVerlusten"])
}

/// Dasselbe am Tagesstand der Ampel: Der 08.04. endet mit einem Verlust in Folge, auch nachdem der Rest ohne Kurs
/// verkauft ist. Am 15.04. sind alle Teile zu, einer ohne Kurs: Die Position zählt in USD, +100 − 99 + 2 = +3, kein
/// Verlust.
@Test func r5F4TagesstandVorDemRestverkaufBleibt() throws {
    #expect(try f4Tagesstaende(f4Eth()) == ["2026-04-01": 0, "2026-04-08": 1])
    #expect(try f4Tagesstaende(f4Eth() + [f4Restverkauf()])
        == ["2026-04-01": 0, "2026-04-08": 1, "2026-04-15": 0])
}

/// Ein Einstieg nach dem Restverkauf sieht die ganze Position, in USD: kein Verlust, kein Stopp.
@Test func r5F4NachDemRestverkaufZaehltDiePositionInKurswaehrungKontrolle() throws {
    let spaeter = [buchung("KB", "2026-04-15T11:00:00", .buy, zahl("0.01"), zu: 60000, name: "BTC"),
                   buchung("SB", "2026-04-15T12:00:00", .sell, zahl("0.01"), zu: 60000, name: "BTC")]
    #expect(try f4Pruefe(f4Eth() + [f4Restverkauf()] + spaeter) == [])
}

/// Zwei Positionen mit späterem Restverkauf ohne Kurs, Stopp nach zwei Verlusten. ETH wie oben: −2,50 EUR am
/// 08.04. um 10:00. SOL/USD: 1,002 Stück zu 200 gekauft, ein Stück am 08.04. um 10:30 zu 140 verkauft, −60 USD
/// (−50 EUR), Rest 0,002. Um 11:00 stehen zwei Verluste in Folge: Stopp am BTC-Einstieg. Die Restverkäufe vom
/// 15.04. und 16.04. ohne Kurs ändern daran nichts. Vorher zählte ETH danach mit +1 USD: ein Verlust, kein Stopp.
@Test func r5F4ZweiPositionenMitSpaeteremRestverkauf() throws {
    let sol = [buchung("KS1", "2026-04-08T09:00:00", .buy, 1, zu: 200, name: "SOL", waehrung: "USD"),
               buchung("KS2", "2026-04-08T09:05:00", .buy, zahl("0.002"), zu: 200, name: "SOL", waehrung: "USD"),
               buchung("SS1", "2026-04-08T10:30:00", .sell, 1, zu: 140, name: "SOL", waehrung: "USD")]
    let solRest = buchung("SS2", "2026-04-16T10:00:00", .sell, zahl("0.002"), zu: 150, name: "SOL", waehrung: "USD")
    #expect(try f4Pruefe(f4Eth() + sol + f4Btc(), nach: 2) == ["SB stoppNachVerlusten"])
    #expect(try f4Pruefe(f4Eth() + sol + f4Btc() + [f4Restverkauf(), solRest], nach: 2) == ["SB stoppNachVerlusten"])
}

// MARK: F5 Offen und geschlossen dieselbe Regelmenge

/// 100 XRP gekauft, 96 verkauft: 4 bleiben als Rest. Der Kauf von 6 am nächsten Tag beginnt eine neue Position aus
/// 10 Stück.
private func f5Xrp() -> [Ausfuehrung] {
    [buchung("KX1", "2026-09-01T09:00:00", .buy, 100, zu: 1, name: "XRP"),
     buchung("SX1", "2026-09-01T10:00:00", .sell, 96, zu: 1, name: "XRP"),
     buchung("KX2", "2026-09-02T09:00:00", .buy, 6, zu: 1, name: "XRP")]
}

/// Danach ein BTC-Trade von 10:00 bis 11:00 und um 12:00 ein Nachkauf von 10 XRP.
private func f5Buchungen() -> [Ausfuehrung] {
    f5Xrp() + [buchung("KB", "2026-09-02T10:00:00", .buy, zahl("0.01"), zu: 60000, name: "BTC"),
               buchung("SB", "2026-09-02T11:00:00", .sell, zahl("0.01"), zu: 60000, name: "BTC"),
               buchung("KX3", "2026-09-02T12:00:00", .buy, 10, zu: 1, name: "XRP")]
}

private func f5Pruefe(_ buchungen: [Ausfuehrung]) -> [String] {
    let bildung = Positionsbildung.bilde(buchungen)
    return kurz(Regelpruefung.pruefe(bildung.trades.map { $0.mitGeplantemRisiko(100) },
                                     regeln: Handelsregeln(maxOffenesRisiko: 145), zeitzone: utc,
                                     offene: offene(bildung, plan: 100), jetzt: zeit("2026-09-04T00:00:00")))
}

/// Offenes Risiko um `iso`, alle Positionen mit einem Plan von 100.
private func f5Risiko(_ buchungen: [Ausfuehrung], um iso: String) -> Decimal {
    let bildung = Positionsbildung.bilde(buchungen)
    return Regelpruefung.offenesRisiko(bildung.trades.map { $0.mitGeplantemRisiko(100) },
                                       offene: offene(bildung, plan: 100), zeitzone: utc, jetzt: zeit(iso))
}

/// Die XRP-Position wächst mit dem Nachkauf auf 20 Stück. Um 10:00 trägt sie 100 × 10/20 = 50, mit BTC 150 über
/// der Grenze 145. Das gilt, solange XRP offen ist, und danach. Vorher zählten offen nur die 6 und 10 gekauften
/// Stück: 100 × 6/16 = 37,50, mit BTC 137,50, kein Verstoß; mit dem Verkauf kam er dazu.
@Test func r5F5RisikoAmEinstiegOffenWieGeschlossen() {
    let offen = f5Pruefe(f5Buchungen())
    let zu = f5Pruefe(f5Buchungen() + [buchung("SX2", "2026-09-03T09:00:00", .sell, 20, zu: 1, name: "XRP")])
    #expect(offen == ["SB offenesRisiko"])
    #expect(zu == ["SB offenesRisiko"])
}

/// Die Liste der offenen Käufe zeigt weiter nur die Käufe selbst, der Rest steht für sich. Die Reststücke zählen
/// für die Regeln bei dem Kauf, der die neue Position begann, und nur dort.
@Test func r5F5ReststueckeStehenAmErstenKaufDerNeuenPosition() {
    let bildung = Positionsbildung.bilde(f5Buchungen())
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["KX2", "KX3"])
    #expect(bildung.offen.map(\.menge) == [6, 10])
    #expect(bildung.reste.map(\.menge) == [4])
    #expect(bildung.offeneKaeufe.map(\.reststuecke) == [4, 0])
    #expect(bildung.offeneKaeufe.map(\.regelmenge) == [10, 10])
    #expect(offene(bildung).map(\.menge) == [10, 10])
}

/// Ein Verkauf von 2 Stück braucht nach FIFO zuerst zwei der vier Reststücke auf. Offen bleiben 8 von 10: Die
/// Position trägt 100 × 8/10 = 80, offen wie nach dem Schluss. Vorher zählten offen 6 von 8: 75.
@Test func r5F5TeilverkaufAusDemRestOffenWieGeschlossen() {
    let teil = f5Xrp() + [buchung("SX2", "2026-09-02T10:00:00", .sell, 2, zu: 1, name: "XRP")]
    let bildung = Positionsbildung.bilde(teil)
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [6])
    #expect(bildung.offeneKaeufe.map(\.reststuecke) == [2])
    let zu = teil + [buchung("SX3", "2026-09-03T09:00:00", .sell, 8, zu: 1, name: "XRP")]
    #expect(f5Risiko(teil, um: "2026-09-02T12:00:00") == 80)
    #expect(f5Risiko(zu, um: "2026-09-02T12:00:00") == 80)
}

/// Ein kleiner Kauf von 0,5 Stück lässt den Bestand unter der Schwelle (4,50): Er bleibt beim Rest. Der Kauf von 6
/// beginnt die neue Position mit 10,5 Stück für die Regeln, der Nachkauf hebt sie auf 20,5. Um 10:00 trägt sie
/// 100 × 10,5/20,5 = 51,22, mit BTC über der Grenze 145, offen wie nach dem Verkauf aller 20,5 Stück.
@Test func r5F5KleinerKaufAufDenRestZaehltMit() {
    var buchungen = f5Buchungen()
    buchungen.insert(buchung("KX1B", "2026-09-01T12:00:00", .buy, zahl("0.5"), zu: 1, name: "XRP"), at: 2)
    let bildung = Positionsbildung.bilde(buchungen)
    #expect(bildung.reste.map(\.menge) == [4, zahl("0.5")])
    #expect(bildung.offeneKaeufe.map(\.kauf.id) == ["KX2", "KX3"])
    #expect(bildung.offeneKaeufe.map(\.reststuecke) == [zahl("4.5"), 0])
    let zu = buchungen + [buchung("SX2", "2026-09-03T09:00:00", .sell, zahl("20.5"), zu: 1, name: "XRP")]
    #expect(f5Pruefe(buchungen) == ["SB offenesRisiko"])
    #expect(f5Pruefe(zu) == ["SB offenesRisiko"])
}

/// Ein Split 1:2 nach dem neuen Kauf verdoppelt Rest und Kauf: 8 und 12 Stück, für die Regeln 20. So viele Stück
/// trägt auch der Verkauf, der die Position danach schließt.
@Test func r5F5SplitUeberDemRest() {
    let split = Kapitalmassnahme(id: "SPLIT-TEST", zeit: zeit("2026-09-02T09:30:00"), art: .split, vorgang: "SPLIT",
                                 kennung: "KENNUNG-XRP/EUR", menge: 10)
    let bildung = Positionsbildung.bilde(f5Xrp(), kapitalmassnahmen: [split])
    #expect(bildung.offeneKaeufe.map(\.kauf.menge) == [12])
    #expect(bildung.offeneKaeufe.map(\.reststuecke) == [8])
    #expect(bildung.offeneKaeufe.map(\.regelmenge) == [20])
    let zu = Positionsbildung.bilde(
        f5Xrp() + [buchung("SX2", "2026-09-03T09:00:00", .sell, 20, zu: zahl("0.5"), name: "XRP")],
        kapitalmassnahmen: [split])
    #expect(zu.trades.map(\.lots) == [96, 20])
    #expect(zu.offeneKaeufe.isEmpty)
}

/// Ohne Rest davor zählt jeder Kauf mit seinen eigenen Stücken, und ein Rest ohne neuen Kauf ist keine offene
/// Position.
@Test func r5F5OhneRestKontrolle() {
    let ohneRest = Positionsbildung.bilde([buchung("KX1", "2026-09-01T09:00:00", .buy, 100, zu: 1, name: "XRP"),
                                           buchung("SX1", "2026-09-01T10:00:00", .sell, 40, zu: 1, name: "XRP"),
                                           buchung("KX2", "2026-09-02T09:00:00", .buy, 6, zu: 1, name: "XRP")])
    #expect(ohneRest.offeneKaeufe.map(\.reststuecke) == [0, 0])
    #expect(ohneRest.offeneKaeufe.map(\.regelmenge) == [60, 6])
    let nurRest = Positionsbildung.bilde(Array(f5Xrp().prefix(2)))
    #expect(nurRest.offeneKaeufe.isEmpty)
    #expect(nurRest.reste.map(\.menge) == [4])
    #expect(f5Risiko(Array(f5Xrp().prefix(2)), um: "2026-09-02T12:00:00") == 0)
}

// MARK: F6 Zwei Währungen unter einem Positionsschlüssel, beide ohne Kurs

private func f6Pruefe(_ buchungen: [Ausfuehrung], ohneKurs: Set<String>, positionen: Int = 1) -> [String] {
    let bildung = Positionsbildung.bilde(buchungen)
    let angleich = Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: Referenzkurse(kurse: [:]),
                                     zeitzone: utc)
    #expect(Set(bildung.trades.map(\.positionsschluessel)).count == positionen)
    #expect(angleich.ohneKursIDs == ohneKurs)
    return kurz(Regelpruefung.pruefe(angleich, regeln: Handelsregeln(stoppNachVerlusten: 1), zeitzone: utc,
                                     offene: offene(bildung), jetzt: zeit("2026-10-15T12:00:00")))
}

private func f6Btc() -> Ausfuehrung { buchung("KB", "2026-10-15T11:00:00", .buy, zahl("0.01"), zu: 60000, name: "BTC") }

/// ETH/USD und ETH/GBP zur selben Sekunde gekauft, kein Kurs für beide. −110 GBP und +100 USD lassen sich nicht
/// verrechnen: kein Stopp am BTC-Kauf. Vorher galten die nackten Zahlen als Verlust von 10.
/// Seit der siebten ChatGPT-Prüfung (28.12.2026, H5) sind die zwei Bestände zwei Positionen
/// (`Trade.bestandskennung`), nicht mehr eine, die 0 zählt: Der Verlust in GBP steht für sich, der Gewinn in USD
/// danach beendet die Folge. Zwei Währungen unter einem Schlüssel prüft `r5F6FolgeergebnisJeWaehrung` weiter.
@Test func r5F6OhneGemeinsameWaehrungKeinVerlustInFolge() {
    let gemeldet = f6Pruefe([
        buchung("KU", "2026-10-15T09:00:00", .buy, 1, zu: 2000, name: "ETH", waehrung: "USD"),
        buchung("KG", "2026-10-15T09:00:00", .buy, 1, zu: 1700, name: "ETH", waehrung: "GBP"),
        buchung("SG", "2026-10-15T10:00:00", .sell, 1, zu: 1590, name: "ETH", waehrung: "GBP"),
        buchung("SU", "2026-10-15T10:30:00", .sell, 1, zu: 2100, name: "ETH", waehrung: "USD"),
        f6Btc()], ohneKurs: ["SG", "SU"], positionen: 2)
    #expect(gemeldet == [])
}

/// Beide Teile in USD, kein Kurs: −110 und +100 stehen in einer Währung, die Position hat 10 USD verloren. Der
/// Stopp am BTC-Kauf bleibt.
@Test func r5F6EineWaehrungOhneKursKontrolle() {
    let gemeldet = f6Pruefe([
        buchung("KU", "2026-10-15T09:00:00", .buy, 2, zu: 2000, name: "ETH", waehrung: "USD"),
        buchung("SV", "2026-10-15T10:00:00", .sell, 1, zu: 1890, name: "ETH", waehrung: "USD"),
        buchung("SU", "2026-10-15T10:30:00", .sell, 1, zu: 2100, name: "ETH", waehrung: "USD"),
        f6Btc()], ohneKurs: ["SU", "SV"])
    #expect(gemeldet == ["KB stoppNachVerlusten"])
}

/// Die Zählung selbst: zwei Währungen ohne Kurs unter einem Schlüssel zählen je Teil 0, eine Währung ihr Ergebnis.
@Test func r5F6FolgeergebnisJeWaehrung() {
    func teil(_ id: String, _ waehrung: String, _ ergebnis: Decimal) -> Trade {
        Trade(id: id, symbol: "ETH", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
              closeTime: zeit("2026-10-15T10:00:00"), openPrice: 100, closePrice: 100 + ergebnis, stopLoss: nil,
              takeProfit: nil, commission: 0, swap: 0, profit: ergebnis, taxes: 0, waehrung: waehrung)
    }
    let zwei = [teil("TEIL-A", "GBP", -110), teil("TEIL-B", "USD", 100)]
    #expect(zwei.map(Regelpruefung.folgeergebnis(zwei, ohneBetrag: ["TEIL-A", "TEIL-B"])) == [0, 0])
    #expect(Regelpruefung.verlusteInFolge(
        zwei, ergebnis: Regelpruefung.folgeergebnis(zwei, ohneBetrag: ["TEIL-A", "TEIL-B"])) == 0)
    let eine = [teil("TEIL-A", "USD", -110), teil("TEIL-B", "USDT", 100)]
    #expect(eine.map(Regelpruefung.folgeergebnis(eine, ohneBetrag: ["TEIL-A", "TEIL-B"])) == [-110, 100])
    #expect(Regelpruefung.verlusteInFolge(
        eine, ergebnis: Regelpruefung.folgeergebnis(eine, ohneBetrag: ["TEIL-A", "TEIL-B"])) == 1)
}
