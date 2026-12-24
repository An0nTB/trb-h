import Foundation
import Testing
import TradingCalendar
import TradingClock
import TradingCore
import TradingIdeas
import TradingQuotes
@testable import Trading_Buddy

/// Marktbild-Datei der App für die Erweiterung (Handelsideen H3, Doc 74 Abschnitt 9b). Alle Kurse erfunden.
@Suite("Handelsideen: Marktbild der App")
struct HandelsideenMarktbildTests {
    static let berlin = TimeZone(identifier: "Europe/Berlin")!

    /// Zeitpunkt in deutscher Zeit.
    static func um(_ jahr: Int, _ monat: Int, _ tag: Int, _ stunde: Int, _ minute: Int = 0) -> Date {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = berlin
        return kalender.date(from: DateComponents(year: jahr, month: monat, day: tag, hour: stunde, minute: minute))!
    }

    static func tag(_ text: String) -> Journaltag { Journaltag(text)! }

    static func boerse(_ id: String) throws -> Boerse {
        try #require(try Boersenuhr.mitgelieferteBoersen().first { $0.id == id })
    }

    /// Abgeschlossene Tageskerzen (Beginn 00:00 Weltzeit) an den genannten Tagen, Schluss steigt je Kerze um 10.
    static func kerzen(_ tage: [String], basis: Decimal = 1_000) -> [Tageskerze] {
        let weltzeit = TimeZone(secondsFromGMT: 0)!
        return tage.enumerated().map { i, text in
            let schluss = basis + Decimal(i * 10)
            return Tageskerze(zeit: tag(text).beginn(in: weltzeit), eroeffnung: schluss - 5, hoch: schluss + 20,
                              tief: schluss - 20, schluss: schluss)
        }
    }

    // MARK: Namen

    @Test("Namen: einzeilig, ohne senkrechten Strich, höchstens 40 Zeichen")
    func namen() {
        #expect(Marktbildbau.pruefeName("DE40") == nil)
        #expect(Marktbildbau.pruefeName(String(repeating: "A", count: 40)) == nil)
        #expect(Marktbildbau.pruefeName(String(repeating: "A", count: 41)) == .zuLang)
        #expect(Marktbildbau.pruefeName("  ") == .leer)
        #expect(Marktbildbau.pruefeName("DE\n40") == .zeilenumbruch)
        #expect(Marktbildbau.pruefeName("DE\u{7}40") == .zeilenumbruch)
        #expect(Marktbildbau.pruefeName("DE40|US500") == .senkrechterStrich)
        #expect(Marktbildbau.pruefeName("DE40\u{2028}") == .zeilenumbruch)
    }

    @Test("Namen und Liste: Leerraum wie in der Erweiterung, ohne Doppel, höchstens acht")
    func bereinigt() {
        #expect(Marktbildbau.vereinheitlicht(" DE40 \u{00A0} Cash\u{2003}") == "DE40 Cash")
        #expect(Marktbildbau.vorschlag("DE40  Cash").symbol == "DE40 Cash")
        let roh = ["DE40", " DE40 ", "A|B", "US500", String(repeating: "X", count: 41)]
            + (1...10).map { "W\($0)" }
        let liste = Marktbildbau.bereinigt(roh.map { Ideenwert(symbol: $0, klasse: .sonstiges) })
        #expect(liste.map(\.symbol) == ["DE40", "US500", "W1", "W2", "W3", "W4", "W5", "W6"])
        #expect(Marktbildbau.einzeilig("A\r\nB\tC\u{2028}D") == "A B C D")
    }

