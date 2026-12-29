import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Siebte ChatGPT-Prüfung vom 28.12.2026 (main 9ca0096), H13: `hole_notizen` nimmt für „Plan vor dem ersten Trade“
/// den ersten Einstieg des ganzen Kontos und das Urteil aus dem Rechenkern (`Planwirkung.Einstiege`), wie
/// `hole_auswertung`. Beide Werkzeuge nennen denselben Tag gleich, auch mit Währungsfilter, ohne EZB-Kurs, bei einem
/// Nachkauf (H2) und bei einem Kauf nur mit Datum vor einem Verkauf mit Uhrzeit (H11). Kontrollen (Name endet auf
/// „Kontrolle“) halten den Fall daneben fest, der schon vorher stimmte. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-20T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, _ auf: String, _ zu: String, von: Decimal, nach: Decimal, symbol: String = "SAP",
                   waehrung: String? = nil, nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: von,
          closePrice: nach, profit: nach - von, nurDatum: nurDatum, waehrung: waehrung)
}

/// Eine Buchung über `menge` Stück des Werts `wert`, damit die Trades ihre Käufe tragen (`Positionsbildung`).
private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal, wert: String,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "TEST0000-\(wert)", name: wert, seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, waehrung: "EUR",
                produktart: .aktie)
}

private func zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

/// Die Datei, wie die Erweiterung sie liest: einmal durch JSON und mit der Tageslage des Nutzers.
private func gelesen(_ datei: JournalExport) throws -> JournalExport {
    let daten = try datei.json()
    return try JournalExport.lese(daten).mitTageslage()
}

/// EUR-Konto mit `trades` und einem Plan für den Tag `tag`, gespeichert um `planUm`.
private func datei(_ trades: [Trade], plan tag: String, um planUm: String, zone: TimeZone = utc,
                   kurse: [JournalExport.Tageskurse] = []) throws -> JournalExport {
    let journaltag = try #require(Journaltag(tag))
    let notiz = JournalExport.Notiz(tag: journaltag, plan: "Nur Ausbruch", planErstellt: zeit(planUm))
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades)
    return JournalExport(konten: [konto], zeitzone: zone, erstellt: erstellt, tagesnotizen: [notiz],
                         referenzkurse: kurse)
}

// MARK: H13 Notizantwort mit Währungsfilter

/// EUR-Konto am 15.10.2026: S in USD von 08:00 bis 08:30 (+5 USD), Plan um `planUm`, A in EUR von 09:00 bis 10:00
/// (+10). Mit `kurs` steht 1,25 USD je Euro am 15.10. in der Datei, sonst trägt sie keine Kurse.
private func h13Datei(kurs: Bool, planUm: String = "2026-10-15T08:45:00") throws -> JournalExport {
    let s = trade("TEST-S", "2026-10-15T08:00:00", "2026-10-15T08:30:00", von: 100, nach: 105, symbol: "AAPL",
                  waehrung: "USD")
    let a = trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T10:00:00", von: 100, nach: 110)
    let tag = try #require(Journaltag("2026-10-15"))
    let kurs125 = JournalExport.Tageskurse(tag: tag, kurse: ["USD": Decimal(string: "1.25")!])
    let kurse: [JournalExport.Tageskurse] = kurs ? [kurs125] : []
    let app = try datei([s, a], plan: "2026-10-15", um: planUm, kurse: kurse)
    return try gelesen(app)
}

/// `hole_auswertung` und `hole_notizen` mit `waehrung=EUR`: Gezeigt wird nur A. Der erste Einstieg des Kontos an
/// diesem Tag war S um 08:00, der Plan von 08:45 kam danach. Die Auswertung sagt das („ohne Plan“), die Notizantwort
/// sagt „nein“. Vorher: „Plan vor dem ersten Trade: ja“, weil nur die Trades der Antwort zählten.
@Test func r7H13NotizantwortMitWaehrungsfilterNimmtDenErstenEinstiegDesKontos() throws {
    let export = try h13Datei(kurs: true)
    let anfrage = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: export)
    let gezeigt: [String] = anfrage.konto.trades.map { $0.id }
    #expect(gezeigt == ["TEST-A"])
    let auswertung = Ausgabe.auswertung(anfrage)
    #expect(auswertung.contains("| ohne Plan | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(auswertung, mit: "Plan"))")
    let notizen = Ausgabe.notizen(anfrage)
    #expect(notizen.contains("1 Trades, netto 10,00 · Plan vor dem ersten Trade: nein"),
            "\(zeilen(notizen, mit: "Plan vor"))")
    #expect(!notizen.contains("Plan vor dem ersten Trade: ja"), "\(zeilen(notizen, mit: "Plan vor"))")
}

