import Foundation
import Testing
@testable import TradingCore

/// Lampe „Risiko je Trade“ wie die Prüfung (Tim 27.12.2026, Doc 02 Nr. 107; aus der Durchsicht der App zu FÜ1 der
/// fünften ChatGPT-Prüfung): `Regelpruefung.Risikomass` nennt die zwei Zahlen, an denen die Regel misst, und
/// `jeTradeGeprueft` die Trades eines Tages. Prüfung und Ampel lesen beides. Tests mit „Kontrolle“ am Namensende
/// zeigen den Fall daneben, der schon vorher so galt. Nur erfundene Daten.
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private let utc = TimeZone(secondsFromGMT: 0)!
/// Feste Zone UTC−7.
private let west = TimeZone(secondsFromGMT: -7 * 3600)!
private let grenze100 = Handelsregeln(maxRisikoJeTrade: 100)
private func kurz(_ v: [Regelverstoss]) -> [String] { v.map { "\($0.trade) \($0.art.rawValue)" }.sorted() }

/// Ticket Long, ein Lot zu 1000, Wert je Kurspunkt bekannt und 1 (so trägt auch ein Schluss auf dem Einstand ein
/// Risiko aus dem Stop). Stop 950 heißt Risiko 50; Schluss 870 heißt Verlust 130.
private func ticket(_ id: String, auf: String = "2026-10-15T09:00:00", zu: String = "2026-10-15T13:00:00",
                    stop: Decimal?, schluss: Decimal, plan: Decimal? = nil) -> Trade {
    var t = Trade(id: id, symbol: "X", side: .buy, lots: 1, openTime: zeit(auf), closeTime: zeit(zu),
                  openPrice: 1000, closePrice: schluss, stopLoss: stop, profit: schluss - 1000)
    t.wertJePunkt = 1
    t.geplantesRisiko = plan
    return t
}

private func buchung(_ id: String, _ iso: String, _ seite: Side, _ menge: Decimal, zu preis: Decimal,
                     nurDatum: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: zeit(iso), nurDatum: nurDatum, kennung: "KENNUNG-X/EUR", name: "X", seite: seite,
                menge: menge, preis: preis, betrag: (seite == .buy ? -1 : 1) * menge * preis, gebuehr: 0,
                waehrung: "EUR", produktart: .aktie)
}

// MARK: Was die Regel misst

/// Ohne Stop, Standard-Risiko 150, Gewinn 10, Grenze 100. Das geplante Risiko ist `risk`, aber kein Risiko aus dem
/// Stop: Das Maß der Regel ist leer, die Prüfung meldet nichts. Die Lampe der App zeigte dafür „größtes 150 von
/// 100“ in Gelb.
@Test func r5LampeRisikoDasGeplanteRisikoZaehltNicht() {
    let t = ticket("TEST-1", stop: nil, schluss: 1010, plan: 150)
    #expect(t.risk == 150)
    let mass = Regelpruefung.Risikomass([t])
    #expect(mass.stopRisiko == nil)
    #expect(mass.verlust == nil)
    #expect(!mass.ueber(100))
    #expect(kurz(Regelpruefung.pruefe([t], regeln: grenze100, zeitzone: utc)) == [])
}

/// Stop 950 (Risiko 50), Schluss 870 (Verlust 130), Grenze 100: Verstoß über den Verlust. Das Maß trägt beide
/// Zahlen. Die Lampe der App war rot mit „größtes 50 von 100“.
@Test func r5LampeRisikoStopUndVerlustStehenImMass() {
    let t = ticket("TEST-1", stop: 950, schluss: 870)
    let mass = Regelpruefung.Risikomass([t])
    #expect(mass.stopRisiko == 50)
    #expect(mass.verlust == 130)
    #expect(mass.ueber(100))
    #expect(kurz(Regelpruefung.pruefe([t], regeln: grenze100, zeitzone: utc)) == ["TEST-1 risikoJeTrade"])
}

/// Genau auf der Grenze ist kein Verstoß, weder beim Risiko aus dem Stop noch beim Verlust; einen Cent darunter
/// liegt die Grenze unter beiden.
@Test func r5LampeRisikoGenauAufDerGrenzeIstKeinVerstoss() {
    let t = ticket("TEST-1", stop: 900, schluss: 900)
    let mass = Regelpruefung.Risikomass([t])
    #expect(mass.stopRisiko == 100)
    #expect(mass.verlust == 100)
    #expect(!mass.ueber(100))
    #expect(mass.ueber(Decimal(string: "99.99")!))
    #expect(kurz(Regelpruefung.pruefe([t], regeln: grenze100, zeitzone: utc)) == [])
    let enger = Handelsregeln(maxRisikoJeTrade: Decimal(string: "99.99")!)
    #expect(kurz(Regelpruefung.pruefe([t], regeln: enger, zeitzone: utc)) == ["TEST-1 risikoJeTrade"])
}

