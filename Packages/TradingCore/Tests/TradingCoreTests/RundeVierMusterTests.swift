import Foundation
import Testing
@testable import TradingCore

/// Vierte ChatGPT-Prüfung vom 24.12.2026 (main 11fe122), Befunde E9 bis E11: „Revanche“, „Verbilligen“ und „Größe
/// nach Gewinnserie“ beurteilen einen Einstieg. Ob er eine Uhrzeit hat, sagt der Kauf zur Eröffnung, nicht der
/// ganze Trade; wann die erste Position schloss, steht im Kalender des Nutzers; Kurse werden nur in einer Währung
/// verglichen. Dazu der Rest aus E2: Ein Verkauf nur aus dem Rest ist kein Einstieg. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private let utc = TimeZone(secondsFromGMT: 0)!
private let west = TimeZone(secondsFromGMT: -7 * 3600)!
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     name: String = "X", waehrung: String = "EUR", nurDatum: Bool = false,
                     art: Produktart = .aktie, kennung: String? = nil) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: kennung ?? "KENNUNG-\(name)/\(waehrung)",
                name: name, seite: seite, menge: menge, preis: preis,
                betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0, waehrung: waehrung, produktart: art)
}

/// Ticket oder Hand-Trade: ein Stück, Ergebnis aus der Kursbewegung. `nurDatum`: Der Ausstieg trägt nur ein Datum.
private func ticket(_ id: String, auf: String, zu: String, von: Decimal, nach: Decimal, stop: Decimal? = nil,
                    waehrung: String? = nil, nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: "X", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, stopLoss: stop, profit: nach - von, nurDatum: nurDatum, waehrung: waehrung)
}

private func treffer(_ muster: Fehlermuster, _ trades: [Trade], _ zone: TimeZone = utc, umfeld: [Trade]? = nil,
                     kontowaehrung: String? = nil) -> [String]? {
    Fehlermuster.pruefe(trades, zeitzone: zone, umfeld: umfeld, kontowaehrung: kontowaehrung)
        .first { $0.muster == muster }?.trades
}

/// Ein kleiner Trade am 15.10. von 11:00 bis 11:30, damit „größer als üblich“ ein Maß hat (Median 100).
private let klein = [buchung("KC", "2026-10-15T11:00:00", .buy, 1, zu: 100, name: "C"),
                     buchung("SC", "2026-10-15T11:30:00", .sell, 1, zu: 101, name: "C")]

// MARK: E9 Revanche und Größe nach Gewinnserie: Genauigkeit je Kauf und je Schluss

/// A ist am 14.10. nur mit Datum gekauft und am 15.10. um 10:00 mit Verlust verkauft: Der Schluss hat eine Uhrzeit.
/// B folgt fünf Minuten danach mit dreifachem Einsatz. Vorher fiel A heraus, weil der Trade wegen seines Kaufs
/// „nur Datum“ trägt, und B war keine Revanche.
@Test func r4E9RevancheNimmtDenSchlussMitUhrzeit() {
    let bildung = Positionsbildung.bilde([
        buchung("KA", "2026-10-14T00:00:00", .buy, 1, zu: 100, name: "A", nurDatum: true),
        buchung("SA", "2026-10-15T10:00:00", .sell, 1, zu: 90, name: "A"),
        buchung("KB", "2026-10-15T10:05:00", .buy, 3, zu: 100, name: "B"),
        buchung("SB", "2026-10-15T10:30:00", .sell, 3, zu: 101, name: "B")] + klein)
    let verlust = bildung.trades.first { $0.id == "SA" }
    #expect(verlust?.nurDatum == true)
    #expect(verlust?.schlussOhneUhrzeit == false)
    #expect(treffer(.revancheTrade, bildung.trades) == ["SB"])
}

/// B ist um 10:05 gekauft, fünf Minuten nach dem Verlust, und am Folgetag nur mit Datum verkauft: Der Kauf hat eine
/// Uhrzeit. Vorher fiel B heraus, weil der Trade wegen seines Verkaufs „nur Datum“ trägt.
@Test func r4E9RevancheNimmtDenKaufMitUhrzeit() {
    let bildung = Positionsbildung.bilde([
        buchung("KA", "2026-10-15T09:00:00", .buy, 1, zu: 100, name: "A"),
        buchung("SA", "2026-10-15T10:00:00", .sell, 1, zu: 90, name: "A"),
        buchung("KB", "2026-10-15T10:05:00", .buy, 3, zu: 100, name: "B"),
        buchung("SB", "2026-10-16T00:00:00", .sell, 3, zu: 101, name: "B", nurDatum: true)] + klein)
    #expect(bildung.trades.first { $0.id == "SB" }?.nurDatum == true)
    #expect(treffer(.revancheTrade, bildung.trades) == ["SB"])
}

