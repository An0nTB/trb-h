import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74), Paket „Fehlermuster und Gruppen“ an der Erweiterung: FÜ2
/// (Trades ohne Setup unter „Stärken und Schwächen“) und die Uhrzeit des Einstiegs bei Stunde, Trade-Nummer,
/// Heatmap und „Plan vor dem ersten Trade“. Kontrollen zeigen den Fall daneben, der schon stimmte. Nur erfundene
/// Daten.

private let utc = TimeZone(identifier: "UTC")!
/// UTC−7 ohne Sommerzeit: 18:00 UTC ist dort 11:00.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func trade(_ id: String, _ symbol: String, auf: String, zu: String, netto: Decimal,
                   nurDatum: Bool = false) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu), openPrice: 100,
          closePrice: 100 + netto, profit: netto, produktart: .aktie, nurDatum: nurDatum)
}

/// Hand-Trade aus „Trade eintragen“ ohne Ausstiegszeit: Der Trade trägt „nur Datum“ für seinen Schluss, sein
/// Einstieg hat eine Uhrzeit.
private func ohneAusstiegszeit(_ id: String, auf iso: String) -> Trade {
    Trade(ManuellerTrade(symbol: "BEISPIEL", einstieg: zeit(iso), markterwartung: .buy, groesse: 1, einstiegskurs: 100,
                         ausstiegskurs: 110, produktart: .aktie).position(ticket: id))
}

/// Ein Stück X über die Positionsbildung, damit der Trade seine Käufe trägt.
private func buchung(_ id: String, _ iso: String, _ seite: Side, zu preis: Decimal, nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "TEST0000-X", name: "X", seite: seite, menge: 1,
                preis: preis, betrag: (seite == .buy ? -1 : 1) * preis, waehrung: "EUR", produktart: .aktie)
}

/// Die Datei der App und dieselbe Datei, wie die Erweiterung sie lädt.
private func beideFormen(_ trades: [Trade], _ zone: TimeZone, journal: [String: Journalangaben] = [:],
                         notizen: [JournalExport.Notiz] = []) throws -> [Anfrage] {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         journal: journal)
    let app = JournalExport(konten: [konto], zeitzone: zone, erstellt: zeit("2026-11-01T00:00:00"),
                            tagesnotizen: notizen)
    return try [app, try JournalExport.lese(try app.json()).mitTageslage().mitPositionenWieImExport()].map {
        try Anfrage.lies(["monat": "2026-10"], export: $0)
    }
}

// MARK: Uhrzeit des Einstiegs

/// Einstieg um 11:00 Ortszeit, keine Ausstiegszeit: Der Trade steht bei der Stunde unter 11 Uhr, ist der erste des
/// Tages und hat ein Feld in „Wochentag × Stunde“. Die Haltedauer bleibt unbekannt. Vorher stand er überall unter
/// „ohne Uhrzeit“.
@Test func r5ErweiterungNimmtDieUhrzeitDesEinstiegs() throws {
    for anfrage in try beideFormen([ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T18:00:00")], phoenix) {
        let stunde = Ausgabe.aufschluesselung(anfrage, nach: .stunde)
        #expect(stunde.contains("| 11 Uhr | 1 |") && !stunde.contains("ohne Uhrzeit"))
        let nummer = Ausgabe.aufschluesselung(anfrage, nach: .tradeNummerAmTag)
        #expect(nummer.contains("| 1 | 1 |") && !nummer.contains("ohne Uhrzeit"))
        #expect(Ausgabe.aufschluesselung(anfrage, nach: .haltedauer).contains("| ohne Uhrzeit (nur Datum) | 1 |"))
        #expect(Ausgabe.auswertung(anfrage).contains(
            "- 1 von 1 Trades ohne Uhrzeit an Kauf oder Schluss (Trade Republic, Scalable, von Hand eingetragen ohne "
                + "Ausstiegszeit): Haltedauer unbekannt, dort unter „ohne Uhrzeit“, daraus kein Muster. Die Uhrzeit "
                + "des Einstiegs ist bei allen bekannt; sie stehen unter ihrer Stunde."))
        let tief = Ausgabe.tiefenanalyse(anfrage)
        #expect(tief.contains("- 1 Trades ohne Uhrzeit an Kauf oder Schluss: fehlen bei der Haltedauer. Die Uhrzeit "
            + "des Einstiegs ist bei allen bekannt."))
        #expect(!tief.contains("Trades ohne Uhrzeit fehlen hier."))
    }
}

