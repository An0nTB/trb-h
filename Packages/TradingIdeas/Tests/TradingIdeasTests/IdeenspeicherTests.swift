import Dispatch
import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Ideenspeicher: Dateien im Export-Ordner lesen und die Ideen-Datei unter Sperre ändern.

private func inhalt(_ ordner: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: ordner.path).sorted()
}

/// Sammelt Meldungen aus mehreren Threads.
private final class Sammler: @unchecked Sendable {
    private let schloss = NSLock()
    private var meldungen: [String] = []

    func merke(_ meldung: String) {
        schloss.lock()
        meldungen.append(meldung)
        schloss.unlock()
    }

    var alle: [String] {
        schloss.lock()
        defer { schloss.unlock() }
        return meldungen
    }
}

/// Zählt, wie viele Aufrufe zugleich in einem Abschnitt sind.
private final class Zaehler: @unchecked Sendable {
    private let schloss = NSLock()
    private var drin = 0
    private var hoechstens = 0
    private var gesamt = 0

    func hinein() {
        schloss.lock()
        drin += 1
        gesamt += 1
        hoechstens = max(hoechstens, drin)
        schloss.unlock()
    }

    func hinaus() {
        schloss.lock()
        drin -= 1
        schloss.unlock()
    }

    /// Wie viele Aufrufe es gab und wie viele höchstens zugleich.
    var stand: (laeufe: Int, zugleich: Int) {
        schloss.lock()
        defer { schloss.unlock() }
        return (gesamt, hoechstens)
    }
}

/// Lässt `arbeit` in `anzahl` Threads zugleich laufen und wartet, bis alle fertig sind. Eigene Threads statt einer
/// Warteschlange: So überlappen sich die Aufrufe auch auf einem Rechner mit einem Kern.
private func zugleich(_ anzahl: Int, _ arbeit: @escaping @Sendable (Int) -> Void) {
    let gruppe = DispatchGroup()
    for nr in 0..<anzahl {
        gruppe.enter()
        Thread.detachNewThread {
            arbeit(nr)
            gruppe.leave()
        }
    }
    gruppe.wait()
}

@Test func ideenspeicherOhneDateienLiefertNichts() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    #expect(try Ideenspeicher.ideen(in: ordner) == nil)
    #expect(try Ideenspeicher.marktbild(in: ordner) == nil)
    // Die Änderung sieht `nil`; liefert sie nichts Neues, entsteht keine Datei.
    let ohneDatei = try Ideenspeicher.aendere(in: ordner) { alt in (neu: nil, ergebnis: alt == nil) }
    #expect(ohneDatei)
    #expect(try inhalt(ordner).isEmpty)
}

@Test func ideenspeicherSchreibtUndLiestDieIdeen() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let datei = Ablage.datei([H.vorschlag(), Ablage.zweiter])
    let zahl = try Ideenspeicher.aendere(in: ordner) { _ in (neu: datei, ergebnis: 7) }
    #expect(zahl == 7)
    #expect(try Ideenspeicher.ideen(in: ordner) == datei)
    // Geschrieben wird in einem Zug: Im Ordner liegt danach nur die Datei selbst.
    #expect(try inhalt(ordner) == [Ideendatei.dateiname])
    // Die nächste Änderung sieht diesen Stand.
    let gesehen = try Ideenspeicher.aendere(in: ordner) { alt in (neu: nil, ergebnis: alt) }
    #expect(gesehen == datei)
    // So ruft die Erweiterung auf: Auftrag anwenden, nur bei einer Änderung schreiben.
    let bericht = try Ideenspeicher.aendere(in: ordner) { alt in
        let auftrag = Ablage.auftrag(streichen: [.init(kennung: Ablage.kennung1)])
        let ergebnis = Ideenablage.wende(auftrag, auf: alt, marktbild: Ablage.marktbild(), jetzt: H.zeit(8, 40))
        return (neu: ergebnis.bericht.geaendert ? ergebnis.datei : nil, ergebnis: ergebnis.bericht)
    }
    #expect(bericht.streichungen.map(\.ausgang) == [.gestrichen])
    let danach = try Ideenspeicher.ideen(in: ordner)
    #expect(danach?.ideen.map(\.id) == [Ablage.kennung2])
    #expect(danach?.gestrichen.map(\.idee.id) == [Ablage.kennung1])
    #expect(danach?.geschrieben == H.zeit(8, 40))
}