/// Mehrere Trades: das größte Risiko aus dem Stop und der größte Verlust, jede Zahl für sich. A Stop 950 mit Gewinn,
/// B Stop 920 mit Verlust 10, C ohne Stop mit Verlust 60 und Plan 500.
@Test func r5LampeRisikoNimmtDieGroesstenWerte() {
    let mass = Regelpruefung.Risikomass([ticket("TEST-A", stop: 950, schluss: 1010),
                                         ticket("TEST-B", stop: 920, schluss: 990),
                                         ticket("TEST-C", stop: nil, schluss: 940, plan: 500)])
    #expect(mass.stopRisiko == 80)
    #expect(mass.verlust == 60)
    #expect(!mass.ueber(80))
    #expect(mass.ueber(79))
    #expect(Regelpruefung.Risikomass([]).stopRisiko == nil)
    #expect(Regelpruefung.Risikomass([]).verlust == nil)
    #expect(!Regelpruefung.Risikomass([]).ueber(0))
}

/// Ein Stop auf der Gewinnseite oder am Einstieg ist kein Risiko aus dem Stop; ein Gewinn ist kein Verlust.
@Test func r5LampeRisikoStopAufDerGewinnseiteKontrolle() {
    #expect(Regelpruefung.Risikomass([ticket("TEST-1", stop: 1050, schluss: 1100)]).stopRisiko == nil)
    #expect(Regelpruefung.Risikomass([ticket("TEST-2", stop: 1000, schluss: 1100)]).stopRisiko == nil)
    #expect(Regelpruefung.Risikomass([ticket("TEST-3", stop: 950, schluss: 1100)]).verlust == nil)
}

/// Maß und Prüfung urteilen über dieselben Fälle gleich: mit und ohne Stop, mit und ohne Plan, Gewinn und Verlust,
/// unter, auf und über der Grenze. Das erwartete Urteil steht hier aus den Kursen gerechnet, nicht aus dem Maß:
/// Risiko aus dem Stop ist Einstand 1000 minus Stop, wenn der Stop darunter liegt, Verlust ist 1000 minus Schluss.
@Test func r5LampeRisikoMassUndPruefungUrteilenGleich() {
    let stops: [Decimal?] = [nil, 950, 900, 899, 1050]
    let schluesse: [Decimal] = [1100, 1000, 950, 900, 899, 870]
    let plaene: [Decimal?] = [nil, 50, 150]
    var gezaehlt = 0
    var verstoesse = 0
    for stop in stops {
        for schluss in schluesse {
            for plan in plaene {
                let t = ticket("TEST-1", stop: stop, schluss: schluss, plan: plan)
                let gemeldet = !Regelpruefung.pruefe([t], regeln: grenze100, zeitzone: utc).isEmpty
                let ausDemStop = stop.map { 1000 - $0 } ?? 0
                let erwartet = ausDemStop > 100 || 1000 - schluss > 100
                let fall = "Stop \(String(describing: stop)), Schluss \(schluss), Plan \(String(describing: plan))"
                #expect(gemeldet == erwartet, "Prüfung: \(fall)")
                #expect(Regelpruefung.Risikomass([t]).ueber(100) == erwartet, "Maß: \(fall)")
                gezaehlt += 1
                if gemeldet { verstoesse += 1 }
            }
        }
    }
    #expect(gezaehlt == 90)
    // Verstoß bei Stop 899 (Risiko 101, sechs Schlüsse) und sonst bei Schluss 899 oder 870 (vier Stops), je drei Pläne.
    #expect(verstoesse == (6 + 4 * 2) * 3)
}

/// Der Verlust zählt nach Kosten: Schluss 905 heißt −95, mit 10 Gebühr −105 und damit über der Grenze 100.
@Test func r5LampeRisikoVerlustZaehltNachKosten() {
    let ohne = ticket("TEST-1", stop: nil, schluss: 905)
    var mit = ohne
    mit.commission = -10
    #expect(Regelpruefung.Risikomass([ohne]).verlust == 95)
    #expect(Regelpruefung.Risikomass([mit]).verlust == 105)
    #expect(kurz(Regelpruefung.pruefe([ohne], regeln: grenze100, zeitzone: utc)) == [])
    #expect(kurz(Regelpruefung.pruefe([mit], regeln: grenze100, zeitzone: utc)) == ["TEST-1 risikoJeTrade"])
}

// MARK: An welchem Tag die Regel misst

private func tag(_ iso: String) -> Date { zeit(iso) }