/// Kontrolle: Ohne Uhrzeit am Schluss des Verlusts oder am Kauf danach ist der Abstand in Minuten nicht bekannt.
/// Die gespeicherten Zeiten lägen in beiden Fällen innerhalb von 15 Minuten.
@Test func r4E9RevancheOhneBekannteUhrzeitBleibtAus() {
    let schlussOhneUhrzeit = Positionsbildung.bilde([
        buchung("KA", "2026-10-14T09:00:00", .buy, 1, zu: 100, name: "A"),
        buchung("SA", "2026-10-15T00:00:00", .sell, 1, zu: 90, name: "A", nurDatum: true),
        buchung("KB", "2026-10-15T00:05:00", .buy, 3, zu: 100, name: "B"),
        buchung("SB", "2026-10-15T10:30:00", .sell, 3, zu: 101, name: "B")] + klein)
    #expect(treffer(.revancheTrade, schlussOhneUhrzeit.trades) == nil)
    let kaufOhneUhrzeit = Positionsbildung.bilde([
        buchung("KA", "2026-10-14T09:00:00", .buy, 1, zu: 100, name: "A"),
        buchung("SA", "2026-10-14T23:50:00", .sell, 1, zu: 90, name: "A"),
        buchung("KB", "2026-10-15T00:00:00", .buy, 3, zu: 100, name: "B", nurDatum: true),
        buchung("SB", "2026-10-15T10:30:00", .sell, 3, zu: 101, name: "B")] + klein)
    #expect(treffer(.revancheTrade, kaufOhneUhrzeit.trades) == nil)
}

/// Zwei Gewinner bis 10:00, um 12:00 ein Trade mit vierfachem Risiko, dessen Ausstieg nur ein Datum trägt. Sein
/// Einstieg hat eine Uhrzeit: Die Gewinner davor sind sicher davor. Vorher galt der Einstieg als Buchung ohne
/// Uhrzeit, und Gewinner vom selben Tag zählten nicht. Zwei Formen: der Schluss als Datum des Folgetags, und der
/// Trade von Hand ohne Ausstiegszeit, wie die App ihn speichert (Schluss zur Einstiegszeit, `nurDatum`).
@Test(arguments: ["2026-10-16T00:00:00", "2026-10-15T12:00:00"])
func r4E9GroesseNachGewinnserieNimmtDenEinstiegMitUhrzeit(schluss: String) {
    let erster = ticket("TEST-1", auf: "2026-10-15T08:00:00", zu: "2026-10-15T09:00:00", von: 100, nach: 110, stop: 90)
    let zweiter = ticket("TEST-2", auf: "2026-10-15T09:10:00", zu: "2026-10-15T10:00:00", von: 100, nach: 110, stop: 90)
    let grosser = ticket("TEST-3", auf: "2026-10-15T12:00:00", zu: schluss, von: 100, nach: 105, stop: 60,
                         nurDatum: true)
    #expect([erster, zweiter, grosser].compactMap(\.stopRisiko) == [10, 10, 40])
    #expect(treffer(.groesseNachGewinnserie, [erster, zweiter, grosser]) == ["TEST-3"])
}

