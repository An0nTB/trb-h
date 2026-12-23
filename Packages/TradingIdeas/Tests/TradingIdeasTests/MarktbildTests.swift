import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

/// 15 Tageskerzen um 100: wahre Spannen 12 × 10, einmal 20 (Lücke nach oben), einmal 28 (Lücke nach unten).
/// Summe der letzten 14 wahren Spannen 168, also ATR 12. Die letzte Kerze: Hoch 105, Tief 95, Schluss 100.
private func kerzenMitLuecken(vor: Journaltag = H.handelstag) -> [Kerze] {
    var werte = Array(repeating: (o: Decimal(100), h: Decimal(105), l: Decimal(95), c: Decimal(100)), count: 12)
    werte.append((o: 116, h: 120, l: 115, c: 118))
    werte.append((o: 99, h: 100, l: 90, c: 95))
    werte.append((o: 96, h: 105, l: 95, c: 100))
    return H.tageskerzen(werte, vor: vor)
}

/// Handeingabe: Hoch, Tief und Schluss des Vortags, für den Handelstag aller Tests.
private func eingabe(_ hoch: Decimal, _ tief: Decimal, _ schluss: Decimal, nachtHoch: Decimal? = nil,
                     nachtTief: Decimal? = nil, tag: Journaltag = H.handelstag) -> Handniveaus {
    Handniveaus(handelstag: tag, vortagHoch: hoch, vortagTief: tief, vortagSchluss: schluss, nachtHoch: nachtHoch,
                nachtTief: nachtTief)
}

@Test func marktbildNimmtDieLetzteAbgeschlosseneTageskerzeVorDemHandelstag() throws {
    var kerzen = H.tageskerzen([(o: 980, h: 995, l: 975, c: 990), (o: 990, h: 1010, l: 990, c: 1000)])
    // Der Handelstag selbst zählt nicht, auch nicht als abgeschlossene Kerze; laufende Kerzen nie.
    kerzen.append(Kerze(tag: H.handelstag, open: 1000, high: 1100, low: 900, close: 1050))
    kerzen.append(Kerze(tag: H.tag(2026, 12, 29), open: 1050, high: 1200, low: 1040, close: 1150, laufend: true))
    let bild = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                               tageskerzen: kerzen.reversed()))
    #expect(bild.quelle == .kerzen)
    #expect(bild.naeherung == nil)
    #expect(bild.kerzenBis == H.tag(2026, 12, 27))
    #expect(bild.alterDerKerzen == 1)
    #expect(bild.vortagHoch == 1010)
    #expect(bild.vortagTief == 990)
    #expect(bild.vortagSchluss == 1000)
    #expect(bild.pivot == Pivotniveaus(hoch: 1010, tief: 990, schluss: 1000))
    #expect([bild.pivot.pivot, bild.pivot.r1, bild.pivot.r2, bild.pivot.s1, bild.pivot.s2] == [1000, 1010, 1020, 990, 980])
    // Zu wenige Kerzen für ATR und Schnitte: Die Tagesspanne ist dann die Spanne des Vortags.
    #expect(bild.atr14 == nil)
    #expect(bild.schnitt20 == nil)
    #expect(bild.schnitt50 == nil)
    #expect(bild.tagesspanne == 20)
    #expect(bild.luecke == nil)
    #expect(bild.bezugskurs == 1000)
}

@Test func marktbildOhneBrauchbareKerzenUndOhneHandGibtEsNicht() {
    let nurHeuteUndLaufend = [Kerze(tag: H.handelstag, open: 1, high: 2, low: 1, close: 2),
                              Kerze(tag: H.tag(2026, 12, 27), open: 1, high: 2, low: 1, close: 2, laufend: true)]
    #expect(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                               tageskerzen: nurHeuteUndLaufend) == nil)
    #expect(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag, tageskerzen: []) == nil)
}

@Test func atrIstDasMittelDerWahrenSpanneUeber14TageUndBraucht15Kerzen() throws {
    let kerzen = kerzenMitLuecken()
    let bild = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                               tageskerzen: kerzen, letzterKurs: 103))
    #expect(bild.atr14 == 12)
    #expect(bild.tagesspanne == 12)
    #expect(bild.vortagHoch == 105)
    #expect(bild.vortagTief == 95)
    #expect(bild.luecke == 3)
    #expect(bild.bezugskurs == 103)
    let zuWenige = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                   tageskerzen: Array(kerzen.dropFirst())))
    #expect(zuWenige.atr14 == nil)
    #expect(zuWenige.tagesspanne == 10)
}

