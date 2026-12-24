import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Die Probe (Doc 02 Nr. 95): Urteil über die ersten 50 ausgelösten Ideen oder am Stichtag.
// Die Ideen und ihre Ergebnisse stehen in Bilanzhilfen.swift.

@Test func probeLaeuftBisFuenfzigAusgeloesteIdeen() {
    let zehn = urteil([reihe(wechsel(10, 2, -1))], heute: tag(10))
    #expect(zehn == Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 10, erwartungswert: H.d("0.5"), konfidenz: .offen))
    #expect(zehn.zeigtEinstiege)
    #expect(zehn.zeigtKonfidenz)
    #expect(zehn.nochNichtBewertet)
    // 49 ausgelöste und fünf nicht ausgelöste Ideen: Nur ausgelöste zählen bis 50.
    let fastVoll = urteil([reihe(wechsel(49, 2, -1) + [nil, nil, nil, nil, nil])], heute: tag(54))
    #expect(fastVoll.stand == .laeuft)
    #expect(fastVoll.ausgeloest == 49)
}

@Test func probeBestehtMitErwartungswertUeberNull() {
    let bestanden = urteil([reihe(wechsel(50, 2, -1))], heute: tag(50))
    #expect(bestanden == Ideenbilanz.Probeurteil(stand: .bestanden, ausgeloest: 50, erwartungswert: H.d("0.5"),
                                                 konfidenz: .nichtPruefbar))
    #expect(bestanden.zeigtEinstiege)
    #expect(bestanden.zeigtKonfidenz)
    #expect(!bestanden.nochNichtBewertet)
}

@Test func probeKipptBeiNullOderDarunter() {
    // Genau null ist nicht "über null": gekippt.
    let nullsumme = reihe(wechsel(50, 1, -1))
    let gekippt = urteil([nullsumme], heute: tag(50))
    #expect(gekippt == Ideenbilanz.Probeurteil(stand: .gekippt, ausgeloest: 50, erwartungswert: 0, konfidenz: .nichtPruefbar))
    #expect(!gekippt.zeigtEinstiege)
    #expect(!gekippt.nochNichtBewertet)
    #expect(urteil([reihe(wechsel(50, 1, -2))], heute: tag(50)).stand == .gekippt)
    // Eine 51. Idee mit großem Gewinn ändert nichts mehr, auch wenn sie in der Liste vorn steht.
    let spaeter = idee(60)
    let mitNachzuegler = Ideenbilanz.berechne(ideen: [spaeter] + nullsumme.ideen,
                                              aufloesungen: [ergebnis(spaeter, r: 100)] + nullsumme.ausgaenge,
                                              heute: tag(61))
    #expect(mitNachzuegler.probe == gekippt)
    #expect(mitNachzuegler.gesamt.ausgeloest == 51)
    #expect(mitNachzuegler.gesamt.summeR == 100)
    // Steht dieselbe Idee zeitlich vorn, gehört sie zu den ersten 50.
    let frueher = idee(-1)
    let mitVorlaeufer = Ideenbilanz.berechne(ideen: nullsumme.ideen + [frueher],
                                             aufloesungen: nullsumme.ausgaenge + [ergebnis(frueher, r: 100)],
                                             heute: tag(61))
    #expect(mitVorlaeufer.probe.stand == .bestanden)
    #expect(mitVorlaeufer.probe.ausgeloest == 50)
    #expect(mitVorlaeufer.probe.erwartungswert == H.d("2.02"))
}