/// Daneben ein Trade, der an beiden Seiten nur ein Datum trägt: Er bleibt bei der Stunde unter „ohne Uhrzeit“, und
/// der Hinweis nennt beide Zahlen.
@Test func r5ErweiterungNenntTradesOhneUhrzeitDesEinstiegsGetrennt() throws {
    let trades = [ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T18:00:00"),
                  trade("TEST-D1", "BEISPIEL", auf: "2026-10-20T00:00:00", zu: "2026-10-21T00:00:00", netto: 10,
                        nurDatum: true)]
    for anfrage in try beideFormen(trades, phoenix) {
        let stunde = Ausgabe.aufschluesselung(anfrage, nach: .stunde)
        #expect(stunde.contains("| 11 Uhr | 1 |") && stunde.contains("| ohne Uhrzeit (nur Datum) | 1 |"))
        #expect(Ausgabe.aufschluesselung(anfrage, nach: .haltedauer).contains("| ohne Uhrzeit (nur Datum) | 2 |"))
        #expect(Ausgabe.auswertung(anfrage).contains(
            "- 2 von 2 Trades ohne Uhrzeit an Kauf oder Schluss (Trade Republic, Scalable, von Hand eingetragen ohne "
                + "Ausstiegszeit): Haltedauer unbekannt, dort unter „ohne Uhrzeit“, daraus kein Muster. Bei 1 davon "
                + "fehlt auch die Uhrzeit des Einstiegs; sie stehen bei der Stunde unter „ohne Uhrzeit“."))
        let tief = Ausgabe.tiefenanalyse(anfrage)
        #expect(tief.contains("- 2 Trades ohne Uhrzeit an Kauf oder Schluss: fehlen bei der Haltedauer; 1 davon ohne "
            + "Uhrzeit des Einstiegs fehlen auch bei Wochentag × Stunde und Stunde."))
        #expect(tief.contains("1 Trades ohne Uhrzeit fehlen hier."))
    }
}

/// Positionen aus Ausführungen tragen ihre Käufe. Kauf um 11:00 Ortszeit, Verkauf nur mit Datum: Stunde 11. Vorher
/// „ohne Uhrzeit“, weil das Merkmal des Trades galt.
@Test func r5ErweiterungNimmtDenKaufZurEroeffnungBeiPositionenAusAusfuehrungen() throws {
    let trades = Positionsbildung.bilde([buchung("K1", "2026-10-15T18:00:00", .buy, zu: 100),
                                         buchung("S1", "2026-10-16T00:00:00", .sell, zu: 110, nurDatum: true)]).trades
    #expect(trades.first?.nurDatum == true)
    for anfrage in try beideFormen(trades, phoenix) {
        let stunde = Ausgabe.aufschluesselung(anfrage, nach: .stunde)
        #expect(stunde.contains("| 11 Uhr | 1 |") && !stunde.contains("ohne Uhrzeit"))
    }
}

