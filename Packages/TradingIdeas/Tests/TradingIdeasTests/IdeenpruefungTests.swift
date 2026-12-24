import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

/// Gründe, mit denen ein einzelner Vorschlag abgelehnt wird; leer heißt angenommen.
private func gruende(_ v: Ideenvorschlag, bild: Marktbild = H.bild(), jetzt: Date = H.zeit(8, 30),
                     termine: [Ideentermin] = [], bestand: [Handelsidee] = [],
                     grenzen: Ideenpruefung.Grenzen = Ideenpruefung.Grenzen()) -> [Ideenpruefung.Grund] {
    let ergebnis = Ideenpruefung.pruefe([v], bestand: bestand, vergebeneKennungen: [],
                                        marktbilder: [bild.symbol: bild], termine: termine, jetzt: jetzt,
                                        grenzen: grenzen)
    #expect(ergebnis.angenommen.count + ergebnis.abgelehnt.count == 1)
    return ergebnis.abgelehnt.first?.gruende ?? []
}

private func pruefe(_ vorschlaege: [Ideenvorschlag], bestand: [Handelsidee] = [],
                    bilder: [Marktbild] = [H.bild()], jetzt: Date = H.zeit(8, 30)) -> Ideenpruefung.Ergebnis {
    Ideenpruefung.pruefe(vorschlaege, bestand: bestand, vergebeneKennungen: [],
                         marktbilder: Dictionary(uniqueKeysWithValues: bilder.map { ($0.symbol, $0) }), jetzt: jetzt)
}

@Test func gueltigerVorschlagWirdZurIdeeMitHenrysStempeln() {
    // Kennung, Annahmezeit (nächste volle Sekunde), Horizont, Wertklasse und Schluss kommen von Henry.
    let ergebnis = pruefe([H.vorschlag()], jetzt: H.zeit(8, 30).addingTimeInterval(0.4))
    #expect(ergebnis.abgelehnt.isEmpty)
    #expect(ergebnis.angenommen == [H.idee(angenommen: H.zeit(8, 30, 1))])
    #expect(ergebnis.angenommen.first?.risiko == 5)
    #expect(ergebnis.angenommen.first?.chance == 10)
    #expect(ergebnis.angenommen.first?.chanceRisiko == 2)
}

@Test func fremderWertUndFalscherHandelstagWerdenAbgelehnt() {
    #expect(gruende(H.vorschlag(symbol: "ANDERERWERT")) == [.fremderWert])
    #expect(gruende(H.vorschlag(symbol: "ANDERERWERT", hinweis: "")) == [.fremderWert, .pflichtsatzFehlt])
    let morgen = H.vorschlag(handelstag: H.tag(2026, 12, 29), von: H.am(2026, 12, 29, 9), bis: H.am(2026, 12, 29, 12))
    #expect(gruende(morgen) == [.falscherHandelstag(marktbild: H.handelstag)])
    // Veralteter Export: Marktbild und Idee nennen gestern.
    #expect(gruende(H.vorschlag(), jetzt: H.am(2026, 12, 29, 8, 30))
        == [.handelstagVorbei(heute: H.tag(2026, 12, 29)), .zeitfensterVorbei])
}

@Test func pflichtsatzUndTexteMuessenDaSein() {
    #expect(gruende(H.vorschlag(hinweis: "")) == [.pflichtsatzFehlt])
    #expect(gruende(H.vorschlag(hinweis: "Keine Anlageberatung.")) == [.pflichtsatzFehlt])
    let mitRahmen = pruefe([H.vorschlag(hinweis: "Hinweis: \(Handelsidee.pflichtsatz) Danke.")])
    #expect(mitRahmen.angenommen.map(\.hinweis) == [Handelsidee.pflichtsatz])
    var ohneTexte = H.vorschlag()
    ohneTexte.begruendung = "  "
    ohneTexte.verfaelltWenn = ""
    #expect(gruende(ohneTexte) == [.begruendungFehlt, .verfallFehlt])
}