@Test func probeEndetAmStichtagAuchMitWenigerIdeen() {
    #expect(tag(93) == H.tag(2027, 3, 31))
    let fuenfunddreissig = reihe(wechsel(35, 2, -1))
    // Am Stichtag selbst läuft die Probe noch, am Tag danach wird gewertet (18 mal +2, 17 mal −1).
    #expect(urteil([fuenfunddreissig], heute: H.tag(2027, 3, 31)).stand == .laeuft)
    let gewertet = urteil([fuenfunddreissig], heute: H.tag(2027, 4, 1))
    #expect(gewertet.stand == .bestanden)
    #expect(gewertet.ausgeloest == 35)
    #expect(gewertet.erwartungswert == Decimal(19) / Decimal(35))
    #expect(urteil([reihe(wechsel(30, -1, 1))], heute: H.tag(2027, 4, 1)).stand == .gekippt)
    // 29 ausgelöste Ideen reichen nicht für ein Urteil.
    let zuWenig = urteil([reihe(wechsel(29, 2, -1))], heute: H.tag(2027, 4, 1))
    #expect(zuWenig.stand == .nichtAuswertbar)
    #expect(zuWenig.ausgeloest == 29)
    #expect(zuWenig.konfidenz == .offen)
    #expect(zuWenig.zeigtEinstiege)
    #expect(zuWenig.nochNichtBewertet)
    #expect(urteil([], heute: H.tag(2027, 4, 1)).stand == .nichtAuswertbar)
}

/// 49 aufgelöste Ideen an den Tagen 0 bis 48 mit der Summe 0,5 R, dazu am Tag 49 zwei Ideen: A mit dem früheren
/// Zeitfenster (08:00 bis 09:00) und B mit dem späteren (09:00 bis 12:00). B ist am Stop beendet.
private func kurzVorDemUrteil() -> (bisher: (ideen: [Handelsidee], ausgaenge: [Ideenaufloesung]), a: Handelsidee,
                                    b: Handelsidee, bAmStop: Ideenaufloesung) {
    let bisher = reihe(wechsel(48, 1, -1) + [H.d("0.5")])
    let tag49 = tag(49)
    let a = H.idee(id: "\(tag49)-TESTWERT-1", symbol: "TESTWERT", handelstag: tag49, von: H.zeit(8), bis: H.zeit(9))
    let b = H.idee(id: "\(tag49)-TESTINDEX-1", handelstag: tag49)
    return (bisher, a, b, ergebnis(b, r: -1))
}

@Test func urteilWartetAufOffeneIdeenDieNochInDieStichprobeFallen() {
    let (bisher, a, b, bAmStop) = kurzVorDemUrteil()
    func probe(_ ausgaengeDazu: [Ideenaufloesung], heute: Journaltag = tag(49),
               dazu: [Handelsidee] = []) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: bisher.ideen + [b, a] + dazu, aufloesungen: bisher.ausgaenge + ausgaengeDazu,
                             heute: heute).probe
    }
    // B ist die 50. aufgelöste Idee, die Summe wäre −0,5 R: gekippt. Aber A steht in der Folge vor B und ist noch
    // offen. Erreicht A am Abend ihr Ziel, gehört A zu den ersten 50 und B nicht mehr. Bis dahin: kein Urteil.
    #expect(probe([bAmStop]) == Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 50, erwartungswert: H.d("-0.01"),
                                                        konfidenz: .offen, wartetAuf: 1))
    #expect(probe([bAmStop]).zeigtEinstiege)
    #expect(probe([bAmStop]).nochNichtBewertet)
    // A am Ziel: 0,5 + 2 = 2,5 R über 50 Ideen, bestanden. B ist die 51. und zählt nicht.
    #expect(probe([bAmStop, ergebnis(a, r: 2)]) == Ideenbilanz.Probeurteil(
        stand: .bestanden, ausgeloest: 50, erwartungswert: H.d("0.05"), konfidenz: .nichtPruefbar))
    // A nicht ausgelöst: Es bleibt bei B als 50. Idee, gekippt.
    #expect(probe([bAmStop, ohneTrade(a)]) == Ideenbilanz.Probeurteil(
        stand: .gekippt, ausgeloest: 50, erwartungswert: H.d("-0.01"), konfidenz: .nichtPruefbar))
    // Eine Auflösung "ausgelöst" ohne Kurse ist keine: A gilt weiter als offen.
    let ohneKurse = Ideenaufloesung(ideeID: a.id, ausgang: .ziel, quelle: .hand, richtung: .long, risiko: 5, kosten: 0)
    #expect(probe([bAmStop, ohneKurse]).wartetAuf == 1)
    // Eine offene Idee hinter der 50. ändert die Stichprobe nicht mehr und hält nichts auf: späteres Fenster am
    // selben Tag, oder ein späterer Tag.
    let spaeter = H.idee(id: "\(tag(49))-TESTETF-1", symbol: "TESTETF", handelstag: tag(49), von: H.zeit(13),
                         bis: H.zeit(14))
    let morgen = H.idee(id: "\(tag(50))-TESTINDEX-1", handelstag: tag(50))
    #expect(probe([bAmStop, ohneTrade(a)], dazu: [spaeter, morgen]).stand == .gekippt)
    #expect(probe([bAmStop, ohneTrade(a)], dazu: [spaeter, morgen]).wartetAuf == 0)
}

