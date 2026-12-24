import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Die Datei, die die App für die Erweiterung schreibt, und was davon zu einem Zeitpunkt gilt.

/// Marktbild aus Kerzen, die letzte `alter` Kalendertage vor dem Handelstag; `nil`: ohne Tag der letzten Kerze.
private func ausKerzen(klasse: Wertklasse = .index, quelle: Niveauquelle = .kerzen, alter: Int?) -> Marktbild {
    var bild = Ablage.bild(klasse: klasse)
    bild.quelle = quelle
    bild.kerzenBis = alter.map { tage in
        let weltzeit = TimeZone(secondsFromGMT: 0)!
        let beginn = H.handelstag.beginn(in: weltzeit)
        return Journaltag(beginn.addingTimeInterval(TimeInterval(-86_400 * tage)), zeitzone: weltzeit)
    }
    return bild
}

private func sicht(_ bild: Marktbild, um jetzt: Date = H.zeit(8, 30)) -> Marktbilddatei.Sicht {
    Ablage.marktbild([bild]).sicht(jetzt: jetzt)
}

@Test func probemeldungSagtObIdeenNochAlsProbeGelten() {
    // Wie `Probeurteil.nochNichtBewertet` (Doc 74 P10): Der Zusatz "Probe, noch nicht bewertet" entfällt erst mit
    // einem Urteil, und nur "gekippt" sperrt die Annahme.
    let erwartet: [Ideenbilanz.Probestand: (zusatz: Bool, nimmtAn: Bool)] = [
        .laeuft: (true, true), .nichtAuswertbar: (true, true), .bestanden: (false, true), .gekippt: (false, false)
    ]
    #expect(erwartet.count == Ideenbilanz.Probestand.allCases.count)
    for stand in Ideenbilanz.Probestand.allCases {
        let meldung = Probemeldung(stand: stand, ausgeloest: 10, zielAusgeloest: 50)
        #expect(meldung.nochNichtBewertet == erwartet[stand]?.zusatz)
        #expect(meldung.nimmtIdeenAn == erwartet[stand]?.nimmtAn)
        let urteil = Ideenbilanz.Probeurteil(stand: stand, ausgeloest: 10, erwartungswert: nil, konfidenz: .offen,
                                             wartetAuf: 0)
        #expect(Probemeldung(urteil).nochNichtBewertet == urteil.nochNichtBewertet)
    }
    // Aus dem Urteil der Bilanz: Ziel der Probe und Erwartungswert auf vier Stellen.
    let urteil = Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 12, erwartungswert: H.d("0.123456"),
                                         konfidenz: .offen, wartetAuf: 0)
    #expect(Probemeldung(urteil) == Probemeldung(stand: .laeuft, ausgeloest: 12, zielAusgeloest: 50,
                                                 erwartungswert: H.d("0.1235")))
}

@Test func marktbilddateiKommtGenauZurueck() throws {
    let index = Ablage.bild(letzterKurs: 1003, letzterKursUm: H.zeit(8, 20))
    let krypto = Ablage.bild(symbol: "TESTCOIN/EUR", klasse: .krypto, eroeffnung: nil)
    let probe = Probemeldung(stand: .laeuft, ausgeloest: 12, zielAusgeloest: 50, erwartungswert: H.d("0.25"))
    let datei = Marktbilddatei(geschrieben: H.zeit(8, 25), werte: [index, krypto],
                               termine: [Ideentermin(zeit: H.zeit(14, 30), titel: "TESTDATEN")], probe: probe)
    let daten = try datei.daten()
    let text = try H.text(daten)
    #expect(text.contains("TESTCOIN/EUR"))
    #expect(!text.contains("\\/"))
    #expect(try Marktbilddatei.lies(daten) == datei)
    #expect(Marktbilddatei.dateiname == "trading-buddy-marktbild.json")
    // Eröffnung und Zeitpunkt des letzten Kurses stehen als Weltzeit im Marktbild; fehlen sie, fehlt das Feld.
    let mit = try H.json(index)
    #expect(mit.contains(#""eroeffnung":"2026-12-28T08:00:00Z""#))
    #expect(mit.contains(#""letzterKurs":"1003","letzterKursUm":"2026-12-28T07:20:00Z""#))
    let ohne = try H.json(krypto)
    #expect(!ohne.contains("eroeffnung"))
    #expect(!ohne.contains("letzterKurs"))
}

