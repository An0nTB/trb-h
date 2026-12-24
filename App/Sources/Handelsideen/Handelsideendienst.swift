import Foundation
import Observation
import TradingClock
import TradingCore
import TradingIdeas
import TradingQuotes

/// Handelsideen in der App (Paket H3, Doc 74): hält Schalter, Werteliste und Handeingaben, schreibt jede Minute die
/// Marktbild-Datei neben den Export und liest die Ideen-Datei der Erweiterung. Die App schreibt nur die Marktbild-
/// Datei, die Erweiterung nur die Ideen-Datei (Doc 76 Festlegung 1). Henry ruft Claude nie selbst auf.
@Observable @MainActor
final class Handelsideendienst {
    static let geteilt = Handelsideendienst()

    static let schluesselAn = "handelsideenAn"
    static let schluesselWerte = "handelsideenWerte"
    static let schluesselHand = "handelsideenHand"

    /// Warum ein Wert nicht in die Liste kam.
    enum Aufnahme: Equatable {
        case aufgenommen
        case name(Marktbildbau.Namensfehler)
        case doppelt
        case voll
    }

    private let speicher: UserDefaults
    /// Schalter in den Einstellungen (Doc 02 Nr. 96), Vorgabe an.
    private(set) var eingeschaltet: Bool
    /// `nil`, solange der Nutzer keine Liste angelegt hat; dann bietet der Reiter den Vorschlag an.
    private(set) var werte: [Ideenwert]?
    /// Letzte Handeingabe je Wert; sie gilt nur für ihren Handelstag.
    private(set) var hand: [String: Handniveaus]
    private(set) var ergebnisse: [Marktbildbau.Ergebnis] = []
    private(set) var anzeige = Ideenanzeige.leer
    /// Die Ideen-Datei ist da, lässt sich aber nicht lesen (neueres Format, beschädigt).
    private(set) var ideenfehler: String?
    /// Stand der Marktbild-Datei für die Zeile im Reiter.
    private(set) var dateistand: String?
    private var laeuft = false
    /// Inhalt der zuletzt geschriebenen Datei ohne Schreibzeit: Gleiches wird nicht noch einmal geschrieben.
    private var zuletztGeschrieben: Data?

    init(speicher: UserDefaults = .standard) {
        self.speicher = speicher
        eingeschaltet = speicher.object(forKey: Self.schluesselAn) as? Bool ?? true
        werte = speicher.data(forKey: Self.schluesselWerte).flatMap { try? JSONDecoder().decode([Ideenwert].self, from: $0) }
        hand = speicher.data(forKey: Self.schluesselHand)
            .flatMap { try? JSONDecoder().decode([String: Handniveaus].self, from: $0) } ?? [:]
    }

    // MARK: Einstellungen

    func setzeEingeschaltet(_ an: Bool) {
        eingeschaltet = an
        speicher.set(an, forKey: Self.schluesselAn)
    }

    /// Übernimmt eine Liste; ungültige Namen und Doppel fallen weg, höchstens `Marktbildbau.hoechstensWerte`.
    func setzeWerte(_ neu: [Ideenwert]) {
        var gesehen: Set<String> = []
        var liste: [Ideenwert] = []
        for var wert in neu {
            wert.symbol = wert.symbol.trimmingCharacters(in: .whitespaces)
            guard Marktbildbau.pruefeName(wert.symbol) == nil, gesehen.insert(wert.symbol).inserted else { continue }
            liste.append(wert)
        }
        werte = Array(liste.prefix(Marktbildbau.hoechstensWerte))
        if let daten = try? JSONEncoder().encode(werte) { speicher.set(daten, forKey: Self.schluesselWerte) }
        hand = hand.filter { eintrag in liste.contains { $0.symbol == eintrag.key } }
        speichereHand()
    }

    func nimmAuf(_ eingabe: String) -> Aufnahme {
        let name = eingabe.trimmingCharacters(in: .whitespaces)
        if let fehler = Marktbildbau.pruefeName(name) { return .name(fehler) }
        let liste = werte ?? []
        if liste.contains(where: { $0.symbol == name }) { return .doppelt }
        if liste.count >= Marktbildbau.hoechstensWerte { return .voll }
        setzeWerte(liste + [Marktbildbau.vorschlag(name)])
        return .aufgenommen
    }

    func entferne(_ symbol: String) {
        setzeWerte((werte ?? []).filter { $0.symbol != symbol })
    }

    /// Ändert Wertklasse oder Börse eines Werts der Liste.
    func aendere(_ wert: Ideenwert) {
        setzeWerte((werte ?? []).map { $0.symbol == wert.symbol ? wert : $0 })
    }

    /// Handeingabe für einen Wert; `nil` löscht sie.
    func setzeHand(_ niveaus: Handniveaus?, fuer symbol: String) {
        hand[symbol] = niveaus
        speichereHand()
    }

    private func speichereHand() {
        if let daten = try? JSONEncoder().encode(hand) { speicher.set(daten, forKey: Self.schluesselHand) }
    }

