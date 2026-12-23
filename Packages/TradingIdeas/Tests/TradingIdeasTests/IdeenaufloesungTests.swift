import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Die Idee aller Tests, wenn nichts anderes dasteht: Long, "steigt auf 1005", Stop 1000, Ziel 1015 (1 R = 5 Punkte),
// Zeitfenster 09:00 bis 12:00, spätester Schluss 22:00, angenommen um 08:30. Kerzen sind Minutenkerzen, die Kurse
// liegen ab 08:00 vor.

private func loese(_ idee: Handelsidee, _ kerzen: [Zeitkerze], kosten: Decimal = 0, kurseAb: Date = H.zeit(8),
                   kurseBis: Date = H.zeit(22)) -> Ideenaufloesung? {
    Ideenaufloesung.loese(idee, kerzen: kerzen, kosten: kosten, kurseAb: kurseAb, kurseBis: kurseBis)
}

/// Dasselbe für die Idee aller Tests.
private func loese(_ kerzen: [Zeitkerze], kosten: Decimal = 0, kurseAb: Date = H.zeit(8),
                   kurseBis: Date = H.zeit(22)) -> Ideenaufloesung? {
    loese(H.idee(), kerzen, kosten: kosten, kurseAb: kurseAb, kurseBis: kurseBis)
}

/// Kerze, die die Idee zum Auslöser 1005 auslöst, ohne Stop oder Ziel zu berühren.
private let ausloesung = H.kerze(9, 1, o: 1003, h: 1006, l: 1003, c: H.d("1005.5"))

@Test func ideeOhneAusloesungVerfaelltMitDemZeitfenster() throws {
    let kerzen = [H.kerze(9, 0, o: 1001, h: 1004, l: H.d("1000.5"), c: 1003),
                  H.kerze(9, 1, o: 1003, h: H.d("1004.9"), l: 1002, c: 1004)]
    let ausgang = try #require(loese(kerzen, kurseBis: H.zeit(12)))
    #expect(ausgang == Ideenaufloesung(ideeID: "2026-12-28-TESTINDEX-1", ausgang: .nichtAusgeloest, quelle: .kerzen,
                                       richtung: .long, risiko: 5, kosten: 0, beendetUm: H.zeit(12)))
    #expect(ausgang.punkte == nil)
    #expect(ausgang.rNachKosten == nil)
    #expect(!ausgang.ausgang.ausgeloest)
    // Solange die Kurse das Zeitfenster nicht abdecken, ist nichts entschieden.
    #expect(loese(kerzen, kurseBis: H.zeit(11, 59, 59)) == nil)
}

@Test func ausloesungZumAusloeserUndZielInEinerSpaeterenKerze() throws {
    let kerzen = [H.kerze(9, 0, o: 1003, h: 1004, l: 1002, c: H.d("1003.5")), ausloesung,
                  H.kerze(9, 2, o: H.d("1005.5"), h: 1016, l: 1005, c: H.d("1015.5"))]
    // Stop und Ziel stehen fest, sobald sie zu sehen sind: Die Kurse müssen nicht bis zum Schluss reichen.
    let ausgang = try #require(loese(kerzen, kosten: 1, kurseBis: H.zeit(9, 3)))
    #expect(ausgang == Ideenaufloesung(ideeID: "2026-12-28-TESTINDEX-1", ausgang: .ziel, quelle: .kerzen,
                                       richtung: .long, risiko: 5, kosten: 1, einstieg: 1005, ausstieg: 1015,
                                       ausgeloestUm: H.zeit(9, 1), beendetUm: H.zeit(9, 2)))
    #expect(ausgang.punkte == 10)
    #expect(ausgang.rVorKosten == 2)
    #expect(ausgang.rNachKosten == H.d("1.8"))
    // Umgekehrte Richtung: minus 10 Punkte, dann 1 Punkt Kosten.
    #expect(ausgang.rUmgekehrt == H.d("-2.2"))
}

