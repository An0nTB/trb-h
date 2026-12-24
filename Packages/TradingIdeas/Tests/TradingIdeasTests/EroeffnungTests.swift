import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Eröffnung des Handelstags: ab wann eine Idee feststeht und ab wann eine Idee für den Folgetag gilt.

private func pruefe(_ vorschlag: Ideenvorschlag, bild: Marktbild, um jetzt: Date) -> Ideenpruefung.Ergebnis {
    Ideenpruefung.pruefe([vorschlag], bestand: [], vergebeneKennungen: [], marktbilder: [bild.symbol: bild],
                         jetzt: jetzt)
}

@Test func angenommeneIdeeTraegtDieEroeffnungAusDemMarktbild() throws {
    let mit = try #require(pruefe(H.vorschlag(), bild: Ablage.bild(), um: H.zeit(8, 30)).angenommen.first)
    #expect(mit.eroeffnung == H.zeit(9))
    let ohneBild = Ablage.bild(eroeffnung: nil)
    let ohne = try #require(pruefe(H.vorschlag(), bild: ohneBild, um: H.zeit(8, 30)).angenommen.first)
    #expect(ohne.eroeffnung == nil)
    #expect(ohne == H.idee())
    // In der Datei steht die Eröffnung als Weltzeit; fehlt sie, fehlt das Feld.
    let json = try H.json(mit)
    #expect(json.contains(#""eroeffnung":"2026-12-28T08:00:00Z""#))
    let jsonOhne = try H.json(ohne)
    #expect(!jsonOhne.contains("eroeffnung"))
    #expect(try JSONDecoder().decode(Handelsidee.self, from: Data(json.utf8)) == mit)
    #expect(try JSONDecoder().decode(Handelsidee.self, from: Data(jsonOhne.utf8)) == ohne)
}

@Test func ideeStehtFestSobaldSieBeginntOderDerMarktEroeffnet() {
    // Fenster ab 10:00, Eröffnung 09:00: Mit der Eröffnung steht die Idee fest.
    var idee = H.idee(von: H.zeit(10), angenommen: H.zeit(8, 30))
    idee.eroeffnung = H.zeit(9)
    #expect(idee.festAb == H.zeit(9))
    // Fenster ab 08:40, also vor der Eröffnung: Die Idee läuft schon, sie steht ab 08:40 fest.
    idee = H.idee(von: H.zeit(8, 40), angenommen: H.zeit(8, 30))
    idee.eroeffnung = H.zeit(9)
    #expect(idee.festAb == H.zeit(8, 40))
    // Fenster hat bei der Annahme schon begonnen: fest ab der Annahme.
    idee = H.idee(von: H.zeit(8), angenommen: H.zeit(8, 30))
    idee.eroeffnung = H.zeit(9)
    #expect(idee.festAb == H.zeit(8, 30))
    // Nach der Eröffnung angenommen: steht sofort fest, auch wenn das Fenster erst später beginnt.
    idee = H.idee(von: H.zeit(11), angenommen: H.zeit(10))
    idee.eroeffnung = H.zeit(9)
    #expect(idee.festAb == H.zeit(9))
    #expect(idee.festAb < idee.angenommen)
    // Ohne Eröffnung (Krypto): fest ab dem Beginn.
    idee = H.idee(von: H.zeit(10), angenommen: H.zeit(8, 30))
    #expect(idee.eroeffnung == nil)
    #expect(idee.festAb == H.zeit(10))
    // Gemessen wird in vollen Sekunden: Schon ein Bruchteil nach 09:59:59 zählt als 10:00:00.
    #expect(!idee.stehtFest(um: H.zeit(9, 59, 59)))
    #expect(idee.stehtFest(um: H.zeit(9, 59, 59).addingTimeInterval(0.5)))
    #expect(idee.stehtFest(um: H.zeit(10)))
    #expect(idee.stehtFest(um: H.zeit(10, 0, 1)))
}