    // MARK: Rechnen und Schreiben

    /// Rechnet die Marktbilder neu, schreibt die Marktbild-Datei, wenn sich ihr Inhalt geändert hat, und liest die
    /// Ideen-Datei. Ohne Export-Ordner bleibt es beim Rechnen; der Reiter sagt dann, dass Claude nichts sieht.
    func aktualisiere(_ modell: AppModell, jetzt: Date = Date()) {
        let liste = werte ?? []
        ergebnisse = liste.map { ergebnis($0, modell: modell, jetzt: jetzt) }
        let tage = ergebnisse.compactMap { $0.plan?.handelstag }
        let termine = Marktbildbau.termine(modell.termine.termine, handelstage: tage,
                                           waehrungen: Marktbildbau.terminwaehrungen(liste))
        let datei = Marktbildbau.datei(ergebnisse, termine: termine, eingeschaltet: eingeschaltet, jetzt: jetzt)
        #if os(macOS)
        schreibe(datei, jetzt: jetzt)
        #endif
    }

    private func ergebnis(_ wert: Ideenwert, modell: AppModell, jetzt: Date) -> Marktbildbau.Ergebnis {
        var boerse: Boerse?
        if let id = wert.boerse {
            guard let gefunden = modell.boersen.boerse(id) else {
                return Marktbildbau.Ergebnis(wert: wert, plan: nil, bild: nil, luecke: .keinHandelstag)
            }
            boerse = gefunden.mitSitzungsarten([.kern]) // Eröffnung ist der Kernhandel, nicht die Vorbörse
        }
        let verlauf = modell.kurse.verlaeufe.verlaeufe[wert.symbol]
        let eintrag = modell.kurse.stand.kurse[wert.symbol]
        let kurse = Ideenkurse(kerzen: verlauf?.kerzen ?? [], kerzenNaeherung: verlauf?.naeherung,
                               letzterKurs: eintrag?.kurs.preis, letzterKursUm: eintrag?.kurs.zeit,
                               kursNaeherung: eintrag?.naeherung)
        return Marktbildbau.ergebnis(wert, boerse: boerse, kurse: kurse, hand: hand[wert.symbol], jetzt: jetzt)
    }

    /// Jede Minute rechnen und schreiben, solange die App läuft: Der Handelstag wechselt um 22:00, der letzte Kurs
    /// gilt 30 Minuten (`Marktbilddatei.hoechstesKursalter`). Tageskerzen lädt der Kursdienst wie für die Analyse,
    /// höchstens alle 20 Stunden und nur bei eingeschalteten Kursen. Läuft je Programm einmal.
    func laufe(_ modell: AppModell) async {
        guard !laeuft else { return }
        laeuft = true
        defer { laeuft = false }
        while !Task.isCancelled {
            if eingeschaltet, let liste = werte, !liste.isEmpty {
                // Dieselben Werte wie die Analyse dazu, damit deren Kerzen beim Erneuern nicht wegfallen.
                let andere = AnalyseWerte.liste(
                    trades: modell.alleTrades.map(\.symbol), positionen: modell.offenePositionen.map(\.symbol),
                    merkliste: modell.nachrichten.aktiveEintraege.filter { $0.art == .symbol }.map(\.begriff),
                    chartwerte: modell.kurse.chartwerte)
                await modell.kurse.ladeVerlaeufe(fuer: andere + liste.map(\.symbol))
            }
            aktualisiere(modell)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    #if os(macOS)
    private func schreibe(_ datei: Marktbilddatei, jetzt: Date) {
        guard let ordner = ExportOrdner.gemerkterOrdner() else {
            dateistand = nil
            anzeige = .leer
            ideenfehler = nil
            return
        }
        guard ordner.startAccessingSecurityScopedResource() else {
            dateistand = String(localized: "Kein Zugriff auf den Export-Ordner, bitte in den Einstellungen neu wählen.")
            return
        }
        defer { ordner.stopAccessingSecurityScopedResource() }
        var ohneZeit = datei
        ohneZeit.geschrieben = Date(timeIntervalSince1970: 0)
        let vergleich = try? ohneZeit.daten()
        let ziel = ordner.appending(path: Marktbilddatei.dateiname)
        if vergleich == nil || vergleich != zuletztGeschrieben || !FileManager.default.fileExists(atPath: ziel.path) {
            do {
                try datei.daten().write(to: ziel, options: .atomic)
                zuletztGeschrieben = vergleich
                dateistand = String(localized: "Marktbild für Claude geschrieben: \(Format.uhrzeit(jetzt))")
            } catch {
                zuletztGeschrieben = nil
                dateistand = String(localized: "Marktbild nicht geschrieben: \(error.localizedDescription)")
            }
        }
        do {
            anzeige = Ideenanzeige(try Ideenspeicher.ideen(in: ordner), jetzt: jetzt)
            ideenfehler = nil
        } catch {
            anzeige = .leer
            ideenfehler = error.localizedDescription
        }
    }
    #endif
}
