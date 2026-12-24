import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Ideenablage: annehmen, streichen und ersetzen, solange eine Idee noch nicht feststeht.
// Der Beispielwert eröffnet um 09:00; ohne andere Angabe läuft der Auftrag um 08:30.

private func streichen(_ kennung: String, grund: String = "") -> Ideenauftrag {
    Ablage.auftrag(streichen: [.init(kennung: kennung, grund: grund)])
}

@Test func ersteIdeeLegtDenBestandAn() {
    let (datei, bericht) = Ablage.wende(Ablage.auftrag([H.vorschlag()]))
    #expect(bericht.sperre == nil)
    #expect(bericht.angenommen.map(\.id) == [Ablage.kennung1])
    #expect(bericht.geaendert)
    #expect(datei.ideen == bericht.angenommen)
    #expect(datei.format == Ideendatei.aktuellesFormat)
    #expect(datei.geschrieben == H.zeit(8, 30))
    #expect(datei.ideen.first?.eroeffnung == Ablage.eroeffnung)
    #expect(datei.ideen.first?.festAb == Ablage.eroeffnung)
    #expect(datei.gestrichen.isEmpty)
    // Mitten in einer Sekunde: Annahme und Schreibzeit sind die nächste volle Sekunde.
    let spaeter = Ablage.wende(Ablage.auftrag([H.vorschlag()]), um: H.zeit(8, 30).addingTimeInterval(0.4))
    #expect(spaeter.datei.geschrieben == H.zeit(8, 30, 1))
    #expect(spaeter.datei.ideen.first?.angenommen == H.zeit(8, 30, 1))
    // Ein leerer Auftrag ändert nichts.
    let leer = Ablage.wende(Ideenauftrag(), auf: datei, um: H.zeit(8, 40))
    #expect(leer.datei == datei)
    #expect(leer.bericht == Ideenablage.Bericht())
}

@Test func ausgeschaltetOderGekipptNimmtHenryNichtsAn() {
    let bestand = Ablage.datei([H.vorschlag()])
    let auftrag = Ablage.auftrag([Ablage.zweiter], streichen: [.init(kennung: Ablage.kennung1)], keinTrade: [Ablage.absage()])
    let aus = Ablage.wende(auftrag, auf: bestand, marktbild: Ablage.marktbild(eingeschaltet: false), um: H.zeit(8, 40))
    #expect(aus.bericht == Ideenablage.Bericht(sperre: .ausgeschaltet))
    #expect(aus.datei == bestand)
    let probe = Probemeldung(stand: .gekippt, ausgeloest: 50, zielAusgeloest: 50, erwartungswert: H.d("-0.1"))
    let gekippt = Ablage.wende(auftrag, auf: bestand, marktbild: Ablage.marktbild(probe: probe), um: H.zeit(8, 40))
    #expect(gekippt.bericht == Ideenablage.Bericht(sperre: .probeGekippt(probe)))
    #expect(gekippt.datei == bestand)
    // Beides zugleich: Der Schalter geht vor. Ohne Datei bleibt es bei einer leeren.
    let beides = Ablage.wende(auftrag, marktbild: Ablage.marktbild(eingeschaltet: false, probe: probe))
    #expect(beides.bericht.sperre == .ausgeschaltet)
    #expect(beides.datei.ideen.isEmpty)
    #expect(!beides.bericht.geaendert)
    // Jeder andere Stand der Probe sperrt nicht.
    for stand in Ideenbilanz.Probestand.allCases where stand != .gekippt {
        let meldung = Probemeldung(stand: stand, ausgeloest: 10, zielAusgeloest: 50)
        let ergebnis = Ablage.wende(Ablage.auftrag([H.vorschlag()]), marktbild: Ablage.marktbild(probe: meldung))
        #expect(ergebnis.bericht.sperre == nil)
        #expect(ergebnis.bericht.angenommen.count == 1)
    }
}