@Test func errechneteNiveausHabenZweiStellenMehrAlsDieKurse() throws {
    // Ganze Kurse: Pivot 3001 / 3 = 1000,333…, in der Datei 1000.33.
    let ganz = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                               tageskerzen: [], hand: eingabe(1010, 990, 1001)))
    #expect([ganz.pivot.pivot, ganz.pivot.r1, ganz.pivot.r2, ganz.pivot.s1, ganz.pivot.s2]
        == [H.d("1000.33"), H.d("1010.67"), H.d("1020.33"), H.d("990.67"), H.d("980.33")])
    #expect(try JSONDecoder().decode(Marktbild.self, from: Data(H.json(ganz).utf8)) == ganz)
    // Fünf Nachkommastellen (Devisen): sieben Stellen. Summe 3,24718, ein Drittel davon ist 1,0823933…
    let devisen = try #require(Marktbild.berechne(
        symbol: "TESTPAAR", klasse: .devisen, handelstag: H.handelstag, tageskerzen: [],
        hand: eingabe(H.d("1.08456"), H.d("1.08012"), H.d("1.0825"))))
    #expect(devisen.pivot.pivot == H.d("1.0823933"))
    // Tagesspanne aus Kerzen: 169 / 14 = 12,0714…, bei ganzen Kursen 12.07.
    var kerzen = kerzenMitLuecken()
    kerzen[14] = Kerze(tag: kerzen[14].tag, open: 96, high: 106, low: 95, close: 100)
    let ausKerzen = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                    tageskerzen: kerzen))
    #expect(ausKerzen.atr14 == H.d("12.07"))
    #expect(ausKerzen.pivot.pivot == H.d("100.33"))
    // Höchstens zehn Stellen, auch wenn ein Kurs mit Rechenresten ankommt.
    let reste = try #require(Marktbild.berechne(
        symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag, tageskerzen: [],
        hand: eingabe(H.d("105.26000213623047"), 95, 100)))
    #expect(Marktbild.nachkommastellen(reste.pivot.pivot) == 10)
    #expect([Decimal(1010), H.d("1010.25"), H.d("0.00001234")].map(Marktbild.nachkommastellen) == [0, 2, 8])
    // Ohne Angabe rundet der Baustein nicht.
    #expect(Pivotniveaus(hoch: 1010, tief: 990, schluss: 1001).pivot == Decimal(3001) / 3)
}

@Test func schnitteBrauchen20Und50Schlusskurse() throws {
    let werte = Array(repeating: (o: Decimal(100), h: Decimal(101), l: Decimal(99), c: Decimal(100)), count: 30)
        + Array(repeating: (o: Decimal(110), h: Decimal(111), l: Decimal(109), c: Decimal(110)), count: 20)
    let bild = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                               tageskerzen: H.tageskerzen(werte)))
    #expect(bild.schnitt20 == 110)
    #expect(bild.schnitt50 == 104)
    let ohneErste = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                    tageskerzen: H.tageskerzen(Array(werte.dropFirst()))))
    #expect(ohneErste.schnitt20 == 110)
    #expect(ohneErste.schnitt50 == nil)
}

@Test func handniveausHabenVorrangUndTagesspanneKommtAusPassendenKerzen() throws {
    let hand = eingabe(106, 96, 101, nachtHoch: 107, nachtTief: 99)
    let bild = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                               tageskerzen: kerzenMitLuecken(), naeherung: "TESTETF statt TESTINDEX",
                                               hand: hand, nacht: (hoch: 200, tief: 1)))
    #expect(bild.quelle == .hand)
    #expect([bild.vortagHoch, bild.vortagTief, bild.vortagSchluss] == [106, 96, 101])
    #expect(bild.nachtHoch == 107)
    #expect(bild.nachtTief == 99)
    // Die Kerzen stehen in denselben Kursen (Schluss 100 gegen 101): ATR und Stand der Kerzen bleiben.
    #expect(bild.atr14 == 12)
    #expect(bild.kerzenBis == H.tag(2026, 12, 27))
    #expect(bild.naeherung == "TESTETF statt TESTINDEX")
    // Die Nacht-Spanne kommt als Paar aus einer Quelle. Steht von Hand nur das Hoch da, bleibt das Tief leer und
    // kommt nicht aus den Kursen dazu; sonst stünden zwei Zahlen verschiedener Herkunft nebeneinander.
    let nurHoch = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                                  tageskerzen: [], hand: eingabe(106, 96, 101, nachtHoch: 107),
                                                  nacht: (hoch: 200, tief: 1)))
    #expect(nurHoch.nachtHoch == 107)
    #expect(nurHoch.nachtTief == nil)
    let nurTief = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                                  tageskerzen: [], hand: eingabe(106, 96, 101, nachtTief: 99),
                                                  nacht: (hoch: 200, tief: 1)))
    #expect(nurTief.nachtHoch == nil)
    #expect(nurTief.nachtTief == 99)
    // Ohne Nacht-Werte von Hand zählt die Spanne aus den Kursen.
    let ohneNacht = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                                    tageskerzen: [], hand: eingabe(106, 96, 101),
                                                    nacht: (hoch: 104, tief: 98)))
    #expect(ohneNacht.quelle == .hand)
    #expect(ohneNacht.nachtHoch == 104)
    #expect(ohneNacht.nachtTief == 98)
}

