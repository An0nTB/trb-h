import Foundation
import TradingCore

/// Wendet einen Auftrag auf die Ideen-Datei an: streichen, prüfen und annehmen oder ersetzen, Absagen vermerken.
/// Reine Rechnung ohne Dateizugriff; gelesen und geschrieben wird in `Ideenspeicher`.
///
/// Regeln:
/// 1. Reihenfolge: erst Streichungen, dann die Vorschläge in ihrer Reihenfolge, dann die Absagen.
/// 2. Ändern lässt sich eine Idee nur vor `Handelsidee.festAb` (`stehtFest(um:)`): Danach steht sie, wie sie ist,
///    und zählt in der Bilanz (Doc 74 Abschnitt 9b: gezählt wird die Fassung, die bei Eröffnung stand).
/// 3. Ein Vorschlag mit `ersetzt` löst die genannte Idee nur ab, wenn er selbst die Prüfung besteht; sonst bleibt
///    die alte. Die neue Fassung bekommt eine neue Kennung, die alte steht danach unter `gestrichen`.
/// 4. Ein Vorschlag ohne `ersetzt`, der einer stehenden Idee gleicht (`Ideenpruefung.Wiederholung`), bestätigt sie
///    nur: Die Idee bleibt, auch ihr Zeitfenster.
/// 5. Eine Absage gilt nur, solange für Wert und Tag keine Idee steht; eine angenommene Idee löscht die Absage.
/// 6. Derselbe Auftrag ein zweites Mal ändert nichts mehr.
public enum Ideenablage {
    /// Warum Henry gerade gar keine Ideen annimmt.
    public enum Sperre: Sendable, Equatable {
        /// Die Funktion ist in der App ausgeschaltet.
        case ausgeschaltet
        /// Das Kill-Kriterium hat gegriffen (Doc 02 Nr. 95).
        case probeGekippt(Probemeldung)
    }

    public enum Streichausgang: Sendable, Equatable {
        case gestrichen
        /// Eine Idee mit dieser Kennung gab es nie.
        case unbekannt
        case schonGestrichen
        case stehtFest(seit: Date)
    }

    public struct Streichbefund: Sendable, Equatable {
        public var kennung: String
        public var ausgang: Streichausgang
    }

    public enum Absagegrund: Sendable, Equatable {
        /// Für diesen Wert gibt es kein brauchbares Marktbild.
        case fremderWert
        case falscherHandelstag(marktbild: Journaltag)
        case grundFehlt
        case grundZuLang(erlaubt: Int)
        /// Für Wert und Tag stehen noch Ideen mit diesen Kennungen.
        case ideenStehen([String])
        /// Derselbe Auftrag hat für Wert und Tag schon eine Absage vermerkt; es gilt die erste.
        case doppelt
    }

    public struct Absagebefund: Sendable, Equatable {
        public var absage: Ideenauftrag.Absage
        public var grund: Absagegrund
    }

    public struct Ersetzung: Sendable, Equatable {
        public var alt: String
        public var neu: String
    }

    /// Ein Vorschlag, den es als Idee schon gibt.
    public struct Bestaetigung: Sendable, Equatable {
        public var wiederholung: Ideenpruefung.Wiederholung
        /// Kennung der Idee, die der Vorschlag ersetzen sollte; sie bleibt unverändert stehen.
        public var sollteErsetzen: String?
    }

    public struct Bericht: Sendable, Equatable {
        /// Gesetzt, wenn Henry nichts angenommen und nichts geändert hat.
        public var sperre: Sperre?
        public var angenommen: [Handelsidee] = []
        /// Welche der angenommenen Ideen eine frühere ablösen.
        public var ersetzt: [Ersetzung] = []
        public var bestaetigt: [Bestaetigung] = []
        public var abgelehnt: [Ideenpruefung.Ablehnung] = []
        public var streichungen: [Streichbefund] = []
        /// Absagen, die jetzt in der Datei stehen, auch unverändert übernommene.
        public var vermerkt: [KeinTrade] = []
        public var absagenAbgelehnt: [Absagebefund] = []
        /// Wahr, wenn sich die Datei geändert hat und zu schreiben ist.
        public var geaendert = false

        public init(sperre: Sperre? = nil) { self.sperre = sperre }
    }