/// Verkäufe nur aus dem Rest sind keine Einstiege: Ihr Risiko zählt nicht in „üblich“, und sie selbst sind kein
/// Treffer. Drei Restverkäufe mit Risiko 0,1 zögen den Median von 10 auf 5,05; die Einstiege mit Risiko 10 und 12
/// lägen dann über dem Anderthalbfachen. Mit Risiko 16 liegt der dritte Einstieg wirklich darüber.
@Test func r4MusterGewinnserieZaehltKeineRestverkaeufe() {
    let reste = (0..<3).map { n in
        var rest = ticket("TEST-R\(n)", auf: "2026-10-15T07:0\(n):00", zu: "2026-10-15T07:3\(n):00", von: 100,
                          nach: 101, stop: zahl("99.9"))
        rest.ausRest = true
        return rest
    }
    let erster = ticket("TEST-1", auf: "2026-10-15T08:00:00", zu: "2026-10-15T09:00:00", von: 100, nach: 110, stop: 90)
    let zweiter = ticket("TEST-2", auf: "2026-10-15T09:10:00", zu: "2026-10-15T10:00:00", von: 100, nach: 110, stop: 90)
    func dritter(stop: Decimal) -> Trade {
        ticket("TEST-3", auf: "2026-10-15T12:00:00", zu: "2026-10-15T13:00:00", von: 100, nach: 105, stop: stop)
    }
    #expect((reste + [erster, zweiter, dritter(stop: 88)]).compactMap(\.stopRisiko)
        == [zahl("0.1"), zahl("0.1"), zahl("0.1"), 10, 10, 12])
    #expect(treffer(.groesseNachGewinnserie, reste + [erster, zweiter, dritter(stop: 88)]) == nil)
    #expect(treffer(.groesseNachGewinnserie, reste + [erster, zweiter, dritter(stop: 84)]) == ["TEST-3"])
    // Ein Restverkauf mit vierfachem Risiko nach drei Gewinnen ist selbst kein Treffer.
    var grosserRest = ticket("TEST-R9", auf: "2026-10-15T14:00:00", zu: "2026-10-15T15:00:00", von: 100, nach: 105,
                             stop: 60)
    grosserRest.ausRest = true
    #expect(grosserRest.stopRisiko == 40)
    #expect(treffer(.groesseNachGewinnserie, reste + [erster, zweiter, dritter(stop: 84), grosserRest]) == ["TEST-3"])
}

/// Dasselbe bei „Schwankende Größe“: Die Streuung misst das Risiko der Einstiege. Mit den drei Restverkäufen läge
/// der Variationskoeffizient bei 1,0, ohne sie bei 0,09. Kontrolle: Risiko 10, 10 und 60 streut wirklich (0,88).
@Test func r4MusterSchwankendeGroesseZaehltKeineRestverkaeufe() {
    let reste = (0..<3).map { n in
        var rest = ticket("TEST-R\(n)", auf: "2026-10-15T07:0\(n):00", zu: "2026-10-15T07:3\(n):00", von: 100,
                          nach: 101, stop: zahl("99.9"))
        rest.ausRest = true
        return rest
    }
    func einstiege(drittesRisiko stop: Decimal) -> [Trade] {
        [ticket("TEST-1", auf: "2026-10-15T08:00:00", zu: "2026-10-15T09:00:00", von: 100, nach: 110, stop: 90),
         ticket("TEST-2", auf: "2026-10-15T09:10:00", zu: "2026-10-15T10:00:00", von: 100, nach: 90, stop: 90),
         ticket("TEST-3", auf: "2026-10-15T12:00:00", zu: "2026-10-15T13:00:00", von: 100, nach: 105, stop: stop)]
    }
    func streuung(_ trades: [Trade]) -> Befund? {
        Fehlermuster.pruefe(trades, zeitzone: utc).first { $0.muster == .schwankendeGroesse }
    }
    #expect(streuung(reste + einstiege(drittesRisiko: 88)) == nil)
    #expect(streuung(reste + einstiege(drittesRisiko: 40))?.stichprobe == 3)
    #expect(streuung(einstiege(drittesRisiko: 40))?.stichprobe == 3)
}

// MARK: Eröffnung und eigener Einstieg meinen denselben Kauf

private func kauf(_ id: String, _ iso: String, name: String, nurDatum: Bool = false, sparplan: Bool = false)
    -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-\(name)/EUR", name: name, seite: .buy,
                menge: 1, preis: 100, betrag: -100, gebuehr: 0, waehrung: "EUR", sparplan: sparplan, produktart: .aktie)
}

