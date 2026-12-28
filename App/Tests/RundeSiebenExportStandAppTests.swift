import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Siebte ChatGPT-Prüfung vom 28.12.2026, H15: `ExportOrdner.schreibe` schrieb die Datei zuerst mit Ausstiegsanalyse
/// und Best-Exit des letzten Laufs und rechnete dann neu. Bis zum zweiten Schreiben stand ein Trade mit neuem Plan
/// neben dem Best-Exit zum alten. Jetzt lässt das erste Schreiben beides für jeden Trade weg, zu dem der letzte Lauf
/// nicht mehr passt (`ExportOrdner.ohneUeberholteAnalysen`). Alle Werte erfunden.
@Suite struct RundeSiebenExportStandAppTests {
    private typealias T = AppTestdaten

    private static let beginn = T.zeit(2026, 10, 15, 10, 0)
    /// Schlüssel des Kontos aus `datei(_:)`, unter dem der Stand des letzten Laufs seine Trades führt.
    private static let kontoschluessel = ExportOrdner.ausstiegskonto("Testbroker", "TEST-0001")

    /// Kauf zu 100, eine Stunde später zu 110 verkauft: +10. Mit Stop 95 sind das 2 R.
    private func trade(_ id: String, stop: Decimal? = 95, waehrung: String? = nil) -> Trade {
        Trade(id: id, symbol: "TESTWERT", side: .buy, lots: 1, openTime: Self.beginn,
              closeTime: Self.beginn.addingTimeInterval(3_600), openPrice: 100, closePrice: 110, stopLoss: stop,
              profit: 10, waehrung: waehrung)
    }

    /// Datei mit einem Konto in Euro, in der jeder Trade eine Ausstiegsanalyse trägt (und einen Best-Exit, wenn er
    /// ein Risiko hat), gerechnet aus einer Kerze zum Trade, wie er hier übergeben ist.
    private func datei(_ trades: [Trade]) throws -> JournalExport {
        let kerze = Zeitkerze(beginn: Self.beginn, dauer: 60, open: 100, high: 112, low: 99, close: 110)
        var eintraege: [JournalExport.Ausstieg] = []
        for t in trades {
            let analyse = try #require(Ausstiegsanalyse(trade: t, kerzen: [kerze]))
            eintraege.append(JournalExport.Ausstieg(analyse, bestExit: BestExit(trade: t, kerzen: [kerze])))
        }
        let kontodaten = JournalExport.Kontodaten(broker: "Testbroker", kontonummer: "TEST-0001", waehrung: "EUR",
                                                  trades: trades, ausstieg: eintraege)
        return JournalExport(konten: [kontodaten], zeitzone: T.berlin)
    }

    /// Erstes Schreiben von `daten`, wenn der letzte Lauf im Konto aus `datei(_:)` zu diesen Trades gerechnet hat.
    private func erstesSchreiben(_ daten: JournalExport, letzterLauf: [Trade], kerzenGleich: Bool = true,
                                 kurseGleich: Bool = true) -> JournalExport {
        ExportOrdner.ohneUeberholteAnalysen(daten, letzterLauf: [Self.kontoschluessel: letzterLauf],
                                            kerzenGleich: kerzenGleich, kurseGleich: kurseGleich)
    }

    /// IDs der Trades, die im ersten Konto der Datei eine Analyse tragen.
    private func mitAnalyse(_ daten: JournalExport) -> [String] {
        (daten.konten.first?.ausstieg ?? []).map(\.tradeID)
    }

