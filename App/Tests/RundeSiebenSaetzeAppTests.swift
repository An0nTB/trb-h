import Foundation
import Testing
import TradingCore
import TradingQuotes
import TradingStore
@testable import Trading_Buddy

/// Siebte ChatGPT-Prüfung vom 28.12.2026, Befunde H16 bis H19, H21 und H23 bis H25: Sätze und Hinweise der Auswertung
/// stimmen mit ihren Zahlen. Die Texte kommen aus Funktionen ohne Ansicht; geprüft wird, welcher Fall gilt, ob ein
/// Hinweis dasteht und welche Zahl er nennt, nicht der übersetzte Wortlaut. Alle Werte erfunden.
@MainActor @Suite struct RundeSiebenSaetzeAppTests {
    private typealias T = AppTestdaten

    // MARK: H16 Offene Position mit Kurs, aber ohne Wert je Kurspunkt

    /// Ticket aus einem Auszug: Kauf zu 60.000, im Auszug bei `auszugskurs` mit `ergebnis`.
    private func ticket(auszugskurs: Decimal, ergebnis: Decimal) -> OpenPosition {
        OpenPosition(ticket: "TEST-1", rohzeile: [], side: .buy, lots: 1, symbol: "btcusd",
                     openTime: T.zeit(2026, 10, 15, 9), openPrice: 60_000, currentPrice: auszugskurs,
                     commission: 0, swap: 0, profit: ergebnis)
    }

    /// Offener Kauf aus einem Import: ein Stück zu 60.000 in `waehrung`.
    private func kauf(_ waehrung: String) -> Ausfuehrung {
        Ausfuehrung(id: "TEST-BTC-\(waehrung)", zeit: T.zeit(2026, 10, 15, 9), kennung: "BTC/\(waehrung)", name: "BTC",
                    seite: .buy, menge: 1, preis: 60_000, betrag: -60_000, waehrung: waehrung)
    }

    /// Lage einer Position mit Kurs, der bewerten darf.
    private func bewertet(_ ergebnis: OffeneBewertung.Ergebnis) -> Kursbewertung {
        Kursbewertung(wahl: .ohneQuelle("Test"), eintrag: nil, sperre: nil, ergebnis: ergebnis, umrechnung: nil)
    }

    /// Lage einer Position, deren Kurs auf eine andere Währung lautet: kein Ergebnis.
    private var gesperrt: Kursbewertung {
        Kursbewertung(wahl: .ohneQuelle("Test"), eintrag: nil,
                      sperre: .andereWaehrung(kurs: "EUR", position: "USDT"), ergebnis: nil, umrechnung: nil)
    }

    /// Der Auszugskurs steht auf dem Einstieg, das Auszugsergebnis ist 0: kein Wert je Kurspunkt, zum Kurs 62.000
    /// gibt es ein Ergebnis ohne Betrag. Die Zeile sagt das und nennt das Ergebnis rechts „laut Auszug“; die Fußzeile
    /// nennt den Wert je Kurspunkt als Grund. Vorher nannte sie die Währung, obwohl die einzige Position einen Kurs
    /// hatte.
    @Test func ticketOhneWertJePunktNenntDenGrundStattDerWaehrung() {
        let ergebnis = OffeneBewertung.bewerte(ticket(auszugskurs: 60_000, ergebnis: 0), kurs: 62_000)
        #expect(ergebnis.netto == nil)
        let lage = bewertet(ergebnis)
        #expect(Kurszeilentext.ohneWertJePunkt(lage))
        #expect(Kurszeilentext.summenluecke([lage], kontowaehrung: "USD") == .wertJePunkt)
        let hinweis = Kurszeilentext.summenhinweis([lage], kontowaehrung: "USD")
        #expect(hinweis != nil)
        let waehrungshinweis = Kurszeilentext.summenhinweis([gesperrt, bewertet(bewertung(kauf("USDT")))],
                                                            kontowaehrung: "USD")
        #expect(waehrungshinweis != nil)
        #expect(hinweis != waehrungshinweis)

        // Untertitel: beim Ticket der Grund und das Wort zum Ergebnis rechts, sonst (Schein von Hand) nur der Grund.
        let mitAuszug = Kurszeilentext.zusatzOhneWert(lage, lautAuszug: true)
        let ohneAuszug = Kurszeilentext.zusatzOhneWert(lage, lautAuszug: false)
        #expect(mitAuszug.count == 2)
        #expect(ohneAuszug.count == 1)
        #expect(mitAuszug.first == ohneAuszug.first)
    }

