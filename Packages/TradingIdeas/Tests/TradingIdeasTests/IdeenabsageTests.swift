import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Ideenablage: "kein Trade" je Wert und Tag, und was das Marktbild der App für die Annahme bedeutet.

private let zweiWerte = Ablage.marktbild([Ablage.bild(), Ablage.bild(symbol: "TESTWERT")])

@Test func keinTradeWirdVermerktUndErsetzt() {
    let erste = Ablage.wende(Ablage.auftrag(keinTrade: [Ablage.absage(symbol: " TESTWERT ")]), marktbild: zweiWerte)
    let vermerk = KeinTrade(handelstag: H.handelstag, symbol: "TESTWERT", grund: "Kein Niveau in Reichweite.",
                            vermerkt: H.zeit(8, 30))
    #expect(erste.bericht.vermerkt == [vermerk])
    #expect(erste.datei.keinTrade == [vermerk])
    #expect(erste.bericht.geaendert)
    #expect(erste.datei.geschrieben == H.zeit(8, 30))
    // Ein anderer Grund ersetzt den Vermerk.
    let termin = Ablage.auftrag(keinTrade: [Ablage.absage("Termin um 14:30.", symbol: "TESTWERT")])
    let zweite = Ablage.wende(termin, auf: erste.datei, marktbild: zweiWerte, um: H.zeit(8, 40))
    let neuer = KeinTrade(handelstag: H.handelstag, symbol: "TESTWERT", grund: "Termin um 14:30.",
                          vermerkt: H.zeit(8, 40))
    #expect(zweite.datei.keinTrade == [neuer])
    #expect(zweite.bericht.vermerkt == [neuer])
    #expect(zweite.bericht.geaendert)
    // Derselbe Grund noch einmal ändert nichts, auch nicht den Zeitpunkt.
    let mitRand = Ablage.auftrag(keinTrade: [Ablage.absage(" Termin um 14:30. ", symbol: "TESTWERT")])
    let dritte = Ablage.wende(mitRand, auf: zweite.datei, marktbild: zweiWerte, um: H.zeit(8, 50))
    #expect(dritte.datei == zweite.datei)
    #expect(!dritte.bericht.geaendert)
    #expect(dritte.bericht.vermerkt == [neuer])
    // Vermerke für verschiedene Werte stehen nebeneinander.
    let beide = Ablage.wende(Ablage.auftrag(keinTrade: [Ablage.absage()]), auf: zweite.datei, marktbild: zweiWerte,
                             um: H.zeit(8, 55))
    #expect(beide.datei.keinTrade.map(\.symbol) == ["TESTWERT", "TESTINDEX"])
}

@Test func keinTradeWirdAbgelehntWennErNichtPasst() {
    func grund(_ absage: Ideenauftrag.Absage, auf datei: Ideendatei? = nil) -> [Ideenablage.Absagegrund] {
        let ergebnis = Ablage.wende(Ablage.auftrag(keinTrade: [absage]), auf: datei, um: H.zeit(8, 40))
        #expect(ergebnis.bericht.vermerkt.isEmpty)
        #expect(ergebnis.datei.keinTrade.isEmpty)
        #expect(!ergebnis.bericht.geaendert)
        #expect(ergebnis.bericht.absagenAbgelehnt.map(\.absage) == [absage])
        return ergebnis.bericht.absagenAbgelehnt.map(\.grund)
    }
    #expect(grund(Ablage.absage(symbol: "FREMD")) == [.fremderWert])
    #expect(grund(Ablage.absage(handelstag: H.tag(2026, 12, 29))) == [.falscherHandelstag(marktbild: H.handelstag)])
    #expect(grund(Ablage.absage(" \n ")) == [.grundFehlt])
    #expect(grund(Ablage.absage(String(repeating: "x", count: 501))) == [.grundZuLang(erlaubt: 500)])
    // Solange eine Idee steht, gibt es für Wert und Tag kein "kein Trade".
    #expect(grund(Ablage.absage(), auf: Ablage.datei([H.vorschlag()])) == [.ideenStehen([Ablage.kennung1])])
    // 500 Zeichen gehen, Leerraum am Rand zählt nicht.
    let genau = Ablage.wende(Ablage.auftrag(keinTrade: [Ablage.absage("  " + String(repeating: "x", count: 500) + " ")]))
    #expect(genau.bericht.vermerkt.map(\.grund.count) == [500])
    #expect(genau.bericht.absagenAbgelehnt.isEmpty)
}

