import Foundation
import TradingCore

extension Ideenpruefung.Grund {
    /// Der Grund als Satz, mit Zeiten in Weltzeit ("…Z"). Für Protokolle und Tests.
    public var text: String { Satz(grund: self, zone: nil).text }

    /// Der Grund als Satz, für die Antwort an Claude. Zeiten stehen in der Ortszeit von `zone` mit ihrem Abstand zur
    /// Weltzeit ("2026-12-28T09:00:00+01:00"), so wie das Werkzeug sie auch wieder annimmt.
    public func text(in zone: TimeZone) -> String { Satz(grund: self, zone: zone).text }
}

/// Ein Grund mit der Zone, in der seine Zeiten geschrieben werden.
private struct Satz {
    let grund: Ideenpruefung.Grund
    let zone: TimeZone?

    private func zeit(_ zeitpunkt: Date) -> String {
        zone.map { Zeittext.schreibe(zeitpunkt, in: $0) } ?? Zeittext.schreibe(zeitpunkt)
    }

    var text: String {
        switch grund {
        case .fremderWert:
            "Für diesen Wert gibt es kein Marktbild."
        case .falscherHandelstag(let marktbild):
            "Das Marktbild gilt für den Handelstag \(marktbild), die Idee nennt einen anderen."
        case .handelstagVorbei(let heute):
            "Der Handelstag der Idee liegt vor heute (\(heute))."
        case .pflichtsatzFehlt:
            "Der Pflichtsatz fehlt: „\(Handelsidee.pflichtsatz)“"
        case .begruendungFehlt:
            "Die Begründung fehlt."
        case .verfallFehlt:
            "Es fehlt, wann die Idee verfällt."
        case .textZuLang(let feld, let erlaubt):
            "\(feld.name) ist zu lang, erlaubt sind höchstens \(erlaubt) Zeichen."
        case .kursNichtPositiv(let niveau):
            "\(niveau.name) muss über null liegen."
        case .zeitfensterVerkehrt:
            "Das Zeitfenster endet nicht nach seinem Beginn."
        case .zeitfensterVorHandelstag:
            "Das Zeitfenster beginnt vor dem Handelstag."
        case .zeitfensterNachSchluss(let schluss):
            "Das Zeitfenster endet nach dem spätesten Schluss (\(zeit(schluss)))."
        case .zeitfensterVorbei:
            "Das Zeitfenster ist schon abgelaufen."
        case .zeitfensterVorEroeffnung(let eroeffnung):
            "Eine Idee für einen späteren Handelstag gilt erst ab seiner Eröffnung (\(zeit(eroeffnung))); "
                + "das Zeitfenster beginnt davor."
        case .stopFalscheSeite:
            "Der Stop liegt nicht auf der Verlustseite des Auslösers."
        case .zielFalscheSeite:
            "Ziel 1 liegt nicht auf der Gewinnseite des Auslösers."
        case .ziel2NichtHinterZiel1:
            "Ziel 2 liegt nicht hinter Ziel 1."
        case .chanceRisikoZuKlein(let verhaeltnis):
            "Chance zu Risiko ist \(Kurstext.schreibe(verhaeltnis)) und damit zu klein."
        case .keineTagesspanne:
            "Das Marktbild hat keine Tagesspanne; Abstände lassen sich nicht prüfen."
        case .stopZuWeit(let spannen):
            "Der Stop liegt \(Kurstext.schreibe(spannen)) Tagesspannen vom Auslöser entfernt, das ist zu weit."
        case .stopZuNah(let mindestabstand, let spannen):
            "Der Stop liegt zu nah am Auslöser: Der Abstand muss mindestens \(Kurstext.schreibe(mindestabstand)) "
                + "betragen (\(Kurstext.schreibe(spannen)) Tagesspannen)."
        case .niveauZuWeit(let niveau, let spannen):
            "\(niveau.name) liegt \(Kurstext.schreibe(spannen)) Tagesspannen vom Bezugskurs entfernt "
                + "(letzter Kurs, sonst Vortagesschluss), das ist zu weit."
        case .ausloeserSchonErreicht(let letzterKurs):
            "Der Auslöser ist beim letzten Kurs (\(Kurstext.schreibe(letzterKurs))) schon erreicht."
        case .terminImFenster(let termin):
            "Im Zeitfenster liegt ein wichtiger Termin (\(termin.titel), \(zeit(termin.zeit))), "
                + "die Idee kennzeichnet das nicht."
        case .zuVieleIdeen(let erlaubt):
            "Für diesen Wert und Tag gibt es schon \(erlaubt) Ideen."
        case .ersetzteIdeeFehlt(let kennung):
            "Die Idee \(kennung), die ersetzt werden soll, gibt es nicht oder nicht mehr."
        case .ersetzteIdeeStehtFest(let kennung, let seit):
            "Die Idee \(kennung) steht seit \(zeit(seit)) fest und lässt sich nicht mehr ersetzen."
        case .ersetzteIdeeAndererPlatz(let kennung):
            "Die Idee \(kennung) gilt für einen anderen Wert oder Handelstag; ersetzen geht nur am selben Platz."
        }
    }
}