/// Eine Position aus einem Kauf nur mit Datum (15.10.) und einem um 03:00 UTC, davor ein Verlust bis 02:50 UTC.
/// Welcher Kauf die Position eröffnet, entscheidet der Kalender des Nutzers, und derselbe Kauf entscheidet, ob der
/// Einstieg ein eigener ist. In UTC−7 liegt 03:00 UTC am Vorabend des 15.10.: Dieser Kauf eröffnet.
/// Vorher kam „eigener Einstieg“ aus der gespeicherten Reihenfolge und die Zeit der Eröffnung aus dem Kalender:
/// Eine Revanche hing an der Uhrzeit einer Sparplan-Ausführung, und ein eigener Kauf blieb ungeprüft.
@Test(arguments: [true, false])
func r4MusterEroeffnungUndEigenerEinstiegMeinenDenselbenKauf(sparplanMitUhrzeit: Bool) {
    let trades = Positionsbildung.bilde([
        buchung("KA", "2026-10-14T09:00:00", .buy, 1, zu: 100, name: "A"),
        buchung("SA", "2026-10-15T02:50:00", .sell, 1, zu: 90, name: "A"),
        kauf("KD", "2026-10-15T00:00:00", name: "B", nurDatum: true, sparplan: !sparplanMitUhrzeit),
        kauf("KU", "2026-10-15T03:00:00", name: "B", sparplan: sparplanMitUhrzeit),
        buchung("SB", "2026-10-16T12:00:00", .sell, 2, zu: 101, name: "B")] + klein).trades
    #expect(trades.map(\.id).sorted() == ["SA", "SB", "SC"])
    // UTC−7: Der Kauf um 03:00 UTC eröffnet. Als Sparplan-Ausführung ist er kein Einstieg; als eigener Kauf folgt er
    // zehn Minuten auf den Verlust und ist doppelt so groß wie üblich.
    #expect(treffer(.revancheTrade, trades, west) == (sparplanMitUhrzeit ? nil : ["SB"]))
    // UTC: Das Datum steht zuerst. Ein Einstieg nur mit Datum hat keinen Abstand in Minuten.
    #expect(treffer(.revancheTrade, trades, utc) == nil)
}

// MARK: E10 Verbilligen: der Verkauf nur mit Datum im Kalender des Nutzers

private func nachkaufVorDemVerkaufNurMitDatum() -> [Trade] {
    Positionsbildung.bilde([buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100),
                            buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 90),
                            buchung("S1", "2026-10-15T00:00:00", .sell, 1, zu: 95, nurDatum: true),
                            buchung("S2", "2026-10-16T12:00:00", .sell, 1, zu: 92)]).trades
}

/// Nutzer in UTC−7. Der Verkauf des ersten Stücks trägt nur das Datum 15.10. und steht für die eigene Position am
/// Ende seines Buchungstags. Der Nachkauf zu 90 (15.10. 06:30 UTC, beim Nutzer der 14.10. um 23:30) fällt in die
/// Haltezeit des ersten Stücks zu 100. Vorher verglich die App die gespeicherte Zeit 00:00 UTC: kein Treffer.
@Test func r4E10VerbilligenRechnetDenVerkaufNurMitDatumBisTagesende() {
    let trades = nachkaufVorDemVerkaufNurMitDatum()
    #expect(trades.map(\.id) == ["S1", "S2"])
    #expect(treffer(.verbilligen, trades, west) == ["S2"])
    #expect(treffer(.verbilligen, trades, utc) == ["S2"])
}

/// Kontrolle: Nach dem Ende des Buchungstags ist die erste Position zu. Der Kauf um 00:30 UTC am 16.10. beginnt
/// eine neue Position und verbilligt nichts.
@Test func r4E10VerbilligenNachDemBuchungstagBleibtAus() {
    let trades = Positionsbildung.bilde([buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100),
                                         buchung("S1", "2026-10-15T00:00:00", .sell, 1, zu: 95, nurDatum: true),
                                         buchung("K2", "2026-10-16T00:30:00", .buy, 1, zu: 90),
                                         buchung("S2", "2026-10-16T12:00:00", .sell, 1, zu: 92)]).trades
    #expect(trades.map(\.id) == ["S1", "S2"])
    #expect(treffer(.verbilligen, trades, west) == nil)
    #expect(treffer(.verbilligen, trades, utc) == nil)
}