    @Test("Vorschlag: Jede Börse der Index-Liste und der Terminwährungen gibt es in der Börsenuhr")
    func boersenGibtEs() throws {
        let ids = Set(try Boersenuhr.mitgelieferteBoersen().map(\.id))
        for index in Marktbildbau.indizes { #expect(ids.contains(index.boerse), "\(index.boerse)") }
        for id in Marktbildbau.boersenwaehrung.keys { #expect(ids.contains(id), "\(id)") }
        #expect(Marktbildbau.vorschlag("SUI20").boerse == "xswx")
        #expect(Marktbildbau.vorschlag("JP225").boerse == "xtks")
    }

    @Test("Vorschlag: Wertklasse und Börse aus dem Namen")
    func vorschlag() {
        #expect(Marktbildbau.vorschlag("DE40") == Ideenwert(symbol: "DE40", klasse: .index, boerse: "xetra"))
        #expect(Marktbildbau.vorschlag("de40.c") == Ideenwert(symbol: "de40.c", klasse: .index, boerse: "xetra"))
        #expect(Marktbildbau.vorschlag(" US500 ") == Ideenwert(symbol: "US500", klasse: .index, boerse: "nyse"))
        #expect(Marktbildbau.vorschlag("BTC/EUR") == Ideenwert(symbol: "BTC/EUR", klasse: .krypto, boerse: nil))
        #expect(Marktbildbau.vorschlag("AAPL.US") == Ideenwert(symbol: "AAPL.US", klasse: .aktie, boerse: "nyse"))
        #expect(Marktbildbau.vorschlag("EURUSD") == Ideenwert(symbol: "EURUSD", klasse: .devisen, boerse: nil))
        #expect(Marktbildbau.vorschlag("XAUUSD") == Ideenwert(symbol: "XAUUSD", klasse: .rohstoff, boerse: nil))
        #expect(Marktbildbau.vorschlag("SAP.DE") == Ideenwert(symbol: "SAP.DE", klasse: .aktie, boerse: "xetra"))
        #expect(Marktbildbau.vorschlag("WASAUCHIMMER") == Ideenwert(symbol: "WASAUCHIMMER", klasse: .sonstiges))
    }

    @Test("Vorschlagsliste: neueste Trades der letzten 30 Tage, dann Positionen und Merkliste, höchstens acht")
    func vorschlagsliste() {
        let jetzt = Self.um(2026, 12, 29, 8)
        let tage = { (n: Double) in jetzt.addingTimeInterval(-n * 86_400) }
        let trades = [("ALT", tage(31)), ("DE40", tage(5)), ("US500", tage(1)), ("DE40", tage(2)), ("A|B", tage(1))]
        let liste = Marktbildbau.vorschlagsliste(trades: trades.map { (symbol: $0.0, zeit: $0.1) },
                                                 positionen: ["BTC/EUR", "US500"], merkliste: ["EURUSD"], jetzt: jetzt)
        #expect(liste == ["US500", "DE40", "BTC/EUR", "EURUSD"])
        let lang = Marktbildbau.vorschlagsliste(trades: [], positionen: [String(repeating: "L", count: 41), "OK"],
                                                merkliste: [], jetzt: jetzt)
        #expect(lang == ["OK"])
        let viele = (1...12).map { (symbol: "W\($0)", zeit: tage(Double($0) / 10)) }
        let gekuerzt = Marktbildbau.vorschlagsliste(trades: viele, positionen: [], merkliste: [], jetzt: jetzt)
        #expect(gekuerzt == (1...8).map { "W\($0)" })
    }

    // MARK: Handelstag

    @Test("Handelstag mit Börse: Feiertage, Abendlauf nach 22 Uhr, Eröffnung aus der Börsenuhr")
    func handelstagMitBoerse() throws {
        let xetra = try Self.boerse("xetra")
        let dax = Ideenwert(symbol: "DE40", klasse: .index, boerse: "xetra")
        // Montag nach Weihnachten: Der 24. und 25.12.2026 sind an der Xetra geschlossen.
        let montag = try #require(Marktbildbau.tagesplan(dax, boerse: xetra, jetzt: Self.um(2026, 12, 28, 8)))
        #expect(montag == .init(handelstag: Self.tag("2026-12-28"), vortag: Self.tag("2026-12-23"),
                                eroeffnung: Self.um(2026, 12, 28, 9)))
        // Nach Börsenschluss, aber vor 22 Uhr gilt noch der Tag selbst.
        let abend = try #require(Marktbildbau.tagesplan(dax, boerse: xetra, jetzt: Self.um(2026, 12, 29, 21, 59)))
        #expect(abend.handelstag == Self.tag("2026-12-29"))
        // Abendlauf 22:15: der nächste Handelstag (Doc 02 Nr. 93).
        let spaet = try #require(Marktbildbau.tagesplan(dax, boerse: xetra, jetzt: Self.um(2026, 12, 29, 22, 15)))
        #expect(spaet == .init(handelstag: Self.tag("2026-12-30"), vortag: Self.tag("2026-12-29"),
                               eroeffnung: Self.um(2026, 12, 30, 9)))
        // Silvester und Neujahr geschlossen, dann Wochenende: Montag, 04.01.2027.
        let jahr = try #require(Marktbildbau.tagesplan(dax, boerse: xetra, jetzt: Self.um(2026, 12, 30, 22, 15)))
        #expect(jahr == .init(handelstag: Self.tag("2027-01-04"), vortag: Self.tag("2026-12-30"),
                              eroeffnung: Self.um(2027, 1, 4, 9)))
        let nyse = try Self.boerse("nyse")
        let spx = Ideenwert(symbol: "US500", klasse: .index, boerse: "nyse")
        let us = try #require(Marktbildbau.tagesplan(spx, boerse: nyse, jetzt: Self.um(2026, 12, 29, 15)))
        #expect(us == .init(handelstag: Self.tag("2026-12-29"), vortag: Self.tag("2026-12-28"),
                            eroeffnung: Self.um(2026, 12, 29, 15, 30)))
    }

    @Test("Handelstag ohne Börse: Montag bis Freitag; Krypto: der Kalendertag ohne Eröffnung")
    func handelstagOhneBoerse() throws {
        let euro = Ideenwert(symbol: "EURUSD", klasse: .devisen, boerse: nil)
        let samstag = try #require(Marktbildbau.tagesplan(euro, boerse: nil, jetzt: Self.um(2026, 12, 26, 10)))
        #expect(samstag == .init(handelstag: Self.tag("2026-12-28"), vortag: Self.tag("2026-12-25"), eroeffnung: nil))
        let btc = Ideenwert(symbol: "BTC/EUR", klasse: .krypto, boerse: nil)
        let krypto = try #require(Marktbildbau.tagesplan(btc, boerse: nil, jetzt: Self.um(2026, 12, 26, 23, 30)))
        #expect(krypto == .init(handelstag: Self.tag("2026-12-26"), vortag: Self.tag("2026-12-25"), eroeffnung: nil))
    }

    @Test("Börsen ohne Tagessitzungen zählen wie keine Börse; Hongkong eröffnet mit der ersten Sitzung")
    func besondereBoersen() throws {
        let jetzt = Self.um(2026, 12, 26, 10)
        let euro = Ideenwert(symbol: "EURUSD", klasse: .devisen, boerse: "forex")
        let forex = try Self.boerse("forex")
        #expect(!Marktbildbau.taugt(forex, um: jetzt))
        #expect(Marktbildbau.tagesplan(euro, boerse: forex, jetzt: jetzt)
            == Marktbildbau.tagesplan(euro, boerse: nil, jetzt: jetzt))
        let rundUm = try Self.boerse("krypto")
        let index = Ideenwert(symbol: "DE40", klasse: .index, boerse: "krypto")
        #expect(!Marktbildbau.taugt(rundUm, um: jetzt))
        #expect(Marktbildbau.tagesplan(index, boerse: rundUm, jetzt: jetzt)
            == Marktbildbau.tagesplan(index, boerse: nil, jetzt: jetzt))
        let xhkg = try Self.boerse("xhkg")
        #expect(Marktbildbau.taugt(xhkg, um: jetzt))
        let hk = Ideenwert(symbol: "HK50", klasse: .index, boerse: "xhkg")
        let plan = try #require(Marktbildbau.tagesplan(hk, boerse: xhkg, jetzt: Self.um(2026, 12, 30, 1)))
        #expect(plan.handelstag == Self.tag("2026-12-30"))
        #expect(plan.eroeffnung == Self.um(2026, 12, 30, 2, 30)) // 09:30 Hongkong, nicht 13:00
    }

    // MARK: Marktbild je Wert

    @Test("Kerzen bis zum Handelstag davor ergeben ein Marktbild; laufende Kerzen zählen nicht")
    func kerzenPassen() throws {
        let wert = Ideenwert(symbol: "BTC/EUR", klasse: .krypto, boerse: nil)
        var kerzen = Self.kerzen(["2026-12-26", "2026-12-27", "2026-12-28"])
        kerzen.append(Tageskerze(zeit: Self.tag("2026-12-29").beginn(in: TimeZone(secondsFromGMT: 0)!),
                                 eroeffnung: 9, hoch: 9_999, tief: 1, schluss: 9, abgeschlossen: false))
        let e = Marktbildbau.ergebnis(wert, boerse: nil, kurse: Ideenkurse(kerzen: kerzen), hand: nil,
                                      jetzt: Self.um(2026, 12, 29, 8))
        let bild = try #require(e.bild)
        #expect(e.luecke == nil)
        #expect(bild.quelle == .kerzen)
        #expect(bild.handelstag == Self.tag("2026-12-29"))
        #expect(bild.kerzenBis == Self.tag("2026-12-28"))
        #expect(bild.vortagSchluss == 1_020)
        #expect(bild.vortagHoch == 1_040)
    }

    @Test("Krypto kurz nach Mitternacht: Die Kerze des Vortags läuft noch, es zählt die davor")
    func kryptoNachMitternacht() throws {
        let wert = Ideenwert(symbol: "BTC/EUR", klasse: .krypto, boerse: nil)
        let weltzeit = TimeZone(secondsFromGMT: 0)!
        var kerzen = Self.kerzen(["2026-12-26", "2026-12-27"])
        // Die Tageskerze der Quelle schließt um 00:00 Weltzeit; um 00:30 deutscher Zeit läuft die vom 28. noch.
        kerzen.append(Tageskerze(zeit: Self.tag("2026-12-28").beginn(in: weltzeit), eroeffnung: 9, hoch: 9_999,
                                 tief: 1, schluss: 9, abgeschlossen: false))
        let e = Marktbildbau.ergebnis(wert, boerse: nil, kurse: Ideenkurse(kerzen: kerzen), hand: nil,
                                      jetzt: Self.um(2026, 12, 29, 0, 30))
        let bild = try #require(e.bild)
        #expect(e.luecke == nil)
        #expect(bild.kerzenBis == Self.tag("2026-12-27"))
        #expect(bild.vortagHoch == 1_030)
        // Drei Tage alt ist auch bei Krypto zu alt.
        let alt = Marktbildbau.ergebnis(wert, boerse: nil, kurse: Ideenkurse(kerzen: Self.kerzen(["2026-12-26"])),
                                        hand: nil, jetzt: Self.um(2026, 12, 29, 0, 30))
        #expect(alt.luecke == .kerzenVeraltet(bis: Self.tag("2026-12-26")))
    }

    @Test("Veraltete Kerzen zählen nicht; mit Handeingabe gibt es trotzdem ein Marktbild")
    func kerzenVeraltet() throws {
        let xetra = try Self.boerse("xetra")
        let wert = Ideenwert(symbol: "DE40", klasse: .index, boerse: "xetra")
        let kurse = Ideenkurse(kerzen: Self.kerzen(["2026-12-21", "2026-12-22"]))
        let jetzt = Self.um(2026, 12, 28, 8)
        let ohne = Marktbildbau.ergebnis(wert, boerse: xetra, kurse: kurse, hand: nil, jetzt: jetzt)
        #expect(ohne.bild == nil)
        #expect(ohne.luecke == .kerzenVeraltet(bis: Self.tag("2026-12-22")))
        let hand = Handniveaus(handelstag: Self.tag("2026-12-28"), vortagHoch: 24_100, vortagTief: 23_900,
                               vortagSchluss: 24_000)
        let mit = Marktbildbau.ergebnis(wert, boerse: xetra, kurse: kurse, hand: hand, jetzt: jetzt)
        let bild = try #require(mit.bild)
        #expect(bild.quelle == .hand)
        #expect(bild.kerzenBis == nil)
        #expect(bild.eroeffnung == Self.um(2026, 12, 28, 9))
        #expect(mit.luecke == .kerzenVeraltet(bis: Self.tag("2026-12-22")))
    }

    @Test("Kerzen: eine Tageskerze ist nach einem Tag abgeschlossen; eine unbrauchbare Vortageskerze macht alt")
    func kerzenAlter() throws {
        let xetra = try Self.boerse("xetra")
        let wert = Ideenwert(symbol: "DE40", klasse: .index, boerse: "xetra")
        let jetzt = Self.um(2026, 12, 28, 8)
        var kerzen = Self.kerzen(["2026-12-22", "2026-12-23"])
        kerzen[1].abgeschlossen = false // beim Laden am 23. noch laufend, seitdem nicht neu geladen
        let e = Marktbildbau.ergebnis(wert, boerse: xetra, kurse: Ideenkurse(kerzen: kerzen), hand: nil, jetzt: jetzt)
        let bild = try #require(e.bild)
        #expect(e.luecke == nil)
        #expect(bild.kerzenBis == Self.tag("2026-12-23"))
        // Fünf Tage alt nimmt die Erweiterung an (Xetra über Weihnachten).
        let datei = Marktbildbau.datei([e], termine: [], eingeschaltet: true, jetzt: jetzt)
        #expect(try Marktbilddatei.lies(datei.daten()).sicht(jetzt: jetzt).brauchbar.map(\.symbol) == ["DE40"])
        kerzen[1].abgeschlossen = true
        kerzen[1].tief = 0
        let kaputt = Marktbildbau.ergebnis(wert, boerse: xetra, kurse: Ideenkurse(kerzen: kerzen), hand: nil,
                                           jetzt: jetzt)
        #expect(kaputt.bild == nil)
        #expect(kaputt.luecke == .kerzenVeraltet(bis: Self.tag("2026-12-22")))
    }

    @Test("Handeingabe gilt nur für ihren Handelstag; ohne Niveaus kein Marktbild")
    func handNurFuerIhrenTag() {
        let wert = Ideenwert(symbol: "DE40", klasse: .index, boerse: nil)
        let gestern = Handniveaus(handelstag: Self.tag("2026-12-28"), vortagHoch: 24_100, vortagTief: 23_900,
                                  vortagSchluss: 24_000)
        let e = Marktbildbau.ergebnis(wert, boerse: nil, kurse: Ideenkurse(), hand: gestern,
                                      jetzt: Self.um(2026, 12, 29, 8))
        #expect(e.bild == nil)
        #expect(e.luecke == .keineNiveaus)
        let verkehrt = Handniveaus(handelstag: Self.tag("2026-12-29"), vortagHoch: 23_900, vortagTief: 24_100,
                                   vortagSchluss: 24_000)
        let falsch = Marktbildbau.ergebnis(wert, boerse: nil, kurse: Ideenkurse(), hand: verkehrt,
                                           jetzt: Self.um(2026, 12, 29, 8))
        #expect(falsch.bild == nil)
    }

    @Test("Näherung: Kerzen und Kurs eines anderen Werts zählen nur neben einer Handeingabe")
    func naeherung() throws {
        let wert = Ideenwert(symbol: "btcusd", klasse: .krypto, boerse: nil)
        let jetzt = Self.um(2026, 12, 29, 8)
        let kurse = Ideenkurse(kerzen: Self.kerzen(["2026-12-27", "2026-12-28"]), kerzenNaeherung: "Kraken",
                               letzterKurs: 1_030, letzterKursUm: jetzt, kursNaeherung: "Kraken")
        let ohne = Marktbildbau.ergebnis(wert, boerse: nil, kurse: kurse, hand: nil, jetzt: jetzt)
        #expect(ohne.bild == nil)
        #expect(ohne.luecke == .nurNaeherung("Kraken"))
        let handGestern = Handniveaus(handelstag: Self.tag("2026-12-28"), vortagHoch: 1_031, vortagTief: 990,
                                      vortagSchluss: 1_012)
        let alteHand = Marktbildbau.ergebnis(wert, boerse: nil, kurse: kurse, hand: handGestern, jetzt: jetzt)
        #expect(alteHand.bild == nil)
        #expect(alteHand.luecke == .nurNaeherung("Kraken"))
        let hand = Handniveaus(handelstag: Self.tag("2026-12-29"), vortagHoch: 1_031, vortagTief: 990,
                               vortagSchluss: 1_012)
        let mit = try #require(Marktbildbau.ergebnis(wert, boerse: nil, kurse: kurse, hand: hand, jetzt: jetzt).bild)
        #expect(mit.quelle == .hand)
        #expect(mit.naeherung == "Kraken")
        #expect(mit.letzterKurs == 1_030)
        // Eigene Kerzen, aber der letzte Kurs ist eine Näherung: Ohne Handeingabe zählt er nicht.
        let kursFremd = Ideenkurse(kerzen: Self.kerzen(["2026-12-27", "2026-12-28"]), letzterKurs: 1_030,
                                   letzterKursUm: jetzt, kursNaeherung: "Kraken")
        let ohneKurs = try #require(Marktbildbau.ergebnis(wert, boerse: nil, kurse: kursFremd, hand: nil,
                                                          jetzt: jetzt).bild)
        #expect(ohneKurs.quelle == .kerzen)
        #expect(ohneKurs.letzterKurs == nil)
        #expect(ohneKurs.letzterKursUm == nil)
        // Näherungskurs in anderem Maßstab (ETF statt Index): zählt auch neben der Handeingabe nicht.
        let zehntel = Ideenkurse(letzterKurs: 101, letzterKursUm: jetzt, kursNaeherung: "SPY")
        let massstab = try #require(Marktbildbau.ergebnis(wert, boerse: nil, kurse: zehntel, hand: hand,
                                                          jetzt: jetzt).bild)
        #expect(massstab.letzterKurs == nil)
        #expect(massstab.letzterKursUm == nil)
    }

    // MARK: Termine und Datei

    static func termin(_ id: String, _ beginn: Date, wichtig: Bool = true, ganztaegig: Bool = false,
                       waehrung: String = "USD", titel: String = "Termin") -> Termin {
        Termin(id: id, art: .inflation, institution: "bls", titel: titel, beginn: beginn,
               ende: ganztaegig ? beginn.addingTimeInterval(86_400) : beginn, ganztaegig: ganztaegig,
               zeitzone: berlin, waehrungen: [waehrung], wichtigkeit: wichtig ? .hoch : .mittel)
    }

    @Test("Termine: nur wichtige mit Uhrzeit an den Handelstagen, passende Währung, einzeilig")
    func termine() {
        let alle = [
            Self.termin("a", Self.um(2026, 12, 29, 14, 30), titel: "US-Inflation\nDezember"),
            Self.termin("b", Self.um(2026, 12, 29, 16), wichtig: false),
            Self.termin("c", Self.um(2026, 12, 29, 0), ganztaegig: true),
            Self.termin("d", Self.um(2026, 12, 30, 0, 30)),
            Self.termin("e", Self.um(2026, 12, 29, 10), waehrung: "JPY"),
            Self.termin("f", Self.um(2026, 12, 28, 23, 59))
        ]
        let tage = [Self.tag("2026-12-29")]
        let mitUSD = Marktbildbau.termine(alle, handelstage: tage, waehrungen: ["USD", "EUR"])
        #expect(mitUSD == [Ideentermin(zeit: Self.um(2026, 12, 29, 14, 30), titel: "US-Inflation Dezember")])
        let alleWaehrungen = Marktbildbau.termine(alle, handelstage: tage, waehrungen: [])
        #expect(alleWaehrungen.map(\.titel) == ["Termin", "US-Inflation Dezember"])
        #expect(Marktbildbau.termine(alle, handelstage: [], waehrungen: []).isEmpty)
    }

    @Test("Termine: Krypto bis zum Ende des Folgetags; Währungen aus Name, Börse und Krypto")
    func terminwaehrungenUndTage() {
        let jetzt = Self.um(2026, 12, 29, 8)
        let btc = Ideenwert(symbol: "BTC/EUR", klasse: .krypto, boerse: nil)
        let dax = Ideenwert(symbol: "DE40", klasse: .index, boerse: nil)
        let e = [btc, dax].map { Marktbildbau.ergebnis($0, boerse: nil, kurse: Ideenkurse(), hand: nil, jetzt: jetzt) }
        #expect(Marktbildbau.termintage(e) == [Self.tag("2026-12-29"), Self.tag("2026-12-30"), Self.tag("2026-12-29")])
        #expect(Marktbildbau.termintage([e[1]]) == [Self.tag("2026-12-29")])
        #expect(Marktbildbau.terminwaehrungen([btc]) == ["EUR", "USD"])
        #expect(Marktbildbau.terminwaehrungen([dax]) == ["EUR"])
        #expect(Marktbildbau.terminwaehrungen([Ideenwert(symbol: "AAPL", klasse: .aktie, boerse: "nyse")]) == ["USD"])
        #expect(Marktbildbau.terminwaehrungen([Ideenwert(symbol: "XYZ", klasse: .sonstiges)]).isEmpty)
    }

    @Test("Datei: Die Erweiterung nimmt die Marktbilder der App an; ausgeschaltet stehen keine Werte darin")
    func datei() throws {
        let jetzt = Self.um(2026, 12, 29, 8)
        let werte = [Ideenwert(symbol: "BTC/EUR", klasse: .krypto, boerse: nil),
                     Ideenwert(symbol: "DE40", klasse: .index, boerse: nil)]
        let hand = Handniveaus(handelstag: Self.tag("2026-12-29"), vortagHoch: 24_100, vortagTief: 23_900,
                               vortagSchluss: 24_000)
        let ergebnisse = [
            Marktbildbau.ergebnis(werte[0], boerse: nil,
                                  kurse: Ideenkurse(kerzen: Self.kerzen(["2026-12-27", "2026-12-28"]),
                                                    letzterKurs: 1_015, letzterKursUm: jetzt),
                                  hand: nil, jetzt: jetzt),
            Marktbildbau.ergebnis(werte[1], boerse: nil, kurse: Ideenkurse(), hand: hand, jetzt: jetzt)
        ]
        let termine = [Ideentermin(zeit: Self.um(2026, 12, 29, 14, 30), titel: "US-Inflation")]
        let an = Marktbildbau.datei(ergebnisse, termine: termine, eingeschaltet: true, jetzt: jetzt)
        let gelesen = try Marktbilddatei.lies(an.daten())
        let sicht = gelesen.sicht(jetzt: jetzt.addingTimeInterval(60))
        #expect(sicht.brauchbar.map(\.symbol) == ["BTC/EUR", "DE40"])
        #expect(sicht.maengel.isEmpty)
        #expect(sicht.kursVerworfen.isEmpty)
        #expect(gelesen.termine == termine)
        #expect(gelesen.eingeschaltet)
        #expect(gelesen.probe == nil)
        let aus = Marktbildbau.datei(ergebnisse, termine: termine, eingeschaltet: false, jetzt: jetzt)
        #expect(aus.werte.isEmpty)
        #expect(aus.termine.isEmpty)
        #expect(!aus.eingeschaltet)
    }
}