@Test func unlesbareIdeenDateiWirdNichtUeberschrieben() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let pfad = ordner.appending(path: Ideendatei.dateiname)
    let muell = Data("kein json".utf8)
    try muell.write(to: pfad)
    let unlesbar = Ideenspeicher.Fehler.unlesbar(datei: Ideendatei.dateiname, grund: "kein gültiger Inhalt")
    #expect(throws: unlesbar) { try Ideenspeicher.ideen(in: ordner) }
    // Die Änderung läuft gar nicht erst: Sonst schriebe sie einen neuen Bestand über die Datei.
    let gelaufen = Sammler()
    #expect(throws: unlesbar) {
        try Ideenspeicher.aendere(in: ordner) { _ in
            gelaufen.merke("gelaufen")
            return (neu: Ablage.datei([H.vorschlag()]), ergebnis: 0)
        }
    }
    #expect(gelaufen.alle.isEmpty)
    #expect(try Data(contentsOf: pfad) == muell)
    #expect(unlesbar.errorDescription == "trading-buddy-handelsideen.json ist nicht lesbar (kein gültiger Inhalt).")
    // Ein neueres Format sagt selbst, was los ist, und bleibt ebenso liegen.
    let neuer = Data(#"{"format":2,"geschrieben":"2026-12-28T07:31:00Z","ideen":[]}"#.utf8)
    try neuer.write(to: pfad)
    let grund = "Die Datei mit den Handelsideen hat das Format 2. Diese Fassung liest bis Format 1."
    #expect(throws: Ideenspeicher.Fehler.unlesbar(datei: Ideendatei.dateiname, grund: grund)) {
        try Ideenspeicher.aendere(in: ordner) { _ in (neu: Ablage.datei([H.vorschlag()]), ergebnis: 0) }
    }
    #expect(try Data(contentsOf: pfad) == neuer)
}

@Test func ideenspeicherLiestDieMarktbildDatei() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let pfad = ordner.appending(path: Marktbilddatei.dateiname)
    let datei = Ablage.marktbild([Ablage.bild(letzterKurs: 1003, letzterKursUm: H.zeit(8, 20))],
                                 termine: [Ideentermin(zeit: H.zeit(14, 30), titel: "TESTDATEN")])
    try datei.daten().write(to: pfad)
    #expect(try Ideenspeicher.marktbild(in: ordner) == datei)
    #expect(try Ideenspeicher.ideen(in: ordner) == nil)
    try Data("{}".utf8).write(to: pfad)
    let unlesbar = Ideenspeicher.Fehler.unlesbar(datei: "trading-buddy-marktbild.json", grund: "kein gültiger Inhalt")
    #expect(throws: unlesbar) { try Ideenspeicher.marktbild(in: ordner) }
    let neuer = #"{"eingeschaltet":true,"format":3,"geschrieben":"2026-12-28T07:00:00Z","werte":[]}"#
    try Data(neuer.utf8).write(to: pfad)
    let grund = "Die Datei mit dem Marktbild hat das Format 3. Diese Fassung liest bis Format 1."
    #expect(throws: Ideenspeicher.Fehler.unlesbar(datei: "trading-buddy-marktbild.json", grund: grund)) {
        try Ideenspeicher.marktbild(in: ordner)
    }
}

@Test func fehlenderOrdnerIstEinSchreibfehler() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let fehlt = ordner.appending(path: "gibt-es-nicht")
    #expect(try Ideenspeicher.ideen(in: fehlt) == nil)
    // Nichts zu schreiben: kein Fehler.
    let ohneSchreiben = try Ideenspeicher.aendere(in: fehlt) { _ in (neu: nil, ergebnis: 3) }
    #expect(ohneSchreiben == 3)
    do {
        _ = try Ideenspeicher.aendere(in: fehlt) { _ in (neu: Ablage.datei([H.vorschlag()]), ergebnis: 0) }
        Issue.record("Das Schreiben in einen fehlenden Ordner ging durch.")
    } catch let fehler as Ideenspeicher.Fehler {
        guard case .nichtGeschrieben(let grund) = fehler else {
            Issue.record("Anderer Fehler als erwartet: \(fehler)")
            return
        }
        #expect(!grund.isEmpty)
    }
    #expect(!FileManager.default.fileExists(atPath: fehlt.path))
    #expect(Ideenspeicher.Fehler.nichtGeschrieben(grund: "voll").errorDescription
        == "Die Handelsideen ließen sich nicht schreiben (voll).")
    #expect(Ideenspeicher.Fehler.belegt.errorDescription == "Ein anderer Aufruf schreibt gerade die Handelsideen.")
}

@Test func abgebrocheneAenderungGibtDieSperrenFrei() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    struct Abbruch: Error {}
    #expect(throws: Abbruch.self) {
        try Ideenspeicher.aendere(in: ordner) { _ -> (neu: Ideendatei?, ergebnis: Int) in throw Abbruch() }
    }
    #expect(try inhalt(ordner).isEmpty)
    // Der nächste Aufruf kommt sofort durch: Keine Sperre ist hängen geblieben.
    let danach = try Ideenspeicher.aendere(in: ordner, frist: 0.5) { _ in (neu: Ablage.datei([H.vorschlag()]), ergebnis: 1) }
    #expect(danach == 1)
    #expect(try inhalt(ordner) == [Ideendatei.dateiname])
}