@Test func zeitfensterMussImHandelstagLiegenUndNochOffenSein() {
    #expect(gruende(H.vorschlag(von: H.zeit(12), bis: H.zeit(9))) == [.zeitfensterVerkehrt])
    #expect(gruende(H.vorschlag(von: H.zeit(9), bis: H.zeit(9))) == [.zeitfensterVerkehrt])
    #expect(gruende(H.vorschlag(von: H.am(2026, 12, 27, 23, 59, 59))) == [.zeitfensterVorHandelstag])
    #expect(gruende(H.vorschlag(von: H.zeit(0))).isEmpty)
    #expect(gruende(H.vorschlag(bis: H.zeit(22, 0, 1))) == [.zeitfensterNachSchluss(schluss: H.zeit(22))])
    #expect(gruende(H.vorschlag(bis: H.zeit(22))).isEmpty)
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(12, 30)) == [.zeitfensterVorbei])
    // Die Annahme zählt ab der nächsten vollen Sekunde: 11:59:59,5 ist 12:00:00, und dann ist das Fenster zu.
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(11, 59, 59).addingTimeInterval(0.5)) == [.zeitfensterVorbei])
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(11, 59, 59)).isEmpty)
    // Ein Fenster, das schon läuft, ist erlaubt; die Auflösung zählt erst ab der Annahme.
    #expect(pruefe([H.vorschlag()], jetzt: H.zeit(10)).angenommen.map(\.angenommen) == [H.zeit(10)])
}

@Test func kurseMuessenUeberNullUndAufDerRichtigenSeiteLiegen() {
    #expect(gruende(H.vorschlag(stop: 0)) == [.kursNichtPositiv(.stop)])
    #expect(gruende(H.vorschlag(ziel2: -1)) == [.kursNichtPositiv(.ziel2)])
    #expect(gruende(H.vorschlag(ausloeser: 0, stop: -1)) == [.kursNichtPositiv(.ausloeser), .kursNichtPositiv(.stop)])
    // Long: Stop unter dem Auslöser, Ziel darüber.
    #expect(gruende(H.vorschlag(stop: 1006)) == [.stopFalscheSeite])
    #expect(gruende(H.vorschlag(stop: 1005)) == [.stopFalscheSeite])
    #expect(gruende(H.vorschlag(ziel1: 1004)) == [.zielFalscheSeite])
    #expect(gruende(H.vorschlag(ziel1: 1005)) == [.zielFalscheSeite])
    #expect(gruende(H.vorschlag(stop: 1006, ziel1: 1004)) == [.stopFalscheSeite, .zielFalscheSeite])
    // Ohne Risiko über null gibt es kein Verhältnis von Chance zu Risiko, auch kein negatives.
    #expect(H.vorschlag().chanceRisiko == 2)
    #expect(H.vorschlag(stop: 1005).chanceRisiko == nil)
    #expect(H.vorschlag(stop: 1006).chanceRisiko == nil)
    #expect(H.idee(stop: 1006).chanceRisiko == nil)
    // Short: Stop über dem Auslöser, Ziel darunter.
    let short = H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    #expect(gruende(short).isEmpty)
    #expect(gruende(H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 990, ziel1: 985))
        == [.stopFalscheSeite])
    #expect(gruende(H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 996))
        == [.zielFalscheSeite])
    // Ziel 2 liegt hinter Ziel 1.
    #expect(gruende(H.vorschlag(ziel2: 1012)) == [.ziel2NichtHinterZiel1])
    #expect(gruende(H.vorschlag(ziel2: 1015)) == [.ziel2NichtHinterZiel1])
    #expect(gruende(H.vorschlag(ziel2: 1025)).isEmpty)
    #expect(gruende(H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985,
                                ziel2: 990)) == [.ziel2NichtHinterZiel1])
    #expect(gruende(H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985,
                                ziel2: 975)).isEmpty)
}

@Test func chanceZuRisikoMussMindestensAnderthalbSein() {
    // Risiko 5 (1005 gegen 1000). Ziel 1012: Chance 7, Verhältnis 1,4.
    #expect(gruende(H.vorschlag(ziel1: 1012)) == [.chanceRisikoZuKlein(H.d("1.4"))])
    #expect(gruende(H.vorschlag(ziel1: H.d("1012.5"))).isEmpty)
    // 1,498 erscheint als 1,49, nicht als 1,5: Die Meldung nennt nie die Grenze selbst.
    #expect(gruende(H.vorschlag(ziel1: H.d("1012.49"))) == [.chanceRisikoZuKlein(H.d("1.49"))])
    // Genau die Grenze, auch bei krummen Abständen: Risiko 0,7, Chance 1,05.
    #expect(gruende(H.vorschlag(stop: H.d("1004.3"), ziel1: H.d("1006.05"))).isEmpty)
    #expect(gruende(H.vorschlag(stop: H.d("1004.3"), ziel1: H.d("1006.04"))) == [.chanceRisikoZuKlein(H.d("1.48"))])
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.minChanceRisiko = 1
    #expect(gruende(H.vorschlag(ziel1: 1012), grenzen: grenzen).isEmpty)
}

