import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Achte ChatGPT-Prüfung vom 29.12.2026, Befunde an den Minutenkerzen. Alle Werte erfunden.
/// - I1: Eine Aktie behält in jeder Währung ihr Kürzel als Kerzenschlüssel. Ein Trade in Euro las die Dollar-Kerzen,
///   die für einen Dollar-Trade unter demselben Schlüssel geladen wurden. Jetzt merkt sich der Kerzenspeicher die
///   Währung des Abrufs, und ein Trade mit eigener Währung liest nur passende Kerzen; Bestand ohne Angabe bleibt
///   lesbar wie bisher.
/// - I6: Die Vorschau des MT4-Kursimports zählte Trades nach dem Symbol statt nach dem Kerzenschlüssel.
/// - I7: Der Hinweis im Export nannte unter „…/USD“ immer USDT, auch nach einem Abruf aus einem USDC-Paar.
/// - I15: Die Minutenautomatik merkte sich nur die Kennung; ein geänderter Hand-Trade blieb bis zum Neustart ohne
///   Abruf.
@Suite @MainActor struct RundeAchtKerzenAppTests {
    private typealias T = AppTestdaten

    private static let beginn = T.zeit(2026, 10, 15, 15, 0)
    /// Die Minute des Dollar-Trades: 100, 101, 99,50, 101.
    private static let dollarKerze = Zeitkerze(beginn: beginn, dauer: 60, open: 100, high: 101, low: T.d("99.50"),
                                               close: 101)

    /// A: Kauf 1 Stück „APPT“ zu 100 USD mit Stop 99, eine Minute später zu 101 verkauft: +1 USD, 1 R.
    private func r8DollarTrade() -> Trade {
        Trade(id: "TEST-R8-USD-0001", symbol: "APPT", side: .buy, lots: 1, openTime: Self.beginn,
              closeTime: Self.beginn.addingTimeInterval(60), openPrice: 100, closePrice: 101, stopLoss: 99,
              profit: 1, produktart: .aktie, waehrung: "USD")
    }

    /// B: dasselbe Kürzel in Euro. Kauf zu 80 mit Stop 79,20, verkauft zu 80,80: +0,80 EUR, 1 R.
    private func r8EuroTrade() -> Trade {
        Trade(id: "TEST-R8-EUR-0001", symbol: "APPT", side: .buy, lots: 1, openTime: Self.beginn,
              closeTime: Self.beginn.addingTimeInterval(60), openPrice: 80, closePrice: T.d("80.80"),
              stopLoss: T.d("79.20"), profit: T.d("0.80"), produktart: .aktie, waehrung: "EUR")
    }

    private func r8Kerze(nach sekunden: TimeInterval) -> Zeitkerze {
        Zeitkerze(beginn: Self.beginn.addingTimeInterval(sekunden), dauer: 60, open: 101, high: 102, low: 100,
                  close: 101)
    }