@Test func inDerAusloeseKerzeZaehltDerStopImmer() throws {
    // Die Kerze löst aus und berührt den Stop: Das zählt, auch wenn sie zugleich das Ziel berührt.
    let mitStop = try #require(loese([H.kerze(9, 1, o: 1003, h: 1006, l: H.d("999.5"), c: 1004)], kosten: H.d("0.5")))
    #expect(mitStop.ausgang == .stop)
    #expect(mitStop.einstieg == 1005)
    #expect(mitStop.ausstieg == 1000)
    #expect(mitStop.ausgeloestUm == H.zeit(9, 1))
    #expect(mitStop.beendetUm == H.zeit(9, 1))
    #expect(mitStop.rVorKosten == -1)
    #expect(mitStop.rNachKosten == H.d("-1.1"))
    let beides = try #require(loese([H.kerze(9, 1, o: 1003, h: 1016, l: 1000, c: 1010)]))
    #expect(beides.ausgang == .stop)
    #expect(beides.rVorKosten == -1)
}

@Test func inDerAusloeseKerzeZaehltDasZielNurWennEsSicherNachDemEinstiegKam() throws {
    // Ausbruch: Die Kerze eröffnet unter dem Auslöser 1005 und läuft bis über das Ziel 1015. Der Kurs kam erst am
    // Auslöser vorbei, dann ans Ziel. Der Stop ist unberührt: Ziel, 2 R.
    let ausbruch = try #require(loese([H.kerze(9, 1, o: 1003, h: 1016, l: 1002, c: H.d("1015.5"))]))
    #expect(ausbruch.ausgang == .ziel)
    #expect(ausbruch.einstieg == 1005)
    #expect(ausbruch.ausstieg == 1015)
    #expect(ausbruch.ausgeloestUm == H.zeit(9, 1))
    #expect(ausbruch.beendetUm == H.zeit(9, 1))
    #expect(ausbruch.rVorKosten == 2)
    // Das Ziel genau berührt (Hoch 1015) zählt, knapp darunter nicht: Dann endet die Idee zum Schlusskurs.
    #expect(try #require(loese([H.kerze(9, 1, o: 1003, h: 1015, l: 1002, c: 1010)])).ausgang == .ziel)
    let knappDarunter = try #require(loese([H.kerze(9, 1, o: 1003, h: H.d("1014.9"), l: 1002, c: 1010)]))
    #expect(knappDarunter.ausgang == .schluss)
    #expect(knappDarunter.ausstieg == 1010)
    // Einstieg zur Eröffnung (Kurslücke über den Auslöser): Die ganze Kerze liegt nach dem Einstieg.
    let luecke = try #require(loese([H.kerze(9, 1, o: 1007, h: 1016, l: 1006, c: 1015)]))
    #expect(luecke.ausgang == .ziel)
    #expect(luecke.einstieg == 1007)
    #expect(luecke.rVorKosten == H.d("1.6"))
    // Berührt dieselbe Kerze auch den Stop, bleibt die Reihenfolge offen: schlechtere Lesart.
    let lueckeMitStop = try #require(loese([H.kerze(9, 1, o: 1007, h: 1016, l: 999, c: 1015)]))
    #expect(lueckeMitStop.ausgang == .stop)
    #expect(lueckeMitStop.rVorKosten == H.d("-1.4"))
    // Rücklauf: "fällt auf 995", Stop 990, Ziel 1005. Die Kerze eröffnet über dem Auslöser; ihr Hoch über dem Ziel
    // kann vor dem Einstieg gelegen haben. Das Ziel zählt hier nicht, die nächste Kerze entscheidet.
    let ruecklauf = H.idee(bedingung: .faelltAuf, ausloeser: 995, stop: 990, ziel1: 1005)
    let unklar = H.kerze(9, 1, o: 997, h: 1006, l: 994, c: 996)
    let danachSchluss = try #require(loese(ruecklauf, [unklar, H.kerze(9, 2, o: 996, h: 999, l: 995, c: 998)]))
    #expect(danachSchluss.ausgeloestUm == H.zeit(9, 1))
    #expect(danachSchluss.ausgang == .schluss)
    #expect(danachSchluss.ausstieg == 998)
    let danachZiel = try #require(loese(ruecklauf, [unklar, H.kerze(9, 2, o: 996, h: 1005, l: 995, c: 1004)]))
    #expect(danachZiel.ausgang == .ziel)
    #expect(danachZiel.beendetUm == H.zeit(9, 2))
    // Schließt die Kerze am Ziel oder dahinter, steht die Reihenfolge fest: Der Schluss ist ihr letzter Kurs und
    // kam nach dem Einstieg zu 995. Das Ziel zählt, auch wenn die nächste Kerze den Stop reißt.
    let absturz = H.kerze(9, 2, o: 1004, h: H.d("1004.5"), l: 989, c: 990)
    for schluss in [Decimal(1005), 1006] {
        let amZiel = try #require(loese(ruecklauf, [H.kerze(9, 1, o: 997, h: 1006, l: 994, c: schluss), absturz]))
        #expect(amZiel.ausgang == .ziel)
        #expect(amZiel.einstieg == 995)
        #expect(amZiel.ausstieg == 1005)
        #expect(amZiel.beendetUm == H.zeit(9, 1))
        #expect(amZiel.rVorKosten == 2)
    }
    // Schluss knapp unter dem Ziel: Die Reihenfolge bleibt offen, und die nächste Kerze stoppt die Idee aus.
    let knappUnterZiel = H.kerze(9, 1, o: 997, h: 1006, l: 994, c: H.d("1004.9"))
    #expect(try #require(loese(ruecklauf, [knappUnterZiel, absturz])).ausgang == .stop)
    // Ein berührter Stop geht in der Auslöse-Kerze immer vor, auch bei einem Schluss am Ziel.
    #expect(try #require(loese(ruecklauf, [H.kerze(9, 1, o: 997, h: 1006, l: 990, c: 1005)])).ausgang == .stop)
    // Eröffnung genau am Auslöser gilt als Einstieg zur Eröffnung: Die ganze Kerze liegt danach, das Ziel zählt.
    let genauAmAusloeser = try #require(loese(ruecklauf, [H.kerze(9, 1, o: 995, h: 1006, l: 994, c: 1000)]))
    #expect(genauAmAusloeser.ausgang == .ziel)
    #expect(genauAmAusloeser.einstieg == 995)
    // Derselbe Rücklauf mit Einstieg zur Eröffnung (die Kerze eröffnet schon unter dem Auslöser): Das Hoch liegt
    // sicher nach dem Einstieg, das Ziel zählt.
    let ruecklaufLuecke = try #require(loese(ruecklauf, [H.kerze(9, 1, o: 993, h: 1006, l: 992, c: 1004)]))
    #expect(ruecklaufLuecke.ausgang == .ziel)
    #expect(ruecklaufLuecke.einstieg == 993)
    #expect(ruecklaufLuecke.rVorKosten == H.d("2.4"))
    // Short gespiegelt. Ausbruch nach unten: "fällt auf 995", Stop 1000, Ziel 985.
    let shortAusbruch = H.idee(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    #expect(try #require(loese(shortAusbruch, [H.kerze(9, 1, o: 997, h: 998, l: 984, c: 986)])).ausgang == .ziel)
    // Verkauf in einen Anstieg: "steigt auf 1005", Stop 1010, Ziel 995. Das Tief kann vor dem Einstieg liegen.
    let shortAnstieg = H.idee(richtung: .short, bedingung: .steigtAuf, ausloeser: 1005, stop: 1010, ziel1: 995)
    let offen = try #require(loese(shortAnstieg, [H.kerze(9, 1, o: 1003, h: 1006, l: 994, c: 1004)]))
    #expect(offen.ausgang == .schluss)
    #expect(offen.ausstieg == 1004)
    // Schluss am Ziel 995 oder darunter: Das Ziel kam nach dem Einstieg.
    #expect(try #require(loese(shortAnstieg, [H.kerze(9, 1, o: 1003, h: 1006, l: 994, c: 995)])).ausgang == .ziel)
    #expect(try #require(loese(shortAnstieg, [H.kerze(9, 1, o: 1003, h: 1006, l: 994, c: H.d("995.1"))])).ausgang == .schluss)
    // Eröffnung genau am Auslöser 1005: Einstieg zur Eröffnung.
    #expect(try #require(loese(shortAnstieg, [H.kerze(9, 1, o: 1005, h: 1006, l: 994, c: 1000)])).ausgang == .ziel)
    // Derselbe Verkauf mit Einstieg zur Eröffnung (über dem Auslöser): Das Tief liegt sicher danach.
    let shortLuecke = try #require(loese(shortAnstieg, [H.kerze(9, 1, o: 1006, h: 1007, l: 994, c: 996)]))
    #expect(shortLuecke.ausgang == .ziel)
    #expect(shortLuecke.einstieg == 1006)
    #expect(shortLuecke.rVorKosten == H.d("2.2"))
}

@Test func genauErreichteNiveausZaehlen() throws {
    // Auslöser genau erreicht (Hoch 1005), danach Stop genau erreicht (Tief 1000).
    let genau = try #require(loese([H.kerze(9, 1, o: 1003, h: 1005, l: 1003, c: 1004),
                                    H.kerze(9, 2, o: 1004, h: 1004, l: 1000, c: 1001)]))
    #expect(genau.ausgeloestUm == H.zeit(9, 1))
    #expect(genau.ausgang == .stop)
    #expect(genau.rVorKosten == -1)
    // Knapp daneben zählt nicht: Hoch 1004,9 löst nicht aus, Tief 1000,1 stoppt nicht.
    let ohneAusloesung = try #require(loese([H.kerze(9, 1, o: 1003, h: H.d("1004.9"), l: 1003, c: 1004)]))
    #expect(ohneAusloesung.ausgang == .nichtAusgeloest)
    let ohneStop = try #require(loese([H.kerze(9, 1, o: 1003, h: 1005, l: 1003, c: 1004),
                                       H.kerze(9, 2, o: 1004, h: 1004, l: H.d("1000.1"), c: 1001)]))
    #expect(ohneStop.ausgang == .schluss)
    // Short, "fällt auf 995", Stop 1000, Ziel 985: Auslöser (Tief 995), Ziel (Tief 985) und Stop (Hoch 1000) genau.
    let short = H.idee(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    let einstieg = H.kerze(9, 1, o: 997, h: 998, l: 995, c: 996)
    let ziel = try #require(loese(short, [einstieg, H.kerze(9, 2, o: 996, h: 997, l: 985, c: 986)]))
    #expect(ziel.ausgeloestUm == H.zeit(9, 1))
    #expect(ziel.ausgang == .ziel)
    let stop = try #require(loese(short, [einstieg, H.kerze(9, 2, o: 996, h: 1000, l: 990, c: 999)]))
    #expect(stop.ausgang == .stop)
    let knapp = try #require(loese(short, [einstieg, H.kerze(9, 2, o: 996, h: H.d("999.9"), l: H.d("985.1"), c: 990)]))
    #expect(knapp.ausgang == .schluss)
    #expect(try #require(loese(short, [H.kerze(9, 1, o: 997, h: 998, l: H.d("995.1"), c: 996)])).ausgang == .nichtAusgeloest)
}