/// A am 14.10. eröffnet, B am 15.10., beide am 15.10. geschlossen: Jeder Trade steht am Tag seines Einstiegs, nicht
/// am Schlusstag.
@Test func r5LampeRisikoJederTradeStehtAmTagSeinesEinstiegs() {
    let a = ticket("TEST-A", auf: "2026-10-14T09:00:00", stop: 950, schluss: 990)
    let b = ticket("TEST-B", auf: "2026-10-15T09:00:00", stop: 920, schluss: 990)
    func ids(_ iso: String, _ zone: TimeZone) -> [String] {
        Regelpruefung.jeTradeGeprueft([a, b], am: tag(iso), zeitzone: zone).map(\.id)
    }
    #expect(ids("2026-10-14T00:00:00", utc) == ["TEST-A"])
    #expect(ids("2026-10-15T00:00:00", utc) == ["TEST-B"])
    #expect(ids("2026-10-16T00:00:00", utc) == [])
    // In UTC−7 beginnt der 14.10. um 07:00 UTC; beide Einstiege um 09:00 UTC bleiben an ihrem Tag.
    #expect(ids("2026-10-14T07:00:00", west) == ["TEST-A"])
    #expect(ids("2026-10-15T07:00:00", west) == ["TEST-B"])
    // Ein Zeitpunkt, der kein Tagesbeginn des Nutzers ist, trifft keinen Tag.
    #expect(ids("2026-10-15T00:00:00", west) == [])
}

/// Nutzer in UTC−7. Ein Kauf nur mit Datum 15.10. (beim Nutzer ab 07:00 UTC), einer um 06:30 UTC (beim Nutzer am
/// 14.10. um 23:30), Verkauf beider mit Verlust 130. Die Prüfung meldet das Risiko am 14.10., dem Tag des frühesten
/// Kaufs, und dort steht der Trade für die Lampe. Seine gespeicherte Eröffnung fällt auf den 15.10.: Mit ihr
/// suchte die App vorher die Trades des Tages und fand ihn am 14.10., dem Tag seines Verstoßes, nicht.
@Test func r5LampeRisikoTagIstDerFruehesteKaufWieInDerPruefung() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-15T00:00:00", .buy, 1, zu: 100, nurDatum: true),
        buchung("K2", "2026-10-15T06:30:00", .buy, 1, zu: 110),
        buchung("S", "2026-10-15T12:00:00", .sell, 2, zu: 40)]).trades
    #expect(trades.map(\.netProfit) == [-130])
    let verstoesse = Regelpruefung.pruefe(trades, regeln: grenze100, zeitzone: west)
    #expect(kurz(verstoesse) == ["S risikoJeTrade"])
    let vortag = tag("2026-10-14T07:00:00")
    let folgetag = tag("2026-10-15T07:00:00")
    #expect(verstoesse.map(\.tag) == [vortag])
    #expect(Regelpruefung.jeTradeGeprueft(trades, am: vortag, zeitzone: west).map(\.id) == ["S"])
    #expect(Regelpruefung.jeTradeGeprueft(trades, am: folgetag, zeitzone: west).isEmpty)
    #expect(Regelpruefung.Risikomass(Regelpruefung.jeTradeGeprueft(trades, am: vortag, zeitzone: west)).verlust == 130)
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = west
    #expect(trades.first?.eroeffnungstag(kalender) == folgetag)
}

/// Jeder Verstoß „Risiko je Trade“ steht an einem Tag, an dem `jeTradeGeprueft` seinen Trade nennt, und jeder Trade
/// steht an genau einem Tag. Geprüft in drei Zonen über Tickets an Tagesgrenzen.
@Test func r5LampeRisikoVerstossUndTagPassenZusammen() {
    let trades = [
        ticket("TEST-A", auf: "2026-10-14T23:30:00", zu: "2026-10-15T01:00:00", stop: 800, schluss: 990),
        ticket("TEST-B", auf: "2026-10-15T00:00:00", zu: "2026-10-15T08:00:00", stop: nil, schluss: 850),
        ticket("TEST-C", auf: "2026-10-15T06:59:59", zu: "2026-10-16T08:00:00", stop: 950, schluss: 1010),
        ticket("TEST-D", auf: "2026-10-15T07:00:00", zu: "2026-10-15T08:00:00", stop: 890, schluss: 880),
    ]
    for zone in [utc, west, TimeZone(secondsFromGMT: 5 * 3600)!] {
        let verstoesse = Regelpruefung.pruefe(trades, regeln: grenze100, zeitzone: zone)
        #expect(kurz(verstoesse) == ["TEST-A risikoJeTrade", "TEST-B risikoJeTrade", "TEST-D risikoJeTrade"])
        for v in verstoesse {
            let amTag = Regelpruefung.jeTradeGeprueft(trades, am: v.tag, zeitzone: zone)
            #expect(amTag.map(\.id).contains(v.trade), "\(v.trade) in \(zone.identifier)")
            #expect(Regelpruefung.Risikomass(amTag).ueber(100))
        }
        let tage = Set(Regelpruefung.tagesstaende(trades, regeln: grenze100, zeitzone: zone).map(\.tag))
        let genannt = tage.flatMap { Regelpruefung.jeTradeGeprueft(trades, am: $0, zeitzone: zone).map(\.id) }
        #expect(genannt.sorted() == ["TEST-A", "TEST-B", "TEST-C", "TEST-D"])
    }
}