@Test func offeneIdeeHaeltDasUrteilHoechstensSiebenTageAuf() {
    let (bisher, a, b, bAmStop) = kurzVorDemUrteil()
    func stand(_ heute: Journaltag, frist: Int? = nil) -> Ideenbilanz.Probeurteil {
        var probe = Ideenbilanz.Probe()
        if let frist { probe.fristOffen = frist }
        return Ideenbilanz.berechne(ideen: bisher.ideen + [a, b], aufloesungen: bisher.ausgaenge + [bAmStop],
                                    heute: heute, probe: probe).probe
    }
    // A bleibt offen (niemand löst sie auf). Sieben Tage nach ihrem Handelstag wartet das Urteil noch, am achten
    // nicht mehr: Sonst bliebe die Probe für immer stehen.
    #expect(stand(tag(56)).stand == .laeuft)
    #expect(stand(tag(56)).wartetAuf == 1)
    #expect(stand(tag(57)) == Ideenbilanz.Probeurteil(stand: .gekippt, ausgeloest: 50, erwartungswert: H.d("-0.01"),
                                                      konfidenz: .nichtPruefbar))
    // Die Frist ist einstellbar.
    #expect(stand(tag(50), frist: 0).stand == .gekippt)
    #expect(stand(tag(49), frist: 0).wartetAuf == 1)
    #expect(stand(tag(70), frist: 30).wartetAuf == 1)
}

@Test func nachDemStichtagWartetDasUrteilAufOffeneIdeenBisZumStichtag() {
    // 35 aufgelöste Ideen (bestanden, siehe oben) und eine offene am Stichtag selbst, dem 31.03.2027.
    let fuenfunddreissig = reihe(wechsel(35, 2, -1))
    let amStichtag = idee(93)
    func stand(_ heute: Journaltag, offen: Handelsidee = amStichtag) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: fuenfunddreissig.ideen + [offen], aufloesungen: fuenfunddreissig.ausgaenge,
                             heute: heute).probe
    }
    // Am Stichtag läuft die Probe ohnehin noch; das ist kein Warten auf eine Idee.
    #expect(stand(H.tag(2027, 3, 31)) == Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 35,
                                                                 erwartungswert: Decimal(19) / Decimal(35),
                                                                 konfidenz: .offen))
    // Danach wartet das Urteil auf die offene Idee, bis zum siebten Tag nach ihrem Handelstag.
    #expect(stand(H.tag(2027, 4, 1)).stand == .laeuft)
    #expect(stand(H.tag(2027, 4, 1)).wartetAuf == 1)
    #expect(stand(H.tag(2027, 4, 7)).wartetAuf == 1)
    #expect(stand(H.tag(2027, 4, 8)).stand == .bestanden)
    #expect(stand(H.tag(2027, 4, 8)).wartetAuf == 0)
    // Eine offene Idee nach dem Stichtag gehört nicht zur Probe und hält nichts auf.
    #expect(stand(H.tag(2027, 4, 2), offen: idee(94)).stand == .bestanden)
    // Auch "nicht auswertbar" ist ein Urteil und wartet: Die offene Idee könnte die dreißigste sein.
    let neunundzwanzig = reihe(wechsel(29, 2, -1))
    func knapp(_ heute: Journaltag) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: neunundzwanzig.ideen + [amStichtag], aufloesungen: neunundzwanzig.ausgaenge,
                             heute: heute).probe
    }
    #expect(knapp(H.tag(2027, 4, 7)).stand == .laeuft)
    #expect(knapp(H.tag(2027, 4, 7)).wartetAuf == 1)
    #expect(knapp(H.tag(2027, 4, 8)).stand == .nichtAuswertbar)
    #expect(knapp(H.tag(2027, 4, 8)).wartetAuf == 0)
}

