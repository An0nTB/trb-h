import Foundation
import TradingCore
import TradingIdeas

/// Texte des Reiters. Kurse wie in der Datei, Zeiten in der Zeitzone des Macs.
enum HandelsideenFormat {
    /// Bitte an Claude; derselbe Wortlaut wie die Vorlage „Handelsideen“ der Erweiterung
    /// (`Rezept.handelsideenvorlage(wert: nil)`). Deutsch wie alle Fragetexte.
    static let frage = "Erstelle meine Handelsideen. Rufe dazu hole_marktbild ohne Angabe (dann kommen alle Werte) "
        + "auf und folge dem Rezept am Ende der Werkzeugantwort."

    static func tag(_ tag: Journaltag) -> String {
        // Mittag dieses Tages in der Zeitzone des Macs, in der `Format.datum` zeigt; so bleibt es derselbe Tag.
        Format.datum(tag.beginn(in: .current).addingTimeInterval(12 * 3600))
    }

    static func klasse(_ k: Wertklasse) -> String {
        switch k {
        case .index: String(localized: "Index")
        case .aktie: String(localized: "Aktie")
        case .krypto: String(localized: "Krypto")
        case .devisen: String(localized: "Devisen")
        case .rohstoff: String(localized: "Rohstoff")
        case .sonstiges: String(localized: "Sonstiges")
        }
    }

    static func quelle(_ bild: Marktbild) -> String {
        switch bild.quelle {
        case .hand:
            guard let herkunft = bild.naeherung else { return String(localized: "Niveaus von Hand") }
            return String(localized: "Niveaus von Hand, Spanne und Schnitte als Näherung: \(herkunft)")
        case .kerzen: return String(localized: "Aus Tageskerzen")
        case .naeherung:
            let herkunft = bild.naeherung ?? String(localized: "anderer Wert")
            return String(localized: "Näherung: \(herkunft)")
        }
    }

    struct Zeile {
        var titel: String
        var wert: String
    }

    static func zeilen(_ bild: Marktbild) -> [Zeile] {
        let vortag = [bild.vortagHoch, bild.vortagTief, bild.vortagSchluss].map(Format.kurs).joined(separator: " · ")
        let pivot = [bild.pivot.pivot, bild.pivot.r1, bild.pivot.s1].map(Format.kurs).joined(separator: " · ")
        let spanne: String
        if let atr = bild.atr14 {
            spanne = String(localized: "\(Format.kurs(atr)) (ATR 14)")
        } else {
            spanne = String(localized: "\(Format.kurs(bild.tagesspanne)) (Spanne des Vortags)")
        }
        var z = [Zeile(titel: String(localized: "Vortag Hoch, Tief, Schluss"), wert: vortag),
                 Zeile(titel: String(localized: "Pivot, R1, S1"), wert: pivot),
                 Zeile(titel: String(localized: "Tagesspanne"), wert: spanne)]
        if let h = bild.nachtHoch, let t = bild.nachtTief {
            z.append(Zeile(titel: String(localized: "Nacht Hoch, Tief"), wert: "\(Format.kurs(h)) · \(Format.kurs(t))"))
        }
        if let s20 = bild.schnitt20 {
            let s50 = bild.schnitt50.map { " · \(Format.kurs($0))" } ?? ""
            z.append(Zeile(titel: String(localized: "Schnitt 20 und 50 Tage"), wert: Format.kurs(s20) + s50))
        }
        if let kurs = bild.letzterKurs {
            let um = bild.letzterKursUm.map { " · \(Format.uhrzeit($0))" } ?? ""
            z.append(Zeile(titel: String(localized: "Letzter Kurs"), wert: Format.kurs(kurs) + um))
        }
        if let eroeffnung = bild.eroeffnung {
            z.append(Zeile(titel: String(localized: "Eröffnung"), wert: Format.zeit(eroeffnung)))
        }
        return z
    }

