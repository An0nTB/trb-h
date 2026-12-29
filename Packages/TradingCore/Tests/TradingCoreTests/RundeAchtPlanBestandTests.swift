import Foundation
import Testing
@testable import TradingCore

/// Achte ChatGPT-Prüfung vom 29.12.2026 (Stand ab68dc3), Befunde I13 und I14 („Plan vor dem ersten Trade“, V6) und
/// I17 (Bestand ohne Kennung, V8). Jeder Test `r8I<Nr>…` war vor der Korrektur rot; Kontrollen (Name endet auf
/// „Kontrolle“) prüfen den Fall daneben, der vorher schon stimmte. Nur erfundene Daten.
///
/// I13: Der Plan wird in ganzen Sekunden verglichen (`Tagesnotiz.hatPlan(vor:)`), dieselbe Sekunde zählt als „vor“,
/// am Kauf wie an der Schranke. Die Importer lesen ganze Sekunden (`CSVWerte.zeit`), der Speicher hält den Plan auf
/// die Millisekunde.
/// I14: Ein Plan aus der Sekunde des Tagesbeginns zählt als „vor Tagesbeginn“ (wie die Sekunde des Kaufs), ein Plan
/// aus der ersten Sekunde des Folgetags nicht mehr als Plan aus dem Lauf des Tages.
/// I17: Ohne Kennung führt der Name den Bestand. Der Fall ist nur über eine von Hand geänderte Datei belegt.

private func r8Zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let r8UTC = TimeZone(secondsFromGMT: 0)!
private let r8Berlin = TimeZone(identifier: "Europe/Berlin")!
private let r8Tag30 = Journaltag("2026-09-30")!

/// Plan für `tag`, zuerst gespeichert um `zeit` (mit Sekundenbruchteilen, wie der Speicher sie hält).
private func r8Plan(_ tag: String, um zeit: Date) -> Tagesnotiz {
    Tagesnotiz(tag: Journaltag(tag)!, plan: "Nur Ausbruch", planErstellt: zeit, erstellt: zeit)
}

private let r8TRKopf =
    "datetime,category,type,name,symbol,shares,price,amount,fee,tax,currency,description,transaction_id"

/// Eine Handelszeile des Trade-Republic-Exports: 1 Stück des Werts `wert` in EUR, Zeit wie in der Datei (UTC, mit
/// Sekundenbruchteilen; „00:00:00.000000“ heißt nur Datum).
private func r8TRZeile(_ zeitpunkt: String, _ art: String, _ id: String, wert: String, kurs: String) -> String {
    let betrag = art == "BUY" ? "-\(kurs).00" : "\(kurs).00"
    return "\(zeitpunkt),TRADING,\(art),Beispielwert \(wert),DE000TEST0\(wert)1,1,\(kurs),\(betrag),,,EUR,"
        + "Order \(id),\(id)"
}

/// Der Weg des Nutzers: Trade-Republic-Datei lesen, Positionen bilden.
private func r8TRTrades(_ zeilen: [String]) throws -> [Trade] {
    let text = ([r8TRKopf] + zeilen + [""]).joined(separator: "\n")
    let gelesen = try TradeRepublicCSV.lies(text)
    return Positionsbildung.bilde(gelesen.ausfuehrungen).trades
}

/// Tage mit Plan, ohne Plan und unklar über alle `trades` mit einer Notiz.
private func r8Zahlen(_ trades: [Trade], _ notiz: Tagesnotiz) -> [Int] {
    let w = Planwirkung(trades: trades, notizen: [notiz], zeitzone: r8UTC)
    return [w.tageMitPlan, w.tageOhnePlan, w.tageUnklar]
}

/// „Plan vor dem ersten Trade“ im Bericht für Oktober 2026, wie PDF und Erweiterung ihn rechnen.
private func r8PlanwirkungImOktober(_ trades: [Trade], _ notiz: Tagesnotiz) throws -> Planwirkung {
    let oktober = try #require(Zeitspanne.monat(jahr: 2026, monat: 10, zeitzone: r8UTC))
    let bericht = Zeitraumbericht(trades: trades, zeitraum: oktober, zeitzone: r8UTC, kontowaehrung: "EUR",
                                  notizen: [notiz])
    return bericht.planwirkung
}

/// A: Kauf am 30.09. um 08:00:00,800 zu 100 (die Datei nennt die Millisekunden), Verkauf um 09:00 zu 110.
private func r8I13TradesA() throws -> [Trade] {
    try r8TRTrades([
        r8TRZeile("2026-09-30T08:00:00.800Z", "BUY", "TEST-I13-K", wert: "A", kurs: "100"),
        r8TRZeile("2026-09-30T09:00:00.000Z", "SELL", "TEST-I13-V", wert: "A", kurs: "110")])
}