@Test func spaeterAngenommeneIdeeRuecktNichtVorEineSchonGewerteteIdee() {
    let (bisher, _, b, _) = kurzVorDemUrteil()
    func probe(_ dazu: [Handelsidee], _ ausgaenge: [Ideenaufloesung] = []) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: bisher.ideen + [b] + dazu,
                             aufloesungen: bisher.ausgaenge + [ergebnis(b, r: 2)] + ausgaenge, heute: tag(49)).probe
    }
    // B (Fenster 09:00 bis 12:00, angenommen um 08:30) erreicht ihr Ziel und ist die 50. Idee: 0,5 + 2 = 2,5 R.
    let bestanden = Ideenbilanz.Probeurteil(stand: .bestanden, ausgeloest: 50, erwartungswert: H.d("0.05"),
                                            konfidenz: .nichtPruefbar)
    #expect(probe([]) == bestanden)
    // Danach nimmt Henry um 10:00 eine Idee an, deren Fenster seit 08:00 läuft. Sie gilt erst ab 10:00 und steht
    // deshalb hinter B: Das Urteil bleibt, ob sie offen ist oder am Stop endet.
    let nachzuegler = H.idee(id: "\(tag(49))-TESTWERT-1", symbol: "TESTWERT", handelstag: tag(49), von: H.zeit(8),
                             bis: H.zeit(16), angenommen: H.zeit(10))
    #expect(nachzuegler.beginn == H.zeit(10))
    #expect(probe([nachzuegler]) == bestanden)
    #expect(probe([nachzuegler], [ergebnis(nachzuegler, r: -1)]) == bestanden)
    // Dieselbe Idee, schon um 08:30 angenommen, gilt ab 08:30 und steht vor B: Auf sie wartet das Urteil, und
    // am Stop macht sie B zur 51. Idee (0,5 − 1 = −0,5 R).
    let frueh = H.idee(id: "\(tag(49))-TESTWERT-1", symbol: "TESTWERT", handelstag: tag(49), von: H.zeit(8),
                       bis: H.zeit(16))
    #expect(frueh.beginn == H.zeit(8, 30))
    #expect(probe([frueh]).wartetAuf == 1)
    #expect(probe([frueh], [ergebnis(frueh, r: -1)]) == Ideenbilanz.Probeurteil(
        stand: .gekippt, ausgeloest: 50, erwartungswert: H.d("-0.01"), konfidenz: .nichtPruefbar))
}

@Test func volleStichprobeWartetNurAufOffeneIdeenVorIhrerLetzten() {
    var probe = Ideenbilanz.Probe()
    probe.zielAusgeloest = 2
    probe.mindestAusgeloest = 1
    probe.stichtag = tag(9)
    let entschieden = Ideenbilanz.Probeurteil(stand: .bestanden, ausgeloest: 2, erwartungswert: H.d("0.5"),
                                              konfidenz: .nichtPruefbar)
    // Zwei aufgelöste Ideen: am Vortag (−1 R) und am 28.12. mit der Nummer 2 (+2 R). Die Stichprobe ist voll.
    let vortag = idee(-1)
    let zweite = H.idee(id: "2026-12-28-TESTINDEX-2")
    func amSelbenTag(_ offen: [Handelsidee]) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: [zweite, vortag] + offen,
                             aufloesungen: [ergebnis(zweite, r: 2), ergebnis(vortag, r: -1)], heute: H.handelstag,
                             probe: probe).probe
    }
    #expect(amSelbenTag([]) == entschieden)
    // Gleicher Tag, gleicher Beginn: Die Kennung entscheidet. Nummer 1 steht vor der letzten Idee der Stichprobe
    // (Nummer 2) und hält das Urteil auf, Nummer 3 steht dahinter.
    let erste = H.idee(id: "2026-12-28-TESTINDEX-1", ausloeser: 1006)
    let dritte = H.idee(id: "2026-12-28-TESTINDEX-3", ausloeser: 1007)
    #expect(amSelbenTag([erste]) == Ideenbilanz.Probeurteil(stand: .laeuft, ausgeloest: 2, erwartungswert: H.d("0.5"),
                                                           konfidenz: .offen, wartetAuf: 1))
    #expect(amSelbenTag([dritte]) == entschieden)
    // Zwei offene Ideen davor: Das Urteil wartet auf beide.
    let frueh = H.idee(id: "2026-12-28-TESTWERT-1", symbol: "TESTWERT", von: H.zeit(8), bis: H.zeit(9))
    #expect(amSelbenTag([dritte, erste, frueh]).wartetAuf == 2)
    // Nach dem Stichtag (Tag 9) gilt dasselbe. Stichprobe: Vortag und Tag 8. Eine offene Idee vom Tag 5 steht davor
    // und hält auf; eine vom Tag 9 steht dahinter und hält nichts auf, obwohl sie zur Probe gehört und ihre Frist
    // noch läuft.
    let achter = idee(8)
    func nachStichtag(_ offen: Handelsidee) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: [achter, vortag, offen],
                             aufloesungen: [ergebnis(achter, r: 2), ergebnis(vortag, r: -1)], heute: tag(10),
                             probe: probe).probe
    }
    #expect(nachStichtag(idee(5)).wartetAuf == 1)
    #expect(nachStichtag(idee(9)) == entschieden)
}