/// Derselbe Fall ohne Währungsfilter, wenn S der EZB-Kurs fehlt (Datei ohne Kurse): Die Antwort in EUR zeigt nur A,
/// S bleibt als Trade ohne Kurs draußen. Für den ersten Einstieg des Tages zählt S trotzdem. Die Auswertung sagt
/// „ohne Plan“, die Notizantwort „nein“ (vorher „ja“).
@Test func r7H13TradeOhneKursZaehltAuchOhneFilterAlsErsterEinstieg() throws {
    let export = try h13Datei(kurs: false)
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    let gezeigt: [String] = anfrage.konto.trades.map { $0.id }
    #expect(gezeigt == ["TEST-A"])
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-S"])
    let auswertung = Ausgabe.auswertung(anfrage)
    #expect(auswertung.contains("| ohne Plan | 1 | 1 | 10,00 | 10,00 |"), "\(zeilen(auswertung, mit: "Plan"))")
    let notizen = Ausgabe.notizen(anfrage)
    #expect(notizen.contains("Plan vor dem ersten Trade: nein"), "\(zeilen(notizen, mit: "Plan vor"))")
}

/// Kontrolle: ohne Währungsfilter und mit Kurs. Beide Trades stehen in der Antwort (S mit 5 / 1,25 = 4 EUR), beide
/// Werkzeuge nennen den Tag „ohne Plan“ mit 2 Trades und 14,00.
@Test func r7H13OhneFilterMitKursKontrolle() throws {
    let export = try h13Datei(kurs: true)
    let anfrage = try Anfrage.lies(["monat": "2026-10"], export: export)
    let gezeigt: [String] = anfrage.konto.trades.map { $0.id }.sorted()
    #expect(gezeigt == ["TEST-A", "TEST-S"])
    let auswertung = Ausgabe.auswertung(anfrage)
    #expect(auswertung.contains("| ohne Plan | 1 | 2 | 14,00 | 14,00 |"), "\(zeilen(auswertung, mit: "Plan"))")
    let notizen = Ausgabe.notizen(anfrage)
    #expect(notizen.contains("2 Trades, netto 14,00 · Plan vor dem ersten Trade: nein"),
            "\(zeilen(notizen, mit: "Plan vor"))")
}

/// Kontrolle gegen eine zu weite Korrektur: Der Plan von 07:45 stand vor S und vor A. Mit `waehrung=EUR` und ohne
/// Kurs sagen beide Werkzeuge „mit Plan“ und „ja“.
@Test func r7H13PlanVorDemFrueherenTradeBleibtJaKontrolle() throws {
    let dateiMitKurs = try h13Datei(kurs: true, planUm: "2026-10-15T07:45:00")
    let dateiOhneKurs = try h13Datei(kurs: false, planUm: "2026-10-15T07:45:00")
    let mitFilter = try Anfrage.lies(["monat": "2026-10", "waehrung": "EUR"], export: dateiMitKurs)
    let ohneKurs = try Anfrage.lies(["monat": "2026-10"], export: dateiOhneKurs)
    for anfrage in [mitFilter, ohneKurs] {
        let auswertung = Ausgabe.auswertung(anfrage)
        #expect(auswertung.contains("| mit Plan vor dem ersten Trade | 1 | 1 | 10,00 | 10,00 |"),
                "\(zeilen(auswertung, mit: "Plan"))")
        let notizen = Ausgabe.notizen(anfrage)
        #expect(notizen.contains("1 Trades, netto 10,00 · Plan vor dem ersten Trade: ja"),
                "\(zeilen(notizen, mit: "Plan vor"))")
    }
}

// MARK: Dieselbe Regel wie im Rechenkern (H2, H11)

