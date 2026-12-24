import Foundation
import TradingCore
import TradingIdeas

/// Was der Reiter „Handelsideen“ aus der Ideen-Datei der Erweiterung zeigt (Doc 74 Abschnitt 1, Teil 2). Die App
/// schreibt die Datei nie, sie liest nur (Doc 76 Festlegung 1). Auflösung und Bilanz folgen mit Paket H4.
struct Ideenanzeige: Equatable {
    /// Wo eine Idee gerade steht.
    enum Stand: Equatable {
        /// Ein späterer Lauf darf sie noch ändern oder streichen, bis `festAb`.
        case aenderbar(bis: Date)
        /// Sie hat begonnen oder der Markt hat eröffnet; sie zählt so, wie sie steht.
        case stehtFest
        /// Der späteste Schluss ist vorbei; das Ergebnis kommt mit der Bilanz (H4).
        case vorbei
    }

    struct Zeile: Equatable, Identifiable {
        var idee: Handelsidee
        var stand: Stand
        var id: String { idee.id }
    }

    /// Ideen, die heute oder später gelten oder noch laufen, nach Handelstag, Wert, Beginn und Kennung.
    var aktuell: [Zeile]
    /// „Kein Trade“ für heute oder später, nach Handelstag und Wert.
    var keinTrade: [KeinTrade]
    /// Ideen, deren Handelstag vorbei ist und deren Schluss hinter `jetzt` liegt; sie warten auf die Bilanz.
    var frueher: Int
    /// Gestrichene und ersetzte Ideen insgesamt; sie zählen nirgends.
    var gestrichen: Int

    static let leer = Ideenanzeige(aktuell: [], keinTrade: [], frueher: 0, gestrichen: 0)

    /// `zone`: Zone der Handelstage, wie in der Prüfung (`Ideenpruefung.Grenzen`).
    init(_ datei: Ideendatei?, jetzt: Date, zone: TimeZone = Ideenpruefung.Grenzen().zeitzone) {
        guard let datei else {
            self = .leer
            return
        }
        let heute = Journaltag(jetzt, zeitzone: zone)
        let gilt = { (idee: Handelsidee) in idee.handelstag >= heute || idee.schluss > jetzt }
        aktuell = datei.ideen.filter(gilt)
            .sorted { ($0.handelstag, $0.symbol, $0.beginn, $0.id) < ($1.handelstag, $1.symbol, $1.beginn, $1.id) }
            .map { Zeile(idee: $0, stand: Self.stand($0, jetzt: jetzt)) }
        keinTrade = datei.keinTrade.filter { $0.handelstag >= heute }
            .sorted { ($0.handelstag, $0.symbol) < ($1.handelstag, $1.symbol) }
        frueher = datei.ideen.count - aktuell.count
        gestrichen = datei.gestrichen.count
    }

    init(aktuell: [Zeile], keinTrade: [KeinTrade], frueher: Int, gestrichen: Int) {
        self.aktuell = aktuell
        self.keinTrade = keinTrade
        self.frueher = frueher
        self.gestrichen = gestrichen
    }

    static func stand(_ idee: Handelsidee, jetzt: Date) -> Stand {
        if jetzt >= idee.schluss { return .vorbei }
        if idee.stehtFest(um: jetzt) { return .stehtFest }
        return .aenderbar(bis: idee.festAb)
    }
}