/// Umgekehrt Kauf nur mit Datum, Verkauf mit Uhrzeit: ohne Uhrzeit, wie vorher. Die Erweiterung rückt den Kauf auf
/// den Tagesbeginn des Nutzers; er bleibt der Kauf zur Eröffnung.
@Test func r5ErweiterungKaufNurMitDatumBleibtOhneUhrzeitNachDemRueckenKontrolle() throws {
    let trades = Positionsbildung.bilde([buchung("K1", "2026-10-15T00:00:00", .buy, zu: 100, nurDatum: true),
                                         buchung("S1", "2026-10-16T18:00:00", .sell, zu: 110)]).trades
    for anfrage in try beideFormen(trades, phoenix) {
        let stunde = Ausgabe.aufschluesselung(anfrage, nach: .stunde)
        #expect(stunde.contains("| ohne Uhrzeit (nur Datum) | 1 |") && !stunde.contains("Uhr |"))
        #expect(Ausgabe.aufschluesselung(anfrage, nach: .tradeNummerAmTag).contains("| ohne Uhrzeit (nur Datum) | 1 |"))
    }
}

/// Nur Trades mit Datum an beiden Seiten: Der Hinweis bleibt beim alten Satz.
@Test func r5ErweiterungNurDatumBleibtBeimAltenHinweisKontrolle() throws {
    let trades = [trade("TEST-D1", "BEISPIEL", auf: "2026-10-20T00:00:00", zu: "2026-10-21T00:00:00", netto: 10,
                        nurDatum: true)]
    for anfrage in try beideFormen(trades, phoenix) {
        #expect(Ausgabe.aufschluesselung(anfrage, nach: .stunde).contains("| ohne Uhrzeit (nur Datum) | 1 |"))
        #expect(Ausgabe.auswertung(anfrage).contains("- 1 von 1 Trades nur mit Datum gebucht (Trade Republic, Scalable)"))
        #expect(Ausgabe.tiefenanalyse(anfrage).contains(
            "- 1 Trades nur mit Datum: fehlen bei Wochentag × Stunde, Stunde und Haltedauer."))
    }
}

/// Plan um 10:00 Ortszeit geschrieben. Ein Einstieg um 11:00 liegt danach, einer um 09:00 davor. Vorher hieß es
/// in beiden Fällen „unklar (Trades ohne Uhrzeit)“, und die Auswertung zählte den Tag weder mit noch ohne Plan.
@Test func r5ErweiterungPlanVorDemErstenTradeNimmtDenEinstiegMitUhrzeit() throws {
    let tag = try #require(Journaltag("2026-10-15"))
    let plan = JournalExport.Notiz(tag: tag, plan: "Nur Ausbruch", planErstellt: zeit("2026-10-15T17:00:00"))
    let danach = ohneAusstiegszeit("TEST-H1", auf: "2026-10-15T18:00:00")
    let davor = ohneAusstiegszeit("TEST-H2", auf: "2026-10-15T16:00:00")
    #expect(Ausgabe.planVorErstemTrade(plan.modell, [danach], tag: tag, phoenix) == "ja")
    #expect(Ausgabe.planVorErstemTrade(plan.modell, [davor], tag: tag, phoenix) == "nein")
    for anfrage in try beideFormen([danach], phoenix, notizen: [plan]) {
        #expect(Ausgabe.notizen(anfrage).contains("Plan vor dem ersten Trade: ja"))
        #expect(Ausgabe.auswertung(anfrage).contains("| mit Plan vor dem ersten Trade | 1 | 1 |"))
    }
    for anfrage in try beideFormen([davor], phoenix, notizen: [plan]) {
        #expect(Ausgabe.notizen(anfrage).contains("Plan vor dem ersten Trade: nein"))
        #expect(Ausgabe.auswertung(anfrage).contains("| ohne Plan | 1 | 1 |"))
    }
}

/// Kauf nur mit Datum am selben Tag: Ob der Plan von 10:00 vor dem Trade stand, bleibt unklar.
@Test func r5ErweiterungPlanBeiKaufNurMitDatumBleibtUnklarKontrolle() throws {
    let tag = try #require(Journaltag("2026-10-15"))
    let plan = JournalExport.Notiz(tag: tag, plan: "Nur Ausbruch", planErstellt: zeit("2026-10-15T17:00:00"))
    let datum = trade("TEST-D1", "BEISPIEL", auf: "2026-10-15T00:00:00", zu: "2026-10-16T00:00:00", netto: 10,
                      nurDatum: true)
    for anfrage in try beideFormen([datum], phoenix, notizen: [plan]) {
        #expect(Ausgabe.notizen(anfrage).contains("Plan vor dem ersten Trade: unklar (Trades ohne Uhrzeit)"))
    }
}