    private func bewertung(_ kauf: Ausfuehrung) -> OffeneBewertung.Ergebnis {
        OffeneBewertung.bewerte(kauf, kurs: 61_000)
    }

    /// Kontrolle: Fehlt einer Position der Kurs in ihrer Währung, oder lauten die Ergebnisse auf zwei Währungen,
    /// bleibt der Hinweis auf Kurs und Währung, auch neben einem Ticket ohne Wert je Kurspunkt.
    @Test func kurslueckeUndGemischteWaehrungBehaltenDenWaehrungshinweisKontrolle() {
        let inUSDT = bewertet(bewertung(kauf("USDT")))
        let inEuro = bewertet(bewertung(kauf("EUR")))
        let ohneWert = bewertet(OffeneBewertung.bewerte(ticket(auszugskurs: 60_000, ergebnis: 0), kurs: 62_000))
        #expect(Kurszeilentext.summenluecke([gesperrt, inUSDT], kontowaehrung: "USD") == .kurs)
        #expect(Kurszeilentext.summenluecke([inUSDT, inEuro], kontowaehrung: "USD") == .kurs)
        #expect(Kurszeilentext.summenluecke([gesperrt, ohneWert], kontowaehrung: "USD") == .kurs)
        #expect(!Kurszeilentext.ohneWertJePunkt(gesperrt))
        #expect(Kurszeilentext.zusatzOhneWert(gesperrt, lautAuszug: true).isEmpty)
    }

    /// Kontrolle: Ein Ticket mit Wert je Kurspunkt (1.000 Punkte im Auszug bei 900) ist bewertet: Die Summe steht da,
    /// kein Hinweis, kein Zusatz. Ohne ein einziges Ergebnis steht wie bisher auch kein Hinweis.
    @Test func bewertetePositionenBrauchenKeinenHinweisKontrolle() {
        let ergebnis = OffeneBewertung.bewerte(ticket(auszugskurs: 61_000, ergebnis: 900), kurs: 62_000)
        #expect(ergebnis.netto == 1800)
        let lage = bewertet(ergebnis)
        #expect(!Kurszeilentext.ohneWertJePunkt(lage))
        #expect(Kurszeilentext.zusatzOhneWert(lage, lautAuszug: true).isEmpty)
        #expect(Kurszeilentext.summenluecke([lage], kontowaehrung: "USD") == .keine)
        #expect(Kurszeilentext.summenhinweis([lage], kontowaehrung: "USD") == nil)
        #expect(Kurszeilentext.summenluecke([gesperrt], kontowaehrung: "USD") == .keine)
        #expect(Kurszeilentext.summenhinweis([], kontowaehrung: "USD") == nil)
    }

    // MARK: H17 bis H19 Best-Exit

    /// Kauf am 09.12.2026 um 10:00, eine Minute gehalten; mit `plan` trägt er ein geplantes Risiko von 10.
    private func trade(_ id: String, von: Decimal, nach: Decimal, stop: Decimal? = nil, plan: Bool = false) -> Trade {
        let roh = Trade(id: id, symbol: "BEISPIEL-\(id)", side: .buy, lots: 1, openTime: T.zeit(2026, 12, 9, 10),
                        closeTime: T.zeit(2026, 12, 9, 10, 1), openPrice: von, closePrice: nach, stopLoss: stop,
                        profit: nach - von)
        return plan ? roh.mitGeplantemRisiko(10) : roh
    }