@Test func ideeLaesstSichBisZurEroeffnungStreichen() throws {
    let bestand = Ablage.datei([H.vorschlag()])
    let idee = try #require(bestand.ideen.first)
    let auftrag = streichen(" \(Ablage.kennung1) ", grund: "  Die Lage ist anders.  ")
    // Eine Sekunde vor der Eröffnung geht es noch.
    let (datei, bericht) = Ablage.wende(auftrag, auf: bestand, um: H.zeit(8, 59, 59))
    #expect(bericht.streichungen == [.init(kennung: Ablage.kennung1, ausgang: .gestrichen)])
    #expect(bericht.geaendert)
    #expect(datei.ideen.isEmpty)
    #expect(datei.gestrichen == [GestricheneIdee(idee: idee, gestrichenUm: H.zeit(8, 59, 59),
                                                 grund: "Die Lage ist anders.")])
    #expect(datei.geschrieben == H.zeit(8, 59, 59))
    #expect(datei.vergebeneKennungen == [Ablage.kennung1])
    // Ab der Eröffnung steht die Idee fest.
    let zuSpaet = Ablage.wende(auftrag, auf: bestand, um: H.zeit(9))
    #expect(zuSpaet.bericht.streichungen == [.init(kennung: Ablage.kennung1, ausgang: .stehtFest(seit: H.zeit(9)))])
    #expect(!zuSpaet.bericht.geaendert)
    #expect(zuSpaet.datei == bestand)
    // Noch einmal streichen, und eine Kennung, die es nie gab.
    let fremd = "2026-12-28-TESTINDEX-9"
    let nochmal = Ablage.auftrag(streichen: [.init(kennung: Ablage.kennung1), .init(kennung: fremd)])
    let zweimal = Ablage.wende(nochmal, auf: datei, um: H.zeit(8, 59, 59))
    #expect(zweimal.bericht.streichungen == [.init(kennung: Ablage.kennung1, ausgang: .schonGestrichen),
                                             .init(kennung: fremd, ausgang: .unbekannt)])
    #expect(!zweimal.bericht.geaendert)
    #expect(zweimal.datei == datei)
}

@Test func grundEinerStreichungWirdGekuerzt() {
    let bestand = Ablage.datei([H.vorschlag()])
    let lang = String(repeating: "x", count: 600)
    let datei = Ablage.wende(streichen(Ablage.kennung1, grund: lang), auf: bestand).datei
    #expect(datei.gestrichen.first?.grund == String(repeating: "x", count: 500))
    let ohne = Ablage.wende(streichen(Ablage.kennung1), auf: bestand).datei
    #expect(ohne.gestrichen.first?.grund == "")
    #expect(ohne.gestrichen.first?.ersetztDurch == nil)
    #expect(ohne.gestrichen.first?.gestrichenUm == H.zeit(8, 30))
}

@Test func gestricheneIdeeGibtIhrenPlatzFreiUndBehaeltIhreKennung() {
    let bestand = Ablage.datei([H.vorschlag(), Ablage.zweiter])
    #expect(bestand.ideen.map(\.id) == [Ablage.kennung1, Ablage.kennung2])
    // Zwei stehen: kein dritter.
    let voll = Ablage.wende(Ablage.auftrag([Ablage.dritter]), auf: bestand, um: H.zeit(8, 40))
    #expect(voll.bericht.abgelehnt == [.init(vorschlag: Ablage.dritter, gruende: [.zuVieleIdeen(erlaubt: 2)])])
    #expect(!voll.bericht.geaendert)
    // Erst wird gestrichen, dann geprüft, auch im selben Auftrag.
    let auftrag = Ablage.auftrag([Ablage.dritter], streichen: [.init(kennung: Ablage.kennung1)])
    let (datei, bericht) = Ablage.wende(auftrag, auf: bestand, um: H.zeit(8, 40))
    #expect(bericht.streichungen.map(\.ausgang) == [.gestrichen])
    #expect(bericht.angenommen.map(\.id) == [Ablage.kennung3])
    #expect(datei.ideen.map(\.id) == [Ablage.kennung2, Ablage.kennung3])
    #expect(datei.gestrichen.map(\.idee.id) == [Ablage.kennung1])
    // Derselbe Plan nach dem Streichen noch einmal: eine neue Idee, die alte Kennung bleibt vergeben.
    let einzeln = Ablage.datei([H.vorschlag()])
    let wieder = Ablage.wende(Ablage.auftrag([H.vorschlag()], streichen: [.init(kennung: Ablage.kennung1)]), auf: einzeln,
                              um: H.zeit(8, 40))
    #expect(wieder.bericht.angenommen.map(\.id) == [Ablage.kennung2])
    #expect(wieder.bericht.angenommen.first?.angenommen == H.zeit(8, 40))
    #expect(wieder.bericht.bestaetigt.isEmpty)
}

