import Foundation
import Testing
@testable import TradingCore

/// Dritte ChatGPT-Prüfung vom 23.12.2026 (main 469a313), Befunde D15, D16, D18 und AÜ1 bis AÜ3 am Rechenkern: welche
/// Karte gilt, ein Name je Setup, Regeltreue und Profitfaktor im Score. Erfundene Trades.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

private let utc = TimeZone(secondsFromGMT: 0)!
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }

/// 30 Trades X am 02.03.2026, alle zwei Minuten einer, je eine Minute offen, 1 × 100 → `schluss`.
private func dreissig(schluss: Decimal) -> [Trade] {
    (0..<30).map { i in
        Trade(id: "TEST-\(i)", symbol: "X", side: .buy, lots: 1,
              openTime: zeit("2026-03-02T09:00:00Z").addingTimeInterval(Double(i) * 120),
              closeTime: zeit("2026-03-02T09:01:00Z").addingTimeInterval(Double(i) * 120), openPrice: 100,
              closePrice: schluss, profit: schluss - 100)
    }
}

private func einzeln(_ id: String, _ tag: String, netto: Decimal) -> Trade {
    Trade(id: id, symbol: "X", side: .buy, lots: 1, openTime: zeit("\(tag)T09:00:00Z"),
          closeTime: zeit("\(tag)T10:00:00Z"), openPrice: 100, closePrice: 100 + netto, profit: netto)
}

// MARK: D18 Ohne Gewinner gibt der Profitfaktor keine Punkte, auch mit eigener Kurve

@Test func d18ProfitfaktorOhneGewinnerGibtKeinePunkte() throws {
    var richtwerte = Leistungsscore.Richtwerte.standard
    richtwerte[.profitfaktor] = [Leistungsscore.Anker(1, 20), Leistungsscore.Anker(2, 80)]
    #expect(richtwerte.gueltig)
    let score = try #require(Leistungsscore(trades: dreissig(schluss: 99), zeitzone: utc, richtwerte: richtwerte))
    #expect(score.wert(.profitfaktor) == 0)
    #expect(score.wert(.payoff) == 0)
    #expect(score.gesamt == 0)

    // Mit Gewinnern bleibt die eigene Kurve, wie sie ist: ein Gewinner von 1, 29 Verlierer von je 1, Profitfaktor
    // 1/29 unter dem ersten Anker, also dessen 20 Punkte.
    var gemischt = dreissig(schluss: 99)
    gemischt[0] = Trade(id: "TEST-0", symbol: "X", side: .buy, lots: 1, openTime: gemischt[0].openTime,
                        closeTime: gemischt[0].closeTime, openPrice: 100, closePrice: 101, profit: 1)
    let mitGewinner = try #require(Leistungsscore(trades: gemischt, zeitzone: utc, richtwerte: richtwerte))
    #expect(mitGewinner.wert(.profitfaktor) == 20)
    // Nur Gewinner: Punkte des letzten Ankers der eigenen Kurve.
    let nurGewinner = try #require(Leistungsscore(trades: dreissig(schluss: 101), zeitzone: utc, richtwerte: richtwerte))
    #expect(nurGewinner.wert(.profitfaktor) == 80)
}

// MARK: D15 Die Journalbewertung an einem Trade ohne Kurs schaltet die Regeltreue ein

