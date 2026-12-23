import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Welche Kerzen bei der Auflösung zählen: Annahme und Zeitfenster, Beginn und Stand der Kurse, Reihenfolge und
// Überschneidungen. Die Idee aller Tests, wenn nichts anderes dasteht: Long, "steigt auf 1005", Stop 1000,
// Ziel 1015, Zeitfenster 09:00 bis 12:00, spätester Schluss 22:00, angenommen um 08:30.

private func loese(_ idee: Handelsidee, _ kerzen: [Zeitkerze], kurseAb: Date = H.zeit(8),
                   kurseBis: Date = H.zeit(22)) -> Ideenaufloesung? {
    Ideenaufloesung.loese(idee, kerzen: kerzen, kosten: 0, kurseAb: kurseAb, kurseBis: kurseBis)
}

/// Dasselbe für die Idee aller Tests.
private func loese(_ kerzen: [Zeitkerze], kurseAb: Date = H.zeit(8), kurseBis: Date = H.zeit(22)) -> Ideenaufloesung? {
    loese(H.idee(), kerzen, kurseAb: kurseAb, kurseBis: kurseBis)
}

/// Kerze, die die Idee zum Auslöser 1005 auslöst, ohne Stop oder Ziel zu berühren.
private let ausloesung = H.kerze(9, 1, o: 1003, h: 1006, l: 1003, c: H.d("1005.5"))

@Test func kerzenVorDerAnnahmeUndAusserhalbDesFenstersLoesenNichtAus() throws {
    // Angenommen erst um 09:30: Die Kerze von 09:10 und die, die über 09:30 läuft, zählen nicht.
    let spaet = H.idee(angenommen: H.zeit(9, 30))
    let vorher = [H.kerze(9, 10, o: 1003, h: 1006, l: 1003, c: 1005),
                  H.kerze(9, 29, o: 1003, h: 1006, l: 1003, c: 1004, dauer: 120),
                  H.kerze(9, 31, o: 1004, h: H.d("1004.5"), l: 1003, c: 1004)]
    #expect(try #require(loese(spaet, vorher, kurseBis: H.zeit(12))).ausgang == .nichtAusgeloest)
    // Dieselben Kerzen lösen aus, wenn die Idee schon um 08:30 angenommen war.
    #expect(try #require(loese(vorher)).ausgeloestUm == H.zeit(9, 10))
    // Vor Beginn des Zeitfensters, über sein Ende hinaus und danach: keine Auslösung.
    let daneben = [H.kerze(8, 45, o: 1003, h: 1006, l: 1003, c: 1004),
                   H.kerze(10, 0, o: 1003, h: 1004, l: 1002, c: 1003),
                   H.kerze(11, 59, o: 1003, h: 1006, l: 1003, c: 1004, dauer: 120),
                   H.kerze(13, 0, o: 1003, h: 1006, l: 1003, c: 1004)]
    let verfallen = try #require(loese(daneben))
    #expect(verfallen.ausgang == .nichtAusgeloest)
    // Als Ende zählt das Ende des Zeitfensters, nicht der Stand der Kurse (hier 22:00).
    #expect(verfallen.beendetUm == H.zeit(12))
    // Die letzte volle Minute im Fenster löst noch aus.
    #expect(try #require(loese([H.kerze(11, 59, o: 1003, h: 1006, l: 1003, c: 1004)])).ausgeloestUm == H.zeit(11, 59))
}

@Test func kerzenDieSichUeberschneidenErgebenKeinUrteil() throws {
    // Zwei Längen gemischt: Die Minute 09:00 löst aus (Tief 1003), die Fünf-Minuten-Kerze über dieselbe Zeit hat
    // ein Tief von 999. Der Stop fiel also zwischen 09:01 und 09:05, und die Minutenkerzen dazu fehlen. Aus
    // solchen Kerzen gibt es kein Urteil, in welcher Folge sie auch geliefert werden.
    let minute = H.kerze(9, 0, o: 1003, h: 1006, l: 1003, c: 1005)
    let fuenfMinuten = H.kerze(9, 0, o: 1003, h: 1006, l: 999, c: 1001, dauer: 300)
    let danach = H.kerze(9, 5, o: 1005, h: 1016, l: 1004, c: 1015)
    for folge in [[minute, fuenfMinuten, danach], [fuenfMinuten, minute, danach], [danach, fuenfMinuten, minute]] {
        #expect(loese(folge) == nil)
    }
    // Ohne die Fünf-Minuten-Kerze ist die Folge eindeutig.
    #expect(try #require(loese([minute, danach])).ausgang == .ziel)
    // Eine Kerze, die in einer längeren liegt, eine doppelte Kerze, eine Sekunde Überschneidung: kein Urteil.
    let darin = H.kerze(9, 2, o: 1004, h: 1004, l: 1003, c: 1004)
    #expect(loese([H.kerze(9, 0, o: 1003, h: 1006, l: 1003, c: 1005, dauer: 300), darin, danach]) == nil)
    #expect(loese([minute, minute, danach]) == nil)
    #expect(loese([H.kerze(9, 0, o: 1003, h: 1006, l: 1003, c: 1005, dauer: 301), danach]) == nil)
    // Auch wenn die Idee vor der Überschneidung schon entschieden wäre: Solchen Kursen traut die Auflösung nicht.
    #expect(loese([minute, danach, H.kerze(15, 0, o: 1015, h: 1016, l: 1014, c: 1015, dauer: 300),
                   H.kerze(15, 2, o: 1015, h: 1016, l: 1014, c: 1015)]) == nil)
    // Wechselt die Länge, ohne dass sich Kerzen überschneiden, zählt jede in ihrer Folge.
    let ersteFuenf = H.kerze(9, 0, o: 1003, h: 1006, l: 1003, c: 1005, dauer: 300)
    let wechsel = try #require(loese([danach, ersteFuenf]))
    #expect(wechsel.ausgeloestUm == H.zeit(9))
    #expect(wechsel.ausgang == .ziel)
    #expect(wechsel.beendetUm == H.zeit(9, 5))
    // Geprüft werden nur Kerzen, die zählen: Überschneidungen vor dem Beginn der Idee, nach dem Stand der Kurse
    // und unter unbrauchbaren Kerzen stören nicht.
    let ausserhalb = [H.kerze(8, 40, o: 1001, h: 1002, l: 1000, c: 1001, dauer: 300),
                      H.kerze(8, 41, o: 1001, h: 1002, l: 1000, c: 1001),
                      H.kerze(9, 0, o: 1003, h: 1006, l: 1003, c: 1005, dauer: 0),
                      H.kerze(9, 6, o: 1015, h: 1016, l: 1014, c: 1015, dauer: 300),
                      H.kerze(9, 7, o: 1015, h: 1016, l: 1014, c: 1015)]
    #expect(try #require(loese([minute, danach] + ausserhalb, kurseBis: H.zeit(9, 6))).ausgang == .ziel)
}