@Test func stopGehtVorZielWennEineKerzeBeideTrifft() throws {
    let ausgang = try #require(loese([ausloesung, H.kerze(9, 2, o: H.d("1005.5"), h: 1016, l: 999, c: 1010)]))
    #expect(ausgang.ausgang == .stop)
    #expect(ausgang.ausstieg == 1000)
    #expect(ausgang.rVorKosten == -1)
    // Ausnahme: Die Kerze eröffnet schon am Ziel oder dahinter. Die Eröffnung ist ihr erster Kurs, das Ziel kam
    // also vor dem Stop, den sie danach reißt.
    for eroeffnung in [Decimal(1015), 1017] {
        let amZiel = try #require(loese([ausloesung, H.kerze(9, 2, o: eroeffnung, h: 1018, l: 999, c: 1000)]))
        #expect(amZiel.ausgang == .ziel)
        #expect(amZiel.ausstieg == 1015)
        #expect(amZiel.beendetUm == H.zeit(9, 2))
    }
    // Knapp vor dem Ziel eröffnet: Stop und Ziel in einer Kerze, es zählt der Stop.
    let knapp = try #require(loese([ausloesung, H.kerze(9, 2, o: H.d("1014.9"), h: 1018, l: 999, c: 1000)]))
    #expect(knapp.ausgang == .stop)
    // Short: Ziel 985, Stop 1000. Eröffnung unter dem Ziel, danach Hoch über dem Stop.
    let short = H.idee(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    let einstieg = H.kerze(9, 1, o: 997, h: 998, l: 995, c: 996)
    let shortZiel = try #require(loese(short, [einstieg, H.kerze(9, 2, o: 984, h: 1001, l: 983, c: 999)]))
    #expect(shortZiel.ausgang == .ziel)
    #expect(shortZiel.ausstieg == 985)
}

@Test func kurslueckenBeimEinstiegUndBeimAusstieg() throws {
    // Die erste Kerze im Fenster eröffnet schon über dem Auslöser: Einstieg zur Eröffnung, 1 R bleibt 5 Punkte.
    let lueckeRein = try #require(loese([H.kerze(9, 0, o: 1007, h: 1008, l: H.d("1006.5"), c: H.d("1007.5")),
                                         H.kerze(9, 1, o: H.d("1007.5"), h: 1015, l: 1007, c: H.d("1014.9"))]))
    #expect(lueckeRein.ausgang == .ziel)
    #expect(lueckeRein.einstieg == 1007)
    #expect(lueckeRein.punkte == 8)
    #expect(lueckeRein.rVorKosten == H.d("1.6"))
    // Eröffnung hinter dem Stop: Ausstieg zur Eröffnung, also schlechter als der Stop.
    let durchDenStop = try #require(loese([ausloesung, H.kerze(9, 2, o: 998, h: 999, l: 997, c: H.d("998.5"))]))
    #expect(durchDenStop.ausgang == .stop)
    #expect(durchDenStop.ausstieg == 998)
    #expect(durchDenStop.rVorKosten == H.d("-1.4"))
    // Eröffnung hinter dem Ziel: Es zählt das Ziel, nicht der bessere Kurs.
    let ueberDasZiel = try #require(loese([ausloesung, H.kerze(9, 2, o: 1017, h: 1018, l: 1016, c: 1017)]))
    #expect(ueberDasZiel.ausgang == .ziel)
    #expect(ueberDasZiel.ausstieg == 1015)
    #expect(ueberDasZiel.rVorKosten == 2)
}