    static func luecke(_ l: Marktbildbau.Luecke) -> String {
        switch l {
        case .keineNiveaus:
            String(localized: "Keine Niveaus: Für diesen Wert hat Henry keine Tageskerzen. Bitte die Niveaus von Hand eintragen.")
        case .kerzenVeraltet(let bis):
            String(localized: "Die letzte Tageskerze ist vom \(tag(bis)), nicht vom Handelstag davor; sie zählt nicht.")
        case .nurNaeherung(let text):
            String(localized: "Die Kerzen stammen von einem anderen Wert (\(text)). Sie zählen nur neben Niveaus von Hand.")
        case .keinHandelstag:
            String(localized: "Für diesen Wert kennt Henry keinen Handelstag in den nächsten 14 Tagen. Börse prüfen.")
        }
    }

    static func namensfehler(_ f: Marktbildbau.Namensfehler) -> String {
        switch f {
        case .leer: String(localized: "Bitte einen Namen eingeben.")
        case .zeilenumbruch: String(localized: "Der Name darf keinen Zeilenumbruch enthalten.")
        case .senkrechterStrich: String(localized: "Der Name darf kein „|“ enthalten.")
        case .zuLang: String(localized: "Der Name darf höchstens 40 Zeichen haben.")
        }
    }

    static func kopf(_ idee: Handelsidee) -> String {
        let richtung = idee.richtung == .long ? String(localized: "Long") : String(localized: "Short")
        let art: String
        switch idee.art {
        case .ausbruch: art = String(localized: "Ausbruch")
        case .ruecklauf: art = String(localized: "Rücklauf")
        case .umkehr: art = String(localized: "Umkehr")
        case .spanne: art = String(localized: "Spanne")
        }
        let konfidenz: String
        switch idee.konfidenz {
        case .niedrig: konfidenz = String(localized: "Konfidenz niedrig")
        case .mittel: konfidenz = String(localized: "Konfidenz mittel")
        case .hoch: konfidenz = String(localized: "Konfidenz hoch")
        }
        return "\(richtung) · \(art) · \(konfidenz)"
    }

    static func ausloeser(_ idee: Handelsidee) -> String {
        let kurs = Format.kurs(idee.ausloeser)
        let von = Format.uhrzeit(idee.gueltigVon)
        let bis = Format.uhrzeit(idee.gueltigBis)
        switch (idee.richtung, idee.bedingung) {
        case (.long, .steigtAuf): return String(localized: "Kauf, wenn der Kurs auf \(kurs) steigt, \(von) bis \(bis)")
        case (.long, .faelltAuf): return String(localized: "Kauf, wenn der Kurs auf \(kurs) fällt, \(von) bis \(bis)")
        case (.short, .steigtAuf): return String(localized: "Verkauf, wenn der Kurs auf \(kurs) steigt, \(von) bis \(bis)")
        case (.short, .faelltAuf): return String(localized: "Verkauf, wenn der Kurs auf \(kurs) fällt, \(von) bis \(bis)")
        }
    }

    static func niveaus(_ idee: Handelsidee) -> String {
        var teile = [String(localized: "Stop \(Format.kurs(idee.stop))"),
                     String(localized: "Ziel \(Format.kurs(idee.ziel1))")]
        if let ziel2 = idee.ziel2 { teile.append(String(localized: "Ziel 2 \(Format.kurs(ziel2))")) }
        if let crv = idee.chanceRisiko { teile.append(String(localized: "Chance zu Risiko \(Format.zahl(crv, stellen: 1))")) }
        teile.append(String(localized: "Schluss spätestens \(Format.zeit(idee.schluss))"))
        return teile.joined(separator: " · ")
    }

    static func stand(_ stand: Ideenanzeige.Stand) -> String {
        switch stand {
        case .aenderbar(let bis): String(localized: "änderbar bis \(Format.uhrzeit(bis))")
        case .stehtFest: String(localized: "steht fest")
        case .vorbei: String(localized: "vorbei, Ergebnis folgt mit der Bilanz")
        }
    }

    static func keinTrade(_ eintrag: KeinTrade) -> String {
        String(localized: "Kein Trade: \(eintrag.symbol) am \(tag(eintrag.handelstag)). \(eintrag.grund)")
    }
}
