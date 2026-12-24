import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Wiederholte Vorschläge und Kennungen. Im Bestand steht, wenn nichts anderes dasteht, `H.idee()`: Long,
// "steigt auf 1005", Stop 1000, Ziel 1015, Zeitfenster 09:00 bis 12:00, Kennung mit der Nummer 1.

private let erste = "2026-12-28-TESTINDEX-1"
private let zweite = "2026-12-28-TESTINDEX-2"

private func pruefe(_ vorschlaege: [Ideenvorschlag], bestand: [Handelsidee] = [], vergeben: Set<String> = [],
                    bilder: [Marktbild] = [H.bild()], jetzt: Date = H.zeit(8, 30)) -> Ideenpruefung.Ergebnis {
    Ideenpruefung.pruefe(vorschlaege, bestand: bestand, vergebeneKennungen: vergeben,
                         marktbilder: Dictionary(uniqueKeysWithValues: bilder.map { ($0.symbol, $0) }), jetzt: jetzt)
}

@Test func gleicherVorschlagWirdNichtZweimalAngenommen() {
    // Derselbe Plan noch einmal, etwa wenn der Morgenlauf die Idee vom Vorabend bestätigt: Die Idee bleibt, wie
    // sie ist, und zählt in der Bilanz einmal. Texte, Art, Konfidenz, Ziel 2 und die Kennzeichnung "über Termin"
    // machen daraus keine neue Idee, die Schreibweise eines Kurses auch nicht.
    var nochmal = H.vorschlag(ausloeser: H.d("1005.0"), ziel2: 1025, konfidenz: .hoch, ueberTermin: true)
    nochmal.begruendung = "Anders begründet."
    nochmal.verfaelltWenn = "der Kurs unter 990 fällt"
    nochmal.art = .umkehr
    let gegenBestand = pruefe([nochmal], bestand: [H.idee()], jetzt: H.zeit(10))
    #expect(gegenBestand.angenommen.isEmpty)
    #expect(gegenBestand.abgelehnt.isEmpty)
    #expect(gegenBestand.wiederholt == [Ideenpruefung.Wiederholung(vorschlag: nochmal, kennung: erste)])
    // Auch im selben Aufruf, und mit Rand am Symbol. Die Wiederholung belegt keinen der zwei Plätze.
    let doppelt = pruefe([H.vorschlag(), H.vorschlag(symbol: " TESTINDEX "), H.vorschlag(ausloeser: 1006)])
    #expect(doppelt.angenommen.map(\.id) == [erste, zweite])
    #expect(doppelt.angenommen.map(\.ausloeser) == [1005, 1006])
    #expect(doppelt.wiederholt.map(\.kennung) == [erste])
    #expect(doppelt.wiederholt.map(\.vorschlag.symbol) == [" TESTINDEX "])
    #expect(doppelt.abgelehnt.isEmpty)
    // Eine Wiederholung braucht weder Marktbild noch ein offenes Zeitfenster: Geprüft wurde bei der Annahme.
    let spaet = Ideenpruefung.pruefe([H.vorschlag()], bestand: [H.idee()], vergebeneKennungen: [], marktbilder: [:],
                                     jetzt: H.zeit(13))
    #expect(spaet.wiederholt.map(\.kennung) == [erste])
    #expect(spaet.abgelehnt.isEmpty)
    // Ein abgelehnter Vorschlag ist keine Idee: Kommt er noch einmal, wird er noch einmal abgelehnt.
    let zweimalFalsch = pruefe([H.vorschlag(stop: 1006), H.vorschlag(stop: 1006)])
    #expect(zweimalFalsch.abgelehnt.count == 2)
    #expect(zweimalFalsch.wiederholt.isEmpty)
    // Weicht Wert, Handelstag, Richtung, Bedingung oder ein Kurs ab, ist es ein anderer Vorschlag und läuft
    // durch die Prüfung.
    let andere = [H.vorschlag(symbol: "TESTWERT"), H.vorschlag(handelstag: H.tag(2026, 12, 29)),
                  H.vorschlag(richtung: .short), H.vorschlag(bedingung: .faelltAuf), H.vorschlag(ausloeser: 1006),
                  H.vorschlag(stop: 1001), H.vorschlag(ziel1: 1016)]
    for anders in andere {
        let ergebnis = pruefe([anders], bestand: [H.idee()])
        #expect(ergebnis.wiederholt.isEmpty)
        #expect(ergebnis.angenommen.count + ergebnis.abgelehnt.count == 1)
    }
}