@Test func ohneKurseVomBeginnAnGibtEsKeinUrteil() throws {
    // Die Kurse beginnen erst nach dem Fensterbeginn (etwa ein ETF, der später eröffnet): Die Idee kann vorher
    // unbemerkt ausgelöst worden sein. Weder "nicht ausgelöst" noch ein später Einstieg wären belegt. Das gilt
    // auch, wenn die Kurse wie hier bis zum spätesten Schluss reichen; erst ein Abruf mit früherem Beginn hilft.
    let ruhig = [H.kerze(9, 30, o: 1003, h: 1004, l: 1002, c: 1003)]
    let spaeterEinstieg = [H.kerze(9, 30, o: 1007, h: 1016, l: 1006, c: 1015)]
    for kerzen in [ruhig, spaeterEinstieg] {
        #expect(loese(kerzen, kurseAb: H.zeit(9, 30)) == nil)
        #expect(loese(kerzen, kurseAb: H.zeit(9, 0, 1)) == nil)
        #expect(loese(kerzen, kurseAb: H.zeit(9)) != nil)
    }
    #expect(try #require(loese(ruhig, kurseAb: H.zeit(9))).ausgang == .nichtAusgeloest)
    // Maßgeblich ist der spätere von Annahme und Fensterbeginn: Bei einer Annahme um 09:30 reichen Kurse ab 09:30.
    let spaet = H.idee(angenommen: H.zeit(9, 30))
    #expect(spaet.beginn == H.zeit(9, 30))
    #expect(H.idee().beginn == H.zeit(9))
    #expect(try #require(loese(spaet, ruhig, kurseAb: H.zeit(9, 30))).ausgang == .nichtAusgeloest)
    #expect(loese(spaet, ruhig, kurseAb: H.zeit(9, 30, 1)) == nil)
}

@Test func ohneKerzeImFensterGibtEsKeinUrteil() {
    // Keine Kerze im Zeitfenster: "nicht ausgelöst" wäre geraten. Dann bleibt die Hand-Auflösung.
    #expect(loese([H.kerze(13, 0, o: 1003, h: 1006, l: 1003, c: 1004)], kurseBis: H.zeit(23)) == nil)
    #expect(loese([], kurseBis: H.zeit(23)) == nil)
    // Kerzen, die nach dem Stand der Kurse enden, zählen nicht.
    #expect(loese([ausloesung, H.kerze(9, 2, o: 1005, h: 1016, l: 1005, c: 1015)], kurseBis: H.zeit(9, 1, 30)) == nil)
    // Unbrauchbare Kerzen (ohne Dauer, Hoch unter Tief) zählen nicht.
    #expect(loese([H.kerze(9, 1, o: 1003, h: 1006, l: 1003, c: 1005, dauer: 0),
                   H.kerze(9, 2, o: 1003, h: 1002, l: 1006, c: 1005)], kurseBis: H.zeit(23)) == nil)
}

@Test func reihenfolgeDerKerzenIstEgalUndNaeherungWirdGekennzeichnet() throws {
    let kerzen = [H.kerze(9, 2, o: H.d("1005.5"), h: 1016, l: 1005, c: H.d("1015.5")), ausloesung,
                  H.kerze(9, 0, o: 1003, h: 1004, l: 1002, c: H.d("1003.5"))]
    let ausgang = try #require(Ideenaufloesung.loese(H.idee(), kerzen: kerzen, kosten: 0, kurseAb: H.zeit(8),
                                                     kurseBis: H.zeit(22), naeherung: true))
    #expect(ausgang.ausgang == .ziel)
    #expect(ausgang.ausgeloestUm == H.zeit(9, 1))
    #expect(ausgang.quelle == .naeherung)
}