    /// Best-Exit eines Trades mit einer Minutenkerze ab Einstieg: Eröffnung am Einstieg, Schluss am Ausstieg.
    private func bestExit(_ t: Trade, hoch: Decimal, tief: Decimal) -> BestExitAuswertung {
        let kerze = Zeitkerze(beginn: t.openTime, dauer: 60, open: t.openPrice, high: hoch, low: tief,
                              close: t.closePrice)
        return BestExitAuswertung(trades: [t], kerzenJeTrade: [t.id: [kerze]], gleicheWaehrung: true)
    }

    /// 100 auf 101 mit Plan 10: 0,10 R, der Abstand für 1 R sind 10 Punkte. Die Kerze 100/101/100/101 berührt weder
    /// Stop noch Ziel: Jede Stufe endet wie der tatsächliche Ausstieg, Differenz 0. Das ist Gleichstand, nicht
    /// „besser als jedes feste Ziel“; der Satz dazu ist ein eigener.
    @Test func gleichstandMitDemBestenZielIstEinEigenerFall() {
        let gleich = bestExit(trade("G", von: 100, nach: 101, plan: true), hoch: 101, tief: 100)
        #expect(gleich.anzahl == 1)
        let stufe = BestExitText.besteStufe(gleich)
        #expect(stufe?.differenzR == 0)
        #expect(BestExitText.vergleich(gleich) == .gleich)

        // Stop 95 in der Kerze berührt (Tief 94), Schluss bei 102: Jede Stufe endet bei −1 R, tatsächlich +0,40 R.
        let besser = bestExit(trade("B", von: 100, nach: 102, stop: 95), hoch: 103, tief: 94)
        #expect(BestExitText.vergleich(besser) == .weniger)
        // Stop 90, Hoch 125, Schluss bei 105: Das Ziel 2 R (120) war erreicht, tatsächlich +0,50 R.
        let mehr = bestExit(trade("M", von: 100, nach: 105, stop: 90), hoch: 125, tief: 100)
        #expect(BestExitText.vergleich(mehr) == .mehr)
        #expect(BestExitText.besteStufe(mehr)?.ziel == 2)

        let saetze = [BestExitText.satz(gleich), BestExitText.satz(besser), BestExitText.satz(mehr)]
        #expect(Set(saetze).count == 3)
        // Ohne ausgewerteten Trade gibt es keine beste Stufe.
        let leer = BestExitAuswertung([], gleicheWaehrung: true)
        #expect(BestExitText.vergleich(leer) == .ohneStufe)
    }

    /// H18: Stammt das R eines ausgewerteten Trades aus dem geplanten Risiko, nennt die Karte ihre Zahl in einer
    /// eigenen Zeile; mit Risiko aus einem Stop steht die Zeile nicht da.
    @Test func bestExitNenntTradesMitAngenommenemRisiko() throws {
        let angenommen = bestExit(trade("G", von: 100, nach: 101, plan: true), hoch: 101, tief: 100)
        #expect(angenommen.anzahlRisikoAngenommen == 1)
        let hinweis = try #require(BestExitText.angenommen(angenommen))
        #expect(hinweis.contains("1"))
        let zeilen = BestExitText.zaehlzeilen(angenommen)
        #expect(zeilen.count == 2)
        #expect(zeilen.last == hinweis)

        let mitStop = bestExit(trade("M", von: 100, nach: 105, stop: 90), hoch: 125, tief: 100)
        #expect(mitStop.anzahlRisikoAngenommen == 0)
        #expect(BestExitText.angenommen(mitStop) == nil)
        #expect(BestExitText.zaehlzeilen(mitStop).count == 1)
    }