    /// Der Fall der Prüfung über das Journal: Standard-Risiko 12 EUR, netto +48 EUR, also 4 R; der letzte Lauf hat
    /// dazu einen Best-Exit mit 4 R gerechnet. Nach dem Wechsel auf 24 EUR trägt der Trade 2 R. Das erste Schreiben
    /// lässt den Best-Exit zum alten Plan weg, statt 4 R neben 2 R zu stellen.
    @Test func neuerPlanStehtImErstenSchreibenNichtNebenAltemBestExit() throws {
        let journal = try Journal.imSpeicher()
        _ = try journal.importiereCSV(datei: Data(T.scalable.utf8), dateiname: "appt-scalable.csv",
                                      kontonummer: "DE0012345678", kontowaehrung: "EUR", zeitzone: T.berlin)
        let konto = try #require(try journal.konten().first)
        try journal.setzeStandardRisiko(T.d("12"), konto: konto)

        // Stand des letzten Laufs: die Trades der Datei und die Analysen dazu.
        let ersteDatei = try ExportOrdner.export(journal, zeitzone: T.berlin)
        let kontodaten = try #require(ersteDatei.konten.first)
        let alt = try #require(kontodaten.trades.first)
        #expect(alt.rMultiple == 4)
        let schluessel = ExportOrdner.ausstiegskonto(kontodaten.broker, kontodaten.kontonummer)
        let kerze = Zeitkerze(beginn: alt.openTime, dauer: 60, open: 50, high: 51, low: 49, close: 50)
        let analyse = try #require(Ausstiegsanalyse(trade: alt, kerzen: [kerze]))
        let best = try #require(BestExit(trade: alt, kerzen: [kerze]))
        #expect(best.tatsaechlichR == 4)
        let ausstieg = [schluessel: [alt.id: analyse]]
        let bestExit = [schluessel: [alt.id: best]]
        let letzterLauf = [schluessel: kontodaten.trades]

        // Solange sich nichts ändert, bleibt der Eintrag im ersten Schreiben.
        let unveraendert = try ExportOrdner.export(journal, zeitzone: T.berlin, ausstieg: ausstieg, bestExit: bestExit)
        let behalten = ExportOrdner.ohneUeberholteAnalysen(unveraendert, letzterLauf: letzterLauf, kerzenGleich: true,
                                                           kurseGleich: true)
        #expect(behalten == unveraendert)
        let behaltenerBestExit = behalten.konten.first?.ausstiegJeTrade[alt.id]?.bestExit
        #expect(behaltenerBestExit?.tatsaechlichR == 4)

        try journal.setzeStandardRisiko(T.d("24"), konto: konto)
        let voll = try ExportOrdner.export(journal, zeitzone: T.berlin, ausstieg: ausstieg, bestExit: bestExit)
        let neu = try #require(voll.konten.first?.trades.first)
        #expect(neu.id == alt.id)
        #expect(neu.rMultiple == 2)
        // Ohne den Abgleich stünde der Best-Exit zum alten Plan in der Datei.
        let alterBestExit = voll.konten.first?.ausstiegJeTrade[alt.id]?.bestExit
        #expect(alterBestExit?.tatsaechlichR == 4)

        let erstes = ExportOrdner.ohneUeberholteAnalysen(voll, letzterLauf: letzterLauf, kerzenGleich: true,
                                                         kurseGleich: true)
        #expect(mitAnalyse(erstes).isEmpty)
        #expect(erstes.konten.first?.ausstieg == nil)
        // Sonst ändert der Abgleich nichts an der Datei, und er meldet sich als Unterschied für das Nachtragen.
        #expect(erstes.konten.first?.trades == voll.konten.first?.trades)
        #expect(erstes != voll)

        // Zweites Schreiben: Der Lauf hat zum neuen Plan gerechnet, der Eintrag steht wieder da, jetzt mit 2 R.
        // Die Ausstiegsanalyse selbst hängt nicht am Plan und bleibt dieselbe.
        let neuerBest = try #require(BestExit(trade: neu, kerzen: [kerze]))
        let nachLauf = try ExportOrdner.export(journal, zeitzone: T.berlin, ausstieg: ausstieg,
                                               bestExit: [schluessel: [neu.id: neuerBest]])
        let zweites = ExportOrdner.ohneUeberholteAnalysen(nachLauf, letzterLauf: [schluessel: [neu]], kerzenGleich: true,
                                                          kurseGleich: true)
        let nachgetragen = zweites.konten.first?.ausstiegJeTrade[neu.id]?.bestExit
        #expect(nachgetragen?.tatsaechlichR == 2)
    }

