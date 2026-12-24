import Foundation
import TradingCalendar
import TradingClock
import TradingCore
import TradingIdeas
import TradingQuotes

/// Ein Wert der Handelsideen-Liste (Doc 74 Abschnitt 9b): Name wie im Journal, Wertklasse und die Börse, deren
/// Kernhandel Handelstag und Eröffnung bestimmt. Ohne Börse gelten Montag bis Freitag nach deutscher Zeit.
struct Ideenwert: Sendable, Hashable, Codable, Identifiable {
    var symbol: String
    var klasse: Wertklasse
    /// `Boerse.id` aus der Börsenuhr („xetra“, „nyse“); `nil` ohne Börse (Krypto, Devisen, Unbekanntes).
    var boerse: String?

    var id: String { symbol }
}

/// Was die App je Wert an Kursen hat: Tageskerzen aus dem Zwischenspeicher und den letzten Kurs.
struct Ideenkurse: Sendable {
    var kerzen: [Tageskerze] = []
    /// Hinweis der Kurszuordnung, wenn die Kerzen von einem anderen Wert stammen („Kurs von Kraken als Näherung“).
    var kerzenNaeherung: String?
    var letzterKurs: Decimal?
    var letzterKursUm: Date?
    /// Hinweis der Kurszuordnung zum letzten Kurs; dann zählt er nicht (anderer Maßstab möglich).
    var kursNaeherung: String?
}

/// Rechnet die Marktbild-Datei (`Marktbilddatei`), die die App für die Erweiterung neben den Export legt. Henry
/// rechnet, Claude schätzt ein (Doc 74): Jede Zahl der Datei kommt aus Handeingabe, Kerzen oder Börsenuhr.
/// Ohne SwiftUI und ohne Zugriff auf das Modell, damit es sich ohne App prüfen lässt.
enum Marktbildbau {
    /// Zone der Handelstage und des spätesten Schlusses, wie in der Prüfung (`Ideenpruefung.Grenzen`).
    static let zone = Ideenpruefung.Grenzen().zeitzone
    /// Höchstens so viele Werte je Lauf (Doc 74 Abschnitt 9b, Richtwert), damit ein Lauf lesbar bleibt.
    static let hoechstensWerte = 8
    /// Längster erlaubter Name; die Erweiterung zeigt Namen nur bis hier (Doc 76 Festlegung 14).
    static let laengsterName = 40

    // MARK: Namen

    /// Warum ein Name nicht in die Liste darf; `nil`, wenn er passt. Die Erweiterung zeigt Namen einzeilig, ohne „|“
    /// und höchstens 40 Zeichen lang; sonst ließe sich der Wert in Claude nicht ansprechen (Doc 76 Befund 4).
    enum Namensfehler: Equatable {
        case leer, zeilenumbruch, senkrechterStrich, zuLang
    }