/// Ausgelöste Idee am Tag `nr` mit 1 R = `risiko` Punkten und einem Ergebnis von `punkte` Punkten, ohne Kosten.
private func fall(_ nr: Int, risiko: Decimal = 3, punkte: Decimal,
                  konfidenz: Konfidenz = .mittel) -> (idee: Handelsidee, ausgang: Ideenaufloesung) {
    let idee = H.idee(id: "\(tag(nr))-TESTINDEX-1", handelstag: tag(nr), stop: 1005 - risiko, konfidenz: konfidenz)
    return (idee, Ideenaufloesung(ideeID: idee.id, ausgang: .schluss, quelle: .kerzen, richtung: .long,
                                  risiko: idee.risiko, kosten: 0, einstieg: 1005, ausstieg: 1005 + punkte))
}

@Test func amRechenrestEinerDivisionHaengtKeinUrteil() {
    var probe = Ideenbilanz.Probe()
    probe.zielAusgeloest = 4
    probe.mindestAusgeloest = 1
    func stand(_ faelle: [(idee: Handelsidee, ausgang: Ideenaufloesung)]) -> Ideenbilanz.Probeurteil {
        Ideenbilanz.berechne(ideen: faelle.map(\.idee), aufloesungen: faelle.map(\.ausgang), heute: tag(20),
                             probe: probe).probe
    }
    // 1 R = 3 Punkte, ein Punkt ist also ein Drittel R. Dreimal minus ein Drittel und einmal plus eins sind genau
    // null. Als Decimal ist dreimal ein Drittel aber nicht eins: Es bleibt ein Rest in der letzten Stelle. Gekippt
    // ist die Probe trotzdem, gleich in welcher Folge die vier stehen.
    for reihe in [[-1, -1, -1, 3], [3, -1, -1, -1], [-1, 3, -1, -1]] {
        let nullsumme = stand(reihe.enumerated().map { fall($0.offset, punkte: Decimal($0.element)) })
        #expect(nullsumme.stand == .gekippt)
        #expect(nullsumme.ausgeloest == 4)
    }
    // Ein Hundertstel Punkt mehr ist ein echter Gewinn.
    let knapp = [fall(0, punkte: -1), fall(1, punkte: -1), fall(2, punkte: -1), fall(3, punkte: H.d("3.01"))]
    #expect(stand(knapp).stand == .bestanden)
    // Dasselbe mit drei Ideen: zwei Drittel minus zweimal ein Drittel.
    probe.zielAusgeloest = 3
    #expect(stand([fall(0, punkte: 2), fall(1, punkte: -1), fall(2, punkte: -1)]).stand == .gekippt)
    #expect(stand([fall(0, punkte: 2), fall(1, punkte: -1), fall(2, punkte: H.d("-0.99"))]).stand == .bestanden)
    // Verglichen wird auf zwölf Stellen: Ein Mittel von einem Billionstel R ist über null, ein Drittel davon nicht.
    let billionstel = H.d("0.000000001")
    #expect(stand([fall(0, risiko: 1000, punkte: 3 * billionstel), fall(1, punkte: 0), fall(2, punkte: 0)]).stand
        == .bestanden)
    #expect(stand([fall(0, risiko: 1000, punkte: billionstel), fall(1, punkte: 0), fall(2, punkte: 0)]).stand
        == .gekippt)
    // Dasselbe beim Vergleich der Stufen: Beide Reihen ergeben zusammen einen Punkt, im Mittel also je ein
    // Fünfzehntel R. Als Decimal weichen die zwei Mittel in der letzten Stelle voneinander ab, weil die Drittel in
    // anderer Folge addiert werden. "Hoch" war trotzdem nicht besser, gleich welche Reihe in welcher Stufe steht.
    probe.zielAusgeloest = 10
    let reiheA = [-1, -1, -1, 0, 4]
    let reiheB = [-2, -2, 1, 2, 2]
    for (hoch, niedrig) in [(reiheA, reiheB), (reiheB, reiheA)] {
        let obere = hoch.enumerated().map { fall($0.offset, punkte: Decimal($0.element), konfidenz: .hoch) }
        let untere = niedrig.enumerated().map { fall(5 + $0.offset, punkte: Decimal($0.element), konfidenz: .niedrig) }
        let gleich = stand(obere + untere)
        #expect(gleich.stand == .bestanden)
        #expect(gleich.konfidenz == .widerlegt)
    }
    // Ein Punkt mehr in der hohen Stufe ist ein echter Unterschied.
    let besser = [-1, -1, -1, 0, 5].enumerated().map { fall($0.offset, punkte: Decimal($0.element), konfidenz: .hoch) }
    let rest = reiheB.enumerated().map { fall(5 + $0.offset, punkte: Decimal($0.element), konfidenz: .niedrig) }
    #expect(stand(besser + rest).konfidenz == .belegt)
}