@Test func stopHoechstensEineTagesspanneUndNiveausHoechstensZwei() {
    // Tagesspanne 20 (Vortag 1010 gegen 990), Bezugskurs 1000 (Vortagesschluss).
    #expect(gruende(H.vorschlag(stop: 984, ziel1: H.d("1036.5"))) == [.stopZuWeit(tagesspannen: H.d("1.05"))])
    #expect(gruende(H.vorschlag(stop: 985, ziel1: 1035)).isEmpty)
    #expect(gruende(H.vorschlag(ziel1: 1041)) == [.niveauZuWeit(.ziel1, tagesspannen: H.d("2.05"))])
    #expect(gruende(H.vorschlag(ziel1: 1040)).isEmpty)
    #expect(gruende(H.vorschlag(ziel2: 1050)) == [.niveauZuWeit(.ziel2, tagesspannen: H.d("2.5"))])
    let weitWeg = H.vorschlag(ausloeser: 1045, stop: 1040, ziel1: 1055)
    #expect(gruende(weitWeg) == [.niveauZuWeit(.ausloeser, tagesspannen: H.d("2.25")),
                                 .niveauZuWeit(.ziel1, tagesspannen: H.d("2.75"))])
    // Mit einem letzten Kurs misst die Prüfung von dort.
    #expect(gruende(weitWeg, bild: H.bild(letzterKurs: 1030)).isEmpty)
    // Die mittlere Tagesspanne (ATR) geht der Spanne des Vortags vor.
    #expect(gruende(H.vorschlag(), bild: H.bild(atr: 10)).isEmpty)
    #expect(gruende(H.vorschlag(ziel1: 1021), bild: H.bild(atr: 10)) == [.niveauZuWeit(.ziel1, tagesspannen: H.d("2.1"))])
    #expect(gruende(H.vorschlag(stop: 994, ziel1: 1025), bild: H.bild(atr: 10))
        == [.stopZuWeit(tagesspannen: H.d("1.1")), .niveauZuWeit(.ziel1, tagesspannen: H.d("2.5"))])
    // Knapp über der Grenze erscheint nie die Grenze selbst.
    #expect(gruende(H.vorschlag(ziel1: H.d("1040.01"))) == [.niveauZuWeit(.ziel1, tagesspannen: H.d("2.01"))])
    let ohneSpanne = Marktbild(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag, quelle: .hand,
                               vortagHoch: 1000, vortagTief: 1000, vortagSchluss: 1000)
    #expect(gruende(H.vorschlag(), bild: ohneSpanne) == [.keineTagesspanne])
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.maxStopInTagesspannen = 2
    grenzen.maxAbstandInTagesspannen = 3
    #expect(gruende(H.vorschlag(stop: 984, ziel1: 1041), grenzen: grenzen).isEmpty)
}

@Test func stopDarfNichtZuNahAmAusloeserLiegen() {
    // Tagesspanne 20: Der Stop braucht mindestens ein Fünfzigstel davon, also 0,4 Punkte Abstand. Bei 0,3 Punkten
    // Risiko wäre ein Punkt Kosten schon mehr als 3 R, und eine einzige solche Idee entschiede die Probe.
    #expect(Ideenpruefung.Grenzen().minStopInTagesspannen == H.d("0.02"))
    let zuNah = H.vorschlag(stop: H.d("1004.7"), ziel1: 1006)
    #expect(gruende(zuNah) == [.stopZuNah(mindestabstand: H.d("0.4"), grenzeInTagesspannen: H.d("0.02"))])
    // Genau der Mindestabstand ist erlaubt.
    #expect(gruende(H.vorschlag(stop: H.d("1004.6"), ziel1: 1006)).isEmpty)
    // Mit einer Tagesspanne von 10 (ATR) sind es 0,2 Punkte.
    #expect(gruende(zuNah, bild: H.bild(atr: 10)).isEmpty)
    #expect(gruende(H.vorschlag(stop: H.d("1004.81"), ziel1: 1006), bild: H.bild(atr: 10))
        == [.stopZuNah(mindestabstand: H.d("0.2"), grenzeInTagesspannen: H.d("0.02"))])
    // Short gespiegelt.
    let short = H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: H.d("995.3"), ziel1: 994)
    #expect(gruende(short) == [.stopZuNah(mindestabstand: H.d("0.4"), grenzeInTagesspannen: H.d("0.02"))])
    // Ein Stop auf der falschen Seite ist nur das, nicht zusätzlich "zu nah".
    #expect(gruende(H.vorschlag(stop: H.d("1005.1"))) == [.stopFalscheSeite])
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.minStopInTagesspannen = 0
    #expect(gruende(zuNah, grenzen: grenzen).isEmpty)
    grenzen.minStopInTagesspannen = H.d("0.5")
    #expect(gruende(H.vorschlag()).isEmpty)
    #expect(gruende(H.vorschlag(), grenzen: grenzen) == [.stopZuNah(mindestabstand: 10, grenzeInTagesspannen: H.d("0.5"))])
}