@Test func d15BewertungAmTradeOhneKursSchaltetDieRegeltreueEin() throws {
    // 30 Gewinner mit Kurs, dazu ein Trade ohne Kurs. Nur er trägt im Journal „nicht regeltreu“.
    let mitKurs = dreissig(schluss: 101)
    let ohneKurs = Trade(id: "TEST-USD", symbol: "BTC/USD", side: .buy, lots: 1, openTime: zeit("2026-03-02T11:00:00Z"),
                         closeTime: zeit("2026-03-02T12:00:00Z"), openPrice: 100, closePrice: 101, profit: 1,
                         waehrung: "USD")
    let verstoss = Regelverstoss(art: .manuell, trade: "TEST-USD", tag: zeit("2026-03-02T00:00:00Z"))
    let disziplin = Disziplin(trades: mitKurs + [ohneKurs], verstoesse: [verstoss], ohneBetrag: ["TEST-USD"])
    let quote = Decimal(30) / Decimal(31)
    #expect(disziplin.quote == quote)

    let regeltreue = Leistungsscore.regeltreue(disziplin, regelnAktiv: false) { $0 == "TEST-USD" }
    #expect(regeltreue == quote)
    // Fünf Teile mit je 100 Punkten (Gewichte 85), dazu die Regeltreue mit 50 + (30/31 − 0,75) × 200 = 93,548…
    // Punkten und Gewicht 15: (8.500 + 15 × 93,548…) / 100 = 99,03.
    let score = try #require(Leistungsscore(trades: mitKurs, zeitzone: utc, regeltreue: regeltreue))
    #expect(abs(score.gesamt - zahl("99.0322580645")) < zahl("0.0000001"))

    // Ohne Regeln und ohne Bewertung an einem Trade der Kurve bleibt die Regeltreue weg.
    #expect(Leistungsscore.regeltreue(disziplin, regelnAktiv: false) { _ in false } == nil)
    #expect(Leistungsscore.regeltreue(disziplin, regelnAktiv: false) { $0 == "TEST-NICHT-IM-ZEITRAUM" } == nil)
    // Mit Regeln zählt die Quote auch ohne Bewertung.
    #expect(Leistungsscore.regeltreue(disziplin, regelnAktiv: true) { _ in false } == quote)
}

// MARK: D16 Die Grenze einer zweiten Altkarte gleicher Schreibweise ist keine Regel

@Test func d16GrenzeEinerZweitenAltkarteIstKeineRegel() throws {
    // Reihenfolge des Playbooks nach Namen: „Day“ vor „day“. Die erste gilt, und sie hat keine Grenze.
    let ohneGrenze = Setup(name: "Day")
    let zweite = Setup(name: "day", haltedauer: .gleicherTag)
    let playbook = [ohneGrenze, zweite]
    #expect(Setup.geltend(playbook).map(\.name) == ["Day"])
    #expect(!Regelpruefung.regelnAktiv(nil, playbook: playbook))
    #expect(!Regelpruefung.regelnAktiv(Handelsregeln(), playbook: playbook))
    #expect(!Regelpruefung.haltedauerAktiv(playbook))

    // Steht die Karte mit der Grenze vorn, gilt sie.
    let umgekehrt = [Setup(name: "Day", haltedauer: .gleicherTag), Setup(name: "day")]
    #expect(Regelpruefung.regelnAktiv(nil, playbook: umgekehrt))
    #expect(Regelpruefung.haltedauerAktiv(umgekehrt))
    // Grenze je Tag ohne Haltedauer; Kontoregel ohne Karten.
    let jeTag = [Setup(name: "Swing", maxTradesJeTag: 2)]
    #expect(Regelpruefung.regelnAktiv(nil, playbook: jeTag) && !Regelpruefung.haltedauerAktiv(jeTag))
    #expect(Regelpruefung.regelnAktiv(Handelsregeln(maxTradesJeTag: 3), playbook: []))
    #expect(!Regelpruefung.regelnAktiv(nil, playbook: []))

    // Beispiel des Prüfers: 30 Verlierer mit dem Setup „Day“. Die Prüfung findet keinen Verstoß, denn für „Day“ gilt
    // keine Regel; der Score bleibt ohne Regeltreue bei 0 statt 15.
    let trades = dreissig(schluss: 99)
    let setups = Dictionary(uniqueKeysWithValues: trades.map { ($0.id, "Day") })
    let verstoesse = Regelpruefung.pruefe(trades, regeln: Handelsregeln(), zeitzone: utc, setups: setups,
                                          playbook: playbook)
    #expect(verstoesse.isEmpty)
    let disziplin = Disziplin(trades: trades, verstoesse: verstoesse)
    let aktiv = Regelpruefung.regelnAktiv(Handelsregeln(), playbook: playbook)
    let regeltreue = Leistungsscore.regeltreue(disziplin, regelnAktiv: aktiv) { _ in false }
    #expect(regeltreue == nil)
    let score = try #require(Leistungsscore(trades: trades, zeitzone: utc, regeltreue: regeltreue))
    #expect(score.gesamt == 0)
    #expect(score.wert(.regeltreue) == nil)
}