// MARK: I13 Plan und Kauf in derselben Sekunde

/// Plan für den 30.09. um 08:00:00,500 gespeichert, Kauf laut Datei um 08:00:00,800. Der Importer liest 08:00:00.
/// Nach V6 zählt dieselbe Sekunde als „vor“: 1 Tag mit Plan, +10.
/// Vorher: 08:00:00,500 <= 08:00:00,000 ist falsch, der Tag steht unter „ohne Plan“.
@Test func r8I13PlanInDerSekundeDesKaufsZaehltAlsVor() throws {
    let trades = try r8I13TradesA()
    let ids: [String] = trades.map { $0.id }
    #expect(ids == ["TEST-I13-V"])
    let t = try #require(trades.first)
    // Voraussetzung des Falls: Der Kauf steht auf der ganzen Sekunde, der Trade bringt +10.
    let kauf: Date = t.openTime
    #expect(kauf == r8Zeit("2026-09-30T08:00:00"))
    let netto: Decimal = t.netProfit
    #expect(netto == 10)
    let notiz = r8Plan("2026-09-30", um: r8Zeit("2026-09-30T08:00:00").addingTimeInterval(0.5))
    let w = Planwirkung(trades: trades, notizen: [notiz], zeitzone: r8UTC)
    #expect(w.tageMitPlan == 1, "mit Plan: \(w.tageMitPlan) Tage, ohne Plan: \(w.tageOhnePlan) Tage")
    #expect(w.nettoMitPlan == 10)
    #expect(w.tageOhnePlan == 0)
}

/// Dasselbe an der Schranke (H11): X Kauf nur mit Datum am 30.09., Verkauf laut Datei um 08:30:00,800 (gelesen
/// 08:30:00). Plan um 08:30:00,500. Y Kauf 09:00 zu 100, Verkauf am 01.10. um 10:00 zu 110. Der Plan liegt in der
/// Sekunde der Schranke, also nicht nach ihr; erster Einstieg mit Uhrzeit ist Y um 09:00: im Oktober 1 Tag mit Plan,
/// 1 Trade, +10. Vorher: 1 Tag ohne Plan.
@Test func r8I13PlanInDerSekundeDerSchrankeLiegtNichtNachIhr() throws {
    let trades = try r8TRTrades([
        r8TRZeile("2026-09-30T00:00:00.000000Z", "BUY", "TEST-I13-XK", wert: "X", kurs: "100"),
        r8TRZeile("2026-09-30T08:30:00.800Z", "SELL", "TEST-I13-XV", wert: "X", kurs: "101"),
        r8TRZeile("2026-09-30T09:00:00.000Z", "BUY", "TEST-I13-YK", wert: "Y", kurs: "100"),
        r8TRZeile("2026-10-01T10:00:00.000Z", "SELL", "TEST-I13-YV", wert: "Y", kurs: "110")])
    let ids: [String] = trades.map { $0.id }
    #expect(ids == ["TEST-I13-XV", "TEST-I13-YV"])
    // Voraussetzung des Falls: Schranke auf der ganzen Sekunde 08:30:00, erster Einstieg mit Uhrzeit um 09:00.
    let einstiege = Planwirkung.Einstiege(trades, zeitzone: r8UTC)
    let schranken: [Journaltag: Date] = einstiege.spaetestens
    #expect(schranken == [r8Tag30: r8Zeit("2026-09-30T08:30:00")])
    let erster: [Journaltag: Date] = einstiege.erster
    #expect(erster == [r8Tag30: r8Zeit("2026-09-30T09:00:00")])
    let notiz = r8Plan("2026-09-30", um: r8Zeit("2026-09-30T08:30:00").addingTimeInterval(0.5))
    let w = try r8PlanwirkungImOktober(trades, notiz)
    #expect(w.tageMitPlan == 1, "mit Plan: \(w.tageMitPlan) Tage, ohne Plan: \(w.tageOhnePlan) Tage")
    #expect(w.tradesMitPlan == 1)
    #expect(w.nettoMitPlan == 10)
    #expect(w.tageOhnePlan == 0)
}