@Test func ideeFuerDenFolgetagGiltErstAbDerEroeffnung() throws {
    let abend = H.am(2026, 12, 27, 22, 15)
    let bild = Ablage.bild()
    // Fenster ab 08:00, Eröffnung 09:00: Die Idee liefe, bevor der Morgenlauf sie noch ändern kann.
    let zuFrueh = pruefe(H.vorschlag(von: H.zeit(8)), bild: bild, um: abend)
    #expect(zuFrueh.angenommen.isEmpty)
    #expect(zuFrueh.abgelehnt.map(\.gruende) == [[.zeitfensterVorEroeffnung(eroeffnung: H.zeit(9))]])
    // Eine Sekunde vor der Eröffnung ist noch davor, genau zur Eröffnung geht.
    #expect(pruefe(H.vorschlag(von: H.zeit(8, 59, 59)), bild: bild, um: abend).abgelehnt.count == 1)
    let passend = pruefe(H.vorschlag(von: H.zeit(9)), bild: bild, um: abend)
    #expect(passend.abgelehnt.isEmpty)
    let idee = try #require(passend.angenommen.first)
    #expect(idee.horizont == .folgetag)
    #expect(idee.festAb == H.zeit(9))
    // Ohne Eröffnung im Marktbild gibt es die Regel nicht.
    let ohne = pruefe(H.vorschlag(von: H.zeit(8)), bild: Ablage.bild(eroeffnung: nil), um: abend)
    #expect(ohne.abgelehnt.isEmpty)
    #expect(ohne.angenommen.first?.horizont == .folgetag)
}

@Test func ideeFuerHeuteDarfVorDerEroeffnungBeginnen() throws {
    // Am Handelstag selbst gilt die Regel nicht: Der CFD handelt schon vor der Kassa-Eröffnung.
    let ergebnis = pruefe(H.vorschlag(von: H.zeit(8, 40)), bild: Ablage.bild(), um: H.zeit(8, 30))
    #expect(ergebnis.abgelehnt.isEmpty)
    let idee = try #require(ergebnis.angenommen.first)
    #expect(idee.horizont == .heute)
    #expect(idee.festAb == H.zeit(8, 40))
}

@Test func grundZurEroeffnungNenntDieZeitInDerGewuenschtenZone() {
    let grund = Ideenpruefung.Grund.zeitfensterVorEroeffnung(eroeffnung: H.zeit(9))
    #expect(grund.text == "Eine Idee für einen späteren Handelstag gilt erst ab seiner Eröffnung "
        + "(2026-12-28T08:00:00Z); das Zeitfenster beginnt davor.")
    #expect(grund.text(in: H.berlin) == "Eine Idee für einen späteren Handelstag gilt erst ab seiner Eröffnung "
        + "(2026-12-28T09:00:00+01:00); das Zeitfenster beginnt davor.")
    let schluss = Ideenpruefung.Grund.zeitfensterNachSchluss(schluss: H.zeit(22))
    #expect(schluss.text(in: H.berlin) == "Das Zeitfenster endet nach dem spätesten Schluss (2026-12-28T22:00:00+01:00).")
    let termin = Ideenpruefung.Grund.terminImFenster(Ideentermin(zeit: H.zeit(14, 30), titel: "TESTDATEN"))
    #expect(termin.text(in: H.berlin) == "Im Zeitfenster liegt ein wichtiger Termin (TESTDATEN, "
        + "2026-12-28T14:30:00+01:00), die Idee kennzeichnet das nicht.")
    let fest = Ideenpruefung.Grund.ersetzteIdeeStehtFest(kennung: "K-1", seit: H.zeit(9))
    #expect(fest.text(in: H.berlin) == "Die Idee K-1 steht seit 2026-12-28T09:00:00+01:00 fest und lässt sich nicht "
        + "mehr ersetzen.")
    #expect(Ideenpruefung.Grund.ersetzteIdeeFehlt(kennung: "K-1").text
        == "Die Idee K-1, die ersetzt werden soll, gibt es nicht oder nicht mehr.")
    #expect(Ideenpruefung.Grund.ersetzteIdeeAndererPlatz(kennung: "K-1").text
        == "Die Idee K-1 gilt für einen anderen Wert oder Handelstag; ersetzen geht nur am selben Platz.")
}