// MARK: Welche Karte gilt, ein Name je Setup (AÜ1, AÜ2)

@Test func geltendeKarteIstDieErsteJeSchluessel() {
    #expect(Setup.geltenderName("day", karten: ["Day", "day"]) == "Day")
    #expect(Setup.geltenderName("  DAY\n", karten: ["Ausbruch", "day", "Day"]) == "day")
    #expect(Setup.geltenderName("Swing", karten: ["Day", "day"]) == nil)
    let karten = [Setup(name: "Ausbruch", maxTradesJeTag: 1), Setup(name: "Day"), Setup(name: " day "),
                  Setup(name: "ausbruch")]
    #expect(Setup.geltend(karten).map(\.name) == ["Ausbruch", "Day"])
    #expect(Setup.geltend([]).isEmpty)
}

@Test func aue2EinNameJeSetupFuerGruppen() {
    let journal = ["ausbruch", "Ausbruch", " pullback", "Pullback ", "", "  "]
    let namen = Setupnamen(journal: journal, karten: ["Ausbruch"])
    // Mit Karte der Name der Karte.
    #expect(namen.name("ausbruch") == "Ausbruch")
    #expect(namen.name(" AUSBRUCH\n") == "Ausbruch")
    // Ohne Karte die erste Schreibweise des Journals, sortiert: Großbuchstaben stehen vor kleinen.
    #expect(namen.name("pullback") == "Pullback")
    #expect(namen.name("Pullback") == "Pullback")
    // Ein Text, den die Liste nicht kennt: er selbst ohne Leerraum am Rand. Ohne Angabe `nil`.
    #expect(namen.name(" Umkehr ") == "Umkehr")
    #expect(namen.name(nil) == nil)
    #expect(namen.name("") == nil)
    #expect(namen.name(" \n") == nil)
    #expect(namen.jeTrade(["TEST-A": "Ausbruch", "TEST-B": "ausbruch", "TEST-C": " "])
        == ["TEST-A": "Ausbruch", "TEST-B": "Ausbruch"])
    // Die Reihenfolge der Einträge ändert den Namen nicht.
    #expect(Setupnamen(journal: journal.reversed(), karten: ["Ausbruch"]) == namen)
    // Zwei Altkarten: Die erste des Playbooks gibt den Namen, auch für die Schreibweise der zweiten.
    #expect(Setupnamen(journal: ["day"], karten: ["Day", "day"]).name("day") == "Day")
    // Karte ohne Eintrag im Journal.
    #expect(Setupnamen(journal: [String](), karten: ["Swing"]).name("swing") == "Swing")

    // Beispiel des Prüfers: Karte „Ausbruch“, ein Gewinner mit „Ausbruch“ (+10), ein Verlierer mit „ausbruch“ (−5).
    // Eine Gruppe mit 2 Trades, +5 und 50 % Treffern.
    let trades = [einzeln("TEST-A", "2026-03-02", netto: 10), einzeln("TEST-B", "2026-03-03", netto: -5)]
    let jeTrade = namen.jeTrade(["TEST-A": "Ausbruch", "TEST-B": "ausbruch"])
    let gruppen = Dictionary(grouping: trades) { jeTrade[$0.id] ?? "ohne" }
    #expect(gruppen.keys.sorted() == ["Ausbruch"])
    let kennzahlen = Kennzahlen(trades: gruppen["Ausbruch"] ?? [])
    #expect(kennzahlen.anzahl == 2 && kennzahlen.netto == 5 && kennzahlen.trefferquote == zahl("0.5"))
    #expect(Tiefenanalyse.anteileSetups(trades, setups: jeTrade).map(\.schluessel) == ["Ausbruch"])
}