    static func pruefeName(_ roh: String) -> Namensfehler? {
        let name = roh.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return .leer }
        let steuerzeichen = CharacterSet.newlines.union(.controlCharacters)
        if name.unicodeScalars.contains(where: steuerzeichen.contains) { return .zeilenumbruch }
        if name.contains("|") { return .senkrechterStrich }
        if name.count > laengsterName { return .zuLang }
        return nil
    }

    // MARK: Vorschläge

    /// Index-Kürzel der Broker und die Börse, deren Kernhandel für sie gilt (Vorschlag, im Reiter änderbar).
    static let indizes: [(kuerzel: [String], boerse: String)] = [
        (["DE40", "GER40", "DE30", "GER30", "DAX"], "xetra"),
        (["US500", "SPX500", "SPX", "US30", "DJ30", "NAS100", "US100", "USTEC", "NDX"], "nyse"),
        (["UK100", "FTSE"], "lse"),
        (["FRA40", "CAC40"], "euronext_paris"),
        (["SUI20", "SMI20"], "six"),
        (["JP225", "JPN225", "NIKKEI"], "tokio"),
        (["HK50", "HSI"], "hongkong")
    ]
    static let rohstoffe = ["XAU", "XAG", "GOLD", "SILVER", "OIL", "WTI", "BRENT", "NATGAS", "COPPER"]
    static let waehrungen: Set<String> = ["EUR", "USD", "GBP", "JPY", "CHF", "AUD", "NZD", "CAD", "SEK", "NOK",
                                          "DKK", "PLN", "HUF", "CZK", "TRY", "ZAR", "MXN", "SGD", "HKD", "CNH"]

    /// Wertklasse und Börse für einen Namen aus dem Journal. Krypto und US-Aktien erkennt die Kurszuordnung, Indizes
    /// die Liste `indizes`; ohne Treffer „sonstiges“ ohne Börse.
    static func vorschlag(_ symbol: String) -> Ideenwert {
        let name = symbol.trimmingCharacters(in: .whitespaces)
        let gross = name.uppercased()
        let kern = gross.split(separator: ".").first.map(String.init) ?? gross
        if let index = indizes.first(where: { $0.kuerzel.contains(kern) }) {
            return Ideenwert(symbol: name, klasse: .index, boerse: index.boerse)
        }
        if case .zuordnung(let z) = Kurszuordner.vorschlag(fuer: name) {
            switch z.quelle {
            case "kraken": return Ideenwert(symbol: name, klasse: .krypto, boerse: nil)
            case "alpaca": return Ideenwert(symbol: name, klasse: .aktie, boerse: "nyse")
            default: break
            }
        }
        if rohstoffe.contains(where: { kern.hasPrefix($0) }) {
            return Ideenwert(symbol: name, klasse: .rohstoff, boerse: nil)
        }
        let paar = kern.replacingOccurrences(of: "/", with: "")
        if paar.count == 6, waehrungen.contains(String(paar.prefix(3))), waehrungen.contains(String(paar.suffix(3))) {
            return Ideenwert(symbol: name, klasse: .devisen, boerse: nil)
        }
        if gross.hasSuffix(".DE") { return Ideenwert(symbol: name, klasse: .aktie, boerse: "xetra") }
        return Ideenwert(symbol: name, klasse: .sonstiges, boerse: nil)
    }

    /// Vorschlag für die Liste (Doc 74 Abschnitt 9b): Werte aus Trades der letzten 30 Tage (die neuesten zuerst),
    /// dann offene Positionen und Merkliste; ohne Doppel, ohne ungültige Namen, höchstens `hoechstensWerte`.
    static func vorschlagsliste(trades: [(symbol: String, zeit: Date)], positionen: [String], merkliste: [String],
                                jetzt: Date) -> [String] {
        let grenze = jetzt.addingTimeInterval(-30 * 86_400)
        let neu = trades.filter { $0.zeit >= grenze }.sorted { $0.zeit > $1.zeit }.map(\.symbol)
        var gesehen: Set<String> = []
        var liste: [String] = []
        for roh in neu + positionen + merkliste {
            let name = roh.trimmingCharacters(in: .whitespaces)
            guard pruefeName(name) == nil, gesehen.insert(name).inserted else { continue }
            liste.append(name)
            if liste.count == hoechstensWerte { break }
        }
        return liste
    }

    // MARK: Handelstag

    /// Handelstag, für den das Marktbild jetzt gilt, mit dem Handelstag davor und der Eröffnung.
    struct Tagesplan: Equatable {
        var handelstag: Journaltag
        var vortag: Journaltag
        var eroeffnung: Date?
    }

    /// Mit Börse: der erste Tag mit Kernhandel ab heute, an dem der späteste Schluss (22:00 deutscher Zeit) noch
    /// nicht vorbei ist; um 22:15 ist das also der nächste Handelstag (Abendlauf, Doc 02 Nr. 93). Ohne Börse
    /// dasselbe mit Montag bis Freitag. Krypto: der heutige Kalendertag, ohne Eröffnung. Tage zählen in deutscher
    /// Zeit, eine Sitzung gehört zum Tag ihres Beginns. `nil`, wenn die Börse in 14 Tagen nicht handelt.
    static func tagesplan(_ wert: Ideenwert, boerse: Boerse?, jetzt: Date) -> Tagesplan? {
        let heute = Journaltag(jetzt, zeitzone: zone)
        if wert.klasse == .krypto {
            return Tagesplan(handelstag: heute, vortag: heute.um(tage: -1), eroeffnung: nil)
        }
        func offen(_ tag: Journaltag) -> Bool {
            tag > heute || jetzt < Ideenpruefung.spaetesterSchluss(handelstag: tag, klasse: wert.klasse, angenommen: jetzt)
        }
        guard let boerse else {
            guard let tag = (0..<14).lazy.map({ heute.um(tage: $0) }).first(where: { istWerktag($0) && offen($0) }),
                  let vortag = (1..<14).lazy.map({ tag.um(tage: -$0) }).first(where: istWerktag)
            else { return nil }
            return Tagesplan(handelstag: tag, vortag: vortag, eroeffnung: nil)
        }
        let beginn = heute.beginn(in: zone)
        let sitzungen = boerse.sitzungen(von: beginn.addingTimeInterval(-14 * 86_400),
                                         bis: beginn.addingTimeInterval(15 * 86_400))
        let jeTag = sitzungen.map { (tag: Journaltag($0.beginn, zeitzone: zone), beginn: $0.beginn) }
        guard let index = jeTag.firstIndex(where: { $0.tag >= heute && offen($0.tag) }), index > 0 else { return nil }
        let gewaehlt = jeTag[index]
        guard let vortag = jeTag[..<index].last(where: { $0.tag < gewaehlt.tag }) else { return nil }
        // Die erste Sitzung des Tages ist die Eröffnung (Hongkong hat zwei Sitzungen am Tag).
        let eroeffnung = jeTag.first { $0.tag == gewaehlt.tag }?.beginn
        return Tagesplan(handelstag: gewaehlt.tag, vortag: vortag.tag, eroeffnung: eroeffnung)
    }

    static func istWerktag(_ tag: Journaltag) -> Bool {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        let wochentag = kalender.component(.weekday, from: tag.beginn(in: zone))
        return wochentag != 1 && wochentag != 7
    }

    // MARK: Marktbild je Wert

    /// Warum es für einen Wert kein Marktbild gibt oder warum die Kerzen nicht zählen.
    enum Luecke: Equatable {
        /// Weder Handeingabe für diesen Handelstag noch passende Tageskerzen.
        case keineNiveaus
        /// Kerzen da, aber die letzte abgeschlossene ist nicht der Handelstag davor (`bis`: ihr Tag).
        case kerzenVeraltet(bis: Journaltag)
        /// Kerzen stammen von einem anderen Wert; ohne Handeingabe zählen sie nicht (anderer Maßstab möglich).
        case nurNaeherung(String)
        /// Die Börse handelt in den nächsten 14 Tagen nicht, oder ihre Daten fehlen.
        case keinHandelstag
    }

    struct Ergebnis: Equatable {
        var wert: Ideenwert
        var plan: Tagesplan?
        var bild: Marktbild?
        /// Grund, warum Kerzen nicht eingeflossen sind oder es kein Bild gibt; auch neben einem Bild aus der Hand.
        var luecke: Luecke?
    }

    /// Marktbild eines Werts. Kerzen zählen nur, wenn die letzte abgeschlossene der Handelstag davor ist (Krypto: der
    /// Kalendertag davor oder der Tag davor, weil die Kerze in Weltzeit schließt); so verlangt es die Marktbild-Datei.
    /// Kerzen und letzter Kurs eines anderen Werts (Näherung) zählen nur neben einer Handeingabe; dort prüft
    /// `Marktbild.berechne`, ob sie im Maßstab passen. Die Handeingabe gilt nur für ihren Handelstag.
    static func ergebnis(_ wert: Ideenwert, boerse: Boerse?, kurse: Ideenkurse, hand: Handniveaus?,
                         jetzt: Date) -> Ergebnis {
        guard let plan = tagesplan(wert, boerse: boerse, jetzt: jetzt) else {
            return Ergebnis(wert: wert, plan: nil, bild: nil, luecke: .keinHandelstag)
        }
        let handHeute = hand.flatMap { $0.handelstag == plan.handelstag && $0.istStimmig ? $0 : nil }
        let alle = kurse.kerzen.compactMap(kerze)
        let abgeschlossen = alle.filter { !$0.laufend && $0.tag < plan.handelstag }
        var luecke: Luecke?
        var kerzen = alle
        if let letzte = abgeschlossen.map(\.tag).max() {
            let erlaubt = wert.klasse == .krypto ? [plan.vortag, plan.vortag.um(tage: -1)] : [plan.vortag]
            if !erlaubt.contains(letzte) {
                luecke = .kerzenVeraltet(bis: letzte)
                kerzen = []
            } else if let naeherung = kurse.kerzenNaeherung, handHeute == nil {
                luecke = .nurNaeherung(naeherung)
                kerzen = []
            }
        }
        let kursZaehlt = kurse.kursNaeherung == nil || handHeute != nil
        let bild = Marktbild.berechne(symbol: wert.symbol, klasse: wert.klasse, handelstag: plan.handelstag,
                                      tageskerzen: kerzen, naeherung: kerzen.isEmpty ? nil : kurse.kerzenNaeherung,
                                      hand: handHeute,
                                      letzterKurs: kursZaehlt ? kurse.letzterKurs : nil,
                                      letzterKursUm: kursZaehlt ? kurse.letzterKursUm : nil,
                                      eroeffnung: plan.eroeffnung)
        if bild == nil, luecke == nil { luecke = .keineNiveaus }
        return Ergebnis(wert: wert, plan: plan, bild: bild, luecke: luecke)
    }

    /// Tageskerze der Kursquelle als Kerze des Rechenkerns; `nil` bei unlesbarem Tag.
    static func kerze(_ k: Tageskerze) -> Kerze? {
        guard let tag = Journaltag(k.handelstag) else { return nil }
        return Kerze(tag: tag, open: k.eroeffnung, high: k.hoch, low: k.tief, close: k.schluss, volumen: k.volumen,
                     laufend: !k.abgeschlossen)
    }

    // MARK: Datei

    /// Wichtige Termine (Wichtigkeit hoch, mit Uhrzeit) vom Beginn des frühesten bis zum Ende des spätesten
    /// Handelstags; nur solche, die eine der `waehrungen` betreffen, außer die Menge ist leer.
    static func termine(_ alle: [Termin], handelstage: [Journaltag], waehrungen: Set<String>) -> [Ideentermin] {
        guard let erster = handelstage.min(), let letzter = handelstage.max() else { return [] }
        let von = erster.beginn(in: zone)
        let bis = letzter.um(tage: 1).beginn(in: zone)
        return alle
            .filter { !$0.ganztaegig && $0.wichtigkeit == .hoch && $0.beginn >= von && $0.beginn < bis }
            .filter { waehrungen.isEmpty || !$0.waehrungen.isDisjoint(with: waehrungen) }
            .sorted { ($0.beginn, $0.id) < ($1.beginn, $1.id) }
            .map { Ideentermin(zeit: $0.beginn, titel: einzeilig($0.titel)) }
    }

    /// Währungen, deren Termine für die Werte zählen (wie die Kalender-Seite, `Terminkalender.waehrungen`); Krypto
    /// zusätzlich US-Dollar, weil US-Daten auch Krypto bewegen (Einschätzung, nicht belegt).
    static func terminwaehrungen(_ werte: [Ideenwert]) -> Set<String> {
        var menge = werte.reduce(into: Set<String>()) { $0.formUnion(Terminkalender.waehrungen(symbol: $1.symbol)) }
        if werte.contains(where: { $0.klasse == .krypto }) { menge.insert("USD") }
        return menge
    }

    /// Text in einer Zeile: Zeilenumbrüche und Steuerzeichen werden zu Leerzeichen.
    static func einzeilig(_ text: String) -> String {
        let teile = text.components(separatedBy: CharacterSet.newlines.union(.controlCharacters))
        return teile.filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Die Datei für die Erweiterung. Ausgeschaltet stehen keine Werte darin, nur der Schalter: Dann nimmt die
    /// Erweiterung nichts an (Doc 76 Festlegung 9). `probe` bleibt leer, bis die Bilanz in der App steht (Paket H4).
    static func datei(_ ergebnisse: [Ergebnis], termine: [Ideentermin], eingeschaltet: Bool,
                      jetzt: Date) -> Marktbilddatei {
        let werte = eingeschaltet ? ergebnisse.compactMap(\.bild) : []
        return Marktbilddatei(geschrieben: jetzt, eingeschaltet: eingeschaltet, werte: werte,
                              termine: eingeschaltet ? termine : [])
    }
}

extension Journaltag {
    /// Kalendertag `tage` Tage später (negativ: früher).
    func um(tage: Int) -> Journaltag {
        let weltzeit = TimeZone(secondsFromGMT: 0)!
        return Journaltag(beginn(in: weltzeit).addingTimeInterval(TimeInterval(tage) * 86_400), zeitzone: weltzeit)
    }
}