/// Anzeige der Ideen-Datei im Reiter (H3). Die App liest die Datei nur.
@Suite("Handelsideen: Anzeige der Ideen")
struct HandelsideenAnzeigeTests {
    static func um(_ jahr: Int, _ monat: Int, _ tag: Int, _ stunde: Int, _ minute: Int = 0) -> Date {
        HandelsideenMarktbildTests.um(jahr, monat, tag, stunde, minute)
    }

    static func tag(_ text: String) -> Journaltag { Journaltag(text)! }

    static func idee(_ id: String, tag: String, symbol: String = "DE40", klasse: Wertklasse = .index,
                     von: Date, bis: Date, schluss: Date, eroeffnung: Date? = nil, angenommen: Date) -> Handelsidee {
        Handelsidee(id: id, angenommen: angenommen, handelstag: Self.tag(tag), symbol: symbol, klasse: klasse,
                    richtung: .long, art: .ausbruch, bedingung: .steigtAuf, ausloeser: 24_050, gueltigVon: von,
                    gueltigBis: bis, schluss: schluss, eroeffnung: eroeffnung, stop: 24_000, ziel1: 24_150,
                    begruendung: "Erfunden.", verfaelltWenn: "Erfunden.", konfidenz: .mittel)
    }

    @Test("Ohne Datei ist die Anzeige leer")
    func ohneDatei() {
        #expect(Ideenanzeige(nil, jetzt: Self.um(2026, 12, 29, 8)) == .leer)
    }