@Test func ausloeserDarfBeimLetztenKursNochNichtErreichtSein() {
    #expect(gruende(H.vorschlag(), bild: H.bild(letzterKurs: 1005)) == [.ausloeserSchonErreicht(letzterKurs: 1005)])
    #expect(gruende(H.vorschlag(), bild: H.bild(letzterKurs: 1006)) == [.ausloeserSchonErreicht(letzterKurs: 1006)])
    #expect(gruende(H.vorschlag(), bild: H.bild(letzterKurs: H.d("1004.5"))).isEmpty)
    // Rücklauf: Kauf, wenn der Kurs auf 995 fällt.
    let ruecklauf = H.vorschlag(bedingung: .faelltAuf, ausloeser: 995, stop: 990, ziel1: 1005)
    #expect(gruende(ruecklauf, bild: H.bild(letzterKurs: 994)) == [.ausloeserSchonErreicht(letzterKurs: 994)])
    #expect(gruende(ruecklauf, bild: H.bild(letzterKurs: 995)) == [.ausloeserSchonErreicht(letzterKurs: 995)])
    #expect(gruende(ruecklauf, bild: H.bild(letzterKurs: 996)).isEmpty)
    // Ohne letzten Kurs gibt es dafür kein Urteil: Der Vortagesschluss sagt nicht, wo der Kurs jetzt steht.
    #expect(gruende(H.vorschlag(ausloeser: 995, stop: 990, ziel1: 1005)).isEmpty)
}

@Test func wichtigerTerminImZeitfensterBrauchtDieKennzeichnung() {
    let termin = Ideentermin(zeit: H.zeit(10), titel: "Beispieltermin")
    #expect(gruende(H.vorschlag(), termine: [termin]) == [.terminImFenster(termin)])
    let gekennzeichnet = Ideenpruefung.pruefe([H.vorschlag(ueberTermin: true)], bestand: [], vergebeneKennungen: [],
                                              marktbilder: ["TESTINDEX": H.bild()], termine: [termin],
                                              jetzt: H.zeit(8, 30))
    #expect(gekennzeichnet.angenommen.map(\.ueberTermin) == [true])
    // Die Ränder des Fensters gehören dazu.
    for (zeit, imFenster) in [(H.zeit(9), true), (H.zeit(12), true), (H.zeit(8, 59, 59), false), (H.zeit(12, 0, 1), false)] {
        let amRand = Ideentermin(zeit: zeit, titel: "Rand")
        let erwartet: [Ideenpruefung.Grund] = imFenster ? [.terminImFenster(amRand)] : []
        #expect(gruende(H.vorschlag(), termine: [amRand]) == erwartet)
    }
    // Von mehreren Terminen nennt die Meldung den ersten.
    let spaeter = Ideentermin(zeit: H.zeit(11), titel: "Später")
    #expect(gruende(H.vorschlag(), termine: [spaeter, termin]) == [.terminImFenster(termin)])
    // Das Fenster zählt erst ab der Annahme: Ein Termin davor ist vorbei und kein Grund mehr.
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(10), termine: [termin]) == [.terminImFenster(termin)])
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(10).addingTimeInterval(0.4), termine: [termin]).isEmpty)
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(10, 30), termine: [termin]).isEmpty)
    #expect(gruende(H.vorschlag(), jetzt: H.zeit(10, 30), termine: [termin, spaeter]) == [.terminImFenster(spaeter)])
}