/// Kontrolle: derselbe Kauf, der Plan liegt nicht in der Sekunde des Kaufs oder genau auf ihrem Beginn. Genau
/// 08:00:00,000 und 07:59:59,900: mit Plan. 08:00:01,500 (die Sekunde danach): ohne Plan. Gilt heute und nach
/// einem Vergleich in ganzen Sekunden.
@Test func r8I13PlanNebenDerSekundeDesKaufsKontrolle() throws {
    let trades = try r8I13TradesA()
    let kauf = r8Zeit("2026-09-30T08:00:00")
    let genau = r8Zahlen(trades, r8Plan("2026-09-30", um: kauf))
    #expect(genau == [1, 0, 0])
    let kurzDavor = r8Zahlen(trades, r8Plan("2026-09-30", um: kauf.addingTimeInterval(-0.1)))
    #expect(kurzDavor == [1, 0, 0])
    let sekundeDanach = r8Zahlen(trades, r8Plan("2026-09-30", um: kauf.addingTimeInterval(1.5)))
    #expect(sekundeDanach == [0, 1, 0])
}

// MARK: I14 Plan genau auf einer Tagesgrenze, Tag ohne Kauf mit Uhrzeit

/// Kauf am 30.09. und Verkauf am 01.10., beide nur mit Datum, 100 auf 110 (+10). Keine Schranke, kein Einstieg mit
/// Uhrzeit.
private func r8I14Trades() throws -> [Trade] {
    try r8TRTrades([
        r8TRZeile("2026-09-30T00:00:00.000000Z", "BUY", "TEST-I14-K", wert: "A", kurs: "100"),
        r8TRZeile("2026-10-01T00:00:00.000000Z", "SELL", "TEST-I14-V", wert: "A", kurs: "110")])
}

/// Plan des 30.09. in der Sekunde des Tagesbeginns gespeichert (00:00:00,000 und 00:00:00,400): zählt als „vor
/// Tagesbeginn“, wie die Sekunde des Kaufs als „vor“ zählt. So urteilen App und Erweiterung gleich, denn die
/// Exportdatei trägt ganze Sekunden. Der Bericht des Prüfers las den ersten Augenblick als „unklar“; die Vorgabe
/// regelte die Grenze nicht, festgelegt am 29.12.2026.
@Test func r8I14PlanInDerSekundeDesTagesbeginnsZaehltAlsVor() throws {
    let trades = try r8I14Trades()
    let ids: [String] = trades.map { $0.id }
    #expect(ids == ["TEST-I14-V"])
    // Voraussetzung des Falls: kein Einstieg mit Uhrzeit und keine Schranke.
    let einstiege = Planwirkung.Einstiege(trades, zeitzone: r8UTC)
    let ohneUhrzeit: Bool = einstiege.erster.isEmpty && einstiege.spaetestens.isEmpty
    #expect(ohneUhrzeit)
    let genau = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-09-30T00:00:00")))
    #expect(genau == [1, 0, 0], "mit Plan, ohne Plan, unklar: \(genau)")
    let bruchteil = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-09-30T00:00:00").addingTimeInterval(0.4)))
    #expect(bruchteil == [1, 0, 0], "mit Plan, ohne Plan, unklar: \(bruchteil)")
}

/// Plan des 30.09. erst genau um 00:00:00,000 des 01.10. gespeichert: Der Kauftag ist vorbei, der Plan entstand
/// sicher nach dem Kauf: 1 Tag ohne Plan, +10. Vorher: „unklar“ (`erstellt <= ende`), +10 in keiner Zeile.
/// Dasselbe gilt für 00:00:00,400 des Folgetags.
@Test func r8I14PlanGenauZumBeginnDesFolgetagsIstOhnePlan() throws {
    let trades = try r8I14Trades()
    let notiz = r8Plan("2026-09-30", um: r8Zeit("2026-10-01T00:00:00"))
    let zahlen = r8Zahlen(trades, notiz)
    #expect(zahlen == [0, 1, 0], "mit Plan, ohne Plan, unklar: \(zahlen)")
    let w = Planwirkung(trades: trades, notizen: [notiz], zeitzone: r8UTC)
    #expect(w.nettoOhnePlan == 10)
    let bruchteil = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-10-01T00:00:00").addingTimeInterval(0.4)))
    #expect(bruchteil == [0, 1, 0], "mit Plan, ohne Plan, unklar: \(bruchteil)")
}

/// Kontrolle: eine ganze Sekunde neben den beiden Grenzen. 29.09. 23:59:59: mit Plan. 30.09. 00:00:01 und
/// 23:59:59: unklar. 01.10. 00:00:01: ohne Plan. Galt vorher schon.
@Test func r8I14PlanNebenDenTagesgrenzenKontrolle() throws {
    let trades = try r8I14Trades()
    let vorabend = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-09-29T23:59:59")))
    #expect(vorabend == [1, 0, 0])
    let kurzNachBeginn = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-09-30T00:00:01")))
    #expect(kurzNachBeginn == [0, 0, 1])
    let kurzVorEnde = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-09-30T23:59:59")))
    #expect(kurzVorEnde == [0, 0, 1])
    let kurzNachEnde = r8Zahlen(trades, r8Plan("2026-09-30", um: r8Zeit("2026-10-01T00:00:01")))
    #expect(kurzNachEnde == [0, 1, 0])
}