    @Test("Aktuell: heute und später, geordnet; früher zählt; Stand je Idee")
    func aktuellUndStand() {
        let jetzt = Self.um(2026, 12, 29, 8, 30)
        let gestern = Self.idee("2026-12-28-DE40-1", tag: "2026-12-28", von: Self.um(2026, 12, 28, 9),
                                bis: Self.um(2026, 12, 28, 11), schluss: Self.um(2026, 12, 28, 22),
                                angenommen: Self.um(2026, 12, 28, 8))
        let heuteSpaet = Self.idee("2026-12-29-DE40-0", tag: "2026-12-29", von: Self.um(2026, 12, 29, 10),
                                   bis: Self.um(2026, 12, 29, 12), schluss: Self.um(2026, 12, 29, 22),
                                   eroeffnung: Self.um(2026, 12, 29, 9), angenommen: Self.um(2026, 12, 29, 8))
        let heuteFrueh = Self.idee("2026-12-29-DE40-1", tag: "2026-12-29", von: Self.um(2026, 12, 29, 8),
                                   bis: Self.um(2026, 12, 29, 11), schluss: Self.um(2026, 12, 29, 22),
                                   angenommen: Self.um(2026, 12, 29, 7))
        let krypto = Self.idee("2026-12-28-BTC/EUR-1", tag: "2026-12-28", symbol: "BTC/EUR", klasse: .krypto,
                               von: Self.um(2026, 12, 28, 20), bis: Self.um(2026, 12, 28, 23),
                               schluss: Self.um(2026, 12, 29, 20), angenommen: Self.um(2026, 12, 28, 20))
        let datei = Ideendatei(geschrieben: jetzt, ideen: [gestern, heuteSpaet, heuteFrueh, krypto],
                               keinTrade: [KeinTrade(handelstag: Self.tag("2026-12-29"), symbol: "US500",
                                                     grund: "Erfunden.", vermerkt: jetzt),
                                           KeinTrade(handelstag: Self.tag("2026-12-28"), symbol: "US500",
                                                     grund: "Alt.", vermerkt: jetzt)])
        let a = Ideenanzeige(datei, jetzt: jetzt)
        // Nach Beginn, nicht nach Kennung: Die spätere Idee hat hier die kleinere Nummer.
        #expect(a.aktuell.map(\.id) == ["2026-12-28-BTC/EUR-1", "2026-12-29-DE40-1", "2026-12-29-DE40-0"])
        #expect(a.aktuell.map(\.stand) == [.stehtFest, .stehtFest, .aenderbar(bis: Self.um(2026, 12, 29, 9))])
        #expect(a.keinTrade.map(\.grund) == ["Erfunden."])
        #expect(a.frueher == 1)
        #expect(a.gestrichen == 0)
        let spaeter = Ideenanzeige(datei, jetzt: Self.um(2026, 12, 29, 22))
        // Die Krypto-Idee von gestern ist um 20 Uhr ausgelaufen und zählt jetzt zu den früheren.
        #expect(spaeter.aktuell.map(\.id) == ["2026-12-29-DE40-1", "2026-12-29-DE40-0"])
        #expect(spaeter.aktuell.map(\.stand) == [.vorbei, .vorbei])
        #expect(spaeter.frueher == 2)
    }
}