/// H2 an dieser Stelle: X kauft am 29.09. um 12:00, kauft am 30.09. um 08:00 nach und verkauft beide Stücke um 08:30
/// (+10). Y handelt am 30.09. von 09:00 bis 10:00 (+10), der Plan entstand um 08:45. Am 30.09. eröffnet nur Y; der
/// erste Einstieg des Tages war der Nachkauf um 08:00. Auswertung: 2 Tage ohne Plan (29.09. und 30.09.), 2 Trades,
/// 20,00. Notizantwort: „nein“. Vorher „mit Plan 1 | 1 | 10,00“ und „ja“.
@Test func r7H13NachkaufVorDemPlanInBeidenWerkzeugen() throws {
    let trades = Positionsbildung.bilde([
        buchung("KX1", "2026-09-29T12:00:00", .buy, 1, zu: 100, wert: "X"),
        buchung("KX2", "2026-09-30T08:00:00", .buy, 1, zu: 100, wert: "X"),
        buchung("TEST-X", "2026-09-30T08:30:00", .sell, 2, zu: 105, wert: "X"),
        buchung("KY1", "2026-09-30T09:00:00", .buy, 1, zu: 100, wert: "Y"),
        buchung("TEST-Y", "2026-09-30T10:00:00", .sell, 1, zu: 110, wert: "Y")]).trades
    let app = try datei(trades, plan: "2026-09-30", um: "2026-09-30T08:45:00")
    let export = try gelesen(app)
    let anfrage = try Anfrage.lies(["monat": "2026-09"], export: export)
    let auswertung = Ausgabe.auswertung(anfrage)
    #expect(auswertung.contains("| mit Plan vor dem ersten Trade | 0 | 0 | 0,00 | – |"),
            "\(zeilen(auswertung, mit: "Plan"))")
    #expect(auswertung.contains("| ohne Plan | 2 | 2 | 20,00 | 10,00 |"), "\(zeilen(auswertung, mit: "Plan"))")
    let notizen = Ausgabe.notizen(anfrage)
    #expect(notizen.contains("1 Trades, netto 10,00 · Plan vor dem ersten Trade: nein"),
            "\(zeilen(notizen, mit: "Plan vor"))")
}

/// H11 an dieser Stelle, in UTC und westlich davon (UTC−7), in der Datei der App und so, wie die Erweiterung sie
/// liest (das Datum auf den Tagesbeginn des Nutzers gerückt). X: Kauf nur mit Datum am 30.09., Verkauf am selben
/// Tag mit Uhrzeit (+5). Danach der Plan, danach Y mit Uhrzeit (+10). Der Kauf von X lag spätestens beim Verkauf,
/// also vor dem Plan: Auswertung „ohne Plan 1 | 2 | 15,00“, Notizantwort „nein“. Vorher „mit Plan“ und „ja“.
@Test func r7H13KaufNurMitDatumVorVerkaufMitUhrzeitInBeidenWerkzeugen() throws {
    // In UTC: Verkauf 08:30, Plan 08:45, Y 09:00 bis 10:00. In UTC−7 dieselben Ortszeiten, je sieben Stunden später.
    let faelle: [(zone: TimeZone, verkauf: String, plan: String, auf: String, zu: String)] = [
        (utc, "2026-09-30T08:30:00", "2026-09-30T08:45:00", "2026-09-30T09:00:00", "2026-09-30T10:00:00"),
        (phoenix, "2026-09-30T15:30:00", "2026-09-30T15:45:00", "2026-09-30T16:00:00", "2026-09-30T17:00:00")]
    for fall in faelle {
        let trades = Positionsbildung.bilde([
            buchung("KX1", "2026-09-30T00:00:00", .buy, 1, zu: 100, wert: "X", nurDatum: true),
            buchung("TEST-X", fall.verkauf, .sell, 1, zu: 105, wert: "X"),
            buchung("KY1", fall.auf, .buy, 1, zu: 100, wert: "Y"),
            buchung("TEST-Y", fall.zu, .sell, 1, zu: 110, wert: "Y")]).trades
        let app = try datei(trades, plan: "2026-09-30", um: fall.plan, zone: fall.zone)
        let geladen = try gelesen(app)
        for export in [app, geladen] {
            let anfrage = try Anfrage.lies(["monat": "2026-09"], export: export)
            let auswertung = Ausgabe.auswertung(anfrage)
            #expect(auswertung.contains("| ohne Plan | 1 | 2 | 15,00 | 15,00 |"),
                    "\(fall.zone.identifier): \(zeilen(auswertung, mit: "Plan"))")
            let notizen = Ausgabe.notizen(anfrage)
            #expect(notizen.contains("2 Trades, netto 15,00 · Plan vor dem ersten Trade: nein"),
                    "\(fall.zone.identifier): \(zeilen(notizen, mit: "Plan vor"))")
        }
    }
}