@Test func handniveausGeltenNurFuerIhrenHandelstag() throws {
    // Die Eingabe für den 28.12. gilt am 29.12. nicht mehr: Sonst überstimmte sie die Kerzen des neuen Tags.
    let gestern = eingabe(1010, 990, 1000, nachtHoch: 1012, nachtTief: 995)
    let morgen = H.tag(2026, 12, 29)
    let bild = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: morgen,
                                               tageskerzen: kerzenMitLuecken(vor: morgen), hand: gestern))
    #expect(bild.quelle == .kerzen)
    #expect([bild.vortagHoch, bild.vortagTief, bild.vortagSchluss] == [105, 95, 100])
    #expect(bild.nachtHoch == nil)
    #expect(bild.nachtTief == nil)
    #expect(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: morgen, tageskerzen: [],
                               hand: gestern) == nil)
    // Am eigenen Tag gilt sie. Eine Eingabe für einen späteren Tag gilt heute noch nicht.
    let heute = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                tageskerzen: [], hand: gestern))
    #expect(heute.quelle == .hand)
    #expect(heute.nachtHoch == 1012)
    #expect(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag, tageskerzen: [],
                               hand: eingabe(1010, 990, 1000, tag: morgen)) == nil)
    // In der Datei steht der Tag dabei.
    let json = try H.json(gestern)
    #expect(json == #"{"handelstag":"2026-12-28","nachtHoch":"1012","nachtTief":"995","vortagHoch":"1010","#
        + #""vortagSchluss":"1000","vortagTief":"990"}"#)
    #expect(try JSONDecoder().decode(Handniveaus.self, from: Data(json.utf8)) == gestern)
}

@Test func kerzenInAnderenKursenFliessenNebenDerHandeingabeNichtEin() throws {
    // Hand-Schluss 1000, Kerzen-Schluss 100: nicht derselbe Kursmaßstab. Ohne Schutz wäre die Tagesspanne 12 statt 20.
    let hand = eingabe(1010, 990, 1000)
    let bild = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                               tageskerzen: kerzenMitLuecken(), naeherung: "TESTETF statt TESTINDEX",
                                               hand: hand))
    #expect(bild.quelle == .hand)
    #expect(bild.atr14 == nil)
    #expect(bild.kerzenBis == nil)
    #expect(bild.naeherung == nil)
    #expect(bild.tagesspanne == 20)
    // Genau ein Fünftel Abstand gilt noch als derselbe Maßstab.
    let grenze = eingabe(130, 120, 125)
    let knapp = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                                tageskerzen: kerzenMitLuecken(), hand: grenze))
    #expect(knapp.atr14 == 12)
}

@Test func unstimmigeHandniveausZaehlenNicht() throws {
    let unstimmig = [eingabe(990, 1010, 1000), eingabe(1010, 990, 1011), eingabe(1010, 990, 989), eingabe(10, 0, 5),
                     eingabe(1010, 990, 1000, nachtHoch: 995, nachtTief: 1005),
                     eingabe(1010, 990, 1000, nachtHoch: 0), eingabe(1010, 990, 1000, nachtTief: 0)]
    for hand in unstimmig {
        #expect(!hand.istStimmig)
        let bild = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                   tageskerzen: kerzenMitLuecken(), hand: hand))
        #expect(bild.quelle == .kerzen)
        #expect(bild.vortagSchluss == 100)
        #expect(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag, tageskerzen: [],
                                   hand: hand) == nil)
    }
    let nurHand = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                                  tageskerzen: [], hand: eingabe(1010, 990, 1000)))
    #expect(nurHand.quelle == .hand)
    #expect(nurHand.kerzenBis == nil)
    #expect(nurHand.alterDerKerzen == nil)
    #expect(nurHand.tagesspanne == 20)
}

