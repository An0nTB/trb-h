import Foundation
import TradingCore
import TradingIdeas

/// Text des Werkzeugs `speichere_handelsideen`: was Henry angenommen, bestätigt, abgelehnt, gestrichen und vermerkt
/// hat, jeweils mit dem Grund. Zeiten und Kurse wie in `Ideenausgabe`.
enum Ideenbericht {
    private static func kurs(_ wert: Decimal) -> String { Ideenausgabe.kurs(wert) }
    private static func zeit(_ zeitpunkt: Date) -> String { Ideenausgabe.zeit(zeitpunkt) }
    private static func name(_ symbol: String) -> String { Ideenausgabe.name(symbol) }
    private static func kennung(_ kennung: String) -> String { Ideenausgabe.kennung(kennung) }

    static let listen = "ideen, keinTrade und streichen"

    // MARK: Wenn nichts gespeichert wird

    static let auftragUnlesbar = "AUFTRAG UNLESBAR: Die Argumente sind kein Objekt mit den Listen \(listen). "
        + "Nichts gespeichert."

    static func leererAuftrag(_ auftrag: Ideenauftrag) -> String {
        var text = "LEERER AUFTRAG: Der Aufruf enthält keinen Eintrag in \(listen). Nichts gespeichert."
        if !auftrag.unbekannteFelder.isEmpty { text += " " + unbekannt(auftrag.unbekannteFelder) }
        return text
    }

    static func unbekannt(_ felder: [String]) -> String {
        "Unbekannte Felder im Auftrag: \(felder.map { Format.kurz($0, zeichen: 40) }.joined(separator: ", ")). "
            + "Es gibt nur die Listen \(listen)."
    }

    static func gesperrt(_ sperre: Ideenablage.Sperre) -> String {
        switch sperre {
        case .ausgeschaltet:
            return Ideenausgabe.ausgeschaltet + " Nichts gespeichert, nichts geändert."
        case .probeGekippt(let probe):
            return Ideenausgabe.probezeile(probe) + " Nichts gespeichert, nichts geändert."
        }
    }

    static func speicherfehler(_ fehler: Ideenspeicher.Fehler) -> String {
        switch fehler {
        case .unlesbar(let datei, _) where datei == Marktbilddatei.dateiname:
            return Ideenausgabe.marktbildUnlesbar(fehler) + " Nichts gespeichert."
        case .unlesbar:
            return "IDEEN-DATEI UNLESBAR: \(Ideenausgabe.beschreibung(fehler)) Henry überschreibt sie nicht. Nichts "
                + "gespeichert. Was tun: dem Nutzer sagen, dass die Datei im Export-Ordner beschädigt ist oder von "
                + "einer neueren Erweiterung stammt; nennt die Meldung ein neueres Format, die neueste Erweiterung "
                + "installieren."
        case .belegt:
            return "BELEGT: Ein anderer Aufruf schreibt gerade die Handelsideen. Nichts gespeichert. Denselben "
                + "Auftrag gleich noch einmal senden."
        case .nichtGeschrieben:
            return "NICHT GESCHRIEBEN: \(Ideenausgabe.beschreibung(fehler)) Nichts gespeichert. Was tun: mit "
                + "henry_status den Export-Ordner prüfen; die Erweiterung braucht dort Schreibrecht."
        }
    }

    // MARK: Bericht

    static func text(_ lauf: Ideenwerkzeug.Lauf, auftrag: Ideenauftrag) -> String {
        let b = lauf.bericht
        let gestrichen = b.streichungen.filter { $0.ausgang == .gestrichen }.count
        var t = [b.geaendert ? "# Henry · Handelsideen gespeichert" : "# Henry · Handelsideen: nichts geändert",
                 "Stand \(zeit(Zeittext.aufgerundet(lauf.jetzt))) deutscher Zeit. Angenommen \(b.angenommen.count), "
                     + "davon als neue Fassung \(b.ersetzt.count); schon vorhanden \(b.bestaetigt.count); abgelehnt "
                     + "\(b.abgelehnt.count); gestrichen \(gestrichen); kein Trade vermerkt \(b.vermerkt.count); "
                     + "nicht lesbar \(auftrag.lesefehler.count)."]
        t += angenommen(b, jetzt: lauf.jetzt)
        t += bestaetigt(b.bestaetigt)
        if !b.abgelehnt.isEmpty {
            t.append("\n## Abgelehnt")
            t += b.abgelehnt.map { ablehnung in
                "- \(plan(ablehnung.vorschlag)): \(ablehnung.gruende.map(grundtext).joined(separator: " "))"
            }
        }
        if !b.streichungen.isEmpty {
            t.append("\n## Streichungen")
            t += b.streichungen.map { "- \(Format.kurz($0.kennung, zeichen: 60)): \(ausgang($0.ausgang))" }
        }
        t += keinTrade(b)
        t += nichtLesbar(auftrag)
        t += marktbild(lauf, auftrag: auftrag)
        t += hinweise(b, probe: lauf.marktbild.probe)
        return t.joined(separator: "\n")
    }