@Test func gleicheKurseImUeberschneidendenFensterSindEineWiederholung() {
    // Der Morgenlauf nennt die Idee vom Vorabend noch einmal, nur mit einem anderen Zeitfenster. Als zweite Idee
    // löste dieselbe Kerze beide aus, und die Bilanz zählte einen Trade doppelt. Die Idee bleibt deshalb, wie sie
    // ist, mit ihrem Fenster von 09:00 bis 12:00.
    let ueberschneidend = [(H.zeit(9, 30), H.zeit(12)), (H.zeit(9), H.zeit(11)), (H.zeit(10), H.zeit(11)),
                           (H.zeit(8), H.zeit(15)), (H.zeit(8), H.zeit(9, 0, 1)), (H.zeit(11, 59, 59), H.zeit(15))]
    for (von, bis) in ueberschneidend {
        let vorschlag = H.vorschlag(von: von, bis: bis)
        let ergebnis = pruefe([vorschlag], bestand: [H.idee()], jetzt: H.zeit(7))
        #expect(ergebnis.wiederholt == [Ideenpruefung.Wiederholung(vorschlag: vorschlag, kennung: erste)])
        #expect(ergebnis.angenommen.isEmpty)
        #expect(ergebnis.abgelehnt.isEmpty)
    }
    // Fenster, die nur aneinanderstoßen oder getrennt liegen, überschneiden sich nicht: Das ist ein zweiter
    // Versuch und eine eigene Idee.
    let getrennt = [(H.zeit(12), H.zeit(15)), (H.zeit(13), H.zeit(15)), (H.zeit(8), H.zeit(9)),
                    (H.zeit(7, 30), H.zeit(8))]
    for (von, bis) in getrennt {
        let ergebnis = pruefe([H.vorschlag(von: von, bis: bis)], bestand: [H.idee()], jetzt: H.zeit(7))
        #expect(ergebnis.wiederholt.isEmpty)
        #expect(ergebnis.abgelehnt.isEmpty)
        #expect(ergebnis.angenommen.map(\.id) == [zweite])
    }
    // Ein verkehrtes oder leeres Zeitfenster überschneidet sich mit nichts: Der Vorschlag wird abgelehnt, nicht als
    // Wiederholung bestätigt.
    for (von, bis) in [(H.zeit(11), H.zeit(10)), (H.zeit(10), H.zeit(10))] {
        let ergebnis = pruefe([H.vorschlag(von: von, bis: bis)], bestand: [H.idee()], jetzt: H.zeit(7))
        #expect(ergebnis.wiederholt.isEmpty)
        #expect(ergebnis.angenommen.isEmpty)
        #expect(ergebnis.abgelehnt.map(\.gruende) == [[.zeitfensterVerkehrt]])
    }
    // Im selben Aufruf: Der zweite Vorschlag wiederholt den ersten, der dritte ist der zweite Versuch am Nachmittag.
    let lauf = pruefe([H.vorschlag(), H.vorschlag(von: H.zeit(10), bis: H.zeit(14)),
                       H.vorschlag(von: H.zeit(12), bis: H.zeit(14))])
    #expect(lauf.angenommen.map(\.id) == [erste, zweite])
    #expect(lauf.angenommen.map(\.gueltigVon) == [H.zeit(9), H.zeit(12)])
    #expect(lauf.wiederholt.map(\.kennung) == [erste])
    // Trifft ein Vorschlag zwei Ideen, nennt die Meldung die erste des Bestands.
    let nachmittag = H.idee(id: zweite, von: H.zeit(12), bis: H.zeit(14))
    let beide = pruefe([H.vorschlag(von: H.zeit(11), bis: H.zeit(13))], bestand: [nachmittag, H.idee()])
    #expect(beide.wiederholt.map(\.kennung) == [zweite])
}