    /// H19: 101 auf 101 mit Plan 10 und Minutenkerze. Es gibt ein Risiko und Kurse, aber keinen Kursabstand für
    /// 1 R: kein Trade ausgewertet, einer ohne Abstand. Die Zählzeilen stehen trotzdem da (Zahlen und der Satz zum
    /// Abstand), und der Text zu den Voraussetzungen entfällt, weil der Trade sie erfüllt.
    @Test func ohneAusgewertetenTradeStehenDieGruendeDa() {
        let ohneAbstand = bestExit(trade("Y", von: 101, nach: 101, plan: true), hoch: 102, tief: 100)
        #expect(ohneAbstand.anzahl == 0)
        #expect(ohneAbstand.ohneAbstand == 1)
        #expect(BestExitText.zaehlzeilen(ohneAbstand).count == 2)
        #expect(!BestExitText.zeigtVoraussetzungen(ohneAbstand))

        // Ohne Stop und ohne Plan fehlt das Risiko: eine Zählzeile, und der Weg zu den Voraussetzungen bleibt.
        let ohneRisiko = bestExit(trade("W", von: 100, nach: 103), hoch: 103, tief: 100)
        #expect(ohneRisiko.anzahl == 0)
        #expect(ohneRisiko.ohneRisiko == 1)
        #expect(BestExitText.zaehlzeilen(ohneRisiko).count == 1)
        #expect(BestExitText.zeigtVoraussetzungen(ohneRisiko))

        // Solange kein Ergebnis vorliegt und bei einer Auswahl ohne Trades: keine Zählzeile, die Voraussetzungen.
        #expect(BestExitText.zaehlzeilen(nil).isEmpty)
        #expect(BestExitText.zeigtVoraussetzungen(nil))
        let leer = BestExitAuswertung([], gleicheWaehrung: true)
        #expect(BestExitText.zaehlzeilen(leer).isEmpty)
        #expect(BestExitText.zeigtVoraussetzungen(leer))
    }

    // MARK: H21 Hinweis bei null Gruppen

    /// Null Gruppen sind nicht „nur eine“: Der Hinweis bei 0 ist ein anderer als bei 1, ab 2 steht keiner. Bei 0
    /// nennen beide Karten denselben Grund.
    @Test func nullGruppenBekommenIhrenEigenenHinweis() throws {
        let keine = try #require(Auswertungsquelle.aufschluesselungHinweis(gruppen: 0))
        let eine = try #require(Auswertungsquelle.aufschluesselungHinweis(gruppen: 1))
        #expect(keine != eine)
        #expect(Auswertungsquelle.aufschluesselungHinweis(gruppen: 2) == nil)

        let keinMonat = try #require(Auswertungsquelle.monateHinweis(monate: 0))
        let einMonat = try #require(Auswertungsquelle.monateHinweis(monate: 1))
        #expect(keinMonat != einMonat)
        #expect(einMonat != eine)
        #expect(Auswertungsquelle.monateHinweis(monate: 2) == nil)
        #expect(keinMonat == keine)
        #expect(keine == Auswertungsquelle.ohneTradesInSummen)
    }