@Test func einstiegHinterStopOderZielIstUebersprungen() throws {
    // Der Kurs eröffnet am Ziel: Niemand steigt dort noch ein. Kein Trade, kein Ergebnis.
    let amZiel = try #require(loese([H.kerze(9, 0, o: 1015, h: 1016, l: 1014, c: 1015),
                                     H.kerze(9, 1, o: 1015, h: 1030, l: 990, c: 1000)], kurseBis: H.zeit(9, 2)))
    #expect(amZiel == Ideenaufloesung(ideeID: "2026-12-28-TESTINDEX-1", ausgang: .uebersprungen, quelle: .kerzen,
                                      richtung: .long, risiko: 5, kosten: 0, beendetUm: H.zeit(9)))
    #expect(amZiel.rNachKosten == nil)
    // Rücklauf: "fällt auf 995", Stop 990, Ziel 1005. Der Kurs eröffnet unter dem Stop.
    let ruecklauf = H.idee(bedingung: .faelltAuf, ausloeser: 995, stop: 990, ziel1: 1005)
    let unterDemStop = try #require(loese(ruecklauf, [H.kerze(9, 0, o: 989, h: 991, l: 988, c: 990)]))
    #expect(unterDemStop.ausgang == .uebersprungen)
    #expect(try #require(loese(ruecklauf, [H.kerze(9, 0, o: 990, h: 991, l: 988, c: 990)])).ausgang == .uebersprungen)
    // Eröffnung zwischen Auslöser und Stop: besserer Einstieg, der Trade läuft.
    let besser = try #require(loese(ruecklauf, [H.kerze(9, 0, o: 993, h: 994, l: H.d("992.5"), c: H.d("993.5")),
                                                H.kerze(9, 1, o: H.d("993.5"), h: 1005, l: 993, c: 1004)]))
    #expect(besser.ausgang == .ziel)
    #expect(besser.einstieg == 993)
    #expect(besser.rVorKosten == H.d("2.4"))
    // Short, "fällt auf 995", Stop 1000, Ziel 985: Eröffnung am Ziel oder darunter ist übersprungen, knapp
    // darüber ein Einstieg zur Eröffnung.
    let short = H.idee(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    for eroeffnung in [Decimal(985), 984] {
        let kerze = H.kerze(9, 0, o: eroeffnung, h: 986, l: 983, c: 984)
        #expect(try #require(loese(short, [kerze])).ausgang == .uebersprungen)
    }
    let knappDavor = try #require(loese(short, [H.kerze(9, 0, o: H.d("985.1"), h: 986, l: H.d("985.05"), c: H.d("985.5"))]))
    #expect(knappDavor.ausgang == .schluss)
    #expect(knappDavor.einstieg == H.d("985.1"))
}