@Test func doppelteUndUnbrauchbareKerzenVerfaelschenDasMarktbildNicht() throws {
    var kerzen = kerzenMitLuecken()
    let letzterTag = H.tag(2026, 12, 27)
    // Derselbe Tag steht zweimal da: Es zählt die letzte Fassung der Liste, und die Zahl der Tage bleibt 15.
    kerzen.insert(Kerze(tag: letzterTag, open: 1, high: 500, low: 1, close: 400), at: 0)
    // Unbrauchbar: Tief null, Hoch unter Tief, Schluss null. Alle drei lägen nach dem letzten brauchbaren Tag.
    kerzen.append(Kerze(tag: letzterTag, open: 96, high: 105, low: 95, close: 100))
    let bild = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.tag(2027, 1, 4),
                                               tageskerzen: kerzen + [
                                                   Kerze(tag: H.tag(2026, 12, 28), open: 100, high: 105, low: 0, close: 100),
                                                   Kerze(tag: H.tag(2026, 12, 29), open: 100, high: 95, low: 105, close: 100),
                                                   Kerze(tag: H.tag(2026, 12, 30), open: 100, high: 105, low: 95, close: 0)],
                                               nacht: (hoch: 99, tief: 101), letzterKurs: 0))
    #expect(bild.kerzenBis == letzterTag)
    #expect([bild.vortagHoch, bild.vortagTief, bild.vortagSchluss] == [105, 95, 100])
    #expect(bild.atr14 == 12)
    // Eine verkehrte Nacht-Spanne und ein letzter Kurs von null bleiben weg.
    #expect(bild.nachtHoch == nil)
    #expect(bild.nachtTief == nil)
    #expect(bild.letzterKurs == nil)
    #expect(bild.bezugskurs == 100)
    let mitNacht = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                   tageskerzen: kerzenMitLuecken(), nacht: (hoch: 104, tief: 98)))
    #expect(mitNacht.nachtHoch == 104)
    #expect(mitNacht.nachtTief == 98)
    let nachtNull = try #require(Marktbild.berechne(symbol: "TESTWERT", klasse: .aktie, handelstag: H.handelstag,
                                                    tageskerzen: kerzenMitLuecken(), nacht: (hoch: 104, tief: 0)))
    #expect(nachtNull.nachtHoch == nil)
    #expect(nachtNull.nachtTief == nil)
}

@Test func naeherungUndAlterDerKerzenSindAmMarktbildZuSehen() throws {
    // Letzte Kerze am Donnerstag, 24.12.2026; der Handelstag ist Montag, der 28.12.2026.
    let bild = try #require(Marktbild.berechne(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag,
                                               tageskerzen: kerzenMitLuecken(vor: H.tag(2026, 12, 25)),
                                               naeherung: "TESTETF statt TESTINDEX"))
    #expect(bild.quelle == .naeherung)
    #expect(bild.naeherung == "TESTETF statt TESTINDEX")
    #expect(bild.kerzenBis == H.tag(2026, 12, 24))
    #expect(bild.alterDerKerzen == 4)
    // Kalendertage, auch über Monat, Jahr und Zeitumstellung; rückwärts negativ.
    #expect(H.tag(2026, 12, 31).tage(bis: H.tag(2027, 1, 1)) == 1)
    #expect(H.tag(2027, 2, 27).tage(bis: H.tag(2027, 3, 1)) == 2)
    #expect(H.tag(2027, 3, 27).tage(bis: H.tag(2027, 3, 29)) == 2)
    #expect(H.tag(2026, 10, 24).tage(bis: H.tag(2026, 10, 26)) == 2)
    #expect(H.handelstag.tage(bis: H.handelstag) == 0)
    #expect(H.handelstag.tage(bis: H.tag(2026, 12, 24)) == -4)
    #expect(H.tag(2026, 12, 28).tage(bis: H.tag(2027, 12, 28)) == 365)
    // 2028 ist ein Schaltjahr.
    #expect(H.tag(2028, 2, 28).tage(bis: H.tag(2028, 3, 1)) == 2)
    #expect(H.tag(2027, 12, 28).tage(bis: H.tag(2028, 12, 28)) == 366)
}

@Test func marktbildKommtAusJsonGenauZurueck() throws {
    let bild = try #require(Marktbild.berechne(symbol: "TESTCOIN/EUR", klasse: .krypto, handelstag: H.handelstag,
                                               tageskerzen: kerzenMitLuecken(), letzterKurs: H.d("100.25")))
    let json = try H.json(bild)
    #expect(json.contains(#""atr14":"12""#))
    #expect(json.contains(#""letzterKurs":"100.25""#))
    #expect(json.contains(#""handelstag":"2026-12-28""#))
    #expect(json.contains(#""quelle":"kerzen""#))
    #expect(json.contains(#""symbol":"TESTCOIN/EUR""#))
    #expect(!json.contains("schnitt20"))
    #expect(!json.contains("nachtHoch"))
    #expect(!json.contains("naeherung"))
    #expect(try JSONDecoder().decode(Marktbild.self, from: Data(json.utf8)) == bild)
}