@Test func marktbilddateiStehtMitSchalterUndProbeInDerDatei() throws {
    let probe = Probemeldung(stand: .laeuft, ausgeloest: 3, zielAusgeloest: 50, erwartungswert: H.d("0.123456"))
    let datei = Marktbilddatei(geschrieben: H.zeit(8), werte: [], probe: probe)
    let erwartet = #"{"eingeschaltet":true,"format":1,"geschrieben":"2026-12-28T07:00:00Z","#
        + #""probe":{"ausgeloest":3,"erwartungswert":"0.1235","stand":"laeuft","zielAusgeloest":50},"#
        + #""termine":[],"werte":[]}"#
    #expect(try H.json(datei) == erwartet)
    // Ohne ausgelöste Idee gibt es keinen Erwartungswert; das Feld fehlt dann.
    let leer = Probemeldung(stand: .laeuft, ausgeloest: 0, zielAusgeloest: 50)
    let json = try H.json(leer)
    #expect(json == #"{"ausgeloest":0,"stand":"laeuft","zielAusgeloest":50}"#)
    #expect(try JSONDecoder().decode(Probemeldung.self, from: Data(json.utf8)) == leer)
}

@Test func marktbilddateiOhneSchalterIstNichtLesbar() throws {
    let ohneListen = #"{"eingeschaltet":false,"format":1,"geschrieben":"2026-12-28T07:00:00Z","werte":[]}"#
    let datei = try Marktbilddatei.lies(Data(ohneListen.utf8))
    #expect(datei == Marktbilddatei(geschrieben: H.zeit(8), eingeschaltet: false, werte: []))
    #expect(datei.termine.isEmpty)
    #expect(datei.probe == nil)
    // Der Schalter muss dastehen: Fehlte er, gälte eine halbe Datei als eingeschaltet.
    let ohneSchalter = #"{"format":1,"geschrieben":"2026-12-28T07:00:00Z","werte":[]}"#
    #expect(throws: DecodingError.self) { try Marktbilddatei.lies(Data(ohneSchalter.utf8)) }
    #expect(throws: DecodingError.self) { try Marktbilddatei.lies(Data("{}".utf8)) }
    // Ein neueres Format wird nicht geraten, auch wenn die Felder zufällig passen.
    let neuer = #"{"eingeschaltet":true,"format":2,"geschrieben":"2026-12-28T07:00:00Z","werte":[],"mehr":1}"#
    #expect(throws: Marktbilddatei.Dateifehler.neueresFormat(2)) { try Marktbilddatei.lies(Data(neuer.utf8)) }
    #expect(Marktbilddatei.Dateifehler.neueresFormat(2).errorDescription
        == "Die Datei mit dem Marktbild hat das Format 2. Diese Fassung liest bis Format 1.")
}