@Test func hoechstensZweiIdeenJeWertUndTag() {
    // Drei gültige Vorschläge: Auslöser 1005, 1006 und 1004 bei Stop 1000 und Ziel 1015.
    let drei = pruefe([H.vorschlag(), H.vorschlag(ausloeser: 1006), H.vorschlag(ausloeser: 1004)])
    #expect(drei.angenommen.map(\.id) == ["2026-12-28-TESTINDEX-1", "2026-12-28-TESTINDEX-2"])
    #expect(drei.angenommen.map(\.ausloeser) == [1005, 1006])
    #expect(drei.abgelehnt == [Ideenpruefung.Ablehnung(vorschlag: H.vorschlag(ausloeser: 1004),
                                                       gruende: [.zuVieleIdeen(erlaubt: 2)])])
    // Was schon angenommen ist, zählt mit; ein abgelehnter Vorschlag belegt keinen Platz.
    let mitBestand = pruefe([H.vorschlag(stop: 1006), H.vorschlag(ausloeser: 1006), H.vorschlag(ausloeser: 1004)],
                            bestand: [H.idee()])
    #expect(mitBestand.angenommen.map(\.id) == ["2026-12-28-TESTINDEX-2"])
    #expect(mitBestand.abgelehnt.map(\.gruende) == [[.stopFalscheSeite], [.zuVieleIdeen(erlaubt: 2)]])
    // Ein anderer Tag und ein anderer Wert zählen für sich.
    let gestern = [H.idee(id: "2026-12-27-TESTINDEX-1", handelstag: H.tag(2026, 12, 27)),
                   H.idee(id: "2026-12-27-TESTINDEX-2", handelstag: H.tag(2026, 12, 27))]
    let zweiWerte = pruefe([H.vorschlag(), H.vorschlag(symbol: "TESTWERT"), H.vorschlag(ausloeser: 1006),
                            H.vorschlag(symbol: "TESTWERT", ausloeser: 1006)],
                           bestand: gestern, bilder: [H.bild(), H.bild(symbol: "TESTWERT", klasse: .aktie)])
    #expect(zweiWerte.abgelehnt.isEmpty)
    #expect(zweiWerte.angenommen.map(\.id) == ["2026-12-28-TESTINDEX-1", "2026-12-28-TESTWERT-1",
                                               "2026-12-28-TESTINDEX-2", "2026-12-28-TESTWERT-2"])
    #expect(zweiWerte.angenommen.map(\.klasse) == [.index, .aktie, .index, .aktie])
    // Die Kennung ist die kleinste freie Nummer.
    #expect(pruefe([H.vorschlag()], bestand: [H.idee(id: "2026-12-28-TESTINDEX-2", ausloeser: 1006)]).angenommen.map(\.id)
        == ["2026-12-28-TESTINDEX-1"])
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.maxIdeenJeWertUndTag = 1
    #expect(gruende(H.vorschlag(ausloeser: 1006), bestand: [H.idee()], grenzen: grenzen) == [.zuVieleIdeen(erlaubt: 1)])
}

@Test func abgelehnterVorschlagNenntAlleGruende() {
    let vorschlag = H.vorschlag(bis: H.zeit(22, 30), stop: 1006, hinweis: "")
    #expect(gruende(vorschlag) == [.pflichtsatzFehlt, .zeitfensterNachSchluss(schluss: H.zeit(22)), .stopFalscheSeite])
}