@Test func neueFassungLoestDieAlteIdeeAb() throws {
    let bestand = Ablage.datei([H.vorschlag()])
    let alt = try #require(bestand.ideen.first)
    let (datei, bericht) = Ablage.wende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), auf: bestand, um: H.zeit(8, 45))
    #expect(bericht.ersetzt == [.init(alt: Ablage.kennung1, neu: Ablage.kennung2)])
    #expect(bericht.angenommen.map(\.id) == [Ablage.kennung2])
    #expect(bericht.angenommen.first?.ausloeser == 1006)
    #expect(bericht.angenommen.first?.angenommen == H.zeit(8, 45))
    #expect(bericht.abgelehnt.isEmpty)
    #expect(bericht.geaendert)
    #expect(datei.ideen == bericht.angenommen)
    #expect(datei.gestrichen == [GestricheneIdee(idee: alt, gestrichenUm: H.zeit(8, 45), grund: "ersetzt",
                                                 ersetztDurch: Ablage.kennung2)])
    #expect(Ideenablage.grundErsetzt == "ersetzt")
    // Derselbe Auftrag noch einmal ändert nichts mehr: Der Vorschlag ist schon die neue Fassung.
    let nochmal = Ablage.wende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), auf: datei, um: H.zeit(8, 50))
    #expect(nochmal.datei == datei)
    #expect(!nochmal.bericht.geaendert)
    #expect(nochmal.bericht.bestaetigt == [.init(wiederholung: .init(vorschlag: Ablage.dritter, kennung: Ablage.kennung2),
                                                 sollteErsetzen: nil)])
    #expect(nochmal.bericht.abgelehnt.isEmpty)
    // Ein anderer Plan für die schon abgelöste Idee: Die gibt es nicht mehr, und nichts kommt dazu.
    let andere = Ablage.wende(Ablage.ersatz(Ablage.zweiter, fuer: Ablage.kennung1), auf: datei, um: H.zeit(8, 50))
    #expect(andere.bericht.abgelehnt.map(\.gruende) == [[.ersetzteIdeeFehlt(kennung: Ablage.kennung1)]])
    #expect(andere.bericht.angenommen.isEmpty)
    #expect(andere.datei == datei)
}

@Test func abgelehnteNeueFassungLaesstDieAlteStehen() {
    let bestand = Ablage.datei([H.vorschlag()])
    // Chance 2 zu Risiko 5: zu klein.
    let schlecht = H.vorschlag(ausloeser: 1006, stop: 1001, ziel1: 1008)
    let (datei, bericht) = Ablage.wende(Ablage.ersatz(schlecht, fuer: Ablage.kennung1), auf: bestand, um: H.zeit(8, 45))
    #expect(bericht.abgelehnt == [.init(vorschlag: schlecht, gruende: [.chanceRisikoZuKlein(H.d("0.4"))])])
    #expect(bericht.ersetzt.isEmpty)
    #expect(bericht.angenommen.isEmpty)
    #expect(!bericht.geaendert)
    #expect(datei == bestand)
}