/// Eine Position aus Buchungen und ein Trade von Hand im selben Wert sind zwei Positionen. Die erste schließt nur
/// mit Datum am 15.10. Der Hand-Trade steigt um 03:00 UTC ein: beim Nutzer in UTC−7 am 14.10. um 20:00, sicher vor
/// dem Buchungstag des Schlusses. In UTC ist es derselbe Tag, und für eine andere Position gilt ein Schluss nur mit
/// Datum ab Tagesbeginn: kein Treffer. Vorher verglich die App auch in UTC−7 die gespeicherte Zeit 00:00 UTC und
/// meldete nichts.
@Test func r4E10VerbilligenNebenEinemTicketNimmtDenBuchungstagDesNutzers() {
    let erste = Positionsbildung.bilde([buchung("K1", "2026-10-14T12:00:00", .buy, 1, zu: 100),
                                        buchung("S1", "2026-10-15T00:00:00", .sell, 1, zu: 95, nurDatum: true)]).trades
    let zweiter = ticket("TEST-2", auf: "2026-10-15T03:00:00", zu: "2026-10-16T12:00:00", von: 90, nach: 92)
    #expect(erste.map(\.schlussOhneUhrzeit) == [true])
    #expect(treffer(.verbilligen, erste + [zweiter], west, kontowaehrung: "EUR") == ["TEST-2"])
    #expect(treffer(.verbilligen, erste + [zweiter], utc, kontowaehrung: "EUR") == nil)
}

/// Kontrolle auf der Verkaufsseite: Wer leer verkauft hat und zu einem höheren Kurs noch einmal leer verkauft,
/// während die erste Position läuft, erhöht eine Position im Verlust. Zu einem tieferen Kurs nicht.
@Test func r4E10VerbilligenAufDerVerkaufsseite() {
    func leer(_ id: String, auf: String, zu: String, von: Decimal) -> Trade {
        Trade(id: id, symbol: "X", side: .sell, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
              closePrice: von - 1, profit: 1)
    }
    let erster = leer("TEST-1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100)
    let hoeher = leer("TEST-2", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 110)
    let tiefer = leer("TEST-3", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 90)
    #expect(treffer(.verbilligen, [erster, hoeher]) == ["TEST-2"])
    #expect(treffer(.verbilligen, [erster, tiefer]) == nil)
}

/// Kontrolle: Zwei Tickets desselben Werts, zur selben Sekunde eröffnet, das zweite zu einem tieferen Kurs. Keines
/// ist der Nachkauf in eine schon offene Position: kein Treffer, wie vor der Korrektur.
@Test func r4E10VerbilligenBrauchtEineFruehereErstePosition() {
    let erstes = ticket("TEST-1", auf: "2026-10-15T10:00:00", zu: "2026-10-15T12:00:00", von: 100, nach: 101)
    let zweites = ticket("TEST-2", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 90, nach: 91)
    #expect(treffer(.verbilligen, [erstes, zweites]) == nil)
    #expect(treffer(.verbilligen, [zweites, erstes]) == nil)
}

// MARK: E11 Verbilligen: Kurse nur in einer Währung

/// Konto in EUR, 1 EUR = 1,25 USD. ETH/USD zu 2.000 USD (1.600 EUR) von 09:00 bis 11:00, ETH/EUR zu 1.700 EUR von
/// 10:00 bis 12:00. Beide heißen „ETH“. Der zweite Kauf ist teurer, kein Verbilligen. Vorher verglich die Prüfung
/// die Zahlen 1.700 und 2.000 und meldete den zweiten Trade, in der App und in der Erweiterung.
@Test func r4E11VerbilligenVergleichtNurKurseEinerWaehrung() throws {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 2000, name: "ETH", waehrung: "USD", art: .krypto),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 2025, name: "ETH", waehrung: "USD", art: .krypto),
        buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 1700, name: "ETH", art: .krypto),
        buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 1710, name: "ETH", art: .krypto)])
    #expect(Set(bildung.trades.map(\.symbol)) == ["ETH"])
    let kurse = Referenzkurse(kurse: [try #require(Journaltag("2026-10-15")): ["USD": zahl("1.25")]])
    let angleich = Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: kurse)
    #expect(angleich.ohneKurs.isEmpty)
    // Wie in der App: alles in Kontowährung angeglichen, die Kurse bleiben in ihrer Währung.
    #expect(treffer(.verbilligen, angleich.trades, kontowaehrung: "EUR") == nil)
    // Wie in der Erweiterung mit waehrung=EUR: der USD-Trade unverändert im Umfeld.
    let eur = bildung.trades.filter { $0.waehrung == "EUR" }
    let usd = bildung.trades.filter { $0.waehrung == "USD" }
    #expect(treffer(.verbilligen, eur, umfeld: usd, kontowaehrung: "EUR") == nil)
    #expect(treffer(.verbilligen, eur, umfeld: usd) == nil)
}