@Test func horizontUndSchlussSetztHenry() throws {
    // Abendlauf am Vortag: Die Idee gilt für den nächsten Handelstag und trägt "Folgetag".
    let abend = try #require(pruefe([H.vorschlag()], jetzt: H.am(2026, 12, 27, 22, 15)).angenommen.first)
    #expect(abend.horizont == .folgetag)
    #expect(abend.id == "2026-12-28-TESTINDEX-1")
    #expect(abend.angenommen == H.am(2026, 12, 27, 22, 15))
    #expect(Zeittext.schreibe(abend.schluss) == "2026-12-28T21:00:00Z")
    // Sommerzeit: 22:00 deutscher Zeit ist dann 20:00 Weltzeit.
    let sommertag = H.tag(2027, 3, 29)
    let sommer = try #require(pruefe([H.vorschlag(handelstag: sommertag, von: H.am(2027, 3, 29, 9),
                                                  bis: H.am(2027, 3, 29, 12))],
                                     bilder: [H.bild(handelstag: sommertag)], jetzt: H.am(2027, 3, 29, 8, 30)).angenommen.first)
    #expect(sommer.horizont == .heute)
    #expect(Zeittext.schreibe(sommer.schluss) == "2027-03-29T20:00:00Z")
    #expect(Ideenpruefung.spaetesterSchluss(handelstag: sommertag, klasse: .aktie, angenommen: H.am(2027, 3, 29, 8, 30))
        == H.am(2027, 3, 29, 22))
    // Der Tag wechselt um Mitternacht deutscher Zeit, nicht in Weltzeit: 23:30 am Vortag ist noch "Folgetag",
    // 00:30 am Handelstag schon "heute".
    #expect(pruefe([H.vorschlag()], jetzt: H.am(2026, 12, 27, 23, 30)).angenommen.map(\.horizont) == [.folgetag])
    #expect(pruefe([H.vorschlag()], jetzt: H.zeit(0, 30)).angenommen.map(\.horizont) == [.heute])
    #expect(gruende(H.vorschlag(), jetzt: H.am(2026, 12, 29, 0, 30))
        == [.handelstagVorbei(heute: H.tag(2026, 12, 29)), .zeitfensterVorbei])
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.schlussStunde = 18
    #expect(gruende(H.vorschlag(bis: H.zeit(19)), grenzen: grenzen) == [.zeitfensterNachSchluss(schluss: H.zeit(18))])
}

@Test func kryptoVerfaellt24StundenNachDerAnnahme() throws {
    let bild = H.bild(symbol: "TESTCOIN/EUR", klasse: .krypto)
    let ueberNacht = H.vorschlag(symbol: "TESTCOIN/EUR", bis: H.am(2026, 12, 29, 8))
    let idee = try #require(pruefe([ueberNacht], bilder: [bild]).angenommen.first)
    #expect(idee.klasse == .krypto)
    #expect(idee.id == "2026-12-28-TESTCOIN/EUR-1")
    #expect(idee.schluss == H.am(2026, 12, 29, 8, 30))
    #expect(gruende(H.vorschlag(symbol: "TESTCOIN/EUR", bis: H.am(2026, 12, 29, 9)), bild: bild)
        == [.zeitfensterNachSchluss(schluss: H.am(2026, 12, 29, 8, 30))])
}

@Test func symbolUndTexteWerdenOhneRandUebernommen() {
    var vorschlag = H.vorschlag(symbol: " TESTINDEX\n")
    vorschlag.begruendung = "  Ausbruch über das Vortageshoch.\n"
    vorschlag.verfaelltWenn = "\tder Kurs unter 995 fällt "
    let ergebnis = pruefe([vorschlag])
    #expect(ergebnis.angenommen == [H.idee()])
    // Die Ablehnung nennt den Vorschlag so, wie er kam.
    let abgelehnt = pruefe([H.vorschlag(symbol: " TESTINDEX ", stop: 1006)]).abgelehnt
    #expect(abgelehnt.map(\.vorschlag.symbol) == [" TESTINDEX "])
}