@Test func ersetzenGehtNurVorDerEroeffnungUndAmSelbenPlatz() {
    let bestand = Ablage.datei([H.vorschlag()])
    func gruende(_ auftrag: Ideenauftrag, um jetzt: Date = H.zeit(8, 45), auf datei: Ideendatei? = nil,
                 marktbild: Marktbilddatei? = nil) -> [[Ideenpruefung.Grund]] {
        let stand = datei ?? bestand
        let ergebnis = Ablage.wende(auftrag, auf: stand, marktbild: marktbild, um: jetzt)
        #expect(ergebnis.datei == stand)
        #expect(!ergebnis.bericht.geaendert)
        #expect(ergebnis.bericht.angenommen.isEmpty)
        return ergebnis.bericht.abgelehnt.map(\.gruende)
    }
    // Ab der Eröffnung steht die alte Idee fest.
    #expect(gruende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), um: H.zeit(9))
        == [[.ersetzteIdeeStehtFest(kennung: Ablage.kennung1, seit: H.zeit(9))]])
    // Die genannte Idee gab es nie, oder sie ist gestrichen.
    let fremd = "2026-12-28-TESTINDEX-9"
    #expect(gruende(Ablage.ersatz(Ablage.dritter, fuer: fremd)) == [[.ersetzteIdeeFehlt(kennung: fremd)]])
    let gestrichen = Ablage.wende(streichen(Ablage.kennung1), auf: bestand).datei
    #expect(gruende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), auf: gestrichen)
        == [[.ersetzteIdeeFehlt(kennung: Ablage.kennung1)]])
    // Anderer Wert oder anderer Handelstag: Ersetzen geht nur am selben Platz.
    let zweiWerte = Ablage.marktbild([Ablage.bild(), Ablage.bild(symbol: "TESTWERT")])
    #expect(gruende(Ablage.ersatz(H.vorschlag(symbol: "TESTWERT"), fuer: Ablage.kennung1), marktbild: zweiWerte)
        == [[.ersetzteIdeeAndererPlatz(kennung: Ablage.kennung1)]])
    let morgen = H.vorschlag(handelstag: H.tag(2026, 12, 29), von: H.am(2026, 12, 29, 9), bis: H.am(2026, 12, 29, 12))
    #expect(gruende(Ablage.ersatz(morgen, fuer: Ablage.kennung1)) == [[.ersetzteIdeeAndererPlatz(kennung: Ablage.kennung1)]])
}

@Test func anderesZeitfensterBrauchtErsetzen() {
    let bestand = Ablage.datei([H.vorschlag()])
    let spaeter = H.vorschlag(von: H.zeit(10), bis: H.zeit(11, 30))
    // Ohne `ersetzt` bestätigt derselbe Plan nur die Idee; ihr Zeitfenster bleibt.
    let bestaetigt = Ablage.wende(Ablage.auftrag([spaeter]), auf: bestand, um: H.zeit(8, 45))
    #expect(bestaetigt.bericht.bestaetigt == [.init(wiederholung: .init(vorschlag: spaeter, kennung: Ablage.kennung1),
                                                    sollteErsetzen: nil)])
    #expect(bestaetigt.bericht.angenommen.isEmpty)
    #expect(!bestaetigt.bericht.geaendert)
    #expect(bestaetigt.datei == bestand)
    // Mit `ersetzt` gilt das neue Fenster, unter neuer Kennung.
    let (datei, bericht) = Ablage.wende(Ablage.ersatz(spaeter, fuer: Ablage.kennung1), auf: bestand, um: H.zeit(8, 45))
    #expect(bericht.ersetzt == [.init(alt: Ablage.kennung1, neu: Ablage.kennung2)])
    #expect(datei.ideen.map(\.gueltigVon) == [H.zeit(10)])
    #expect(datei.ideen.map(\.gueltigBis) == [H.zeit(11, 30)])
}