    static func angenommen(_ b: Ideenablage.Bericht, jetzt: Date) -> [String] {
        guard !b.angenommen.isEmpty else { return [] }
        let zeilen = b.angenommen.map { idee in
            [kennung(idee.id), name(idee.symbol), "\(idee.handelstag)", idee.horizont.rawValue, idee.richtung.rawValue,
             idee.bedingung.rawValue, kurs(idee.ausloeser), kurs(idee.stop), kurs(idee.ziel1),
             idee.ziel2.map(kurs) ?? "–", idee.chanceRisiko.map { kurs($0.gerundet(2)) } ?? "–",
             "\(zeit(idee.gueltigVon)) bis \(zeit(idee.gueltigBis))", zeit(idee.schluss),
             Ideenausgabe.stand(idee, jetzt: jetzt)]
        }
        var z = ["\n## Angenommen",
                 Format.tabelle(["Kennung", "Wert", "Handelstag", "Horizont", "Richtung", "Bedingung", "Auslöser",
                                 "Stop", "Ziel 1", "Ziel 2", "Chance zu Risiko", "Zeitfenster", "Spätester Schluss",
                                 "Stand"], zeilen)]
        if !b.ersetzt.isEmpty {
            z.append("\n## Neue Fassung")
            z += b.ersetzt.map { paar in
                let alt = kennung(paar.alt)
                return "- \(kennung(paar.neu)) löst \(alt) ab; \(alt) steht jetzt bei den gestrichenen Ideen."
            }
        }
        return z
    }

    static func bestaetigt(_ liste: [Ideenablage.Bestaetigung]) -> [String] {
        guard !liste.isEmpty else { return [] }
        return ["\n## Schon vorhanden"] + liste.map { eintrag in
            var satz = "- \(plan(eintrag.wiederholung.vorschlag)): gleicht der Idee \(kennung(eintrag.wiederholung.kennung)). "
                + "Sie bleibt, wie sie ist, auch ihr Zeitfenster."
            if let alt = eintrag.sollteErsetzen {
                satz += " Die Idee \(kennung(alt)), die abgelöst werden sollte, bleibt ebenfalls stehen; zum Entfernen in "
                    + "streichen nennen."
            }
            return satz
        }
    }

    /// Ein Ablehnungsgrund als Satz in einer Zeile. Der Titel eines Termins kommt aus dem Kalender und die Kennung
    /// hinter `ersetzt` aus dem Auftrag: Beide sind Daten von außen und stehen einzeilig und gekürzt da, damit ein
    /// Zeilenumbruch darin keinen eigenen Abschnitt aufmacht. Der ganze Satz läuft zur Sicherheit noch einmal durch
    /// dieselbe Kürzung.
    static func grundtext(_ grund: Ideenpruefung.Grund) -> String {
        let sauber: Ideenpruefung.Grund = switch grund {
        case .terminImFenster(let termin):
            .terminImFenster(Ideentermin(zeit: termin.zeit, titel: Format.kurz(termin.titel, zeichen: 120)))
        case .ersetzteIdeeFehlt(let kennung):
            .ersetzteIdeeFehlt(kennung: Format.kurz(kennung, zeichen: 60))
        case .ersetzteIdeeStehtFest(let kennung, let seit):
            .ersetzteIdeeStehtFest(kennung: Format.kurz(kennung, zeichen: 60), seit: seit)
        case .ersetzteIdeeAndererPlatz(let kennung):
            .ersetzteIdeeAndererPlatz(kennung: Format.kurz(kennung, zeichen: 60))
        default:
            grund
        }
        return Format.kurz(sauber.text(in: Ideenausgabe.grenzen.zeitzone), zeichen: 600)
    }

    /// Ein Vorschlag in einer Zeile, damit die Antwort ihn ohne Kennung benennen kann.
    static func plan(_ v: Ideenvorschlag) -> String {
        "\(name(v.symbol)), \(v.handelstag), \(v.richtung.rawValue) \(v.bedingung.rawValue) \(kurs(v.ausloeser)), "
            + "Stop \(kurs(v.stop)), Ziel 1 \(kurs(v.ziel1))"
    }

