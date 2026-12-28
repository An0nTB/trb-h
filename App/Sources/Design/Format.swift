import Foundation
import TradingCore

/// Zahlen und Zeiten für die Anzeige. Beträge immer mit Vorzeichen, damit Gewinn und Verlust
/// nicht nur an der Farbe erkennbar sind (Doc 10, Diagrammregeln). Zeiten in der Zeitzone des Nutzers.
enum Format {
    static func geld(_ wert: Decimal, _ waehrung: String) -> String {
        (wert > 0 ? "+" : "") + wert.formatted(.currency(code: waehrung))
    }

    static func betrag(_ wert: Decimal, _ waehrung: String) -> String {
        wert.formatted(.currency(code: waehrung))
    }

    /// Betrag mit Vorzeichen oder ein Strich, wenn es den Wert nicht gibt: ein Durchschnitt ohne Gewinner oder ohne
    /// Verlierer, die Erwartung ohne Trades. Vorher stand dort „0,00“, als gäbe es einen Durchschnitt von null
    /// (sechste ChatGPT-Prüfung 27.12.2026, G1).
    static func geldOderStrich(_ wert: Decimal?, _ waehrung: String) -> String {
        guard let wert else { return "–" }
        return geld(wert, waehrung)
    }

    static func prozent(_ wert: Decimal?) -> String {
        guard let wert else { return "–" }
        return wert.formatted(.percent.precision(.fractionLength(1)))
    }

    static func zahl(_ wert: Decimal?, stellen: Int = 2) -> String {
        guard let wert else { return "–" }
        return wert.formatted(.number.precision(.fractionLength(stellen)))
    }

    static func r(_ wert: Decimal?) -> String {
        guard let wert else { return "–" }
        return (wert > 0 ? "+" : "") + wert.formatted(.number.precision(.fractionLength(2))) + " R"
    }

    /// Kurse mit so vielen Nachkommastellen, wie der Broker liefert (höchstens fünf).
    static func kurs(_ wert: Decimal) -> String {
        wert.formatted(.number.precision(.fractionLength(0...5)))
    }

    /// Mengen: Forex-Lots mit ein bis zwei Nachkommastellen (0,1 · 2,5 · 100,0). Mengen unter 1
    /// (Krypto, Bruchteile) mit allen Stellen bis zur achten, damit 0,0001 nicht als 0,0 erscheint.
    static func lots(_ wert: Decimal) -> String {
        let stellen: ClosedRange<Int> = abs(wert) < 1 ? 1...8 : 1...2
        return wert.formatted(.number.precision(.fractionLength(stellen)))
    }

    /// Ohne Wert und bei negativer Dauer „–“: Ein Verkauf nur mit Datum steht auf 00:00 UTC und damit vor einem
    /// Kauf mit Uhrzeit vom selben Tag; die Haltedauer ist dann nicht bekannt.
    static func dauer(_ sekunden: TimeInterval?) -> String {
        guard let sekunden, sekunden >= 0 else { return "–" }
        return Duration.seconds(sekunden)
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    }