@Test func neueFassungZaehltDenAbgeloestenPlatzNichtMit() {
    let bestand = Ablage.datei([H.vorschlag(), Ablage.zweiter])
    // Beide Plätze sind belegt; die neue Fassung nimmt den Platz der alten.
    let dritte = Ablage.wende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), auf: bestand, um: H.zeit(8, 45))
    #expect(dritte.bericht.ersetzt == [.init(alt: Ablage.kennung1, neu: Ablage.kennung3)])
    #expect(dritte.datei.ideen.map(\.id) == [Ablage.kennung2, Ablage.kennung3])
    // Die neue Fassung gleicht der anderen stehenden Idee: Beide bleiben, wie sie sind.
    let (datei, bericht) = Ablage.wende(Ablage.ersatz(Ablage.zweiter, fuer: Ablage.kennung1), auf: bestand, um: H.zeit(8, 45))
    #expect(bericht.bestaetigt == [.init(wiederholung: .init(vorschlag: Ablage.zweiter, kennung: Ablage.kennung2),
                                         sollteErsetzen: Ablage.kennung1)])
    #expect(bericht.ersetzt.isEmpty)
    #expect(!bericht.geaendert)
    #expect(datei == bestand)
}

@Test func derselbeAuftragEinZweitesMalAendertNichts() {
    let marktbild = Ablage.marktbild([Ablage.bild(), Ablage.bild(symbol: "TESTWERT")])
    let auftrag = Ablage.auftrag([H.vorschlag(), Ablage.zweiter], keinTrade: [Ablage.absage(symbol: "TESTWERT")])
    let erster = Ablage.wende(auftrag, marktbild: marktbild, um: H.zeit(8, 30))
    #expect(erster.bericht.angenommen.count == 2)
    #expect(erster.bericht.vermerkt.count == 1)
    #expect(erster.bericht.geaendert)
    let zweiter = Ablage.wende(auftrag, auf: erster.datei, marktbild: marktbild, um: H.zeit(8, 50))
    #expect(zweiter.datei == erster.datei)
    #expect(!zweiter.bericht.geaendert)
    #expect(zweiter.bericht.angenommen.isEmpty)
    #expect(zweiter.bericht.bestaetigt.map(\.wiederholung.kennung) == [Ablage.kennung1, Ablage.kennung2])
    #expect(zweiter.bericht.vermerkt == erster.datei.keinTrade)
    #expect(zweiter.bericht.abgelehnt.isEmpty)
}

@Test func abendideeWirdMorgensErsetztUndStehtAbDerEroeffnung() throws {
    // Abendlauf am 27.12. für den 28.12.
    let abend = Ablage.wende(Ablage.auftrag([H.vorschlag()]), um: H.am(2026, 12, 27, 22, 15))
    let abendidee = try #require(abend.datei.ideen.first)
    #expect(abendidee.horizont == .folgetag)
    #expect(abendidee.festAb == H.zeit(9))
    // Morgenlauf vor der Eröffnung: Die neue Fassung zählt als Idee von heute.
    let morgen = Ablage.wende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), auf: abend.datei, um: H.zeit(8, 30))
    #expect(morgen.bericht.ersetzt == [.init(alt: Ablage.kennung1, neu: Ablage.kennung2)])
    #expect(morgen.datei.ideen.map(\.horizont) == [.heute])
    #expect(morgen.datei.gestrichen.map(\.idee) == [abendidee])
    // Nach der Eröffnung steht, was dann stand.
    let danach = Ablage.wende(streichen(Ablage.kennung2), auf: morgen.datei, um: H.zeit(9, 0, 1))
    #expect(danach.bericht.streichungen.map(\.ausgang) == [.stehtFest(seit: H.zeit(9))])
    #expect(danach.datei == morgen.datei)
}