@Test func marktbildVonGesternZaehltNicht() throws {
    let datei = Ablage.marktbild()
    let abends = datei.sicht(jetzt: H.zeit(23, 59, 59))
    #expect(abends.brauchbar == datei.werte)
    #expect(abends.maengel.isEmpty)
    #expect(abends.marktbilder == ["TESTINDEX": Ablage.bild()])
    // Mit dem Tageswechsel in deutscher Zeit ist der Handelstag vorbei.
    let mitternacht = datei.sicht(jetzt: H.am(2026, 12, 29, 0))
    #expect(mitternacht.brauchbar.isEmpty)
    #expect(mitternacht.marktbilder.isEmpty)
    #expect(mitternacht.maengel == [.init(symbol: "TESTINDEX", handelstag: H.handelstag,
                                          mangel: .handelstagVorbei(heute: H.tag(2026, 12, 29)))])
    // Der Tag wechselt in der Zone der Prüfung, nicht in der des Rechners.
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    #expect(datei.sicht(jetzt: H.am(2026, 12, 29, 0), zeitzone: newYork).brauchbar == datei.werte)
    // Ein Marktbild für morgen gilt heute schon: So schreibt der Abendlauf Ideen für den Folgetag.
    #expect(datei.sicht(jetzt: H.am(2026, 12, 27, 22, 15)).brauchbar == datei.werte)
}

@Test func marktbildAusAltenKerzenZaehltNicht() {
    // Sonst 1 bis 5 Kalendertage vor dem Handelstag: 3 nach einem Wochenende, 5 nach Ostern.
    for alter in [1, 3, 5] {
        #expect(sicht(ausKerzen(alter: alter)).maengel.isEmpty)
        #expect(sicht(ausKerzen(alter: alter)).brauchbar.count == 1)
    }
    for alter in [-1, 0, 6, 30] {
        #expect(sicht(ausKerzen(alter: alter)).maengel.map(\.mangel) == [.kerzenVeraltet(tage: alter)])
        #expect(sicht(ausKerzen(alter: alter)).brauchbar.isEmpty)
    }
    // Ohne den Tag der letzten Kerze lässt sich das Alter nicht prüfen.
    #expect(sicht(ausKerzen(alter: nil)).maengel.map(\.mangel) == [.kerzenVeraltet(tage: nil)])
    // Kerzen eines anderen Werts zählen wie eigene.
    #expect(sicht(ausKerzen(quelle: .naeherung, alter: 5)).maengel.isEmpty)
    #expect(sicht(ausKerzen(quelle: .naeherung, alter: 6)).maengel.map(\.mangel) == [.kerzenVeraltet(tage: 6)])
    // Krypto handelt jeden Tag: höchstens 2.
    #expect(sicht(ausKerzen(klasse: .krypto, alter: 1)).maengel.isEmpty)
    #expect(sicht(ausKerzen(klasse: .krypto, alter: 2)).maengel.isEmpty)
    #expect(sicht(ausKerzen(klasse: .krypto, alter: 3)).maengel.map(\.mangel) == [.kerzenVeraltet(tage: 3)])
    #expect(Marktbilddatei.hoechstesKerzenalter(.krypto) == 2)
    for klasse in Wertklasse.allCases where klasse != .krypto {
        #expect(Marktbilddatei.hoechstesKerzenalter(klasse) == 5)
    }
    // Niveaus von Hand hängen nicht am Alter der Kerzen.
    var hand = ausKerzen(quelle: .hand, alter: 40)
    #expect(sicht(hand).maengel.isEmpty)
    hand.kerzenBis = nil
    #expect(sicht(hand).brauchbar == [hand])
}