@Test func angenommeneIdeeLoeschtDenVermerk() {
    let absagen = [Ablage.absage(), Ablage.absage(symbol: "TESTWERT")]
    let mitVermerk = Ablage.wende(Ablage.auftrag(keinTrade: absagen), marktbild: zweiWerte).datei
    #expect(mitVermerk.keinTrade.map(\.symbol) == ["TESTINDEX", "TESTWERT"])
    // Die Idee für TESTINDEX löscht nur den Vermerk für TESTINDEX.
    let (datei, bericht) = Ablage.wende(Ablage.auftrag([H.vorschlag()]), auf: mitVermerk, marktbild: zweiWerte, um: H.zeit(8, 40))
    #expect(bericht.angenommen.count == 1)
    #expect(datei.keinTrade.map(\.symbol) == ["TESTWERT"])
    // Idee und "kein Trade" für denselben Wert in einem Auftrag: Die Idee geht vor.
    let beides = Ablage.wende(Ablage.auftrag([H.vorschlag()], keinTrade: [Ablage.absage()]))
    #expect(beides.bericht.angenommen.count == 1)
    #expect(beides.bericht.absagenAbgelehnt.map(\.grund) == [.ideenStehen([Ablage.kennung1])])
    #expect(beides.datei.keinTrade.isEmpty)
    // Wird die Idee abgelehnt, gilt "kein Trade" aus demselben Auftrag.
    let schlecht = H.vorschlag(ausloeser: 1006, stop: 1001, ziel1: 1008)
    let stattdessen = Ablage.wende(Ablage.auftrag([schlecht], keinTrade: [Ablage.absage()]))
    #expect(stattdessen.bericht.abgelehnt.count == 1)
    #expect(stattdessen.bericht.vermerkt.map(\.symbol) == ["TESTINDEX"])
    // Erst streichen, dann "kein Trade": geht in einem Auftrag.
    let auftrag = Ablage.auftrag(streichen: [.init(kennung: Ablage.kennung1)], keinTrade: [Ablage.absage()])
    let gestrichen = Ablage.wende(auftrag, auf: datei, marktbild: zweiWerte, um: H.zeit(8, 50))
    #expect(gestrichen.bericht.streichungen.map(\.ausgang) == [.gestrichen])
    #expect(gestrichen.datei.ideen.isEmpty)
    #expect(gestrichen.datei.keinTrade.map(\.symbol) == ["TESTWERT", "TESTINDEX"])
}

@Test func ohneGueltigesMarktbildWirdNichtsAngenommen() {
    let auftrag = Ablage.auftrag([H.vorschlag()], keinTrade: [Ablage.absage()])
    // Die App hat die Datei seit gestern nicht neu geschrieben.
    let (datei, bericht) = Ablage.wende(auftrag, um: H.am(2026, 12, 29, 0, 10))
    #expect(bericht.abgelehnt.map(\.gruende) == [[.fremderWert]])
    #expect(bericht.absagenAbgelehnt.map(\.grund) == [.fremderWert])
    #expect(!bericht.geaendert)
    #expect(datei.ideen.isEmpty)
    // Niveaus aus Kerzen, die letzte acht Tage alt.
    var alt = Ablage.bild()
    alt.quelle = .kerzen
    alt.kerzenBis = H.tag(2026, 12, 20)
    #expect(Ablage.wende(auftrag, marktbild: Ablage.marktbild([alt])).bericht.abgelehnt.map(\.gruende) == [[.fremderWert]])
    // Vier Tage (über Weihnachten) gehen.
    alt.kerzenBis = H.tag(2026, 12, 24)
    #expect(Ablage.wende(auftrag, marktbild: Ablage.marktbild([alt])).bericht.angenommen.count == 1)
}

@Test func alterLetzterKursEntscheidetNichtUeberDieAnnahme() {
    // 1006 liegt über dem Auslöser 1005: "schon erreicht". Zählen darf das nur mit einem frischen Kurs.
    let frisch = Ablage.marktbild([Ablage.bild(letzterKurs: 1006, letzterKursUm: H.zeit(8, 20))])
    #expect(Ablage.wende(Ablage.auftrag([H.vorschlag()]), marktbild: frisch).bericht.abgelehnt.map(\.gruende)
        == [[.ausloeserSchonErreicht(letzterKurs: 1006)]])
    let alt = Ablage.marktbild([Ablage.bild(letzterKurs: 1006, letzterKursUm: H.zeit(7))])
    #expect(Ablage.wende(Ablage.auftrag([H.vorschlag()]), marktbild: alt).bericht.angenommen.count == 1)
    let ohneZeit = Ablage.marktbild([Ablage.bild(letzterKurs: 1006)])
    #expect(Ablage.wende(Ablage.auftrag([H.vorschlag()]), marktbild: ohneZeit).bericht.angenommen.count == 1)
}

@Test func termineAusDerMarktbildDateiGeltenBeiDerAnnahme() {
    let termin = Ideentermin(zeit: H.zeit(14, 30), titel: "TESTDATEN")
    let marktbild = Ablage.marktbild(termine: [termin])
    let ueber = H.vorschlag(von: H.zeit(14), bis: H.zeit(15))
    #expect(Ablage.wende(Ablage.auftrag([ueber]), marktbild: marktbild).bericht.abgelehnt.map(\.gruende)
        == [[.terminImFenster(termin)]])
    let bewusst = H.vorschlag(von: H.zeit(14), bis: H.zeit(15), ueberTermin: true)
    #expect(Ablage.wende(Ablage.auftrag([bewusst]), marktbild: marktbild).bericht.angenommen.map(\.ueberTermin) == [true])
}