/// Mit Ordnersperre (wie im Betrieb) und nur mit der Sperre im Prozess.
@Test(arguments: [true, false])
func gleichzeitigeAufrufeUeberschreibenEinanderNicht(ordnersperre: Bool) throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let anzahl = 12
    let fehler = Sammler()
    zugleich(anzahl) { nr in
        do {
            try Ideenspeicher.aendere(in: ordner, frist: 60, ordnersperre: ordnersperre) { alt in
                var datei = alt ?? Ideendatei(geschrieben: H.zeit(8), ideen: [])
                // Zwischen Lesen und Schreiben vergeht Zeit: Ohne Sperre läse der nächste Aufruf hier den alten Stand.
                Thread.sleep(forTimeInterval: 0.003)
                datei.ideen.append(H.idee(id: "2026-12-28-TESTINDEX-\(nr + 1)"))
                return (neu: datei, ergebnis: ())
            }
        } catch {
            fehler.merke("Aufruf \(nr + 1): \(error)")
        }
    }
    #expect(fehler.alle.isEmpty)
    let gelesen = try Ideenspeicher.ideen(in: ordner)
    let kennungen = try #require(gelesen).ideen.map(\.id)
    #expect(kennungen.count == anzahl)
    #expect(Set(kennungen).count == anzahl)
}

@Test func ordnersperreLaesstNurEinenAufrufZugleichArbeiten() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let zaehler = Zaehler()
    let fehler = Sammler()
    // Ohne die Sperre im Prozess: So gilt sie auch zwischen zwei Prozessen der Erweiterung.
    zugleich(8) { nr in
        do {
            try Ideenspeicher.mitOrdnersperre(ordner, frist: 60) {
                zaehler.hinein()
                Thread.sleep(forTimeInterval: 0.005)
                zaehler.hinaus()
            }
        } catch {
            fehler.merke("Aufruf \(nr + 1): \(error)")
        }
    }
    #expect(fehler.alle.isEmpty)
    #expect(zaehler.stand.laeufe == 8)
    #expect(zaehler.stand.zugleich == 1)
}

@Test func belegteOrdnersperreMeldetSichNachDerFrist() throws {
    let ordner = try Ablage.ordner()
    defer { Ablage.raeume(ordner) }
    let gehalten = DispatchSemaphore(value: 0)
    let loslassen = DispatchSemaphore(value: 0)
    let fertig = DispatchSemaphore(value: 0)
    // Bricht der Test vorher ab, kommt der Thread trotzdem frei.
    defer { loslassen.signal() }
    Thread.detachNewThread {
        try? Ideenspeicher.mitOrdnersperre(ordner, frist: 60) {
            gehalten.signal()
            loslassen.wait()
        }
        fertig.signal()
    }
    gehalten.wait()
    // Ein zweiter Aufruf wartet die Frist ab und gibt dann auf; seine Arbeit läuft nicht.
    let gelaufen = Sammler()
    let beginn = Date()
    #expect(throws: Ideenspeicher.Fehler.belegt) {
        try Ideenspeicher.mitOrdnersperre(ordner, frist: 0.2) { gelaufen.merke("gelaufen") }
    }
    let dauer = Date().timeIntervalSince(beginn)
    #expect(dauer >= 0.2)
    #expect(dauer < 20)
    // Auch das Ändern der Ideen wartet auf diese Sperre und schreibt dann nichts.
    #expect(throws: Ideenspeicher.Fehler.belegt) {
        try Ideenspeicher.aendere(in: ordner, frist: 0.1) { _ in
            gelaufen.merke("geändert")
            return (neu: Ablage.datei([H.vorschlag()]), ergebnis: 0)
        }
    }
    #expect(gelaufen.alle.isEmpty)
    #expect(try inhalt(ordner).isEmpty)
    loslassen.signal()
    fertig.wait()
    // Danach ist die Sperre frei.
    let danach = try Ideenspeicher.aendere(in: ordner, frist: 0.5) { _ in (neu: Ablage.datei([H.vorschlag()]), ergebnis: 1) }
    #expect(danach == 1)
    #expect(try inhalt(ordner) == [Ideendatei.dateiname])
}

@Test func ordnersperreOhneOrdnerLaesstDieArbeitLaufen() throws {
    // Lässt sich der Ordner nicht öffnen, läuft die Arbeit ohne Sperre; den fehlenden Ordner meldet dann das Schreiben.
    let fehlt = URL(fileURLWithPath: "/gibt/es/nicht/TESTORDNER")
    let ergebnis = try Ideenspeicher.mitOrdnersperre(fehlt, frist: 0.1) { 5 }
    #expect(ergebnis == 5)
}