// MARK: I17 Zwei Wertpapiere ohne Kennung

private let r8ScalableKopf =
    "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

/// Eine Zeile des Scalable-Exports vom 15.10.2026 über 1 Stück, Zahlen im deutschen Format wie in der Datei.
private func r8ScalableZeile(_ uhrzeit: String, _ id: String, _ typ: String, name: String, isin: String,
                             kurs: String) -> String {
    let betrag = typ == "Buy" ? "-\(kurs),00" : "\(kurs),00"
    return "2026-10-15;\(uhrzeit);Executed;\(id);\(name);Security;\(typ);\(isin);1;\(kurs),00;\(betrag);0,00;0,00;EUR"
}

/// Der Weg des Nutzers: Scalable-Datei lesen, Positionen bilden. 09:00 Kauf Alpha zu 100, 10:00 Kauf Beta zu 50,
/// 11:00 Verkauf Beta zu 60.
private func r8I17Bildung(isinAlpha: String, isinBeta: String) throws -> Positionsbildung.Ergebnis {
    let zeilen = [
        r8ScalableZeile("09:00:00", "TEST-I17-KA", "Buy", name: "Alpha", isin: isinAlpha, kurs: "100"),
        r8ScalableZeile("10:00:00", "TEST-I17-KB", "Buy", name: "Beta", isin: isinBeta, kurs: "50"),
        r8ScalableZeile("11:00:00", "TEST-I17-VB", "Sell", name: "Beta", isin: isinBeta, kurs: "60")]
    let text = ([r8ScalableKopf] + zeilen + [""]).joined(separator: "\n")
    let gelesen = try ScalableCSV.lies(text, zeitzone: r8Berlin)
    return Positionsbildung.bilde(gelesen.ausfuehrungen)
}

/// Beide ISIN-Felder leer (von Hand geleert). Der Verkauf von Beta darf nicht den Kauf von Alpha verbrauchen: kein
/// Trade mit 60 − 100 = −40, und Beta zu 50 bleibt nicht als offener Kauf zurück. Bei einem Bestand je Name wäre
/// es ein Trade mit +10 und Alpha offen; bei „nicht zugeordnet“ kein Trade.
/// Vorher: beide Käufe liegen im Bestand „|EUR“, FIFO nimmt Alpha: −40, Beta offen.
@Test func r8I17ZweiWerteOhneIsinTeilenKeinenBestand() throws {
    let bildung = try r8I17Bildung(isinAlpha: "", isinBeta: "")
    let netto: [Decimal] = bildung.trades.map { $0.netProfit }
    #expect(!netto.contains(-40), "Netto der Trades: \(netto)")
    let offen: [String] = bildung.offen.map { $0.name }
    #expect(!offen.contains("Beta"), "offene Käufe: \(offen)")
    // Bestand je Name: Beta schließt mit 60 − 50 = +10, Alpha bleibt offen, der Schlüssel trägt den Namen.
    #expect(netto == [10])
    #expect(offen == ["Alpha"])
    let bestaende: [String?] = bildung.trades.map { $0.bestandskennung }
    #expect(bestaende == ["?beta|EUR"])
    let ohneBestand: Int = bildung.ohneBestand.count
    #expect(ohneBestand == 0)
}

/// Kontrolle: dieselben Zeilen mit zwei ISINs. Ein Trade mit 60 − 50 = +10 im Bestand von Beta, Alpha offen, kein
/// Verkauf ohne Bestand.
@Test func r8I17ZweiWerteMitIsinKontrolle() throws {
    let bildung = try r8I17Bildung(isinAlpha: "DE000TEST0A1", isinBeta: "DE000TEST0B2")
    let ids: [String] = bildung.trades.map { $0.id }
    #expect(ids == ["TEST-I17-VB"])
    let netto: [Decimal] = bildung.trades.map { $0.netProfit }
    #expect(netto == [10])
    let bestaende: [String?] = bildung.trades.map { $0.bestandskennung }
    #expect(bestaende == ["DE000TEST0B2|EUR"])
    let offen: [String] = bildung.offen.map { $0.name }
    #expect(offen == ["Alpha"])
    let ohneBestand: Int = bildung.ohneBestand.count
    #expect(ohneBestand == 0)
}
