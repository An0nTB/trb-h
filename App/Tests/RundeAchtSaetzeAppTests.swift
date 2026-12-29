import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Achte ChatGPT-Prüfung vom 29.12.2026, Befund I11: Jede Leer-Meldung trennt „keine Trades“ von „Trades vorhanden,
/// aber ohne EZB-Kurs nicht in den Summen“. Betroffen waren Heatmap und Balken (Auswertung › Zeit), die Verteilung
/// (Risiko), der Tagesverlauf (Verhalten), die Planwirkung der Tagesseite und Seite 1 des PDF-Berichts. Die Texte
/// kommen aus Funktionen ohne Ansicht; geprüft wird, welcher Fall gilt und welche Zahl der Satz nennt, nicht der
/// übersetzte Wortlaut. Alle Werte erfunden.
@MainActor @Suite struct RundeAchtSaetzeAppTests {
    private typealias T = AppTestdaten

    private static let kurse = Referenzkurse(kurse: [T.tag(2026, 4, 2): ["USD": T.d("1.25")],
                                                     T.tag(2026, 4, 3): ["USD": T.d("1.25")]])

    /// EUR-Konto mit dem einen Kraken-Trade in US-Dollar (Verkauf am 03.04.2026); mit `kurs` hat er einen EZB-Kurs
    /// am Schlusstag, ohne steht er in keiner Summe.
    private func modell(kurs: Bool) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        if kurs { m.ezb.kurse = Self.kurse }
        _ = try m.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-runde8-saetze.csv",
                                kontonummer: "TEST-KR-0000", kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        return m
    }

    /// Satz einer Karte für den Zeitraum ohne Trades; ein Platzhalter, der Wortlaut ist hier ohne Belang.
    private let sonst = "Platzhalter: keine Trades"

    // MARK: Karten der Auswertung

    /// Die Leer-Meldung einer Karte wird nur dann zum Satz über die Kurslücke, wenn kein Trade in den Summen steht
    /// und Trades ohne Kurs im Zeitraum liegen. In jedem anderen Fall bleibt der Satz der Karte.
    @Test func r8I11LeerMeldungTrenntKurslueckeVonKeinenTrades() {
        let luecke = Auswertungsquelle.leerMeldung(sonst, inSummen: 0, ohneKurs: 1)
        #expect(luecke == Auswertungsquelle.ohneTradesInSummen)
        #expect(luecke != sonst)
        #expect(Auswertungsquelle.leerMeldung(sonst, inSummen: 0, ohneKurs: 3) == luecke)
        #expect(Auswertungsquelle.leerMeldung(sonst, inSummen: 0, ohneKurs: 0) == sonst)
        #expect(Auswertungsquelle.leerMeldung(sonst, inSummen: 2, ohneKurs: 1) == sonst)
        #expect(Auswertungsquelle.leerMeldung(sonst, inSummen: 2, ohneKurs: 0) == sonst)
    }

    /// Der Fall über das Modell: Der Zeitraum hat einen Trade, nach dem Angleich keinen. Heatmap, Verteilung in R und
    /// in Geld und die Tage des Tagesverlaufs sind leer; jede dieser Karten nimmt ihre Leer-Meldung aus
    /// `AppModell.leerMeldung` und nennt damit die Kurslücke. Vorher stand dort „Keine Trades …“.
    @Test func r8I11KartenDerAuswertungNennenDieKursluecke() throws {
        let m = try modell(kurs: false)
        #expect(m.trades.count == 1)
        #expect(m.angeglicheneTrades.isEmpty)
        #expect(m.waehrungsstand.ohneKurs == 1)
        let heatmap = Tiefenanalyse.heatmap(m.angeglicheneTrades, zeitzone: m.zeitzone)
        #expect(heatmap.zellen.isEmpty)
        #expect(Tiefenanalyse.rVerteilung(m.angeglicheneTrades).klassen.isEmpty)
        #expect(Tiefenanalyse.betragsverteilung(m.angeglicheneTrades).klassen.isEmpty)
        #expect(Tiefenanalyse.tradesJeTag(m.angeglicheneTrades, zeitzone: m.zeitzone).punkte.isEmpty)
        let meldung = m.leerMeldung(sonst)
        #expect(meldung == Auswertungsquelle.ohneTradesInSummen)
        #expect(meldung != sonst)
        #expect(m.fehler == nil)
    }

    /// Kontrolle: Mit einem EZB-Kurs steht der Trade in den Summen, und ein Konto ganz ohne Trades hat keine
    /// Kurslücke: In beiden Fällen bleibt der Satz der Karte, wie er ist.
    @Test func r8I11OhneKurslueckeBleibtDerSatzDerKarteKontrolle() throws {
        let mitKurs = try modell(kurs: true)
        #expect(mitKurs.angeglicheneTrades.count == 1)
        #expect(mitKurs.waehrungsstand.ohneKurs == 0)
        #expect(mitKurs.leerMeldung(sonst) == sonst)

        let leer = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: T.utc)
        #expect(leer.trades.isEmpty)
        #expect(leer.leerMeldung(sonst) == sonst)
    }

    // MARK: Planwirkung der Tagesseite

    /// Das Konto hat einen Trade, ihm fehlt der Kurs: Es gibt keine Planwirkung, und die Karte nennt die Kurslücke
    /// mit der Zahl der Trades. Vorher: „Noch keine Trades im gewählten Konto.“
    @Test func r8I11PlanwirkungNenntDieKursluecke() throws {
        let m = try modell(kurs: false)
        #expect(m.angleich.trades.isEmpty)
        #expect(m.angleich.ohneKurs.count == 1)
        let seite = TagModell(ablage: FluechtigeTagAblage(), zeitzone: T.utc, tag: T.tag(2026, 4, 3),
                              jetzt: T.zeit(2026, 4, 3, 12))
        let ohneWirkung: Bool = seite.planwirkung(m.angleich) == nil
        #expect(ohneWirkung)
        let ohneTrades = PlanwirkungKarte.leerText(ohneKurs: 0)
        let luecke = PlanwirkungKarte.leerText(ohneKurs: m.angleich.ohneKurs.count)
        #expect(luecke != ohneTrades)
        #expect(luecke.contains("1"))
        #expect(PlanwirkungKarte.leerText(ohneKurs: 3).contains("3"))
        #expect(PlanwirkungKarte.leerText(ohneKurs: 3) != luecke)
    }

    // MARK: PDF, Seite 1

    /// Monatsbericht April 2026: ein Trade geschlossen, keiner in den Kennzahlen. Seite 1 nennt die Kurslücke mit
    /// der Zahl und der Spanne. Vorher: „Kein Trade geschlossen in diesem Monat.“, der Hinweis stand erst auf Seite 3.
    @Test func r8I11BerichtSeiteEinsNenntDieKursluecke() throws {
        let m = try modell(kurs: false)
        let april = m.monatsbericht(T.zeit(2026, 4, 15), jetzt: T.zeit(2026, 5, 1))
        #expect(april.bericht.auswertung.trades.isEmpty)
        #expect(april.bericht.ohneKurs == 1)
        let spanne = april.kontext.inDerSpanne
        let luecke = BerichtUeberblick.leerText(ohneKurs: april.bericht.ohneKurs, inDerSpanne: spanne)
        let ohneTrades = BerichtUeberblick.leerText(ohneKurs: 0, inDerSpanne: spanne)
        #expect(luecke != ohneTrades)
        #expect(luecke.contains("1"))
        #expect(luecke.contains(spanne))
        #expect(ohneTrades.contains(spanne))
    }

    /// Kontrolle: Im März 2026 ist kein Trade geschlossen, auch keiner ohne Kurs: Der Bericht behält seinen Satz.
    /// Und mit einem EZB-Kurs steht der Trade im April in den Kennzahlen; dort gibt es keine Leer-Meldung.
    @Test func r8I11BerichtOhneKurslueckeBehaeltDenSatzKontrolle() throws {
        let m = try modell(kurs: false)
        let maerz = m.monatsbericht(T.zeit(2026, 3, 15), jetzt: T.zeit(2026, 5, 1))
        #expect(maerz.bericht.auswertung.trades.isEmpty)
        #expect(maerz.bericht.ohneKurs == 0)
        let spanne = maerz.kontext.inDerSpanne
        let satz = BerichtUeberblick.leerText(ohneKurs: maerz.bericht.ohneKurs, inDerSpanne: spanne)
        #expect(satz == BerichtUeberblick.leerText(ohneKurs: 0, inDerSpanne: spanne))

        let mitKurs = try modell(kurs: true)
        let april = mitKurs.monatsbericht(T.zeit(2026, 4, 15), jetzt: T.zeit(2026, 5, 1))
        #expect(april.bericht.auswertung.trades.count == 1)
        #expect(april.bericht.ohneKurs == 0)
    }
}
