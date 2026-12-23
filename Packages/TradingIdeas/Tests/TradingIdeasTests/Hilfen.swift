import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

/// Erfundene Daten für alle Tests dieses Pakets. Der Beispielwert heißt "TESTINDEX", Kurse um 1000.
enum H {
    static let berlin = TimeZone(identifier: "Europe/Berlin")!
    static let handelstag = Journaltag(jahr: 2026, monat: 12, tag: 28)!

    static func d(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }

    /// JSON-Daten als Text.
    static func text(_ daten: Data) throws -> String { try #require(String(data: daten, encoding: .utf8)) }

    /// Ein Wert als JSON-Text in einer Zeile, Schlüssel sortiert.
    static func json<T: Encodable>(_ wert: T) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try text(e.encode(wert))
    }

    /// Zeitpunkt in deutscher Zeit am 28.12.2026.
    static func zeit(_ stunde: Int, _ minute: Int = 0, _ sekunde: Int = 0) -> Date {
        am(2026, 12, 28, stunde, minute, sekunde)
    }

    /// Zeitpunkt in deutscher Zeit an einem beliebigen Tag.
    static func am(_ jahr: Int, _ monat: Int, _ tag: Int, _ stunde: Int, _ minute: Int = 0, _ sekunde: Int = 0) -> Date {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = berlin
        return kalender.date(from: DateComponents(year: jahr, month: monat, day: tag, hour: stunde, minute: minute,
                                                  second: sekunde))!
    }

    static func tag(_ jahr: Int, _ monat: Int, _ tag: Int) -> Journaltag { Journaltag(jahr: jahr, monat: monat, tag: tag)! }

    /// Marktbild mit Vortag 1010 / 990 / 1000 und einer Tagesspanne von 20.
    static func bild(symbol: String = "TESTINDEX", klasse: Wertklasse = .index, handelstag: Journaltag = handelstag,
                     letzterKurs: Decimal? = nil, atr: Decimal? = nil) -> Marktbild {
        Marktbild(symbol: symbol, klasse: klasse, handelstag: handelstag, quelle: .hand, vortagHoch: 1010,
                  vortagTief: 990, vortagSchluss: 1000, letzterKurs: letzterKurs, atr14: atr)
    }

    /// Long-Ausbruch über 1005, Stop 1000, Ziel 1015, Fenster 09:00 bis 12:00.
    static func vorschlag(symbol: String = "TESTINDEX", handelstag: Journaltag = handelstag,
                          richtung: Ideenrichtung = .long, bedingung: Ausloesebedingung = .steigtAuf,
                          ausloeser: Decimal = 1005, von: Date = zeit(9), bis: Date = zeit(12), stop: Decimal = 1000,
                          ziel1: Decimal = 1015, ziel2: Decimal? = nil, konfidenz: Konfidenz = .mittel,
                          ueberTermin: Bool = false, hinweis: String = Handelsidee.pflichtsatz) -> Ideenvorschlag {
        Ideenvorschlag(symbol: symbol, handelstag: handelstag, richtung: richtung, art: .ausbruch,
                       bedingung: bedingung, ausloeser: ausloeser, gueltigVon: von, gueltigBis: bis, stop: stop,
                       ziel1: ziel1, ziel2: ziel2, begruendung: "Ausbruch über das Vortageshoch.",
                       verfaelltWenn: "der Kurs unter 995 fällt", konfidenz: konfidenz, ueberTermin: ueberTermin,
                       hinweis: hinweis)
    }

    /// Angenommene Idee, wie die Prüfung sie um 08:30 stempelt.
    static func idee(id: String = "2026-12-28-TESTINDEX-1", symbol: String = "TESTINDEX", klasse: Wertklasse = .index,
                     handelstag: Journaltag = handelstag, horizont: Ideenhorizont = .heute,
                     richtung: Ideenrichtung = .long, bedingung: Ausloesebedingung = .steigtAuf,
                     ausloeser: Decimal = 1005, von: Date = zeit(9), bis: Date = zeit(12), schluss: Date = zeit(22),
                     stop: Decimal = 1000, ziel1: Decimal = 1015, konfidenz: Konfidenz = .mittel,
                     angenommen: Date = zeit(8, 30)) -> Handelsidee {
        Handelsidee(id: id, angenommen: angenommen, handelstag: handelstag, horizont: horizont, symbol: symbol,
                    klasse: klasse, richtung: richtung, art: .ausbruch, bedingung: bedingung, ausloeser: ausloeser,
                    gueltigVon: von, gueltigBis: bis, schluss: schluss, stop: stop, ziel1: ziel1,
                    begruendung: "Ausbruch über das Vortageshoch.", verfaelltWenn: "der Kurs unter 995 fällt",
                    konfidenz: konfidenz)
    }

    /// Minutenkerze, Beginn in deutscher Zeit am 28.12.2026.
    static func kerze(_ stunde: Int, _ minute: Int, o: Decimal, h: Decimal, l: Decimal, c: Decimal,
                      dauer: Int = 60) -> Zeitkerze {
        Zeitkerze(beginn: zeit(stunde, minute), dauer: dauer, open: o, high: h, low: l, close: c)
    }

    /// Tageskerzen an aufeinanderfolgenden Kalendertagen, die letzte am Tag vor `vor`.
    static func tageskerzen(_ werte: [(o: Decimal, h: Decimal, l: Decimal, c: Decimal)],
                            vor: Journaltag = handelstag) -> [Kerze] {
        let weltzeit = TimeZone(secondsFromGMT: 0)!
        let ende = vor.beginn(in: weltzeit)
        return werte.enumerated().map { nr, w in
            let abstand = TimeInterval((werte.count - nr) * 86_400)
            return Kerze(tag: Journaltag(ende.addingTimeInterval(-abstand), zeitzone: weltzeit), open: w.o, high: w.h,
                         low: w.l, close: w.c)
        }
    }
}