/// Kontrolle zu H11: Derselbe Tag in UTC mit dem Plan von 08:15, vor dem Verkauf um 08:30. Der Plan vor der Schranke
/// sagt nichts, der Kauf ohne Uhrzeit bleibt außen vor, Y um 09:00 ist der erste Einstieg mit Uhrzeit: „mit Plan“
/// und „ja“ wie vorher.
@Test func r7H13PlanVorDemVerkaufBleibtJaKontrolle() throws {
    let trades = Positionsbildung.bilde([
        buchung("KX1", "2026-09-30T00:00:00", .buy, 1, zu: 100, wert: "X", nurDatum: true),
        buchung("TEST-X", "2026-09-30T08:30:00", .sell, 1, zu: 105, wert: "X"),
        buchung("KY1", "2026-09-30T09:00:00", .buy, 1, zu: 100, wert: "Y"),
        buchung("TEST-Y", "2026-09-30T10:00:00", .sell, 1, zu: 110, wert: "Y")]).trades
    let app = try datei(trades, plan: "2026-09-30", um: "2026-09-30T08:15:00")
    let export = try gelesen(app)
    let anfrage = try Anfrage.lies(["monat": "2026-09"], export: export)
    let auswertung = Ausgabe.auswertung(anfrage)
    #expect(auswertung.contains("| mit Plan vor dem ersten Trade | 1 | 2 | 15,00 | 15,00 |"),
            "\(zeilen(auswertung, mit: "Plan"))")
    let notizen = Ausgabe.notizen(anfrage)
    #expect(notizen.contains("2 Trades, netto 15,00 · Plan vor dem ersten Trade: ja"),
            "\(zeilen(notizen, mit: "Plan vor"))")
}

/// Die drei Urteile des Rechenkerns als Text der Notizantwort: A mit Uhrzeit um 09:00 am 15.10., D nur mit Datum am
/// 16.10. Plan vor dem Einstieg „ja“, danach „nein“; am Tag nur mit D bleibt ein Plan im Lauf des Tages „unklar“.
@Test func r7H13UrteilDesKernsAlsText() throws {
    let a = trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T10:00:00", von: 100, nach: 110)
    let d = trade("TEST-D", "2026-10-16T00:00:00", "2026-10-17T00:00:00", von: 100, nach: 110, nurDatum: true)
    let einstiege = Planwirkung.Einstiege([a, d], zeitzone: utc)
    let tag15 = try #require(Journaltag("2026-10-15"))
    let tag16 = try #require(Journaltag("2026-10-16"))
    func notiz(_ tag: Journaltag, um iso: String) -> Tagesnotiz {
        JournalExport.Notiz(tag: tag, plan: "Nur Ausbruch", planErstellt: zeit(iso)).modell
    }
    let frueh = Ausgabe.planVorErstemTrade(notiz(tag15, um: "2026-10-15T08:45:00"), einstiege, tag: tag15)
    #expect(frueh == "ja")
    let spaet = Ausgabe.planVorErstemTrade(notiz(tag15, um: "2026-10-15T09:30:00"), einstiege, tag: tag15)
    #expect(spaet == "nein")
    let imTag = Ausgabe.planVorErstemTrade(notiz(tag16, um: "2026-10-16T08:00:00"), einstiege, tag: tag16)
    #expect(imTag == "unklar (Trades ohne Uhrzeit)")
    // Dieselben Trades als Liste: der bisherige Aufruf, jetzt über dieselbe Rechnung.
    let alt = Ausgabe.planVorErstemTrade(notiz(tag15, um: "2026-10-15T09:30:00"), [a, d], tag: tag15, utc)
    #expect(alt == "nein")
}