/// Kontrolle: In einer Währung bleibt das Muster, roh wie nach dem Angleich in die Kontowährung. USDT zählt wie
/// USD (Doc 02, Währungen).
@Test func r4E11VerbilligenInEinerWaehrungBleibt() throws {
    let bildung = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T09:00:00", .buy, 1, zu: 2000, name: "ETH", waehrung: "USD", art: .krypto),
        buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 1900, name: "ETH", waehrung: "USD", art: .krypto),
        buchung("S1", "2026-10-15T11:00:00", .sell, 1, zu: 2025, name: "ETH", waehrung: "USD", art: .krypto),
        buchung("S2", "2026-10-15T12:00:00", .sell, 1, zu: 1950, name: "ETH", waehrung: "USD", art: .krypto)])
    #expect(treffer(.verbilligen, bildung.trades) == ["S2"])
    let kurse = Referenzkurse(kurse: [try #require(Journaltag("2026-10-15")): ["USD": zahl("1.25")]])
    let angleich = Waehrungsangleich(bildung.trades, kontowaehrung: "EUR", kurse: kurse)
    #expect(angleich.umgerechnet == ["S1", "S2"])
    #expect(treffer(.verbilligen, angleich.trades, kontowaehrung: "EUR") == ["S2"])
    let inUSDT = ticket("TEST-1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 2000, nach: 2010,
                        waehrung: "USDT")
    let inUSD = ticket("TEST-2", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 1900, nach: 1910,
                       waehrung: "USD")
    #expect(treffer(.verbilligen, [inUSDT, inUSD], kontowaehrung: "EUR") == ["TEST-2"])
}

/// Ein Trade ohne Währungsangabe steht in Kontowährung (von Hand eingetragen, Ticket). Neben einem importierten
/// Trade in EUR ist das auf einem Euro-Konto dieselbe Währung, auf einem Dollar-Konto nicht. Kennt die Prüfung die
/// Kontowährung nicht, bleibt es offen: im Zweifel kein Treffer.
@Test func r4E11VerbilligenKenntDieWaehrungEinesTradesOhneAngabe() {
    let vonHand = ticket("TEST-1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100, nach: 101)
    let importiert = Positionsbildung.bilde([buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
                                             buchung("S2", "2026-10-15T11:00:00", .sell, 1, zu: 91)]).trades
    #expect(importiert.map(\.waehrung) == ["EUR"])
    #expect(treffer(.verbilligen, [vonHand] + importiert, kontowaehrung: "EUR") == ["S2"])
    #expect(treffer(.verbilligen, [vonHand] + importiert, kontowaehrung: "USD") == nil)
    #expect(treffer(.verbilligen, [vonHand] + importiert) == nil)
}

/// Die Kontowährung kommt über `Auswertung` und `Zeitraumbericht` bei der Prüfung an: derselbe Fall wie oben.
@Test func r4E11AuswertungUndBerichtReichenDieKontowaehrungWeiter() throws {
    let vonHand = ticket("TEST-1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100, nach: 101)
    let trades = [vonHand] + Positionsbildung.bilde([buchung("K2", "2026-10-15T10:00:00", .buy, 1, zu: 90),
                                                     buchung("S2", "2026-10-15T11:00:00", .sell, 1, zu: 91)]).trades
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: utc))
    func verbilligt(_ kontowaehrung: String?) -> [String]? {
        Auswertung(trades: trades, zeitraum: oktober, zeitzone: utc, kontowaehrung: kontowaehrung).befunde
            .first { $0.muster == .verbilligen }?.trades
    }
    #expect(verbilligt("EUR") == ["S2"])
    #expect(verbilligt("USD") == nil)
    #expect(verbilligt(nil) == nil)
    let bericht = Zeitraumbericht(trades: trades, zeitraum: oktober, zeitzone: utc, kontowaehrung: "EUR")
    #expect(bericht.auswertung.befunde.first { $0.muster == .verbilligen }?.trades == ["S2"])
}

/// Kontrolle: Zeigt die App ein Euro-Konto in Dollar, sind die geprüften Trades umgerechnet und das Umfeld steht
/// in Kontowährung. Die Kurse beider bleiben Euro-Kurse, das Muster bleibt.
@Test func r4E11VerbilligenBleibtInDerAnzeigewaehrung() throws {
    let erstes = ticket("TEST-1", auf: "2026-10-15T09:00:00", zu: "2026-10-15T12:00:00", von: 100, nach: 101)
    let zweites = ticket("TEST-2", auf: "2026-10-15T10:00:00", zu: "2026-10-15T11:00:00", von: 90, nach: 91)
    let kurse = Referenzkurse(kurse: [try #require(Journaltag("2026-10-15")): ["USD": zahl("1.25")]])
    let mitWaehrung = [erstes, zweites].map { trade in
        var t = trade
        t.waehrung = "EUR"
        return t
    }
    let anzeige = Waehrungsangleich(mitWaehrung, kontowaehrung: "USD", kurse: kurse)
    #expect(anzeige.umgerechnet == ["TEST-1", "TEST-2"])
    #expect(treffer(.verbilligen, anzeige.trades, umfeld: [erstes, zweites], kontowaehrung: "EUR") == ["TEST-2"])
    #expect(treffer(.verbilligen, anzeige.trades, kontowaehrung: "EUR") == ["TEST-2"])
}

// MARK: Rest unter der Schwelle (E2) in den Mustern zum Einstieg

/// 1 ETH zu 100, Nachkauf 0,002 ETH zu 90, Verkauf von 1 ETH: Der Nachkauf bleibt als Rest und wird am 20.09.
/// allein verkauft. Der Restverkauf ist kein Einstieg (`Trade.ausRest`): Vorher meldete „Verbilligen“ ihn.
/// Seit Kern 0.66.0 wird jeder Kauf beurteilt (Doc 02 Nr. 106): Der Nachkauf zu 90 gehört mit seinen Stücken im Rest
/// zu S1 (`Trade.rest`), dem Verkauf, der die Position schloss, und liegt unter dessen 100. Gemeldet wird S1, der
/// Restverkauf R weiter nicht.
@Test func r4MusterRestverkaufIstKeinVerbilligen() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-09-01T09:00:00", .buy, 1, zu: 100, name: "ETH", art: .krypto),
        buchung("K2", "2026-09-01T10:00:00", .buy, zahl("0.002"), zu: 90, name: "ETH", art: .krypto),
        buchung("S1", "2026-09-01T11:00:00", .sell, 1, zu: 101, name: "ETH", art: .krypto),
        buchung("R", "2026-09-20T09:00:00", .sell, zahl("0.002"), zu: 95, name: "ETH", art: .krypto)]).trades
    #expect(trades.map { $0.ausRest == true } == [false, true])
    #expect(treffer(.verbilligen, trades) == ["S1"])
}