// MARK: FÜ2 Stärken und Schwächen

/// Zwanzig Trades, je eigenes Symbol, 09:00 bis 09:30: die ersten zehn gewinnen je 10, die anderen verlieren je 10.
private func fue2Trades() -> [Trade] {
    (1...20).map { n in
        let name = n < 10 ? "X0\(n)" : "X\(n)"
        return trade("TEST-\(name)", name, auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00",
                     netto: n <= 10 ? 10 : -10)
    }
}

private func fue2Journal(_ karte: String) -> [String: Journalangaben] {
    Dictionary(uniqueKeysWithValues: fue2Trades().prefix(10).map { ($0.id, Journalangaben(setup: karte)) })
}

/// Zehn Trades mit Setup „Day“ gewinnen 100, zehn ohne Setup verlieren 100. Die Trades ohne Setup stehen als
/// Schwäche da, unter dem Namen jeder Gruppierung der Erweiterung: „ohne Angabe“. Vorher fehlten sie.
@Test func r5FUE2ErweiterungNenntDieTradesOhneSetup() throws {
    for anfrage in try beideFormen(fue2Trades(), utc, journal: fue2Journal("Day")) {
        let text = Ausgabe.tiefenanalyse(anfrage)
        #expect(text.contains("| Setup | Day | stark | 10 | \(Format.zahl(100)) |"))
        #expect(text.contains("| Setup | ohne Angabe | schwach | 10 | \(Format.zahl(-100)) |"))
        #expect(text.contains("Schlussmonat, Setup (Journal)."))
    }
}

/// Ein Setup, das selbst „ohne Angabe“ heißt, steht in Anführungszeichen: zwei Gruppen, zwei Namen.
@Test func r5FUE2ErweiterungSetupNamensOhneAngabeBleibtUnterscheidbar() throws {
    for anfrage in try beideFormen(fue2Trades(), utc, journal: fue2Journal("ohne Angabe")) {
        let text = Ausgabe.tiefenanalyse(anfrage)
        #expect(text.contains("| Setup | „ohne Angabe“ | stark | 10 | \(Format.zahl(100)) |"))
        #expect(text.contains("| Setup | ohne Angabe | schwach | 10 | \(Format.zahl(-100)) |"))
    }
}

/// Ohne jedes Setup im Journal gibt es das Merkmal nicht. Hier bleibt damit keine Gruppe übrig.
@Test func r5FUE2ErweiterungOhneJedesSetupKontrolle() throws {
    for anfrage in try beideFormen(fue2Trades(), utc) {
        let text = Ausgabe.tiefenanalyse(anfrage)
        #expect(!text.contains("| Setup |"))
        #expect(text.contains("Keine Gruppe mit mindestens 10 Trades und Netto ungleich 0."))
    }
}

/// Ein Symbol, das wie der Platzhalter der Zeitgruppen heißt, behält in der Aufschlüsselung seinen Namen.
@Test func r5SymbolNamensOhneUhrzeitBehaeltSeinenNamen() throws {
    let trades = [trade("TEST-A", "ohneUhrzeit", auf: "2026-10-15T09:00:00", zu: "2026-10-15T09:30:00", netto: 10)]
    for anfrage in try beideFormen(trades, utc) {
        let text = Ausgabe.aufschluesselung(anfrage, nach: .symbol)
        #expect(text.contains("| ohneUhrzeit | 1 |") && !text.contains("ohne Uhrzeit (nur Datum)"))
    }
}