@Test func ideeNachDerEroeffnungStehtSofortFest() {
    let spaet = H.vorschlag(von: H.zeit(11), bis: H.zeit(12))
    let bestand = Ablage.wende(Ablage.auftrag([spaet]), um: H.zeit(10)).datei
    #expect(bestand.ideen.first?.festAb == H.zeit(9))
    let gleich = Ablage.wende(streichen(Ablage.kennung1), auf: bestand, um: H.zeit(10, 0, 1))
    #expect(gleich.bericht.streichungen.map(\.ausgang) == [.stehtFest(seit: H.zeit(9))])
    // Das gilt schon in der Sekunde der Annahme: Die Zeiten der Datei sind volle Sekunden, also zählt auch "jetzt" so.
    // Der Wert hat hier keine Eröffnung, damit nur die Annahme entscheidet.
    let ohne = Ablage.marktbild([Ablage.bild(eroeffnung: nil)])
    let mitten = Ablage.wende(Ablage.auftrag([H.vorschlag()]), marktbild: ohne, um: H.zeit(10).addingTimeInterval(0.25))
    #expect(mitten.datei.ideen.first?.festAb == H.zeit(10, 0, 1))
    let selbeSekunde = H.zeit(10).addingTimeInterval(0.75)
    let sofort = Ablage.wende(streichen(Ablage.kennung1), auf: mitten.datei, marktbild: ohne, um: selbeSekunde)
    #expect(sofort.bericht.streichungen.map(\.ausgang) == [.stehtFest(seit: H.zeit(10, 0, 1))])
    #expect(sofort.datei == mitten.datei)
    let ersatz = Ablage.wende(Ablage.ersatz(Ablage.dritter, fuer: Ablage.kennung1), auf: mitten.datei, marktbild: ohne,
                              um: selbeSekunde)
    #expect(ersatz.bericht.abgelehnt.map(\.gruende)
        == [[.ersetzteIdeeStehtFest(kennung: Ablage.kennung1, seit: H.zeit(10, 0, 1))]])
    #expect(ersatz.datei == mitten.datei)
    // Vor der Eröffnung genauso: Wer in der letzten Sekunde davor kommt, kommt zu spät.
    let knapp = Ablage.wende(streichen(Ablage.kennung1), auf: Ablage.datei([H.vorschlag()]),
                             um: H.zeit(8, 59, 59).addingTimeInterval(0.5))
    #expect(knapp.bericht.streichungen.map(\.ausgang) == [.stehtFest(seit: H.zeit(9))])
    // Ohne Eröffnung (Krypto) steht die Idee erst mit dem Beginn ihres Fensters fest.
    let coin = Ablage.marktbild([Ablage.bild(symbol: "TESTCOIN/EUR", klasse: .krypto, eroeffnung: nil)])
    let kennung = "2026-12-28-TESTCOIN/EUR-1"
    let vorschlag = H.vorschlag(symbol: "TESTCOIN/EUR", von: H.zeit(11), bis: H.zeit(12))
    let krypto = Ablage.wende(Ablage.auftrag([vorschlag]), marktbild: coin, um: H.zeit(10)).datei
    #expect(krypto.ideen.map(\.id) == [kennung])
    #expect(krypto.ideen.first?.festAb == H.zeit(11))
    let vorher = Ablage.wende(streichen(kennung), auf: krypto, marktbild: coin, um: H.zeit(10, 59, 59))
    #expect(vorher.bericht.streichungen.map(\.ausgang) == [.gestrichen])
    let ab = Ablage.wende(streichen(kennung), auf: krypto, marktbild: coin, um: H.zeit(11))
    #expect(ab.bericht.streichungen.map(\.ausgang) == [.stehtFest(seit: H.zeit(11))])
}

@Test func geaenderteDateiBekommtDasAktuelleFormat() {
    var alt = Ablage.datei([H.vorschlag()])
    alt.format = 0
    let unveraendert = Ablage.wende(Ideenauftrag(), auf: alt, um: H.zeit(8, 40))
    #expect(unveraendert.datei.format == 0)
    #expect(unveraendert.datei.geschrieben == H.zeit(8, 30))
    let geaendert = Ablage.wende(Ablage.auftrag([Ablage.zweiter]), auf: alt, um: H.zeit(8, 40))
    #expect(geaendert.datei.format == Ideendatei.aktuellesFormat)
    #expect(geaendert.datei.geschrieben == H.zeit(8, 40))
}