@Test func doppelterUndLeererWertInDerMarktbildDatei() {
    var zweiter = Ablage.bild()
    zweiter.vortagSchluss = 1001
    let werte = [Ablage.bild(symbol: " TESTINDEX "), Ablage.bild(symbol: "  "), zweiter,
                 Ablage.bild(symbol: "TESTWERT")]
    let ergebnis = Ablage.marktbild(werte).sicht(jetzt: H.zeit(8, 30))
    // Der erste zählt, mit dem Namen ohne Rand; ein Eintrag ohne Namen fällt weg.
    #expect(ergebnis.brauchbar.map(\.symbol) == ["TESTINDEX", "TESTWERT"])
    #expect(ergebnis.brauchbar.first?.vortagSchluss == 1000)
    #expect(ergebnis.maengel == [.init(symbol: "TESTINDEX", handelstag: H.handelstag, mangel: .doppelt)])
    #expect(ergebnis.marktbilder["TESTINDEX"]?.vortagSchluss == 1000)
    #expect(Set(ergebnis.marktbilder.keys) == ["TESTINDEX", "TESTWERT"])
    // Auch ein erster Eintrag, der nicht mehr gilt, bleibt der erste: Der zweite rückt nicht nach.
    let gestern = Ablage.bild(handelstag: H.tag(2026, 12, 27))
    let nachgerueckt = Ablage.marktbild([gestern, Ablage.bild()]).sicht(jetzt: H.zeit(8, 30))
    #expect(nachgerueckt.brauchbar.isEmpty)
    #expect(nachgerueckt.maengel.map(\.mangel) == [.handelstagVorbei(heute: H.handelstag), .doppelt])
}

@Test func alterLetzterKursZaehltNicht() {
    func mitKurs(um zeitpunkt: Date?) -> Marktbilddatei.Sicht {
        sicht(Ablage.bild(letzterKurs: 1003, letzterKursUm: zeitpunkt), um: H.zeit(8, 30))
    }
    // Bis 30 Minuten alt zählt er, auch wenn die Uhr der Quelle bis 5 Minuten vorgeht.
    for zeitpunkt in [H.zeit(8, 30), H.zeit(8), H.zeit(8, 35)] {
        let frisch = mitKurs(um: zeitpunkt)
        #expect(frisch.brauchbar.first?.letzterKurs == 1003)
        #expect(frisch.brauchbar.first?.letzterKursUm == zeitpunkt)
        #expect(frisch.brauchbar.first?.bezugskurs == 1003)
        #expect(frisch.kursVerworfen.isEmpty)
    }
    // Eine Sekunde darüber, oder ohne Zeitpunkt: Das Marktbild bleibt, der Kurs nicht.
    let alte: [Date?] = [H.zeit(7, 59, 59), H.zeit(8, 35, 1), nil]
    for zeitpunkt in alte {
        let alt = mitKurs(um: zeitpunkt)
        #expect(alt.brauchbar.count == 1)
        #expect(alt.brauchbar.first?.letzterKurs == nil)
        #expect(alt.brauchbar.first?.letzterKursUm == nil)
        #expect(alt.brauchbar.first?.bezugskurs == 1000)
        #expect(alt.kursVerworfen == ["TESTINDEX"])
        #expect(alt.maengel.isEmpty)
    }
    #expect(sicht(Ablage.bild()).kursVerworfen.isEmpty)
    #expect(Marktbilddatei.hoechstesKursalter == 1800)
}

@Test func probemeldungAusDemUrteilDerBilanz() {
    let gekippt = Ideenbilanz.Probeurteil(stand: .gekippt, ausgeloest: 50, erwartungswert: H.d("-0.08765432"),
                                          konfidenz: .offen)
    let meldung = Probemeldung(gekippt)
    // Vier Stellen genügen für die Meldung; die Bilanz selbst rechnet die App.
    #expect(meldung == Probemeldung(stand: .gekippt, ausgeloest: 50, zielAusgeloest: 50,
                                    erwartungswert: H.d("-0.0877")))
    #expect(meldung.erwartungswert == H.d("-0.0877"))
    #expect(!meldung.nimmtIdeenAn)
    var probe = Ideenbilanz.Probe()
    probe.zielAusgeloest = 20
    let laeuft = Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 0, erwartungswert: nil, konfidenz: .offen)
    #expect(Probemeldung(laeuft, probe: probe) == Probemeldung(stand: .laeuft, ausgeloest: 0, zielAusgeloest: 20))
    for stand in Ideenbilanz.Probestand.allCases {
        #expect(Probemeldung(stand: stand, ausgeloest: 0, zielAusgeloest: 50).nimmtIdeenAn == (stand != .gekippt))
    }
}