@Test func begruendungUndVerfallHabenEineHoechstlaenge() {
    let bild = Ablage.bild()
    var genau = H.vorschlag()
    genau.begruendung = "  " + String(repeating: "a", count: 500) + "\n"
    genau.verfaelltWenn = String(repeating: "b", count: 500)
    // Leerraum am Rand zählt nicht mit, 500 Zeichen sind erlaubt.
    #expect(pruefe(genau, bild: bild, um: H.zeit(8, 30)).abgelehnt.isEmpty)
    var lang = genau
    lang.begruendung = String(repeating: "a", count: 501)
    #expect(pruefe(lang, bild: bild, um: H.zeit(8, 30)).abgelehnt.map(\.gruende)
        == [[.textZuLang(.begruendung, erlaubt: 500)]])
    lang = genau
    lang.verfaelltWenn = String(repeating: "b", count: 501)
    #expect(pruefe(lang, bild: bild, um: H.zeit(8, 30)).abgelehnt.map(\.gruende)
        == [[.textZuLang(.verfaelltWenn, erlaubt: 500)]])
    #expect(Ideenpruefung.Grund.textZuLang(.begruendung, erlaubt: 500).text
        == "Die Begründung ist zu lang, erlaubt sind höchstens 500 Zeichen.")
    #expect(Ideenpruefung.Grund.textZuLang(.verfaelltWenn, erlaubt: 500).text
        == "Der Text „verfällt, wenn“ ist zu lang, erlaubt sind höchstens 500 Zeichen.")
    // Die Grenze ist einstellbar.
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.maxTextlaenge = 10
    let kurz = Ideenpruefung.pruefe([H.vorschlag()], bestand: [], vergebeneKennungen: [],
                                    marktbilder: ["TESTINDEX": bild], jetzt: H.zeit(8, 30), grenzen: grenzen)
    #expect(kurz.abgelehnt.map(\.gruende)
        == [[.textZuLang(.begruendung, erlaubt: 10), .textZuLang(.verfaelltWenn, erlaubt: 10)]])
}

@Test func zeittextSchreibtOrtszeitMitAbstandZurWeltzeit() throws {
    let winter = H.zeit(9)
    #expect(Zeittext.schreibe(winter, in: H.berlin) == "2026-12-28T09:00:00+01:00")
    #expect(Zeittext.schreibe(H.am(2026, 7, 1, 9, 5, 7), in: H.berlin) == "2026-07-01T09:05:07+02:00")
    #expect(Zeittext.schreibe(winter, in: try #require(TimeZone(identifier: "America/New_York")))
        == "2026-12-28T03:00:00-05:00")
    #expect(Zeittext.schreibe(winter, in: try #require(TimeZone(identifier: "America/St_Johns")))
        == "2026-12-28T04:30:00-03:30")
    #expect(Zeittext.schreibe(winter, in: try #require(TimeZone(identifier: "Asia/Kolkata")))
        == "2026-12-28T13:30:00+05:30")
    #expect(Zeittext.schreibe(winter, in: try #require(TimeZone(secondsFromGMT: 0))) == "2026-12-28T08:00:00+00:00")
    // Über Mitternacht wechselt das Datum mit.
    #expect(Zeittext.schreibe(H.zeit(0, 30), in: try #require(TimeZone(identifier: "America/New_York")))
        == "2026-12-27T18:30:00-05:00")
    // Bruchteile entfallen wie in der Datei, und `lies` nimmt jeden dieser Texte wieder an.
    #expect(Zeittext.schreibe(winter.addingTimeInterval(0.75), in: H.berlin) == "2026-12-28T09:00:00+01:00")
    for name in ["Europe/Berlin", "America/St_Johns", "Asia/Kolkata", "Pacific/Auckland"] {
        let zone = try #require(TimeZone(identifier: name))
        #expect(Zeittext.lies(Zeittext.schreibe(winter, in: zone)) == winter)
    }
    // Ein Abstand mit Sekunden oder ab 24 Stunden passt nicht in "+hh:mm": dann Weltzeit.
    #expect(Zeittext.schreibe(winter, versatz: 3_600) == "2026-12-28T09:00:00+01:00")
    #expect(Zeittext.schreibe(winter, versatz: 3_601) == "2026-12-28T08:00:00Z")
    #expect(Zeittext.schreibe(winter, versatz: -59) == "2026-12-28T08:00:00Z")
    #expect(Zeittext.schreibe(winter, versatz: 86_340) == "2026-12-29T07:59:00+23:59")
    #expect(Zeittext.schreibe(winter, versatz: -86_340) == "2026-12-27T08:01:00-23:59")
    #expect(Zeittext.schreibe(winter, versatz: 86_400) == "2026-12-28T08:00:00Z")
    #expect(Zeittext.schreibe(winter, versatz: -86_400) == "2026-12-28T08:00:00Z")
    for versatz in [86_340, -86_340, -60, 60, 0] {
        #expect(Zeittext.lies(Zeittext.schreibe(winter, versatz: versatz)) == winter)
    }
}