    /// Der Fall dahinter über das Modell: ein Kraken-Trade in US-Dollar auf einem Euro-Konto ohne EZB-Kurs. Der
    /// Zeitraum hat einen Trade, nach dem Angleich keinen: null Gruppen und null Monate.
    @Test func tradeOhneKursErgibtNullGruppenUndNullMonate() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        _ = try m.importiereCSV(daten: Data(T.kraken().utf8), dateiname: "appt-kraken.csv", kontonummer: "KR-00001111",
                                kontoname: "Kraken", waehrung: "EUR", zeitzone: T.berlin)
        #expect(m.trades.count == 1)
        #expect(m.angeglicheneTrades.isEmpty)
        let gruppen = Kennzahlen.aufschluesseln(m.angeglicheneTrades, nach: .symbol, zeitzone: m.zeitzone)
        let monate = Tiefenanalyse.monate(m.angeglicheneTrades, zeitzone: m.zeitzone)
        #expect(gruppen.isEmpty)
        #expect(monate.isEmpty)
        let grund = Auswertungsquelle.ohneTradesInSummen
        let zurAufschluesselung = Auswertungsquelle.aufschluesselungHinweis(gruppen: gruppen.count)
        let zuDenMonaten = Auswertungsquelle.monateHinweis(monate: monate.count)
        #expect(zurAufschluesselung == grund)
        #expect(zuDenMonaten == grund)
        #expect(m.fehler == nil)
    }

    // MARK: H23 Basiswert, der wie die Gruppe ohne Setup heißt

    /// A heißt als Wert wörtlich wie die Gruppe ohne Setup und trägt das Setup „Day“ (+10), B ist der Wert X03 ohne
    /// Setup (−20). In der Karte „Setups und Basiswerte“ stehen beide Listen nebeneinander: Die Gruppe ohne Setup
    /// behält ihren Namen, der gleichnamige Wert steht in Anführungszeichen. Vorher hießen zwei Balken gleich.
    @Test func basiswertNamensOhneSetupStehtInAnfuehrungszeichen() {
        let ohne = Gruppenname.setup(Gruppenname.ohneSetup)
        #expect(Auswertungsquelle.basiswertName(ohne) == "„\(ohne)“")
        #expect(Auswertungsquelle.basiswertName(ohne.uppercased()) == "„\(ohne.uppercased())“")
        #expect(Auswertungsquelle.basiswertName("X03") == "X03")

        let a = trade("TEST-A", von: 100, nach: 110)
        var b = trade("TEST-B", von: 100, nach: 80)
        var mitNamen = a
        mitNamen.symbol = ohne
        b.symbol = "X03"
        let setups = ["TEST-A": "Day"]
        let nachSetup = Auswertungsquelle.gruppen([mitNamen, b],
                                                  schluessel: { setups[$0.id] ?? Gruppenname.ohneSetup },
                                                  name: { Gruppenname.text($0, .setup) })
        let nachWert = Auswertungsquelle.gruppen([mitNamen, b], schluessel: { $0.basiswert ?? $0.symbol },
                                                 name: { Auswertungsquelle.basiswertName($0) })
        let setupNamen: [String] = nachSetup.map(\.name)
        let wertNamen: [String] = nachWert.map(\.name)
        #expect(setupNamen == ["Day", ohne])
        #expect(wertNamen == ["„\(ohne)“", "X03"])
        #expect(Set(setupNamen).isDisjoint(with: wertNamen))
    }

    // MARK: H24 Grundlage des Erwartungswerts in R

    /// A trägt einen Stop auf dem Einstieg (kein Risiko, kein R), B einen Stop bei 90 (Risiko 10, +1 R). Zwei Trades
    /// haben einen Stop, einer ein R: Die Kachel nennt die 1 der Trades mit Risiko aus einem Stop, nicht die 2.
    @Test func rGrundlageZaehltTradesMitRisikoNichtMitStop() {
        let a = trade("TEST-A", von: 100, nach: 110, stop: 100)
        let b = trade("TEST-B", von: 100, nach: 110, stop: 90)
        #expect(a.stopLoss != nil)
        #expect(a.risk == nil)
        #expect(b.rMultiple == 1)
        let kennzahlen = Kennzahlen(trades: [a, b])
        #expect(kennzahlen.anzahlMitR == 1)
        #expect(kennzahlen.anzahlRAngenommen == 0)
        let text = kennzahlen.rGrundlage
        #expect(text.contains("1"))
        #expect(!text.contains("2"))
        // Der Wortlaut mit angenommenem R ist ein anderer und nennt beide Zahlen.
        var angenommen = kennzahlen
        angenommen.anzahlRAngenommen = 1
        #expect(angenommen.rGrundlage != text)
    }

    // MARK: H25 Challenge-Karte bei Kurslücke

    /// Fehlen Trades ohne EZB-Kurs im Saldo, sagt die Karte nicht mehr, ein gemeldeter Verstoß sei sicher: Der Satz
    /// ist dann ein anderer. Ohne Kurslücke bleibt der bisherige; der Handelstag der Firma steht in beiden.
    @Test func naeherungstextDerChallengeHaengtAnDerKursluecke() {
        let wechsel = "17:00 Europe/Athens"
        let ohneLuecke = ChallengeKarte.naeherungstext(ohneKurs: 0, tageswechsel: wechsel)
        let mitLuecke = ChallengeKarte.naeherungstext(ohneKurs: 1, tageswechsel: wechsel)
        #expect(ohneLuecke != mitLuecke)
        #expect(ohneLuecke.contains(wechsel))
        #expect(mitLuecke.contains(wechsel))
        #expect(ChallengeKarte.naeherungstext(ohneKurs: 3, tageswechsel: wechsel) == mitLuecke)
    }
}