@Test func ruecklaufWirdZumAusloeserGekauftUndInDerselbenKerzeGestoppt() throws {
    let ruecklauf = H.idee(bedingung: .faelltAuf, ausloeser: 995, stop: 990, ziel1: 1005)
    // Eröffnung über dem Auslöser, Tief unter dem Stop: gekauft zu 995, gestoppt zu 990.
    let ausgang = try #require(loese(ruecklauf, [H.kerze(9, 0, o: 997, h: 998, l: H.d("989.5"), c: 991)]))
    #expect(ausgang.ausgang == .stop)
    #expect(ausgang.einstieg == 995)
    #expect(ausgang.ausstieg == 990)
    #expect(ausgang.rVorKosten == -1)
    // Das Tief erreicht den Auslöser nicht: keine Auslösung.
    #expect(try #require(loese(ruecklauf, [H.kerze(9, 0, o: 997, h: 998, l: H.d("995.1"), c: 996)],
                               kurseBis: H.zeit(12))).ausgang == .nichtAusgeloest)
}

@Test func shortIdeenSpiegelnDieRegeln() throws {
    // Short, "fällt auf 995", Stop 1000, Ziel 985.
    let short = H.idee(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    let einstieg = H.kerze(9, 1, o: H.d("996.5"), h: 997, l: H.d("994.5"), c: 995)
    let ziel = try #require(loese(short, [einstieg, H.kerze(9, 2, o: 995, h: H.d("995.5"), l: H.d("984.5"), c: 985)], kosten: 1))
    #expect(ziel.ausgang == .ziel)
    #expect(ziel.einstieg == 995)
    #expect(ziel.ausstieg == 985)
    #expect(ziel.punkte == 10)
    #expect(ziel.rNachKosten == H.d("1.8"))
    #expect(ziel.rUmgekehrt == H.d("-2.2"))
    // Eröffnung über dem Stop: Ausstieg zur Eröffnung.
    let stop = try #require(loese(short, [einstieg, H.kerze(9, 2, o: 1002, h: 1003, l: 1001, c: 1002)]))
    #expect(stop.ausgang == .stop)
    #expect(stop.ausstieg == 1002)
    #expect(stop.rVorKosten == H.d("-1.4"))
    // Stop in der Auslöse-Kerze zählt auch hier.
    let sofort = try #require(loese(short, [H.kerze(9, 1, o: 996, h: 1000, l: 994, c: 999)]))
    #expect(sofort.ausgang == .stop)
    #expect(sofort.ausstieg == 1000)
    // Short in einen Anstieg: "steigt auf 1005", Stop 1010, Ziel 995.
    let inDenAnstieg = H.idee(richtung: .short, bedingung: .steigtAuf, ausloeser: 1005, stop: 1010, ziel1: 995)
    let verkauft = try #require(loese(inDenAnstieg, [H.kerze(9, 1, o: 1003, h: H.d("1005.5"), l: 1002, c: 1004),
                                                     H.kerze(9, 2, o: 1004, h: H.d("1004.5"), l: 994, c: 995)]))
    #expect(verkauft.ausgang == .ziel)
    #expect(verkauft.einstieg == 1005)
    #expect(verkauft.rVorKosten == 2)
    // Eröffnung über dem Stop der Short-Idee: übersprungen.
    #expect(try #require(loese(inDenAnstieg, [H.kerze(9, 1, o: 1010, h: 1011, l: 1009, c: 1010)])).ausgang == .uebersprungen)
}