    static func ausgang(_ ausgang: Ideenablage.Streichausgang) -> String {
        switch ausgang {
        case .gestrichen:
            "gestrichen."
        case .unbekannt:
            "Eine Idee mit dieser Kennung gibt es nicht."
        case .schonGestrichen:
            "war schon gestrichen."
        case .stehtFest(let seit):
            "steht seit \(zeit(seit)) fest und lässt sich nicht mehr streichen; sie zählt in der Bilanz."
        }
    }

    static func keinTrade(_ b: Ideenablage.Bericht) -> [String] {
        guard !b.vermerkt.isEmpty || !b.absagenAbgelehnt.isEmpty else { return [] }
        var z = ["\n## Kein Trade"]
        z += b.vermerkt.map {
            "- \(name($0.symbol)), \($0.handelstag): vermerkt („\(Format.kurz($0.grund, zeichen: 200))“)."
        }
        z += b.absagenAbgelehnt.map {
            "- \(name($0.absage.symbol)), \($0.absage.handelstag): nicht vermerkt. \(absagegrund($0.grund))"
        }
        return z
    }

    static func absagegrund(_ grund: Ideenablage.Absagegrund) -> String {
        switch grund {
        case .fremderWert:
            "Für diesen Wert gibt es kein Marktbild."
        case .falscherHandelstag(let marktbild):
            "Das Marktbild gilt für den Handelstag \(marktbild), die Absage nennt einen anderen."
        case .grundFehlt:
            "Die Begründung fehlt."
        case .grundZuLang(let erlaubt):
            "Die Begründung ist zu lang, erlaubt sind höchstens \(erlaubt) Zeichen."
        case .ideenStehen(let kennungen):
            "Für Wert und Tag stehen Ideen (\(kennungen.map(kennung).joined(separator: ", "))); eine Absage gilt nur ohne Idee."
        case .doppelt:
            "Für Wert und Tag steht in diesem Auftrag schon eine Absage; es gilt die erste."
        }
    }

    static func nichtLesbar(_ auftrag: Ideenauftrag) -> [String] {
        guard !auftrag.lesefehler.isEmpty || !auftrag.unbekannteFelder.isEmpty else { return [] }
        var z = ["\n## Nicht lesbar"]
        z += auftrag.lesefehler.map { fehler in
            let stelle = fehler.nummer > 0 ? "\(fehler.liste), Eintrag \(fehler.nummer): " : ""
            return "- \(stelle)\(Format.kurz(fehler.meldung, zeichen: 200))"
        }
        if !auftrag.unbekannteFelder.isEmpty { z.append("- " + unbekannt(auftrag.unbekannteFelder)) }
        return z
    }

    /// Was am Marktbild der Werte dieses Auftrags nicht galt: Sonst stünde bei einem abgelaufenen Marktbild nur
    /// "kein Marktbild" da, ohne den Grund.
    static func marktbild(_ lauf: Ideenwerkzeug.Lauf, auftrag: Ideenauftrag) -> [String] {
        let werte = Set((auftrag.ideen.map(\.vorschlag.symbol) + auftrag.keinTrade.map(\.symbol))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        let sicht = lauf.marktbild.sicht(jetzt: lauf.jetzt, zeitzone: Ideenausgabe.grenzen.zeitzone)
        let zeilen = Ideenausgabe.nichtVerwendbar(sicht.maengel.filter { werte.contains($0.symbol) },
                                                  sicht.kursVerworfen.filter(werte.contains))
        guard !zeilen.isEmpty else { return [] }
        return ["\n## Marktbild"] + zeilen.dropFirst()
    }

    static func hinweise(_ b: Ideenablage.Bericht, probe: Probemeldung?) -> [String] {
        var z = ["\n## Hinweise für die Antwort (Henry)"]
        if !b.angenommen.isEmpty || !b.bestaetigt.isEmpty {
            z.append("- Angenommene und schon vorhandene Ideen nicht noch einmal senden: Sie stehen in Henrys Datei "
                + "\(Ideendatei.dateiname) im Export-Ordner.")
        }
        if !b.abgelehnt.isEmpty {
            z.append("- Einen abgelehnten Vorschlag höchstens einmal berichtigt neu senden. Passt er dann nicht, ist "
                + "„kein Trade“ das Ergebnis für diesen Wert.")
        }
        z.append("- Dem Nutzer berichten: jede angenommene Idee mit Kennung, Bedingung und Auslöser, Stop, Ziel, "
            + "Zeitfenster, Begründung und Konfidenz; jede abgelehnte mit Henrys Grund; jede Absage mit Begründung.")
        if probe?.nochNichtBewertet ?? true {
            z.append("- Jede Idee trägt beim Nutzer den Zusatz „Probe, noch nicht bewertet“.")
        }
        z.append("- Schluss: „\(Rezept.hinweis)“")
        return z
    }
}