@Test func ideenNachDemStichtagZaehlenNichtZurProbe() {
    let bisStichtag = reihe(wechsel(30, 2, -1), ab: tag(64))
    #expect(bisStichtag.ideen.last?.handelstag == H.tag(2027, 3, 31))
    let danach = reihe(wechsel(25, 10, 10), ab: H.tag(2027, 4, 1))
    let probe = urteil([danach, bisStichtag], heute: H.tag(2027, 5, 1))
    #expect(probe == Ideenbilanz.Probeurteil(stand: .bestanden, ausgeloest: 30, erwartungswert: H.d("0.5"),
                                             konfidenz: .nichtPruefbar))
    // Nur Ideen nach dem Stichtag: nichts zu werten.
    #expect(urteil([danach], heute: H.tag(2027, 5, 1)) == Ideenbilanz.Probeurteil(
        stand: .nichtAuswertbar, ausgeloest: 0, erwartungswert: nil, konfidenz: .offen))
}

@Test func konfidenzIstBelegtWennHochBesserWarAlsNiedrig() {
    // Je Zehnerblock: fünfmal "hoch" und fünfmal "niedrig".
    let stufe: (Int) -> Konfidenz = { $0.isMultiple(of: 2) ? .hoch : .niedrig }
    let belegt = urteil([reihe(wechsel(50, 2, -1), konfidenz: stufe)], heute: tag(50))
    #expect(belegt.stand == .bestanden)
    #expect(belegt.konfidenz == .belegt)
    #expect(belegt.zeigtKonfidenz)
    // "Hoch" und "niedrig" gleich gut: nicht besser, also widerlegt.
    let gleich = urteil([reihe(wechsel(50, 1, 1), konfidenz: stufe)], heute: tag(50))
    #expect(gleich.stand == .bestanden)
    #expect(gleich.konfidenz == .widerlegt)
    #expect(!gleich.zeigtKonfidenz)
    #expect(gleich.zeigtEinstiege)
    #expect(urteil([reihe(wechsel(50, -1, 2), konfidenz: stufe)], heute: tag(50)).konfidenz == .widerlegt)
    // Das Urteil über die Konfidenz gibt es auch, wenn die Probe gekippt ist.
    let gekippt = urteil([reihe(wechsel(50, 1, -2), konfidenz: stufe)], heute: tag(50))
    #expect(gekippt.stand == .gekippt)
    #expect(gekippt.konfidenz == .belegt)
}