@Test func aue2UnbekannteSetupsZaehlenJeSchluesselEinmal() {
    // Keine Karte „Scalp“: „Scalp“ und „scalp “ sind ein unbekanntes Setup, nicht zwei.
    let trades = [einzeln("TEST-A", "2026-03-02", netto: 10), einzeln("TEST-B", "2026-03-03", netto: -5),
                  einzeln("TEST-C", "2026-03-04", netto: 1)]
    let checklisten = ["TEST-A": Checkliste(setup: "Scalp"), "TEST-B": Checkliste(setup: "scalp "),
                       "TEST-C": Checkliste(setup: "ausbruch"), "TEST-FRUEHER": Checkliste(setup: "SCALP")]
    let auswertung = PlaybookAuswertung(trades: trades, playbook: [Setup(name: "Ausbruch")], checklisten: checklisten)
    // Der Name kommt aus allen Einträgen des Kontos, auch aus dem eines Trades außerhalb des Zeitraums.
    #expect(auswertung.unbekannteSetups.keys.sorted() == ["SCALP"])
    #expect(auswertung.unbekannteSetups["SCALP"]?.anzahl == 2)
    #expect(auswertung.unbekannteSetups["SCALP"]?.netto == 5)
    #expect(auswertung.setups.map(\.kennzahlen.anzahl) == [1])
}

@Test func verpassteTradesZaehlenJeSetupEinmal() {
    func verpasst(_ setup: String?) -> VerpassterTrade {
        VerpassterTrade(zeit: zeit("2026-03-02T09:00:00Z"), symbol: "X", seite: .buy, setup: setup, grund: .zoegern)
    }
    let auswertung = VerpassteAuswertung([verpasst("pullback "), verpasst("Pullback"), verpasst("Ausbruch"),
                                          verpasst(" "), verpasst(nil)])
    #expect(auswertung.jeSetup == ["Pullback": 2, "Ausbruch": 1])
    #expect(auswertung.anzahl == 5)
}

@Test func karteDerDateiUeberDenselbenSchluessel() {
    let datei = JournalExport(konten: [], zeitzone: utc, erstellt: zeit("2026-03-05T00:00:00Z"),
                              playbook: [JournalExport.Playbookkarte(name: "Day", maxTradesJeTag: 1),
                                         JournalExport.Playbookkarte(name: "day")])
    #expect(datei.playbookkarte(" day\n")?.name == "Day")
    #expect(datei.playbookkarte("DAY")?.maxTradesJeTag == 1)
    #expect(datei.playbookkarte(" ") == nil)
    #expect(datei.playbookkarte(nil) == nil)
    #expect(datei.playbookkarte("Swing") == nil)
}

// MARK: AÜ3 Eine Journal-Sicherung legt neben einer vorhandenen Karte keine zweite an

@Test func aue3SicherungBringtNebenVorhandenerKarteKeineNeue() throws {
    let json = """
        {"trades":[{"id":"1","datum":"2026-03-03","uhrzeit":"11:00","asset":"Z","richtung":"Long","groesse":1,\
        "entry":100,"exit":110,"setup":"Day"}]}
        """
    let sicherung = try JournalSicherung.lies(Data(json.utf8))
    #expect(sicherung.eintraege.map(\.setup) == ["Day"])
    // Karte „day“ gibt es schon: keine neue Karte. Ohne Karte eine.
    #expect(sicherung.neueSetups(vorhanden: ["day"]).isEmpty)
    #expect(sicherung.neueSetups(vorhanden: ["Ausbruch"]) == ["Day"])

    // Liste vor Trades, jede Schreibweise einmal, ohne Leerraum am Rand; leere Namen fallen weg.
    let zwei = JournalSicherung(eintraege: [.init(ticket: "js-1", setup: "day", markterwartung: .buy),
                                            .init(ticket: "js-2", setup: " Umkehr ", markterwartung: .buy),
                                            .init(ticket: "js-3", setup: " ", markterwartung: .buy)],
                                setups: ["Day", "Pullback", "pullback", ""])
    #expect(zwei.neueSetups(vorhanden: []) == ["Day", "Pullback", "Umkehr"])
    #expect(zwei.neueSetups(vorhanden: ["PULLBACK "]) == ["Day", "Umkehr"])
}