    /// Tag und Uhrzeit, z. B. „02.06., 18:02“.
    static func zeit(_ datum: Date) -> String {
        datum.formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour().minute())
    }

    static func uhrzeit(_ datum: Date) -> String {
        datum.formatted(.dateTime.hour().minute())
    }

    /// Schluss eines Trades für Listen: Tag und Uhrzeit wie `zeit`. Hat der Schluss keine Uhrzeit (Buchung nur mit
    /// Datum oder von Hand ohne Ausstiegszeit), steht der Buchungstag ohne Uhrzeit, im Kalender des Nutzers wie im
    /// Kern (`Trade.schlusstag`). Vorher zeigten die Listen die gespeicherte Zeit: für eine Buchung am 15.10.
    /// westlich von UTC „14.10., 17:00“, den Vortag mit einer Uhrzeit, die es nie gab (Durchsicht zur sechsten
    /// ChatGPT-Prüfung 27.12.2026).
    static func schluss(_ trade: Trade, zeitzone: TimeZone = .current) -> String {
        let tag = Date.FormatStyle(timeZone: zeitzone).day(.twoDigits).month(.twoDigits)
        guard trade.schlussOhneUhrzeit else { return trade.closeTime.formatted(tag.hour().minute()) }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return trade.schlusstag(kalender).formatted(tag)
    }

    /// Schlusstag mit Jahr für die Kopfzeile eines Trades und den Bericht, z. B. „15.10.2026“; bei einem Schluss
    /// ohne Uhrzeit der Buchungstag wie in `schluss`. Vorher stand dort westlich von UTC der Vortag, während die
    /// Liste daneben den Buchungstag zeigte (Durchsicht zu Paket 8 der sechsten ChatGPT-Prüfung 27.12.2026).
    static func schlussdatum(_ trade: Trade, zeitzone: TimeZone = .current) -> String {
        let stil = Date.FormatStyle(timeZone: zeitzone).day(.twoDigits).month(.twoDigits).year()
        guard trade.schlussOhneUhrzeit else { return trade.closeTime.formatted(stil) }
        return trade.schlusstag(gregorianisch(zeitzone)).formatted(stil)
    }

    /// Eröffnung eines Trades für Listen: Tag und Uhrzeit wie `zeit`. Trägt der Einstieg nur ein Datum
    /// (`Trade.einstiegOhneUhrzeit`), steht der Tag ohne Uhrzeit wie beim Schluss. Ein Hand-Trade ohne
    /// Ausstiegszeit kennt seine Einstiegszeit und behält sie.
    static func eroeffnung(_ trade: Trade, zeitzone: TimeZone = .current) -> String {
        let tag = Date.FormatStyle(timeZone: zeitzone).day(.twoDigits).month(.twoDigits)
        let kalender = gregorianisch(zeitzone)
        guard trade.einstiegOhneUhrzeit(im: kalender) else { return trade.openTime.formatted(tag.hour().minute()) }
        return trade.eroeffnungstag(kalender).formatted(tag)
    }

    /// Uhrzeit und Kurs einer Seite des Trades, z. B. „18:02 · 101,5“. Trägt die Seite nur ein Datum, steht der Kurs
    /// allein: Die gespeicherte Zeit (00:00 UTC oder, von Hand ohne Ausstiegszeit, die des Einstiegs) ist keine
    /// Uhrzeit des Handels.
    static func uhrzeitUndKurs(_ zeit: Date, _ preis: Decimal, ohneUhrzeit: Bool) -> String {
        ohneUhrzeit ? kurs(preis) : "\(uhrzeit(zeit)) · \(kurs(preis))"
    }

    /// Haltedauer eines Trades für Listen. „–“, wenn eine Seite nur ein Datum trägt und Einstieg und Schluss auf
    /// demselben Zeitpunkt stehen: von Hand ohne Ausstiegszeit (der Schluss steht auf der Einstiegszeit) oder Kauf
    /// und Verkauf nur mit Datum am selben Tag. Vorher stand dort eine Dauer von null, während das Formular sagt,
    /// dass die Haltedauer fehlt (Durchsicht zu Paket 8). Über mehrere Tage bleibt der Abstand der gespeicherten
    /// Zeiten stehen.
    static func haltedauer(_ trade: Trade) -> String {
        trade.nurDatum && trade.holdingTime == 0 ? "–" : dauer(trade.holdingTime)
    }

    private static func gregorianisch(_ zeitzone: TimeZone) -> Calendar {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return kalender
    }

    /// Datum mit Jahr, z. B. „02.06.2025“.
    static func datum(_ datum: Date) -> String {
        datum.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year())
    }

    /// Monat mit Jahr, z. B. „Juni 2025“.
    static func monat(_ datum: Date) -> String {
        datum.formatted(.dateTime.month(.wide).year())
    }

    static func richtung(_ side: Side) -> String {
        side == .buy ? String(localized: "Long") : String(localized: "Short")
    }

    /// Marktrichtung eines Trades: bei Hebelprodukten die Erwartung an den Basiswert (gekaufter Short-Schein ist
    /// Short), sonst die Seite (Kern 0.26.1 `Trade.richtung`).
    static func richtung(_ trade: Trade) -> String {
        richtung(trade.richtung)
    }

    static func double(_ wert: Decimal) -> Double {
        NSDecimalNumber(decimal: wert).doubleValue
    }
}