@Test func konfidenzBrauchtFuenfIdeenJeStufe() {
    // Vier Ideen "niedrig", der Rest "hoch": zu wenig für einen Vergleich.
    let vier = urteil([reihe(wechsel(50, 2, -1), konfidenz: { $0 < 4 ? .niedrig : .hoch })], heute: tag(50))
    #expect(vier.stand == .bestanden)
    #expect(vier.konfidenz == .nichtPruefbar)
    #expect(vier.zeigtKonfidenz)
    let fuenf = urteil([reihe(wechsel(50, 2, -1), konfidenz: { $0 < 5 ? .niedrig : .hoch })], heute: tag(50))
    // Niedrig: 2, −1, 2, −1, 2 = 0,8 im Mittel. Hoch: 22 mal 2 und 23 mal −1 = 21 / 45.
    #expect(fuenf.konfidenz == .widerlegt)
    // Nicht ausgelöste Ideen zählen bei den Stufen nicht mit.
    let werte: [Decimal?] = [nil, nil, nil, nil, nil, nil] + wechsel(50, 2, -1)
    let mitVerfallenen = urteil([reihe(werte, konfidenz: { $0 < 10 ? .niedrig : .hoch })], heute: tag(56))
    #expect(mitVerfallenen.ausgeloest == 50)
    #expect(mitVerfallenen.konfidenz == .nichtPruefbar)
}

@Test func regelnDerProbeSindEinstellbar() {
    var probe = Ideenbilanz.Probe()
    #expect(probe.zielAusgeloest == 50)
    #expect(probe.stichtag == H.tag(2027, 3, 31))
    #expect(probe.mindestAusgeloest == 30)
    #expect(probe.mindestJeStufe == 5)
    #expect(probe.fristOffen == 7)
    probe.zielAusgeloest = 4
    probe.mindestJeStufe = 2
    probe.mindestAusgeloest = 3
    probe.stichtag = tag(9)
    let stufe: (Int) -> Konfidenz = { $0.isMultiple(of: 2) ? .hoch : .niedrig }
    let voll = urteil([reihe(wechsel(6, 2, -1), konfidenz: stufe)], heute: tag(6), probe: probe)
    #expect(voll == Ideenbilanz.Probeurteil(stand: .bestanden, ausgeloest: 4, erwartungswert: H.d("0.5"), konfidenz: .belegt))
    #expect(urteil([reihe(wechsel(3, 2, -1))], heute: tag(9), probe: probe).stand == .laeuft)
    #expect(urteil([reihe(wechsel(3, 2, -1))], heute: tag(10), probe: probe).stand == .bestanden)
    #expect(urteil([reihe(wechsel(2, 2, -1))], heute: tag(10), probe: probe).stand == .nichtAuswertbar)
}

@Test func reihenfolgeDerProbeIstHandelstagDannBeginnDannKennung() {
    var probe = Ideenbilanz.Probe()
    probe.zielAusgeloest = 2
    probe.mindestAusgeloest = 1
    // Drei Ideen am selben Tag: Zuerst zählt der frühere Beginn (auch mit der größten Kennung), bei gleichem
    // Beginn die kleinere Kennung.
    let frueh = H.idee(id: "2026-12-28-TESTWERT-1", symbol: "TESTWERT", von: H.zeit(8), bis: H.zeit(9))
    let erste = H.idee(id: "2026-12-28-TESTINDEX-1")
    let dritte = H.idee(id: "2026-12-28-TESTINDEX-2")
    let bilanz = Ideenbilanz.berechne(ideen: [dritte, erste, frueh],
                                      aufloesungen: [ergebnis(dritte, r: -10), ergebnis(erste, r: 2),
                                                     ergebnis(frueh, r: 1)],
                                      heute: H.handelstag, probe: probe)
    #expect(bilanz.probe == Ideenbilanz.Probeurteil(stand: .bestanden, ausgeloest: 2, erwartungswert: H.d("1.5"),
                                                    konfidenz: .nichtPruefbar))
}