    /// `datei`: der Stand im Export-Ordner, `nil`, wenn es die Datei noch nicht gibt. `marktbild`: was die App
    /// bereitgelegt hat; geprüft wird nur gegen Marktbilder, die um `jetzt` noch gelten (`Marktbilddatei.sicht`).
    public static func wende(_ auftrag: Ideenauftrag, auf datei: Ideendatei?, marktbild: Marktbilddatei, jetzt: Date,
                             grenzen: Ideenpruefung.Grenzen = Ideenpruefung.Grenzen())
        -> (datei: Ideendatei, bericht: Bericht) {
        let alt = datei ?? Ideendatei(geschrieben: jetzt, ideen: [])
        guard marktbild.eingeschaltet else { return (alt, Bericht(sperre: .ausgeschaltet)) }
        if let probe = marktbild.probe, !probe.nimmtIdeenAn { return (alt, Bericht(sperre: .probeGekippt(probe))) }
        let lauf = Lauf(bilder: marktbild.sicht(jetzt: jetzt, zeitzone: grenzen.zeitzone).marktbilder,
                        termine: marktbild.termine, jetzt: jetzt, um: Zeittext.aufgerundet(jetzt), grenzen: grenzen)
        var neu = alt
        var bericht = Bericht()
        for streichung in auftrag.streichen {
            let kennung = streichung.kennung.trimmingCharacters(in: .whitespacesAndNewlines)
            bericht.streichungen.append(Streichbefund(kennung: kennung,
                                                      ausgang: lauf.streiche(kennung, streichung.grund, in: &neu)))
        }
        for eintrag in auftrag.ideen { lauf.nimm(eintrag, in: &neu, bericht: &bericht) }
        for absage in auftrag.keinTrade { lauf.vermerke(absage, in: &neu, bericht: &bericht) }
        bericht.geaendert = neu.ideen != alt.ideen || neu.keinTrade != alt.keinTrade || neu.gestrichen != alt.gestrichen
        if bericht.geaendert {
            neu.geschrieben = lauf.um
            neu.format = Ideendatei.aktuellesFormat
        }
        return (neu, bericht)
    }

    /// Grund, der in der Datei steht, wenn eine Idee durch eine neue Fassung abgelöst wurde.
    public static let grundErsetzt = "ersetzt"
}

/// Ein Aufruf von `Ideenablage.wende` mit dem, was für alle seine Einträge gleich ist.
private struct Lauf {
    let bilder: [String: Marktbild]
    let termine: [Ideentermin]
    let jetzt: Date
    /// Zeitpunkt des Laufs in vollen Sekunden, so wie er in der Datei steht.
    let um: Date
    let grenzen: Ideenpruefung.Grenzen