/// Dasselbe aus einer Depot-Datei (Zeiten in UTC, Uhrzeit 00:00:00 heißt nur Datum), Nutzer in UTC−7: So kommt der
/// Fall in die App.
@Test func r5LampeRisikoDepotDateiMitKaufNurMitDatum() throws {
    let csv = [
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency",
        "2026-10-15;00:00:00;Executed;TEST7101;Testwert 7;Security;Buy;DE000TEST071;1;100,00;-100,00;0,00;0,00;EUR",
        "2026-10-15;06:30:00;Executed;TEST7102;Testwert 7;Security;Buy;DE000TEST071;1;110,00;-110,00;0,00;0,00;EUR",
        "2026-10-15;12:00:00;Executed;TEST7103;Testwert 7;Security;Sell;DE000TEST071;2;40,00;80,00;0,00;0,00;EUR",
        ""].joined(separator: "\n")
    let gelesen = try ScalableCSV.lies(csv, zeitzone: utc)
    #expect(gelesen.ausfuehrungen.map(\.nurDatum) == [true, false, false])
    let trades = Positionsbildung.bilde(gelesen.ausfuehrungen).trades
    let verstoesse = Regelpruefung.pruefe(trades, regeln: grenze100, zeitzone: west)
    let vortag = tag("2026-10-14T07:00:00")
    #expect(verstoesse == [Regelverstoss(art: .risikoJeTrade, trade: "TEST7103", tag: vortag)])
    #expect(Regelpruefung.jeTradeGeprueft(trades, am: vortag, zeitzone: west).map(\.id) == ["TEST7103"])
    #expect(Regelpruefung.jeTradeGeprueft(trades, am: tag("2026-10-15T07:00:00"), zeitzone: west).isEmpty)
}

/// Teilverkauf, Rest, Nachkauf und ein Sparplan-Kauf: Auch dann steht jeder Verstoß „Risiko je Trade“ an einem Tag,
/// an dem `jeTradeGeprueft` seinen Trade nennt, und jeder Trade steht an genau einem Tag. Grenze 5, damit jeder
/// Verkauf im Verlust ein Verstoß ist.
@Test func r5LampeRisikoTeilverkaufRestUndSparplan() {
    let trades = Positionsbildung.bilde([
        buchung("K1", "2026-10-14T23:30:00", .buy, 2, zu: 100),
        buchung("S1", "2026-10-15T10:00:00", .sell, 1, zu: 90),
        buchung("K2", "2026-10-16T00:00:00", .buy, 1, zu: 95, nurDatum: true),
        buchung("S2", "2026-10-17T10:00:00", .sell, 2, zu: 80),
        Ausfuehrung(id: "P1", zeit: zeit("2026-10-19T08:00:00"), kennung: "KENNUNG-Y/EUR", name: "Y", seite: .buy,
                    menge: 1, preis: 100, betrag: -100, waehrung: "EUR", sparplan: true, produktart: .aktie),
        Ausfuehrung(id: "P2", zeit: zeit("2026-10-20T08:00:00"), kennung: "KENNUNG-Y/EUR", name: "Y", seite: .sell,
                    menge: 1, preis: 80, betrag: 80, waehrung: "EUR", produktart: .aktie)]).trades
    #expect(trades.map(\.id).sorted() == ["P2", "S1", "S2"])
    let regeln = Handelsregeln(maxRisikoJeTrade: 5)
    for zone in [utc, west, TimeZone(secondsFromGMT: 5 * 3600)!] {
        let verstoesse = Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: zone)
        #expect(kurz(verstoesse) == ["P2 risikoJeTrade", "S1 risikoJeTrade", "S2 risikoJeTrade"])
        for v in verstoesse {
            let amTag = Regelpruefung.jeTradeGeprueft(trades, am: v.tag, zeitzone: zone)
            #expect(amTag.map(\.id).contains(v.trade), "\(v.trade) in \(zone.identifier)")
        }
        let tage = Set(Regelpruefung.tagesstaende(trades, regeln: regeln, zeitzone: zone).map(\.tag))
        let genannt = tage.flatMap { Regelpruefung.jeTradeGeprueft(trades, am: $0, zeitzone: zone).map(\.id) }
        #expect(genannt.sorted() == ["P2", "S1", "S2"])
    }
}
