import Foundation
import Observation
import TradingClock
import TradingCore
import TradingIdeas
import TradingQuotes

/// Handelsideen in der App (Paket H3, Doc 74): hält Schalter, Werteliste und Handeingaben, rechnet jede Minute die
/// Marktbild-Datei für den Export-Ordner und liest die Ideen-Datei der Erweiterung. Die App schreibt nur die Marktbild-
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
    /// Schalter in den Einstellungen, ab Werk aus (Doc 02 Nr. 130).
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
    /// Welcher Aufruf von `laufe` gerade rechnet; jedes Hauptfenster ruft es, nur einer arbeitet.
    private var fuehrer: UUID?
    /// Inhalt der zuletzt geschriebenen Datei ohne Schreibzeit und wann: Gleiches wird erst nach
    /// `auffrischen` wieder geschrieben, damit die Schreibzeit der Datei zeigt, dass Henry läuft.
    private var zuletztGeschrieben: (inhalt: Data, um: Date)?
    static let auffrischen: TimeInterval = 15 * 60
    /// Unter den App-Tests (⌘U startet die App) kein Lauf: kein Schreiben in den Export-Ordner des Nutzers (G27).
    static let unterTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init(speicher: UserDefaults = .standard) {
        self.speicher = speicher
        // Ohne eigene Wahl aus. Bis 0.4.2 war die Vorgabe an: Wer damals schon eine Werteliste angelegt hat, nutzt die
        // Handelsideen, und eine laufende Probe endet nicht still mit dem Update.
        eingeschaltet = speicher.object(forKey: Self.schluesselAn) as? Bool
            ?? (speicher.data(forKey: Self.schluesselWerte) != nil)
        let gespeichert = speicher.data(forKey: Self.schluesselWerte)
            .flatMap { try? JSONDecoder().decode([Ideenwert].self, from: $0) }
        hand = speicher.data(forKey: Self.schluesselHand)
            .flatMap { try? JSONDecoder().decode([String: Handniveaus].self, from: $0) } ?? [:]
        werte = gespeichert.map(Marktbildbau.bereinigt)
    }

    // MARK: Einstellungen

    func setzeEingeschaltet(_ an: Bool) {
        eingeschaltet = an
        speicher.set(an, forKey: Self.schluesselAn)
    }

    /// Übernimmt eine Liste; ungültige Namen und Doppel fallen weg, höchstens `Marktbildbau.hoechstensWerte`.
    func setzeWerte(_ neu: [Ideenwert]) {
        let liste = Marktbildbau.bereinigt(neu)
        werte = liste
        if let daten = try? JSONEncoder().encode(liste) { speicher.set(daten, forKey: Self.schluesselWerte) }
        hand = hand.filter { eintrag in liste.contains { $0.symbol == eintrag.key } }
        speichereHand()
    }

    func nimmAuf(_ eingabe: String) -> Aufnahme {
        let name = Marktbildbau.vereinheitlicht(eingabe)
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

    /// Rechnet die Marktbilder neu, schreibt die Marktbild-Datei (nur bei neuem Inhalt oder nach 15 Minuten), liest die
    /// Ideen-Datei. Ohne Export-Ordner bleibt es beim Rechnen; der Reiter sagt dann, dass Claude nichts sieht.
    func aktualisiere(_ modell: AppModell, jetzt: Date = Date()) {
        let liste = werte ?? []
        ergebnisse = liste.map { ergebnis($0, modell: modell, jetzt: jetzt) }
        #if os(macOS)
        let termine = Marktbildbau.termine(modell.termine.termine, handelstage: Marktbildbau.termintage(ergebnisse),
                                           waehrungen: Marktbildbau.terminwaehrungen(liste))
        let datei = Marktbildbau.datei(ergebnisse, termine: termine, eingeschaltet: eingeschaltet, jetzt: jetzt)
        schreibe(datei, jetzt: jetzt)
        #endif
    }

    /// Ergebnis eines Werts im letzten Lauf, etwa für den Handelstag im Blatt der Handeingabe.
    func letztesErgebnis(fuer symbol: String) -> Marktbildbau.Ergebnis? {
        ergebnisse.first { $0.wert.symbol == symbol }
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
    /// höchstens alle 20 Stunden und nur bei eingeschalteten Kursen. Jedes Hauptfenster ruft das; es rechnet nur
    /// eines, und schließt dieses Fenster, übernimmt ein anderes binnen einer Minute.
    func laufe(_ modell: AppModell) async {
        guard !Self.unterTests else { return }
        let ich = UUID()
        defer { if fuehrer == ich { fuehrer = nil } }
        while !Task.isCancelled {
            if fuehrer == nil { fuehrer = ich }
            if fuehrer == ich { await arbeite(modell) }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    private func arbeite(_ modell: AppModell) async {
        if eingeschaltet, let liste = werte, !liste.isEmpty {
            // Dieselben Werte wie die Analyse dazu, damit deren Kerzen beim Erneuern nicht wegfallen.
            let andere = AnalyseWerte.liste(
                trades: modell.alleTrades.map(\.symbol), positionen: modell.offenePositionen.map(\.symbol),
                merkliste: modell.nachrichten.aktiveEintraege.filter { $0.art == .symbol }.map(\.begriff),
                chartwerte: modell.kurse.chartwerte)
            await modell.kurse.ladeVerlaeufe(fuer: andere + liste.map(\.symbol))
        }
        aktualisiere(modell)
    }

    #if os(macOS)
    private func schreibe(_ datei: Marktbilddatei, jetzt: Date) {
        guard !Self.unterTests, let ordner = ExportOrdner.gemerkterOrdner() else {
            dateistand = nil
            anzeige = .leer
            ideenfehler = nil
            return
        }
        guard ordner.startAccessingSecurityScopedResource() else {
            dateistand = String(localized: "Kein Zugriff auf den Export-Ordner, bitte in den Einstellungen neu wählen.")
            anzeige = .leer
            ideenfehler = nil
            return
        }
        defer { ordner.stopAccessingSecurityScopedResource() }
        var ohneZeit = datei
        ohneZeit.geschrieben = Date(timeIntervalSince1970: 0)
        let vergleich = try? ohneZeit.daten()
        let ziel = ordner.appending(path: Marktbilddatei.dateiname)
        let gleich = vergleich != nil && vergleich == zuletztGeschrieben?.inhalt
            && jetzt.timeIntervalSince(zuletztGeschrieben?.um ?? .distantPast) < Self.auffrischen
        if !gleich || !FileManager.default.fileExists(atPath: ziel.path) {
            do {
                try datei.daten().write(to: ziel, options: .atomic)
                zuletztGeschrieben = vergleich.map { ($0, jetzt) }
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