@Test func ohneStopUndZielEndetDieIdeeZumLetztenKursVorDemSchluss() throws {
    let kerzen = [ausloesung, H.kerze(9, 2, o: H.d("1005.5"), h: 1009, l: 1004, c: 1008),
                  H.kerze(21, 58, o: 1009, h: 1011, l: 1008, c: 1010),
                  // Diese Kerze endet nach 22:00 und zählt nicht, auch wenn sie den Stop reißt.
                  H.kerze(21, 59, o: 1010, h: 1010, l: 990, c: 991, dauer: 120)]
    let ausgang = try #require(loese(kerzen, kosten: 1, kurseBis: H.zeit(23)))
    #expect(ausgang.ausgang == .schluss)
    #expect(ausgang.ausstieg == 1010)
    #expect(ausgang.beendetUm == H.zeit(21, 59))
    #expect(ausgang.rVorKosten == 1)
    #expect(ausgang.rNachKosten == H.d("0.8"))
    // Reichen die Kurse noch nicht bis zum Schluss, läuft die Idee.
    #expect(loese(kerzen, kurseBis: H.zeit(21, 59, 59)) == nil)
    // Nur die Auslöse-Kerze: Schluss zu ihrem Schlusskurs.
    let nurAusloesung = try #require(loese([ausloesung]))
    #expect(nurAusloesung.ausgang == .schluss)
    #expect(nurAusloesung.ausstieg == H.d("1005.5"))
    #expect(nurAusloesung.beendetUm == H.zeit(9, 2))
    #expect(nurAusloesung.rVorKosten == H.d("0.1"))
}