@Test func grenzenGeltenAuchInDerAblage() throws {
    var grenzen = Ideenpruefung.Grenzen()
    grenzen.maxIdeenJeWertUndTag = 1
    grenzen.maxTextlaenge = 40
    let lang = String(repeating: "x", count: 41)
    let auftrag = Ablage.auftrag([H.vorschlag(), Ablage.zweiter], keinTrade: [Ablage.absage(lang, symbol: "TESTWERT")])
    let erster = Ideenablage.wende(auftrag, auf: nil, marktbild: zweiWerte, jetzt: H.zeit(8, 30), grenzen: grenzen)
    #expect(erster.bericht.angenommen.map(\.id) == [Ablage.kennung1])
    #expect(erster.bericht.abgelehnt.map(\.gruende) == [[.zuVieleIdeen(erlaubt: 1)]])
    #expect(erster.bericht.absagenAbgelehnt.map(\.grund) == [.grundZuLang(erlaubt: 40)])
    let streichen = Ablage.auftrag(streichen: [.init(kennung: Ablage.kennung1, grund: lang)])
    let danach = Ideenablage.wende(streichen, auf: erster.datei, marktbild: zweiWerte, jetzt: H.zeit(8, 40),
                                   grenzen: grenzen)
    #expect(danach.datei.gestrichen.map(\.grund.count) == [40])
    // Auch der Tageswechsel folgt der Zone der Grenzen: In New York ist um 00:10 deutscher Zeit noch der 28.12.
    let nachts = H.am(2026, 12, 29, 0, 10)
    let abend = H.vorschlag(von: H.am(2026, 12, 29, 1), bis: H.am(2026, 12, 29, 3))
    #expect(Ablage.wende(Ablage.auftrag([abend]), um: nachts).bericht.abgelehnt.map(\.gruende) == [[.fremderWert]])
    var newYork = Ideenpruefung.Grenzen()
    newYork.zeitzone = try #require(TimeZone(identifier: "America/New_York"))
    let dort = Ideenablage.wende(Ablage.auftrag([abend]), auf: nil, marktbild: Ablage.marktbild(), jetzt: nachts,
                                 grenzen: newYork)
    #expect(dort.bericht.abgelehnt.isEmpty)
    #expect(dort.bericht.angenommen.map(\.horizont) == [.heute])
}

@Test func vonZweiAbsagenFuerDenselbenPlatzGiltDieErste() {
    // Nacheinander vermerkt, lösten sie einander bei jedem Aufruf neu ab: Derselbe Auftrag änderte die Datei
    // jedes Mal. Deshalb gilt je Wert und Tag die erste Absage eines Auftrags, das Symbol ohne Rand.
    let zweiter = Ablage.absage(" Zweiter Grund. ", symbol: " TESTINDEX ")
    let auftrag = Ablage.auftrag(keinTrade: [Ablage.absage("Erster Grund."), Ablage.absage(symbol: "TESTWERT"), zweiter])
    let erste = Ablage.wende(auftrag, marktbild: zweiWerte)
    #expect(erste.datei.keinTrade.map(\.grund) == ["Erster Grund.", "Kein Niveau in Reichweite."])
    #expect(erste.bericht.vermerkt == erste.datei.keinTrade)
    #expect(erste.bericht.absagenAbgelehnt == [.init(absage: zweiter, grund: .doppelt)])
    let zweite = Ablage.wende(auftrag, auf: erste.datei, marktbild: zweiWerte, um: H.zeit(8, 45))
    #expect(!zweite.bericht.geaendert)
    #expect(zweite.datei == erste.datei)
    #expect(zweite.bericht.absagenAbgelehnt == erste.bericht.absagenAbgelehnt)
    // Eine Absage, die schon in der Datei steht, löst ein späterer Auftrag weiter ab.
    let spaeter = Ablage.wende(Ablage.auftrag(keinTrade: [zweiter]), auf: erste.datei, marktbild: zweiWerte)
    #expect(spaeter.datei.keinTrade.map(\.grund) == ["Kein Niveau in Reichweite.", "Zweiter Grund."])
    // Eine abgelehnte Absage hält den Platz nicht frei: Die nächste gültige wird vermerkt.
    let nachFehler = Ablage.wende(Ablage.auftrag(keinTrade: [Ablage.absage(" "), Ablage.absage("Gilt.")]))
    #expect(nachFehler.bericht.absagenAbgelehnt.map(\.grund) == [.grundFehlt])
    #expect(nachFehler.datei.keinTrade.map(\.grund) == ["Gilt."])
}