@Test func vergebeneKennungenWerdenNichtNeuVergeben() {
    // Gestrichene Ideen stehen nicht mehr im Bestand. Ihre Kennungen bleiben vergeben, sonst hinge eine alte
    // Auflösung an einer neuen Idee. Einen der zwei Plätze belegen sie nicht.
    let ergebnis = pruefe([H.vorschlag(), H.vorschlag(ausloeser: 1006)],
                          vergeben: [erste, "2026-12-28-TESTINDEX-3"])
    #expect(ergebnis.abgelehnt.isEmpty)
    #expect(ergebnis.angenommen.map(\.id) == [zweite, "2026-12-28-TESTINDEX-4"])
    // Bestand und gestrichene zusammen.
    let mitBestand = pruefe([H.vorschlag(ausloeser: 1006)], bestand: [H.idee(id: zweite)], vergeben: [erste])
    #expect(mitBestand.angenommen.map(\.id) == ["2026-12-28-TESTINDEX-3"])
    // Eine gestrichene Idee ist keine Vorlage für eine Wiederholung: Derselbe Plan wird neu angenommen.
    let neu = pruefe([H.vorschlag()], vergeben: [erste])
    #expect(neu.wiederholt.isEmpty)
    #expect(neu.angenommen.map(\.id) == [zweite])
}

@Test func kryptoPlanUeberMitternachtIstDieselbeIdee() {
    // Krypto handelt durch: Ein Fenster in der Nacht passt zum Handelstag davor und zu dem danach. Derselbe Plan
    // mit dem neuen Handelstag ist deshalb eine Wiederholung, solange sich die Fenster überschneiden.
    let coin = "TESTCOIN/EUR"
    let alt = "2026-12-28-TESTCOIN/EUR-1"
    let morgen = H.tag(2026, 12, 29)
    let nachts = (von: H.am(2026, 12, 29, 1), bis: H.am(2026, 12, 29, 8))
    let abends = pruefe([H.vorschlag(symbol: coin, von: nachts.von, bis: nachts.bis)],
                        bilder: [H.bild(symbol: coin, klasse: .krypto)], jetzt: H.zeit(23))
    #expect(abends.abgelehnt.isEmpty)
    #expect(abends.angenommen.map(\.id) == [alt])
    let neuesBild = [H.bild(symbol: coin, klasse: .krypto, handelstag: morgen)]
    let nachMitternacht = H.am(2026, 12, 29, 0, 30)
    let nochmal = H.vorschlag(symbol: coin, handelstag: morgen, von: nachts.von, bis: nachts.bis)
    let danach = pruefe([nochmal], bestand: abends.angenommen, bilder: neuesBild, jetzt: nachMitternacht)
    #expect(danach.wiederholt == [Ideenpruefung.Wiederholung(vorschlag: nochmal, kennung: alt)])
    #expect(danach.angenommen.isEmpty)
    #expect(danach.abgelehnt.isEmpty)
    // Ein Fenster danach ist ein zweiter Versuch und eine eigene Idee des neuen Handelstags.
    let spaeter = pruefe([H.vorschlag(symbol: coin, handelstag: morgen, von: nachts.bis, bis: H.am(2026, 12, 29, 12))],
                         bestand: abends.angenommen, bilder: neuesBild, jetzt: nachMitternacht)
    #expect(spaeter.wiederholt.isEmpty)
    #expect(spaeter.angenommen.map(\.id) == ["2026-12-29-TESTCOIN/EUR-1"])
    // Bei den anderen Klassen liegt das Fenster im Handelstag; dort bleibt der Handelstag Teil des Plans
    // (`gleicherVorschlagWirdNichtZweimalAngenommen`).
}