    /// Nur der geänderte Trade verliert seinen Eintrag (hier: neuer Stop), der andere behält ihn; die Reihenfolge
    /// der Trades im letzten Lauf spielt keine Rolle.
    @Test func nurDerGeaenderteTradeVerliertSeineAnalyseImErstenSchreiben() throws {
        let a = trade("TEST-A")
        let b = trade("TEST-B")
        let voll = try datei([trade("TEST-A", stop: 90), b])
        #expect(mitAnalyse(voll) == ["TEST-A", "TEST-B"])

        let erstes = erstesSchreiben(voll, letzterLauf: [b, a])
        #expect(mitAnalyse(erstes) == ["TEST-B"])
        #expect(erstes.konten.first?.trades == voll.konten.first?.trades)

        // Derselbe Stand in anderer Reihenfolge: nichts fällt weg.
        let gleich = try datei([a, b])
        #expect(erstesSchreiben(gleich, letzterLauf: [b, a]) == gleich)
    }

    /// Ein Trade, den der letzte Lauf nicht kannte, und ein Konto, zu dem es keinen Lauf gab, tragen keine Analyse.
    @Test func ohnePassendenLaufBleibtKeineAnalyseImErstenSchreiben() throws {
        let a = trade("TEST-A")
        let voll = try datei([a, trade("TEST-NEU")])

        let nurBekannt = erstesSchreiben(voll, letzterLauf: [a])
        #expect(mitAnalyse(nurBekannt) == ["TEST-A"])

        let anderesKonto = ExportOrdner.ausstiegskonto("Testbroker", "TEST-0002")
        let fremd = ExportOrdner.ohneUeberholteAnalysen(voll, letzterLauf: [anderesKonto: [a]], kerzenGleich: true,
                                                        kurseGleich: true)
        #expect(fremd.konten.first?.ausstieg == nil)

        let ohneLauf = ExportOrdner.ohneUeberholteAnalysen(voll, letzterLauf: [:], kerzenGleich: true, kurseGleich: true)
        #expect(ohneLauf.konten.first?.ausstieg == nil)
    }

    /// Andere Kerzen als im letzten Lauf: Keine Analyse passt mehr sicher, auch nicht die unveränderter Trades.
    @Test func geaenderterKerzenstandLaesstImErstenSchreibenAlleAnalysenWeg() throws {
        let trades = [trade("TEST-A"), trade("TEST-B")]
        let voll = try datei(trades)
        #expect(erstesSchreiben(voll, letzterLauf: trades) == voll)

        let erstes = erstesSchreiben(voll, letzterLauf: trades, kerzenGleich: false)
        #expect(erstes.konten.first?.ausstieg == nil)
        #expect(erstes.konten.first?.trades == trades)
    }

    /// Andere EZB-Kurse treffen nur den Trade, dessen Best-Exit mit ihnen rechnet: fremde Währung und Risiko aus dem
    /// Plan statt aus einem Stop. Ein Trade in Kontowährung und einer mit Risiko aus dem Stop behalten ihre Analyse.
    @Test func neueKurseTreffenImErstenSchreibenNurFremdeWaehrungOhneStop() throws {
        let euroMitPlan = trade("TEST-EUR", stop: nil).mitGeplantemRisiko(10)
        let dollarMitStop = trade("TEST-USD-STOP", waehrung: "USD")
        let dollarMitPlan = trade("TEST-USD-PLAN", stop: nil, waehrung: "USD").mitGeplantemRisiko(10)
        #expect(dollarMitStop.stopRisiko == 5)
        #expect(dollarMitPlan.stopRisiko == nil)
        let trades = [euroMitPlan, dollarMitStop, dollarMitPlan]
        let voll = try datei(trades)
        #expect(mitAnalyse(voll) == ["TEST-EUR", "TEST-USD-PLAN", "TEST-USD-STOP"])

        let neueKurse = erstesSchreiben(voll, letzterLauf: trades, kurseGleich: false)
        #expect(mitAnalyse(neueKurse) == ["TEST-EUR", "TEST-USD-STOP"])
        #expect(erstesSchreiben(voll, letzterLauf: trades) == voll)
    }
}