    private func r8Ordner() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("appt-zeitkerzen-r8-\(UUID().uuidString)", isDirectory: true)
    }

    // MARK: I1 Währung der Kerzen beim Lesen

    /// Der Fall der Prüfung: Unter „APPT“ liegt die Minute des Dollar-Trades, geladen in US-Dollar. Der Dollar-Trade
    /// liest sie, der Euro-Trade bekommt weder Analyse noch Chart noch Best-Exit. Vorher las er sie: MFE 21 statt
    /// 0,80 und jede Best-Exit-Stufe „Ziel zuerst“.
    @Test func r8I1EuroTradeLiestKeineDollarKerzenDesAnderenTrades() async throws {
        let ort = r8Ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let speicher = Zeitkerzenspeicher(ordner: ort)
        let d = Ausstiegsdienst(speicher: speicher)
        let a = r8DollarTrade()
        let b = r8EuroTrade()
        #expect(a.kerzenschluessel() == "APPT")
        #expect(b.kerzenschluessel() == "APPT")
        try await d.uebernimm([Self.dollarKerze], symbol: a.kerzenschluessel(), quelle: "Alpaca", waehrung: "USD")
        #expect(d.bestand.count == 1)
        #expect(d.bestand.first?.waehrungen == ["USD"])
        #expect(d.waehrungen("APPT") == ["USD"])

        let analysen = await d.analysen([a, b])
        let erwartet = Ausstiegsanalyse(trade: a, kerzen: [Self.dollarKerze], nachlauf: Ausstiegsdienst.nachlauf)
        #expect(analysen[a.id] != nil)
        #expect(analysen[a.id] == erwartet)
        #expect(analysen[b.id] == nil)
        let einzeln = await d.analyse(b)
        #expect(einzeln == nil)

        let chartA = await d.chartkerzen(a)
        #expect(chartA == [Self.dollarKerze])
        let chartB = await d.chartkerzen(b)
        #expect(chartB.isEmpty)
        #expect(d.hatKerzen(fuer: a))
        #expect(!d.hatKerzen(fuer: b))
        // Der Schlüssel selbst hat Kerzen; nur dieser Trade liest sie nicht.
        #expect(d.hatKerzen("APPT"))

        let bestA = ExportOrdner.bestExits([a], kontowaehrung: "USD", kurse: nil, speicher: speicher)
        #expect(bestA[a.id] != nil)
        #expect(bestA[a.id] == BestExit(trade: a, kerzen: [Self.dollarKerze]))
        let bestB = ExportOrdner.bestExits([b], kontowaehrung: "EUR", kurse: nil, speicher: speicher)
        #expect(bestB[b.id] == nil)
        let beide = ExportOrdner.bestExits([a, b], kontowaehrung: "EUR", kurse: nil, speicher: speicher)
        #expect(beide.keys.sorted() == [a.id])

        // Zum Vergleich die alte Rechnung mit der Dollar-Kerze am Euro-Trade.
        let alt = try #require(Ausstiegsanalyse(trade: b, kerzen: [Self.dollarKerze]))
        #expect(alt.mfe == 21)
    }

    /// Dateien, wie die App sie vor dieser Korrektur geschrieben hat (Format 1 ohne das Feld `waehrungen`), lesen
    /// sich weiter, und ohne Angabe gibt es nichts zu vergleichen: Beide Trades lesen wie bisher. Ein Import ohne
    /// Währung ändert daran nichts. Erst ein Abruf mit Währung legt sie für den Schlüssel fest; die alten Kerzen
    /// bleiben dabei liegen.
    @Test func r8I1AltbestandOhneWaehrungBleibtLesbar() async throws {
        let ort = r8Ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let symbolordner = ort.appendingPathComponent("APPT", isDirectory: true)
        try FileManager.default.createDirectory(at: symbolordner, withIntermediateDirectories: true)
        let kerze = #"{"beginn":"2026-10-15T15:00:00Z","dauer":60,"open":"100","high":"101","low":"99.5","close":"101"}"#
        let monat = #"{"format":1,"symbol":"APPT","monat":"2026-10","quellen":["Alpaca"],"kerzen":["# + kerze + "]}"
        try Data(monat.utf8).write(to: symbolordner.appendingPathComponent("2026-10.json"))
        let eintrag = #"{"symbol":"APPT","anzahl":1,"von":"2026-10-15T15:00:00Z","bis":"2026-10-15T15:01:00Z","#
            + #""kerzenDauer":60,"quellen":["Alpaca"]}"#
        let uebersicht = #"{"format":1,"symbole":["# + eintrag + "]}"
        try Data(uebersicht.utf8).write(to: ort.appendingPathComponent("bestand.json"))

        let speicher = Zeitkerzenspeicher(ordner: ort)
        let d = Ausstiegsdienst(speicher: speicher)
        await d.ladeBestand()
        #expect(d.bestand.count == 1)
        #expect(d.bestand.first?.anzahl == 1)
        #expect(d.bestand.first?.waehrungen == nil)
        #expect(speicher.kerzen(symbol: "APPT", monat: "2026-10") == [Self.dollarKerze])

        let a = r8DollarTrade()
        let b = r8EuroTrade()
        let vorher = await d.analysen([a, b])
        #expect(vorher[a.id] != nil)
        #expect(vorher[b.id] != nil)
        #expect(d.hatKerzen(fuer: b))
        let chart = await d.chartkerzen(b)
        #expect(chart == [Self.dollarKerze])
        let best = ExportOrdner.bestExits([b], kontowaehrung: "EUR", kurse: nil, speicher: speicher)
        #expect(best[b.id] != nil)

        // Import ohne Währung (MT4) in einer anderen Minute: weiter ohne Angabe, nichts geht verloren.
        try await d.uebernimm([r8Kerze(nach: 120)], symbol: "APPT", quelle: "MT4")
        #expect(d.bestand.first?.anzahl == 2)
        #expect(d.bestand.first?.waehrungen == nil)
        let nachImport = await d.analysen([a, b])
        #expect(nachImport[b.id] != nil)

        // Abruf mit Währung in einer dritten Minute: Die Währung gilt ab jetzt für den Schlüssel, die alten Kerzen
        // bleiben gespeichert.
        try await d.uebernimm([r8Kerze(nach: 300)], symbol: "APPT", quelle: "Alpaca", waehrung: "USD")
        #expect(d.bestand.first?.anzahl == 3)
        #expect(d.bestand.first?.waehrungen == ["USD"])
        #expect(speicher.kerzen(symbol: "APPT", monat: "2026-10").count == 3)
        let nachher = await d.analysen([a, b])
        #expect(nachher[a.id] != nil)
        #expect(nachher[b.id] == nil)

        // Die Angabe steht in den Dateien: Ein neuer Dienst liest sie wieder.
        let neu = Ausstiegsdienst(speicher: speicher)
        await neu.ladeBestand()
        #expect(neu.bestand.first?.waehrungen == ["USD"])
        #expect(!neu.hatKerzen(fuer: b))
        #expect(neu.hatKerzen(fuer: a))
    }

    /// Dieselbe Regel wie `kerzenPassen` beim Abruf: USDT und USDC gelten wie US-Dollar; ohne Währung am Trade oder
    /// ohne Angabe zu den Kerzen gibt es nichts zu vergleichen; zwei Währungen unter einem Schlüssel passen zu
    /// keinem Trade mit eigener Währung.
    @Test func r8I1KerzenLesbarNurInDerWaehrungDesTrades() {
        let euro = r8EuroTrade()
        let dollar = r8DollarTrade()
        #expect(euro.kerzenLesbar(["EUR"]))
        #expect(!euro.kerzenLesbar(["USD"]))
        #expect(euro.kerzenLesbar(nil))
        #expect(euro.kerzenLesbar([]))
        #expect(dollar.kerzenLesbar(["USD"]))
        #expect(dollar.kerzenLesbar(["USDT"]))
        #expect(dollar.kerzenLesbar(["usdc"]))
        #expect(dollar.kerzenLesbar(["USDT", "USDC"]))
        #expect(!dollar.kerzenLesbar(["EUR"]))
        #expect(!dollar.kerzenLesbar(["USD", "EUR"]))
        #expect(!euro.kerzenLesbar(["USD", "EUR"]))

        // Ein Ticket aus einem Auszug und ein Hand-Trade tragen keine Währung.
        var ticket = r8DollarTrade()
        ticket.waehrung = nil
        #expect(ticket.kerzenLesbar(["USD"]))
        #expect(ticket.kerzenLesbar(["EUR"]))
        #expect(ticket.kerzenLesbar(["USD", "EUR"]))

        // Nach dem Währungsangleich stehen die Kurse weiter in der Währung des Trades.
        var angeglichen = ticket
        angeglichen.kurswaehrung = "USD"
        #expect(angeglichen.kerzenLesbar(["USDT"]))
        #expect(!angeglichen.kerzenLesbar(["EUR"]))
    }

    /// Der Speicher führt die Währungen je Monatsdatei und zählt sie im Bestand je Schlüssel zusammen. Ersetzt ein
    /// Abruf alle Kerzen eines Monats, gilt nur noch seine Währung; bleibt eine alte Kerze stehen, bleiben beide.
    @Test func r8I1SpeicherFuehrtDieWaehrungenJeSchluessel() throws {
        let ort = r8Ordner()
        defer { try? FileManager.default.removeItem(at: ort) }
        let speicher = Zeitkerzenspeicher(ordner: ort)

        let erster = try speicher.speichere([Self.dollarKerze], symbol: "APPT", quelle: "Test", waehrung: "usdt")
        #expect(erster?.waehrungen == ["USDT"])

        // Derselbe Zeitraum noch einmal, jetzt in Euro: Die alte Kerze ist ersetzt, ihre Währung gilt nicht mehr.
        let euroKerze = Zeitkerze(beginn: Self.beginn, dauer: 60, open: 80, high: 81, low: 79, close: 80)
        let zweiter = try speicher.speichere([euroKerze], symbol: "APPT", quelle: "Test", waehrung: "EUR")
        #expect(zweiter?.anzahl == 1)
        #expect(zweiter?.waehrungen == ["EUR"])

        // Eine andere Minute in US-Dollar: Die Euro-Kerze bleibt stehen, der Schlüssel trägt beide Währungen.
        let dritter = try speicher.speichere([r8Kerze(nach: 300)], symbol: "APPT", quelle: "Test", waehrung: "USD")
        #expect(dritter?.anzahl == 2)
        #expect(dritter?.waehrungen == ["EUR", "USD"])
        #expect(!r8EuroTrade().kerzenLesbar(dritter?.waehrungen))
        #expect(!r8DollarTrade().kerzenLesbar(dritter?.waehrungen))

        // Ein zweiter Monat zählt im Bestand mit; die Übersicht auf der Platte trägt dasselbe.
        let november = Zeitkerze(beginn: T.zeit(2026, 11, 2, 15, 0), dauer: 60, open: 101, high: 102, low: 100,
                                 close: 101)
        let vierter = try speicher.speichere([november], symbol: "APPT", quelle: "Test", waehrung: "USDC")
        #expect(vierter?.anzahl == 3)
        #expect(vierter?.waehrungen == ["EUR", "USD", "USDC"])
        #expect(speicher.bestand().first?.waehrungen == ["EUR", "USD", "USDC"])

        // Ein anderer Schlüssel ohne Währung bleibt ohne Angabe.
        let ohne = try speicher.speichere([Self.dollarKerze], symbol: "appttest", quelle: "MT4")
        #expect(ohne?.waehrungen == nil)
        #expect(ExportOrdner.waehrungenJeSchluessel(speicher.bestand()) == ["APPT": ["EUR", "USD", "USDC"]])
    }

    // MARK: I6 Vorschau des MT4-Kursimports

    /// Ein Trade „BTC“ gegen USDT liest unter „BTC/USDT“. Die Vorschau zählt ihn unter diesem Schlüssel (vorher 0)
    /// und nicht unter „BTC“ (vorher 1), wo der Import Kerzen ablegen würde, die dieser Trade nie liest.
    @Test func r8I6VorschauZaehltNachDemKerzenschluessel() {
        let von = Self.beginn
        let bis = Self.beginn.addingTimeInterval(60)
        let usdt = Trade(id: "TEST-R8-BTC-0001", symbol: "BTC", side: .buy, lots: 1, openTime: von, closeTime: bis,
                         openPrice: 60_000, closePrice: 60_125, stopLoss: 59_875, profit: 125, produktart: .krypto,
                         waehrung: "USDT")
        #expect(usdt.kerzenschluessel(kontowaehrung: "EUR") == "BTC/USDT")
        let unterPaar = MT4Kursdatei.passendeTrades([usdt], schluessel: "BTC/USDT", kontowaehrung: "EUR",
                                                    von: von, bis: bis)
        #expect(unterPaar == 1)
        let unterSymbol = MT4Kursdatei.passendeTrades([usdt], schluessel: "BTC", kontowaehrung: "EUR",
                                                      von: von, bis: bis)
        #expect(unterSymbol == 0)

        // Kontrolle: Ein Ticket aus einem MetaTrader-Auszug trägt keine Währung, Schlüssel und Symbol sind gleich.
        let ticket = Trade(id: "TEST-R8-MT-0001", symbol: "btcusd", side: .buy, lots: 1, openTime: von,
                           closeTime: bis, openPrice: 60_000, closePrice: 60_125, profit: 125)
        let tickets = MT4Kursdatei.passendeTrades([ticket, usdt], schluessel: "btcusd", kontowaehrung: "USD",
                                                  von: von, bis: bis)
        #expect(tickets == 1)

        // Für einen Hand-Trade wählt die Kontowährung das Paar.
        let hand = Trade(id: "hand-test-r8-0001", symbol: "BTC", side: .buy, lots: 1, openTime: von, closeTime: bis,
                         openPrice: 60_000, closePrice: 60_125, profit: 125)
        #expect(MT4Kursdatei.passendeTrades([hand], schluessel: "BTC/USD", kontowaehrung: "USD", von: von, bis: bis) == 1)
        #expect(MT4Kursdatei.passendeTrades([hand], schluessel: "BTC", kontowaehrung: "USD", von: von, bis: bis) == 0)
        #expect(MT4Kursdatei.passendeTrades([hand], schluessel: "BTC", kontowaehrung: "EUR", von: von, bis: bis) == 1)

        // Wie bisher: ohne Uhrzeit oder außerhalb des Zeitraums der Datei zählt der Trade nicht.
        var ohneUhrzeit = usdt
        ohneUhrzeit.nurDatum = true
        #expect(MT4Kursdatei.passendeTrades([ohneUhrzeit], schluessel: "BTC/USDT", kontowaehrung: "EUR",
                                            von: von, bis: bis) == 0)
        let spaeter = bis.addingTimeInterval(3_600)
        #expect(MT4Kursdatei.passendeTrades([usdt], schluessel: "BTC/USDT", kontowaehrung: "EUR",
                                            von: spaeter, bis: spaeter.addingTimeInterval(60)) == 0)
    }

    // MARK: I7 Hinweis im Export

    /// Der Hinweis nennt die Währung der geladenen Kerzen: nach einem Abruf aus „BTCUSDC“ steht USDC, nicht USDT.
    /// Ohne Angabe (Kerzen aus der Zeit vor dem Feld) steht die allgemeine Fassung.
    @Test func r8I7HinweisNenntDieWaehrungDerGeladenenKerzen() {
        let usdc = ExportOrdner.kerzenhinweis(symbol: "BTC/USD", quelle: "Binance", waehrungen: ["USDC"])
        #expect(usdc == "Kurs in USDC statt USD (Binance führt kein USD).")
        let usdt = ExportOrdner.kerzenhinweis(symbol: "BTC/USD", quelle: "Binance", waehrungen: ["USDT"])
        #expect(usdt == "Kurs in USDT statt USD (Binance führt kein USD).")
        let ohne = ExportOrdner.kerzenhinweis(symbol: "BTC/USD", quelle: "Binance", waehrungen: [])
        #expect(ohne == "Kurs aus einem Stablecoin-Paar statt USD (Binance führt kein USD).")

        // Wie bisher: kein Satz für ein Paar gegen Euro oder USDT, der Geldkurs-Hinweis bei MetaTrader.
        #expect(ExportOrdner.kerzenhinweis(symbol: "BTC", quelle: "Binance", waehrungen: ["EUR"]) == nil)
        #expect(ExportOrdner.kerzenhinweis(symbol: "BTC/USDT", quelle: "Binance", waehrungen: ["USDT"]) == nil)
        #expect(ExportOrdner.kerzenhinweis(symbol: "APPT", quelle: "Alpaca", waehrungen: ["USD"]) == nil)
        let bid = "MetaTrader-Kurse des eigenen Brokers, Geldkurs (Bid); Abweichung um den Spread möglich."
        #expect(ExportOrdner.kerzenhinweis(symbol: "btcusd", quelle: "MT4", waehrungen: []) == bid)
        let gemischt = ExportOrdner.kerzenhinweis(symbol: "BTC/USD", quelle: "MT4, Binance", waehrungen: ["USDC"])
        #expect(gemischt == bid + " Kurs in USDC statt USD (Binance führt kein USD).")
    }

    /// Über den Export: Ein Trade ETH gegen US-Dollar liest unter „ETH/USD“. Die Kerzen kamen von Binance aus dem
    /// USDC-Paar; so steht es an seiner Ausstiegsanalyse in der Datei. Vorher stand dort immer „USDT“.
    @Test func r8I7ExportTraegtDenHinweisZumGeladenenPaar() throws {
        let journal = try Journal.imSpeicher()
        _ = try journal.importiereCSV(datei: Data(T.kraken().utf8), dateiname: "appt-kraken-r8.csv",
                                      kontonummer: "KR-TEST-0008", kontowaehrung: "EUR", zeitzone: T.berlin)
        let ersteDatei = try ExportOrdner.export(journal, zeitzone: T.berlin)
        let kontodaten = try #require(ersteDatei.konten.first)
        let trade = try #require(kontodaten.trades.first)
        let schluessel = trade.kerzenschluessel(kontowaehrung: kontodaten.waehrung)
        #expect(schluessel == "ETH/USD")
        let kerze = Zeitkerze(beginn: trade.openTime, dauer: 60, open: 3000, high: 3020, low: 2995, close: 3010)
        let analyse = try #require(Ausstiegsanalyse(trade: trade, kerzen: [kerze]))
        let konto = ExportOrdner.ausstiegskonto(kontodaten.broker, kontodaten.kontonummer)

        let datei = try ExportOrdner.export(journal, zeitzone: T.berlin, ausstieg: [konto: [trade.id: analyse]],
                                            kerzenquellen: [schluessel: "Binance"],
                                            kerzenwaehrungen: [schluessel: ["USDC"]])
        let eintrag = try #require(datei.konten.first?.ausstiegJeTrade[trade.id])
        #expect(eintrag.quelle == "Binance")
        #expect(eintrag.hinweis == "Kurs in USDC statt USD (Binance führt kein USD).")

        // Ohne Angabe zur Währung steht die allgemeine Fassung.
        let alt = try ExportOrdner.export(journal, zeitzone: T.berlin, ausstieg: [konto: [trade.id: analyse]],
                                          kerzenquellen: [schluessel: "Binance"])
        let alterEintrag = try #require(alt.konten.first?.ausstiegJeTrade[trade.id])
        #expect(alterEintrag.hinweis == "Kurs aus einem Stablecoin-Paar statt USD (Binance führt kein USD).")
    }

    // MARK: I15 Minutenautomatik und geänderter Hand-Trade

    private static let jetzt = T.zeit(2026, 10, 5, 12)

    private func r8HandTrade() -> Trade {
        Trade(id: "hand-test-r8-0002", symbol: "BTC", side: .buy, lots: 1, openTime: T.zeit(2026, 10, 4, 9),
              closeTime: T.zeit(2026, 10, 4, 10), openPrice: 100, closePrice: 110, profit: 10)
    }

    /// Ein Hand-Trade hat Kerzen und gilt als erledigt. Im selben Lauf der App bekommt er unter derselben Kennung
    /// ein anderes Symbol: Unter dem neuen Schlüssel liegt nichts, also braucht er einen Abruf. Vorher zählte nur
    /// die Kennung, und es kam keiner.
    @Test func r8I15GeaendertesSymbolBekommtEinenNeuenAbruf() async {
        let automatik = Minutenautomatik()
        var t = r8HandTrade()
        var gespeichert: Set<String> = [t.id]
        var abrufe: [[String]] = []

        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { fehlend in
            abrufe.append(fehlend.map(\.id))
        })
        #expect(abrufe.isEmpty)

        // Kontrolle: Der unveränderte Trade bleibt erledigt, auch wenn inzwischen nichts mehr gespeichert wäre.
        gespeichert = []
        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { fehlend in
            abrufe.append(fehlend.map(\.id))
        })
        #expect(abrufe.isEmpty)

        t.symbol = "ETH"
        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { fehlend in
            abrufe.append(fehlend.map(\.id))
            gespeichert.formUnion(fehlend.map(\.id))
        })
        #expect(abrufe == [[t.id]])

        // Nach dem Abruf ist der geänderte Trade erledigt.
        gespeichert = []
        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { fehlend in
            abrufe.append(fehlend.map(\.id))
        })
        #expect(abrufe == [[t.id]])
    }

    /// Dasselbe nach einer Korrektur der Zeiten: Das neue Fenster braucht einen eigenen Abruf.
    @Test func r8I15GeaenderteZeitBekommtEinenNeuenAbruf() async {
        let automatik = Minutenautomatik()
        var t = r8HandTrade()
        var gespeichert: Set<String> = [t.id]
        var abrufe = 0

        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { _ in
            abrufe += 1
        })
        #expect(abrufe == 0)

        gespeichert = []
        t.openTime = T.zeit(2026, 10, 3, 9)
        t.closeTime = T.zeit(2026, 10, 3, 10)
        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { fehlend in
            abrufe += 1
            gespeichert.formUnion(fehlend.map(\.id))
        })
        #expect(abrufe == 1)

        // Nur der Schluss rückt: wieder ein neues Fenster.
        gespeichert = []
        t.closeTime = T.zeit(2026, 10, 3, 11)
        await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, vorhandene: { _ in
            gespeichert
        }, lade: { _ in
            abrufe += 1
        })
        #expect(abrufe == 2)
    }

    /// Für einen Hand-Trade wählt die Kontowährung den Kerzenschlüssel („BTC“ im Dollar-Konto liegt unter
    /// „BTC/USD“). Gemerkt wird je Konto mit dessen Währung; derselbe Trade bleibt dort erledigt.
    @Test func r8I15MerktDenSchluesselMitDerKontowaehrung() async {
        let automatik = Minutenautomatik()
        let t = r8HandTrade()
        #expect(t.kerzenschluessel(kontowaehrung: "USD") == "BTC/USD")
        var abrufe = 0
        for _ in 1...2 {
            await automatik.rufeAb(kontoId: 1, trades: [t], jetzt: Self.jetzt, kontowaehrung: "USD", vorhandene: { _ in
                [t.id]
            }, lade: { _ in
                abrufe += 1
            })
        }
        #expect(abrufe == 0)
    }
}