/// Zwei Bestände mit demselben Namen in derselben Währung (wie ETH/USD und ETH/USDT). Im ersten bleibt am 01.09.
/// ein Rest, verkauft am 20.09. Der Kauf im zweiten am 05.09. zu einem tieferen Kurs trifft auf keine offene erste
/// Position: Die Position schloss am 01.09., und ein Rest zählt nicht als offen. Vorher galt der Restverkauf bis
/// zum 20.09. als offene Position. Kontrolle: Bleibt die Hälfte liegen, ist die Position offen und das Muster da.
@Test func r4MusterRestIstKeineOffeneErstePosition() {
    func verlauf(nachkauf: Decimal?, erst: Decimal, dann: Decimal) -> [Trade] {
        let nach = nachkauf.map { [buchung("K2", "2026-09-01T10:00:00", .buy, $0, zu: 100, kennung: "KENNUNG-A")] }
        return Positionsbildung.bilde([
            buchung("K1", "2026-09-01T09:00:00", .buy, 1, zu: 100, kennung: "KENNUNG-A"),
            buchung("S1", "2026-09-01T11:00:00", .sell, erst, zu: 101, kennung: "KENNUNG-A"),
            buchung("K3", "2026-09-05T09:00:00", .buy, 1, zu: 80, kennung: "KENNUNG-B"),
            buchung("S3", "2026-09-06T09:00:00", .sell, 1, zu: 81, kennung: "KENNUNG-B"),
            buchung("R", "2026-09-20T09:00:00", .sell, dann, zu: 95, kennung: "KENNUNG-A")] + (nach ?? [])).trades
    }
    let mitRest = verlauf(nachkauf: zahl("0.002"), erst: 1, dann: zahl("0.002"))
    #expect(mitRest.map(\.id) == ["S1", "S3", "R"])
    #expect(Set(mitRest.map(\.symbol)) == ["X"])
    #expect(mitRest.map { $0.ausRest == true } == [false, false, true])
    #expect(treffer(.verbilligen, mitRest) == nil)
    let halbOffen = verlauf(nachkauf: nil, erst: zahl("0.5"), dann: zahl("0.5"))
    #expect(halbOffen.map { $0.ausRest == true } == [false, false, false])
    #expect(treffer(.verbilligen, halbOffen) == ["S3"])
}