/// Texte des Reiters, unabhängig von der Sprache geprüft.
@Suite("Handelsideen: Texte")
struct HandelsideenTexteTests {
    @Test("Auslöser: Richtung und Bedingung ergeben vier verschiedene Sätze mit dem Kurs")
    func ausloeser() {
        let jetzt = HandelsideenMarktbildTests.um(2026, 12, 29, 8)
        let basis = HandelsideenAnzeigeTests.idee("x", tag: "2026-12-29", von: jetzt, bis: jetzt.addingTimeInterval(3600),
                                                  schluss: jetzt.addingTimeInterval(7200), angenommen: jetzt)
        var saetze: Set<String> = []
        for richtung in Ideenrichtung.allCases {
            for bedingung in Ausloesebedingung.allCases {
                var idee = basis
                idee.richtung = richtung
                idee.bedingung = bedingung
                let satz = HandelsideenFormat.ausloeser(idee)
                #expect(satz.contains(Format.kurs(idee.ausloeser)))
                saetze.insert(satz)
            }
        }
        #expect(saetze.count == 4)
    }

    @Test("Frage an Claude: dieselbe wie die Vorlage der Erweiterung, ohne Wert")
    func frage() {
        #expect(HandelsideenFormat.frage == "Erstelle meine Handelsideen. Rufe dazu hole_marktbild ohne Angabe (dann "
            + "kommen alle Werte) auf und folge dem Rezept am Ende der Werkzeugantwort.")
    }
}