@Test func ungepruefteIdeeWirdNichtAufgeloest() {
    let stopFalsch = H.idee(stop: 1006)
    let zielFalsch = H.idee(ziel1: 1004)
    for idee in [stopFalsch, zielFalsch] {
        #expect(loese(idee, [ausloesung]) == nil)
        #expect(Ideenaufloesung.vonHand(idee, .stop, kosten: 0, um: H.zeit(22)) == nil)
    }
}

@Test func aufloesungKommtAusJsonGenauZurueckUndKostenSindNieNegativ() throws {
    let ausgang = try #require(loese([ausloesung, H.kerze(9, 2, o: H.d("1005.5"), h: 1016, l: 1005, c: H.d("1015.5"))],
                                     kosten: H.d("0.75")))
    let json = try H.json(ausgang)
    #expect(json == #"{"ausgang":"ziel","ausgeloestUm":"2026-12-28T08:01:00Z","ausstieg":"1015","#
        + #""beendetUm":"2026-12-28T08:02:00Z","einstieg":"1005","ideeID":"2026-12-28-TESTINDEX-1","kosten":"0.75","#
        + #""quelle":"kerzen","richtung":"long","risiko":"5"}"#)
    #expect(try JSONDecoder().decode(Ideenaufloesung.self, from: Data(json.utf8)) == ausgang)
    // Kosten unter null zählen als null, auch wenn sie so in einer Datei stehen.
    let negativ = json.replacingOccurrences(of: #""kosten":"0.75""#, with: #""kosten":"-2""#)
    let ausDatei = try JSONDecoder().decode(Ideenaufloesung.self, from: Data(negativ.utf8))
    #expect(ausDatei.rVorKosten == 2)
    #expect(ausDatei.rNachKosten == 2)
    #expect(ausDatei.rUmgekehrt == -2)
    let ohne = try #require(loese([H.kerze(9, 0, o: 1001, h: 1004, l: 1000, c: 1003)], kosten: -3, kurseBis: H.zeit(12)))
    #expect(ohne.kosten == 0)
    #expect(try H.json(ohne) == #"{"ausgang":"nichtAusgeloest","#
        + #""beendetUm":"2026-12-28T11:00:00Z","ideeID":"2026-12-28-TESTINDEX-1","kosten":"0","quelle":"kerzen","#
        + #""richtung":"long","risiko":"5"}"#)
}