/// 1.000 Stück zu 1, Nachkauf von 4 Stück um 10:00, fünf Minuten nach einem Verlust in einem anderen Wert. Die
/// 4 Stück bleiben als Rest und werden später allein verkauft. Der Restverkauf ist größer als üblich (Median 1),
/// aber kein Einstieg: keine Revanche. Vorher meldete die Prüfung ihn.
@Test func r4MusterRestverkaufIstKeineRevanche() {
    func paar(_ name: String, _ tag: String) -> [Ausfuehrung] {
        [buchung("K\(name)", "2026-09-\(tag)T09:00:00", .buy, 1, zu: 1, name: name),
         buchung("S\(name)", "2026-09-\(tag)T09:30:00", .sell, 1, zu: zahl("1.1"), name: name)]
    }
    let trades = Positionsbildung.bilde([
        buchung("KV", "2026-09-01T09:30:00", .buy, 1, zu: 1, name: "V"),
        buchung("SV", "2026-09-01T09:55:00", .sell, 1, zu: zahl("0.5"), name: "V"),
        buchung("K1", "2026-09-01T09:00:00", .buy, 1000, zu: 1),
        buchung("K2", "2026-09-01T10:00:00", .buy, 4, zu: 1),
        buchung("S1", "2026-09-01T11:00:00", .sell, 1000, zu: zahl("1.01")),
        buchung("R", "2026-09-20T09:00:00", .sell, 4, zu: zahl("1.02"))] + paar("F", "02") + paar("G", "03")).trades
    let rest = trades.first { $0.id == "R" }
    #expect(rest?.ausRest == true)
    #expect(rest?.openTime == zeit("2026-09-01T10:00:00"))
    #expect(treffer(.revancheTrade, trades) == nil)
}

/// „Größer als üblich“ misst an den Einstiegen. Zwei Positionen zu 1.000 lassen je einen Rest von 4 Stück, später
/// allein verkauft (Einsatz 4). V verliert mit Einsatz 100, B folgt fünf Minuten danach mit Einsatz 150. Üblich
/// ist der Median von 100, 150, 1.000 und 1.000, also 575: B ist kleiner, keine Revanche. Vorher zählten die
/// beiden Restverkäufe mit, der Median fiel auf 125, und B galt als Revanche. Kontrolle: Mit Einsatz 2.000 liegt B
/// über dem Median 1.000 und ist eine.
@Test func r4MusterUeblichZaehltKeineRestverkaeufe() {
    func verlauf(einsatz: Decimal) -> [Trade] {
        func position(_ name: String, _ tag: String) -> [Ausfuehrung] {
            [buchung("K\(name)", "2026-09-\(tag)T09:00:00", .buy, 1000, zu: 1, name: name),
             buchung("N\(name)", "2026-09-\(tag)T10:00:00", .buy, 4, zu: 1, name: name),
             buchung("S\(name)", "2026-09-\(tag)T11:00:00", .sell, 1000, zu: zahl("1.01"), name: name),
             buchung("R\(name)", "2026-09-\(tag)T15:00:00", .sell, 4, zu: zahl("1.02"), name: name)]
        }
        return Positionsbildung.bilde(position("P", "01") + position("Q", "02") + [
            buchung("KV", "2026-09-10T09:00:00", .buy, 100, zu: 1, name: "V"),
            buchung("SV", "2026-09-10T10:00:00", .sell, 100, zu: zahl("0.9"), name: "V"),
            buchung("KB", "2026-09-10T10:05:00", .buy, einsatz, zu: 1, name: "B"),
            buchung("SB", "2026-09-10T11:00:00", .sell, einsatz, zu: zahl("1.01"), name: "B")]).trades
    }
    let trades = verlauf(einsatz: 150)
    #expect(trades.filter { $0.ausRest == true }.map(\.id).sorted() == ["RP", "RQ"])
    #expect(treffer(.revancheTrade, trades) == nil)
    #expect(treffer(.revancheTrade, verlauf(einsatz: 2000)) == ["SB"])
}