    private func gekuerzt(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(grenzen.maxTextlaenge))
    }

    func streiche(_ kennung: String, _ grund: String, in datei: inout Ideendatei) -> Ideenablage.Streichausgang {
        guard let stelle = datei.ideen.firstIndex(where: { $0.id == kennung }) else {
            return datei.gestrichen.contains { $0.idee.id == kennung } ? .schonGestrichen : .unbekannt
        }
        let idee = datei.ideen[stelle]
        guard !idee.stehtFest(um: jetzt) else { return .stehtFest(seit: idee.festAb) }
        datei.ideen.remove(at: stelle)
        datei.gestrichen.append(GestricheneIdee(idee: idee, gestrichenUm: um, grund: gekuerzt(grund)))
        return .gestrichen
    }

    /// Prüft einen Vorschlag gegen `bestand`. Eine abgelöste Idee steht dort nicht mehr und zählt deshalb nicht mit;
    /// ihre Kennung bleibt über `datei` vergeben.
    private func pruefe(_ vorschlag: Ideenvorschlag, bestand: [Handelsidee],
                        in datei: Ideendatei) -> Ideenpruefung.Ergebnis {
        Ideenpruefung.pruefe([vorschlag], bestand: bestand, vergebeneKennungen: datei.vergebeneKennungen,
                             marktbilder: bilder, termine: termine, jetzt: jetzt, grenzen: grenzen)
    }

    func nimm(_ eintrag: Ideenauftrag.Eintrag, in datei: inout Ideendatei, bericht: inout Ideenablage.Bericht) {
        let vorschlag = eintrag.vorschlag
        var bestand = datei.ideen
        var abgeloest: Handelsidee?
        if let kennung = eintrag.ersetzt {
            guard let alt = bestand.first(where: { $0.id == kennung }) else {
                // Derselbe Auftrag ein zweites Mal: Die Idee ist schon abgelöst, und der Vorschlag ist ihre neue Fassung.
                if let schon = pruefe(vorschlag, bestand: bestand, in: datei).wiederholt.first,
                   datei.gestrichen.contains(where: { $0.idee.id == kennung && $0.ersetztDurch == schon.kennung }) {
                    bericht.bestaetigt.append(.init(wiederholung: schon, sollteErsetzen: nil))
                    return
                }
                bericht.abgelehnt.append(.init(vorschlag: vorschlag, gruende: [.ersetzteIdeeFehlt(kennung: kennung)]))
                return
            }
            let symbol = vorschlag.symbol.trimmingCharacters(in: .whitespacesAndNewlines)
            guard alt.symbol == symbol, alt.handelstag == vorschlag.handelstag else {
                bericht.abgelehnt.append(.init(vorschlag: vorschlag,
                                               gruende: [.ersetzteIdeeAndererPlatz(kennung: kennung)]))
                return
            }
            guard !alt.stehtFest(um: jetzt) else {
                bericht.abgelehnt.append(.init(vorschlag: vorschlag,
                                               gruende: [.ersetzteIdeeStehtFest(kennung: kennung, seit: alt.festAb)]))
                return
            }
            bestand.removeAll { $0.id == kennung }
            abgeloest = alt
        }
        let ergebnis = pruefe(vorschlag, bestand: bestand, in: datei)
        bericht.abgelehnt += ergebnis.abgelehnt
        bericht.bestaetigt += ergebnis.wiederholt.map { .init(wiederholung: $0, sollteErsetzen: abgeloest?.id) }
        guard let idee = ergebnis.angenommen.first else { return }
        if let alt = abgeloest {
            datei.ideen.removeAll { $0.id == alt.id }
            datei.gestrichen.append(GestricheneIdee(idee: alt, gestrichenUm: um, grund: Ideenablage.grundErsetzt,
                                                    ersetztDurch: idee.id))
            bericht.ersetzt.append(.init(alt: alt.id, neu: idee.id))
        }
        datei.ideen.append(idee)
        datei.keinTrade.removeAll { $0.symbol == idee.symbol && $0.handelstag == idee.handelstag }
        bericht.angenommen.append(idee)
    }

    func vermerke(_ absage: Ideenauftrag.Absage, in datei: inout Ideendatei, bericht: inout Ideenablage.Bericht) {
        func ablehnen(_ grund: Ideenablage.Absagegrund) {
            bericht.absagenAbgelehnt.append(.init(absage: absage, grund: grund))
        }
        let symbol = absage.symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let grund = absage.grund.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let bild = bilder[symbol] else { return ablehnen(.fremderWert) }
        guard absage.handelstag == bild.handelstag else {
            return ablehnen(.falscherHandelstag(marktbild: bild.handelstag))
        }
        guard !grund.isEmpty else { return ablehnen(.grundFehlt) }
        guard grund.count <= grenzen.maxTextlaenge else { return ablehnen(.grundZuLang(erlaubt: grenzen.maxTextlaenge)) }
        let stehen = datei.ideen.filter { $0.symbol == symbol && $0.handelstag == absage.handelstag }.map(\.id)
        guard stehen.isEmpty else { return ablehnen(.ideenStehen(stehen)) }
        let amPlatz: (KeinTrade) -> Bool = { $0.symbol == symbol && $0.handelstag == absage.handelstag }
        // Zwei Absagen für denselben Wert und Tag in einem Auftrag: Die erste gilt. Nacheinander vermerkt, lösten sie
        // einander bei jedem Aufruf neu ab, und derselbe Auftrag änderte die Datei jedes Mal.
        guard !bericht.vermerkt.contains(where: amPlatz) else { return ablehnen(.doppelt) }
        // Dieselbe Absage noch einmal ändert nichts, auch nicht ihren Zeitpunkt.
        if let schon = datei.keinTrade.first(where: amPlatz), schon.grund == grund {
            bericht.vermerkt.append(schon)
            return
        }
        let vermerk = KeinTrade(handelstag: absage.handelstag, symbol: symbol, grund: grund, vermerkt: um)
        datei.keinTrade.removeAll(where: amPlatz)
        datei.keinTrade.append(vermerk)
        bericht.vermerkt.append(vermerk)
    }
}
