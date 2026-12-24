import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

/// Helfer für die Tests rund um die Ablage: Marktbild-Datei, Auftrag, Speicher.
/// Handelstag ist der 28.12.2026, der Beispielwert eröffnet um 09:00 deutscher Zeit.
enum Ablage {
    static let eroeffnung = H.zeit(9)
    static let kennung1 = "2026-12-28-TESTINDEX-1"
    static let kennung2 = "2026-12-28-TESTINDEX-2"
    static let kennung3 = "2026-12-28-TESTINDEX-3"

    /// Marktbild wie `H.bild`, dazu die Eröffnung.
    static func bild(symbol: String = "TESTINDEX", klasse: Wertklasse = .index,
                     handelstag: Journaltag = H.handelstag, eroeffnung: Date? = eroeffnung,
                     letzterKurs: Decimal? = nil, letzterKursUm: Date? = nil) -> Marktbild {
        var bild = H.bild(symbol: symbol, klasse: klasse, handelstag: handelstag, letzterKurs: letzterKurs)
        bild.eroeffnung = eroeffnung
        bild.letzterKursUm = letzterKursUm
        return bild
    }

    /// Marktbild-Datei, ohne Angabe mit dem einen Marktbild für TESTINDEX.
    static func marktbild(_ werte: [Marktbild]? = nil, termine: [Ideentermin] = [], eingeschaltet: Bool = true,
                          probe: Probemeldung? = nil) -> Marktbilddatei {
        Marktbilddatei(geschrieben: H.zeit(8), eingeschaltet: eingeschaltet, werte: werte ?? [bild()],
                       termine: termine, probe: probe)
    }

    /// Zweiter und dritter Plan neben `H.vorschlag()`, beide gültig.
    static let zweiter = H.vorschlag(richtung: .short, bedingung: .faelltAuf, ausloeser: 995, stop: 1000, ziel1: 985)
    static let dritter = H.vorschlag(ausloeser: 1006, stop: 1001, ziel1: 1016)

    static func auftrag(_ vorschlaege: [Ideenvorschlag] = [], streichen: [Ideenauftrag.Streichung] = [],
                        keinTrade: [Ideenauftrag.Absage] = []) -> Ideenauftrag {
        Ideenauftrag(ideen: vorschlaege.map { .init(vorschlag: $0) }, keinTrade: keinTrade, streichen: streichen)
    }

    static func ersatz(_ vorschlag: Ideenvorschlag, fuer kennung: String) -> Ideenauftrag {
        Ideenauftrag(ideen: [.init(vorschlag: vorschlag, ersetzt: kennung)])
    }

    static func absage(_ grund: String = "Kein Niveau in Reichweite.", symbol: String = "TESTINDEX",
                       handelstag: Journaltag = H.handelstag) -> Ideenauftrag.Absage {
        .init(symbol: symbol, handelstag: handelstag, grund: grund)
    }

    /// `Ideenablage.wende` um 08:30 mit dem Marktbild für TESTINDEX, wenn nichts anderes genannt ist.
    static func wende(_ auftrag: Ideenauftrag, auf datei: Ideendatei? = nil, marktbild: Marktbilddatei? = nil,
                      um jetzt: Date = H.zeit(8, 30)) -> (datei: Ideendatei, bericht: Ideenablage.Bericht) {
        Ideenablage.wende(auftrag, auf: datei, marktbild: marktbild ?? Self.marktbild(), jetzt: jetzt)
    }

    /// Datei mit den angenommenen Ideen aus `vorschlaege`, angenommen um 08:30.
    static func datei(_ vorschlaege: [Ideenvorschlag]) -> Ideendatei { wende(auftrag(vorschlaege)).datei }

    /// Neuer leerer Ordner; der Aufrufer räumt ihn mit `raeume` wieder weg.
    static func ordner() throws -> URL {
        let ordner = FileManager.default.temporaryDirectory.appending(path: "tb-ideen-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        return ordner
    }

    static func raeume(_ ordner: URL) { try? FileManager.default.removeItem(at: ordner) }
}
