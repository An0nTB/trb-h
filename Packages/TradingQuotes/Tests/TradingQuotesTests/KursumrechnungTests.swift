import Foundation
import Testing
import TradingCore
@testable import TradingQuotes

/// Tim 28.12.2026, Doc 02 Nr. 112: Lautet der Kurs auf eine andere Währung als die Position, rechnet der letzte
/// EZB-Referenzkurs um, und das Ergebnis gilt als Näherung. Nur erfundene Daten.

private func zeit(_ tag: Int, _ stunde: Int = 12) -> Date {
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = TimeZone(secondsFromGMT: 0)!
    return kalender.date(from: DateComponents(year: 2026, month: 10, day: tag, hour: stunde))!
}

/// Referenzkurse mit 1,25 US-Dollar je Euro an einem Tag im Oktober 2026.
private func dollarkurs(am tag: Int) -> Referenzkurse {
    Referenzkurse(kurse: [Journaltag(jahr: 2026, monat: 10, tag: tag)!: ["USD": Decimal(string: "1.25")!]])
}

private let dollarGegenEuro = Kurssperre.andereWaehrung(kurs: "USD", position: "EUR")

/// Kurs 150 US-Dollar bei 1,25: 120 Euro. Vorher gab es zu dieser Sperre keinen Weg zu einem Kurs.
@Test func z112DollarKursWirdInEuroUmgerechnet() {
    let u = dollarGegenEuro.umrechnung(preis: 150, referenz: dollarkurs(am: 15), am: zeit(15))
    #expect(u == Kursumrechnung(von: "USD", nach: "EUR", kurs: 120))
}

/// Die Gegenrichtung: Kurs 50.000 Euro, Position in US-Dollar: 62.500.
@Test func z112EuroKursWirdInDollarUmgerechnet() {
    let sperre = Kurssperre.andereWaehrung(kurs: "EUR", position: "USD")
    let u = sperre.umrechnung(preis: 50_000, referenz: dollarkurs(am: 15), am: zeit(15))
    #expect(u == Kursumrechnung(von: "EUR", nach: "USD", kurs: 62_500))
}

/// Es gilt der letzte Kurs am oder vor dem Tag, höchstens fünf Tage alt (Doc 02 Nr. 116): Ein Kurs vom 10.10.
/// rechnet am 15.10. noch um, einer vom 09.10. nicht mehr, und einer von morgen zählt nicht.
@Test func z112LetzterKursHoechstensFuenfTageAlt() {
    let fuenfTage = dollarGegenEuro.umrechnung(preis: 150, referenz: dollarkurs(am: 10), am: zeit(15))
    #expect(fuenfTage?.kurs == 120)
    #expect(dollarGegenEuro.umrechnung(preis: 150, referenz: dollarkurs(am: 9), am: zeit(15)) == nil)
    #expect(dollarGegenEuro.umrechnung(preis: 150, referenz: dollarkurs(am: 16), am: zeit(15)) == nil)
}

/// Ohne Referenzkurs bleibt die Sperre, ebenso bei einer Währung, die die EZB nicht führt (Kurs in Bitcoin).
@Test func z112OhneReferenzkursBleibtDieSperre() {
    #expect(dollarGegenEuro.umrechnung(preis: 150, referenz: Referenzkurse(kurse: [:]), am: zeit(15)) == nil)
    let inBitcoin = Kurssperre.andereWaehrung(kurs: "BTC", position: "USDT")
    #expect(inBitcoin.umrechnung(preis: Decimal(string: "0.05")!, referenz: dollarkurs(am: 15), am: zeit(15)) == nil)
}

/// Ist die Währung des Kurses unbekannt, gibt es nichts umzurechnen.
@Test func z112UnbekannteKurswaehrungBleibtGesperrt() {
    let sperre = Kurssperre.waehrungUnbekannt(position: "EUR")
    #expect(sperre.umrechnung(preis: 150, referenz: dollarkurs(am: 15), am: zeit(15)) == nil)
}

/// USDT gilt wie US-Dollar: Der Kurs bleibt gleich, auch ohne Referenzkurs. Gegen Euro zählt der Dollarkurs.
@Test func z112StablecoinGiltWieDollar() {
    let dollarGegenUSDT = Kurssperre.andereWaehrung(kurs: "USD", position: "USDT")
    let ohneKurse = dollarGegenUSDT.umrechnung(preis: 61_000, referenz: Referenzkurse(kurse: [:]), am: zeit(15))
    #expect(ohneKurse == Kursumrechnung(von: "USD", nach: "USDT", kurs: 61_000))
    #expect(ohneKurse?.gleichgesetzt == true)
    let usdtGegenEuro = Kurssperre.andereWaehrung(kurs: "USDT", position: "EUR")
    let inEuro = usdtGegenEuro.umrechnung(preis: 150, referenz: dollarkurs(am: 15), am: zeit(15))
    #expect(inEuro == Kursumrechnung(von: "USDT", nach: "EUR", kurs: 120))
    #expect(inEuro?.gleichgesetzt == false)
    #expect(Kursumrechnung(von: "usdc", nach: "USDT", kurs: 1).gleichgesetzt)
}

/// Vor dem ersten Kurs steht die Umrechnung schon fest, ihr Kurs fehlt noch.
@Test func z112VorDemErstenKursOhneWert() {
    let u = dollarGegenEuro.umrechnung(preis: nil, referenz: dollarkurs(am: 15), am: zeit(15))
    #expect(u == Kursumrechnung(von: "USD", nach: "EUR", kurs: nil))
}