@Test func spielraumNenntDieGrenzenDerPruefungInKurspunkten() throws {
    typealias Spielraum = Ideenpruefung.Spielraum
    // Tagesspanne 20, Bezug ist der Vortagesschluss 1000.
    #expect(Ideenpruefung.spielraum(H.bild())
        == Spielraum(kleinsterStop: H.d("0.4"), groessterStop: 20, tiefstesNiveau: 960, hoechstesNiveau: 1040))
    // Der letzte Kurs verschiebt den Bezug, die mittlere Tagesspanne ersetzt die Spanne des Vortags.
    #expect(Ideenpruefung.spielraum(H.bild(letzterKurs: 1004, atr: 30))
        == Spielraum(kleinsterStop: H.d("0.6"), groessterStop: 30, tiefstesNiveau: 944, hoechstesNiveau: 1064))
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.maxStopInTagesspannen = H.d("0.5")
    grenzen.minStopInTagesspannen = H.d("0.1")
    grenzen.maxAbstandInTagesspannen = 1
    #expect(Ideenpruefung.spielraum(H.bild(), grenzen: grenzen)
        == Spielraum(kleinsterStop: 2, groessterStop: 10, tiefstesNiveau: 980, hoechstesNiveau: 1020))
    // Ohne Tagesspanne gibt es keinen Spielraum.
    let flach = Marktbild(symbol: "TESTINDEX", klasse: .index, handelstag: H.handelstag, quelle: .hand,
                          vortagHoch: 1000, vortagTief: 1000, vortagSchluss: 1000)
    #expect(Ideenpruefung.spielraum(flach) == nil)
    #expect(gruende(H.vorschlag(), bild: flach) == [.keineTagesspanne])
    // Die Prüfung misst an denselben Zahlen: genau auf der Grenze angenommen, einen Schritt dahinter nicht.
    // Größter Stop 20 und höchstes Niveau 1040.
    #expect(gruende(H.vorschlag(ausloeser: 1010, stop: 990, ziel1: 1040)).isEmpty)
    #expect(gruende(H.vorschlag(ausloeser: 1010, stop: 990, ziel1: H.d("1040.01")))
        == [.niveauZuWeit(.ziel1, tagesspannen: H.d("2.01"))])
    #expect(gruende(H.vorschlag(ausloeser: 1009, stop: H.d("988.99"), ziel1: 1040))
        == [.stopZuWeit(tagesspannen: H.d("1.01"))])
    // Kleinster Stop 0.4.
    #expect(gruende(H.vorschlag(ausloeser: 1005, stop: H.d("1004.6"), ziel1: 1006)).isEmpty)
    #expect(gruende(H.vorschlag(ausloeser: 1005, stop: H.d("1004.61"), ziel1: 1006))
        == [.stopZuNah(mindestabstand: H.d("0.4"), grenzeInTagesspannen: H.d("0.02"))])
    // Tiefstes Niveau 960, mit einer Short-Idee.
    let short = H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 990, stop: 1000, ziel1: 960)
    #expect(gruende(short).isEmpty)
    var zuTief = short
    zuTief.ziel1 = H.d("959.99")
    #expect(gruende(zuTief) == [.niveauZuWeit(.ziel1, tagesspannen: H.d("2.01"))])
}

@Test func gruendeStehenAlsSaetzeBereit() {
    typealias Grund = Ideenpruefung.Grund
    #expect(Grund.chanceRisikoZuKlein(H.d("1.4")).text == "Chance zu Risiko ist 1.4 und damit zu klein.")
    #expect(Grund.stopZuWeit(tagesspannen: H.d("1.05")).text
        == "Der Stop liegt 1.05 Tagesspannen vom Auslöser entfernt, das ist zu weit.")
    #expect(Grund.niveauZuWeit(.ziel1, tagesspannen: H.d("2.05")).text
        == "Ziel 1 liegt 2.05 Tagesspannen vom Bezugskurs entfernt (letzter Kurs, sonst Vortagesschluss), das ist zu weit.")
    #expect(Grund.zeitfensterNachSchluss(schluss: H.zeit(22)).text
        == "Das Zeitfenster endet nach dem spätesten Schluss (2026-12-28T21:00:00Z).")
    #expect(Grund.terminImFenster(Ideentermin(zeit: H.zeit(14, 30), titel: "Beispieltermin")).text
        == "Im Zeitfenster liegt ein wichtiger Termin (Beispieltermin, 2026-12-28T13:30:00Z), die Idee kennzeichnet das nicht.")
    #expect(Grund.pflichtsatzFehlt.text
        == "Der Pflichtsatz fehlt: „Einschätzungen von Claude sind keine Anlageberatung und können falsch sein.“")
    #expect(Grund.kursNichtPositiv(.ausloeser).text == "Auslöser muss über null liegen.")
    #expect(Grund.zuVieleIdeen(erlaubt: 2).text == "Für diesen Wert und Tag gibt es schon 2 Ideen.")
    #expect(Grund.stopZuNah(mindestabstand: H.d("0.4"), grenzeInTagesspannen: H.d("0.02")).text
        == "Der Stop liegt zu nah am Auslöser: Der Abstand muss mindestens 0.4 betragen (0.02 Tagesspannen).")
    let alle: [Grund] = [.fremderWert, .falscherHandelstag(marktbild: H.handelstag), .handelstagVorbei(heute: H.handelstag),
                         .begruendungFehlt, .verfallFehlt, .zeitfensterVerkehrt, .zeitfensterVorHandelstag,
                         .zeitfensterVorbei, .stopFalscheSeite, .zielFalscheSeite, .ziel2NichtHinterZiel1,
                         .keineTagesspanne, .ausloeserSchonErreicht(letzterKurs: 1005)]
    #expect(alle.allSatisfy { $0.text.hasSuffix(".") })
}
