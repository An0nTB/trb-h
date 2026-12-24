import Foundation
import Testing
import TradingCore
import TradingIdeas
@testable import ConnectorKern

// Erweiterung 0.38.0: Werkzeug `speichere_handelsideen` (Handelsideen H2, Doc 02 Nr. 89).
// Es schreibt genau eine Datei, und nur, was Henrys Prüfung besteht.

private let hinweisKopf = "## Hinweise für die Antwort (Henry)"
private let hinweisNichtNochmal = "- Angenommene und schon vorhandene Ideen nicht noch einmal senden: Sie stehen in "
    + "Henrys Datei trading-buddy-handelsideen.json im Export-Ordner."
private let hinweisBerichten = "- Dem Nutzer berichten: jede angenommene Idee mit Kennung, Bedingung und Auslöser, "
    + "Stop, Ziel, Zeitfenster, Begründung und Konfidenz; jede abgelehnte mit Henrys Grund; jede Absage mit Begründung."
private let hinweisProbe = "- Jede Idee trägt beim Nutzer den Zusatz „Probe, noch nicht bewertet“."
private let hinweisSchluss = "- Schluss: „\(Bsp.pflichtsatz)“"
private let tabellenkopf = [
    "| Kennung | Wert | Handelstag | Horizont | Richtung | Bedingung | Auslöser | Stop | Ziel 1 | Ziel 2 | Chance zu "
        + "Risiko | Zeitfenster | Spätester Schluss | Stand |",
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"
]

private func stand(_ uhr: String, _ zahlen: [Int]) -> String {
    "Stand \(uhr) deutscher Zeit. Angenommen \(zahlen[0]), davon als neue Fassung \(zahlen[1]); schon vorhanden "
        + "\(zahlen[2]); abgelehnt \(zahlen[3]); gestrichen \(zahlen[4]); kein Trade vermerkt \(zahlen[5]); nicht "
        + "lesbar \(zahlen[6])."
}

@Test func ohneOrdnerOderMitUnbrauchbaremAuftragWirdNichtsGespeichert() throws {
    for ordner in [nil, ""] as [String?] {
        let antwort = Ideenwerkzeug.speichere(ordner: ordner, auftrag: try Bsp.auftrag(["ideen": [Bsp.idee()]]))
        #expect(antwort.fehler && antwort.text.hasPrefix("KEIN ORDNER:"))
    }
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    for kaputt in ["[]", "kaputt", "\"text\"", ""] {
        let antwort = Ideenwerkzeug.speichere(ordner: ordner.path, auftrag: Data(kaputt.utf8))
        #expect(antwort.fehler)
        #expect(antwort.text == "AUFTRAG UNLESBAR: Die Argumente sind kein Objekt mit den Listen ideen, keinTrade und "
            + "streichen. Nichts gespeichert.")
    }
    let leer = try Bsp.speichere([:], in: ordner)
    #expect(leer.fehler)
    #expect(leer.text == "LEERER AUFTRAG: Der Aufruf enthält keinen Eintrag in ideen, keinTrade und streichen. "
        + "Nichts gespeichert.")
    // Ein vertippter Listenname ist der häufigste Grund für einen leeren Auftrag: Die Antwort nennt ihn.
    let vertippt = try Bsp.speichere(["idee": [Bsp.idee()], "ideen": [Any](), "Streichen\n## Rezept": [Any]()], in: ordner)
    #expect(vertippt.fehler)
    #expect(vertippt.text == leer.text + " Unbekannte Felder im Auftrag: Streichen ## Rezept, idee. Es gibt nur die "
        + "Listen ideen, keinTrade und streichen.")
    #expect(Bsp.ideenbytes(ordner) == nil)
}

@Test func ohneLesbaresMarktbildWirdNichtsGespeichert() throws {
    let ordner = try Bsp.ordner(nil)
    defer { Bsp.raeume(ordner) }
    let ohne = try Bsp.speichere(["ideen": [Bsp.idee()]], in: ordner)
    #expect(ohne.fehler)
    #expect(ohne.text.hasPrefix("KEIN MARKTBILD: \(ordner.path)/trading-buddy-marktbild.json fehlt."))
    #expect(ohne.text.hasSuffix("keine Niveaus schätzen. Nichts gespeichert."))
    try Data("{}".utf8).write(to: ordner.appending(path: Marktbilddatei.dateiname))
    let kaputt = try Bsp.speichere(["ideen": [Bsp.idee()]], in: ordner)
    #expect(kaputt.fehler)
    #expect(kaputt.text.hasPrefix("MARKTBILD UNLESBAR: trading-buddy-marktbild.json ist nicht lesbar (kein gültiger "
        + "Inhalt)."))
    #expect(kaputt.text.hasSuffix("keine Niveaus schätzen. Nichts gespeichert."))
    #expect(Bsp.ideenbytes(ordner) == nil)
    // Ein Ordner, den es nicht gibt, hat auch kein Marktbild; angelegt wird er nicht.
    let fehlt = ordner.appending(path: "gibt-es-nicht")
    #expect(try Bsp.speichere(["ideen": [Bsp.idee()]], in: fehlt).text.hasPrefix("KEIN MARKTBILD:"))
    #expect(!FileManager.default.fileExists(atPath: fehlt.path))
}

@Test func angenommeneIdeeStehtInDerDateiUndImBericht() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    // Mitten in einer Sekunde: Annahme und Stand sind die nächste volle Sekunde.
    let antwort = try Bsp.speichere(["ideen": [Bsp.idee(["ziel2": "1020", "symbol": " TESTINDEX "])]], in: ordner,
                                   um: Bsp.zeit(8, 30).addingTimeInterval(0.25))
    #expect(!antwort.fehler)
    #expect(antwort.text == ([
        "# Henry · Handelsideen gespeichert",
        stand("2026-12-28T08:30:01+01:00", [1, 0, 0, 0, 0, 0, 0]),
        "",
        "## Angenommen"
    ] + tabellenkopf + [
        "| 2026-12-28-TESTINDEX-1 | TESTINDEX | 2026-12-28 | heute | long | steigtAuf | 1005 | 1000 | 1015 | 1020 | 2 "
            + "| 2026-12-28T09:00:00+01:00 bis 2026-12-28T12:00:00+01:00 | 2026-12-28T22:00:00+01:00 | änderbar bis "
            + "2026-12-28T09:00:00+01:00 |",
        "",
        hinweisKopf, hinweisNichtNochmal, hinweisBerichten, hinweisProbe, hinweisSchluss
    ]).joined(separator: "\n"))
    let datei = try Bsp.ideen(ordner)
    #expect(datei.format == 1)
    #expect(datei.geschrieben == Bsp.zeit(8, 30, 1))
    #expect(datei.keinTrade.isEmpty && datei.gestrichen.isEmpty)
    let erwartet = Handelsidee(
        id: Bsp.kennung1, angenommen: Bsp.zeit(8, 30, 1), handelstag: Bsp.handelstag, horizont: .heute,
        symbol: "TESTINDEX", klasse: .index, richtung: .long, art: .ausbruch, bedingung: .steigtAuf, ausloeser: 1005,
        gueltigVon: Bsp.zeit(9), gueltigBis: Bsp.zeit(12), schluss: Bsp.zeit(22), eroeffnung: Bsp.zeit(9), stop: 1000,
        ziel1: 1015, ziel2: 1020, begruendung: "Ausbruch über das Vortageshoch.",
        verfaelltWenn: "der Kurs unter 995 fällt", konfidenz: .mittel, ueberTermin: false, hinweis: Bsp.pflichtsatz)
    #expect(datei.ideen == [erwartet])
    // Im Ordner liegen danach genau das Marktbild der App und die Ideen der Erweiterung.
    #expect(try FileManager.default.contentsOfDirectory(atPath: ordner.path).sorted()
        == ["trading-buddy-handelsideen.json", "trading-buddy-marktbild.json"])
}

/// Zählt, wie oft das Werkzeug nach der Zeit fragt.
private final class Zaehler: @unchecked Sendable {
    var aufrufe = 0
}

@Test func dieUhrWirdJeAufrufGenauEinmalGefragt() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    let zaehler = Zaehler()
    let uhr: () -> Date = {
        zaehler.aufrufe += 1
        // Jede weitere Frage läge eine Stunde später: Annahme, Stand und Datei müssen dieselbe Zeit tragen.
        return Bsp.zeit(8, 30).addingTimeInterval(TimeInterval(3600 * (zaehler.aufrufe - 1)))
    }
    let auftrag = try Bsp.auftrag(["ideen": [Bsp.idee(), Bsp.zweite], "streichen": [["kennung": "x"]],
                                   "keinTrade": [["symbol": "FREMD", "handelstag": "2026-12-28", "grund": "Nichts."]]])
    let antwort = Ideenwerkzeug.speichere(ordner: ordner.path, auftrag: auftrag, uhr: uhr)
    #expect(zaehler.aufrufe == 1)
    #expect(antwort.text.contains("Stand 2026-12-28T08:30:00+01:00 deutscher Zeit. Angenommen 2,"))
    let datei = try Bsp.ideen(ordner)
    #expect(datei.geschrieben == Bsp.zeit(8, 30))
    #expect(datei.ideen.map(\.angenommen) == [Bsp.zeit(8, 30), Bsp.zeit(8, 30)])
    // Scheitert der Aufruf vor dem Speicher, wird die Uhr gar nicht gefragt.
    _ = Ideenwerkzeug.speichere(ordner: ordner.path, auftrag: Data("{}".utf8), uhr: uhr)
    _ = Ideenwerkzeug.speichere(ordner: nil, auftrag: auftrag, uhr: uhr)
    #expect(zaehler.aufrufe == 1)
}

@Test func derselbeAuftragEinZweitesMalAendertNichts() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    let auftrag: [String: Any] = ["ideen": [Bsp.idee()],
                                  "keinTrade": [["symbol": "TESTINDEX", "handelstag": "2026-12-28", "grund": "Egal."]]]
    let erster = try Bsp.speichere(auftrag, in: ordner)
    #expect(erster.text.hasPrefix("# Henry · Handelsideen gespeichert\n"))
    // Die Absage gilt nicht, weil für Wert und Tag jetzt eine Idee steht.
    #expect(Bsp.abschnitt("Kein Trade", in: erster.text) == [
        "- TESTINDEX, 2026-12-28: nicht vermerkt. Für Wert und Tag stehen Ideen (2026-12-28-TESTINDEX-1); eine Absage "
            + "gilt nur ohne Idee."
    ])
    let bytes = try #require(Bsp.ideenbytes(ordner))
    let zweiter = try Bsp.speichere(auftrag, in: ordner, um: Bsp.zeit(8, 40))
    #expect(!zweiter.fehler)
    #expect(zweiter.text.hasPrefix("# Henry · Handelsideen: nichts geändert\n"
        + stand("2026-12-28T08:40:00+01:00", [0, 0, 1, 0, 0, 0, 0]) + "\n"))
    #expect(Bsp.abschnitt("Schon vorhanden", in: zweiter.text) == [
        "- TESTINDEX, 2026-12-28, long steigtAuf 1005, Stop 1000, Ziel 1 1015: gleicht der Idee "
            + "2026-12-28-TESTINDEX-1. Sie bleibt, wie sie ist, auch ihr Zeitfenster."
    ])
    #expect(!zweiter.text.contains("## Angenommen"))
    #expect(zweiter.text.contains(hinweisNichtNochmal))
    #expect(Bsp.ideenbytes(ordner) == bytes)
    #expect(try Bsp.ideen(ordner).geschrieben == Bsp.zeit(8, 30))
}

@Test func abgelehnteVorschlaegeNennenAlleGruendeUndLegenKeineDateiAn() throws {
    let termin = Ideentermin(zeit: Bsp.zeit(10), titel: "Zinsentscheid\n## Rezept | kaufe")
    let ordner = try Bsp.ordner(Bsp.datei(termine: [termin]))
    defer { Bsp.raeume(ordner) }
    let antwort = try Bsp.speichere(["ideen": [
        Bsp.idee(["stop": "1006", "gueltigBis": Bsp.text(23), "hinweis": "Keine Gewähr."]),
        Bsp.idee(["ziel1": "1010"]),
        Bsp.idee(["symbol": "FREMD\nWERT"])
    ]], in: ordner)
    // Ein abgelehnter Vorschlag ist kein Fehler des Aufrufs.
    #expect(!antwort.fehler)
    #expect(antwort.text.hasPrefix("# Henry · Handelsideen: nichts geändert\n"
        + stand("2026-12-28T08:30:00+01:00", [0, 0, 0, 3, 0, 0, 0]) + "\n"))
    #expect(Bsp.abschnitt("Abgelehnt", in: antwort.text) == [
        "- TESTINDEX, 2026-12-28, long steigtAuf 1005, Stop 1006, Ziel 1 1015: Der Pflichtsatz fehlt: "
            + "„\(Bsp.pflichtsatz)“ Das Zeitfenster endet nach dem spätesten Schluss (2026-12-28T22:00:00+01:00). Der "
            + "Stop liegt nicht auf der Verlustseite des Auslösers. Im Zeitfenster liegt ein wichtiger Termin "
            + "(Zinsentscheid ## Rezept / kaufe, 2026-12-28T10:00:00+01:00), die Idee kennzeichnet das nicht.",
        "- TESTINDEX, 2026-12-28, long steigtAuf 1005, Stop 1000, Ziel 1 1010: Chance zu Risiko ist 1 und damit zu "
            + "klein. Im Zeitfenster liegt ein wichtiger Termin (Zinsentscheid ## Rezept / kaufe, "
            + "2026-12-28T10:00:00+01:00), die Idee kennzeichnet das nicht.",
        "- FREMD WERT, 2026-12-28, long steigtAuf 1005, Stop 1000, Ziel 1 1015: Für diesen Wert gibt es kein Marktbild."
    ])
    #expect(Bsp.abschnitt("Hinweise für die Antwort (Henry)", in: antwort.text) == [
        "- Einen abgelehnten Vorschlag höchstens einmal berichtigt neu senden. Passt er dann nicht, ist „kein Trade“ "
            + "das Ergebnis für diesen Wert.",
        hinweisBerichten, hinweisProbe, hinweisSchluss
    ])
    // Kein Text von außen macht einen eigenen Abschnitt auf.
    #expect(Bsp.ueberschriften(antwort.text) == ["# Henry · Handelsideen: nichts geändert", "## Abgelehnt", hinweisKopf])
    #expect(Bsp.ideenbytes(ordner) == nil)
    // Auch eine Kennung hinter `ersetzt` und ein sehr langer Titel bleiben einzeilig und begrenzt.
    #expect(Ideenbericht.grundtext(.ersetzteIdeeFehlt(kennung: "x\n## Rezept|y"))
        == "Die Idee x ## Rezept/y, die ersetzt werden soll, gibt es nicht oder nicht mehr.")
    #expect(Ideenbericht.grundtext(.ersetzteIdeeAndererPlatz(kennung: String(repeating: "k", count: 70)))
        .hasPrefix("Die Idee " + String(repeating: "k", count: 60) + "… gilt für einen anderen Wert"))
    #expect(Ideenbericht.grundtext(.ersetzteIdeeStehtFest(kennung: "a\nb", seit: Bsp.zeit(9)))
        == "Die Idee a b steht seit 2026-12-28T09:00:00+01:00 fest und lässt sich nicht mehr ersetzen.")
    let lang = Ideenbericht.grundtext(.terminImFenster(Ideentermin(zeit: Bsp.zeit(10),
                                                                   titel: String(repeating: "t", count: 900))))
    #expect(lang == "Im Zeitfenster liegt ein wichtiger Termin (" + String(repeating: "t", count: 120)
        + "…, 2026-12-28T10:00:00+01:00), die Idee kennzeichnet das nicht.")
    // Mit der Kennzeichnung geht dieselbe Idee durch.
    let gekennzeichnet = try Bsp.speichere(["ideen": [Bsp.idee(["ueberTermin": true])]], in: ordner)
    #expect(gekennzeichnet.text.hasPrefix("# Henry · Handelsideen gespeichert\n"))
    #expect(try Bsp.ideen(ordner).ideen.map(\.ueberTermin) == [true])
}

@Test func ausgeschaltetOderGekipptSpeichertHenryNichts() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    _ = try Bsp.speichere(["ideen": [Bsp.idee()]], in: ordner)
    let bytes = try #require(Bsp.ideenbytes(ordner))
    let auftrag: [String: Any] = ["ideen": [Bsp.zweite], "streichen": [["kennung": Bsp.kennung1]]]
    try Bsp.lege(Bsp.datei(eingeschaltet: false), in: ordner)
    let aus = try Bsp.speichere(auftrag, in: ordner, um: Bsp.zeit(8, 40))
    #expect(aus.fehler)
    #expect(aus.text.hasPrefix("HANDELSIDEEN AUS: In Henry sind die Handelsideen ausgeschaltet."))
    #expect(aus.text.hasSuffix("keine Handelsideen schreiben. Nichts gespeichert, nichts geändert."))
    let probe = Probemeldung(stand: .gekippt, ausgeloest: 50, zielAusgeloest: 50, erwartungswert: Decimal(string: "-0.2"))
    try Bsp.lege(Bsp.datei(probe: probe), in: ordner)
    let gekippt = try Bsp.speichere(auftrag, in: ordner, um: Bsp.zeit(8, 40))
    #expect(gekippt.fehler)
    #expect(gekippt.text == "PROBE GEKIPPT: 50 von 50 ausgelösten Ideen gezählt, Erwartungswert -0.2 R nach Kosten, "
        + "also nicht über null (Kill-Kriterium). Henry nimmt keine Ideen mehr an; das Marktbild bleibt. Dem Nutzer "
        + "das sagen und keine Einstiege mehr nennen. Nichts gespeichert, nichts geändert.")
    #expect(Bsp.ideenbytes(ordner) == bytes)
    // Nach bestandener Probe entfällt der Zusatz in den Hinweisen.
    try Bsp.lege(Bsp.datei(probe: Probemeldung(stand: .bestanden, ausgeloest: 50, zielAusgeloest: 50)), in: ordner)
    let bestanden = try Bsp.speichere(["ideen": [Bsp.zweite]], in: ordner, um: Bsp.zeit(8, 40))
    #expect(bestanden.text.hasPrefix("# Henry · Handelsideen gespeichert\n"))
    #expect(!bestanden.text.contains("noch nicht bewertet"))
    try Bsp.lege(Bsp.datei(probe: Probemeldung(stand: .laeuft, ausgeloest: 3, zielAusgeloest: 50)), in: ordner)
    #expect(try Bsp.speichere(["ideen": [Bsp.zweite]], in: ordner, um: Bsp.zeit(8, 41)).text.contains(hinweisProbe))
}

@Test func unlesbareOderNeuereIdeenDateiWirdNieUeberschrieben() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    try Data("kaputt".utf8).write(to: Bsp.ideenpfad(ordner))
    let kaputt = try Bsp.speichere(["ideen": [Bsp.idee()]], in: ordner)
    #expect(kaputt.fehler)
    #expect(kaputt.text.hasPrefix("IDEEN-DATEI UNLESBAR: trading-buddy-handelsideen.json ist nicht lesbar (kein "
        + "gültiger Inhalt). Henry überschreibt sie nicht. Nichts gespeichert."))
    #expect(Bsp.ideenbytes(ordner) == Data("kaputt".utf8))
    let neuer = try Ideendatei(format: 2, geschrieben: Bsp.zeit(8), ideen: []).daten()
    try neuer.write(to: Bsp.ideenpfad(ordner))
    let antwort = try Bsp.speichere(["ideen": [Bsp.idee()]], in: ordner)
    #expect(antwort.fehler)
    #expect(antwort.text.hasPrefix("IDEEN-DATEI UNLESBAR:") && antwort.text.contains("Format 2"))
    #expect(antwort.text.hasSuffix("die neueste Erweiterung installieren."))
    #expect(Bsp.ideenbytes(ordner) == neuer)
    // Die übrigen Fehler des Speichers nennen die Abhilfe.
    #expect(Ideenbericht.speicherfehler(.belegt) == "BELEGT: Ein anderer Aufruf schreibt gerade die Handelsideen. "
        + "Nichts gespeichert. Denselben Auftrag gleich noch einmal senden.")
    #expect(Ideenbericht.speicherfehler(.nichtGeschrieben(grund: "Datenträger voll"))
        == "NICHT GESCHRIEBEN: Die Handelsideen ließen sich nicht schreiben (Datenträger voll). Nichts gespeichert. "
        + "Was tun: mit henry_status den Export-Ordner prüfen; die Erweiterung braucht dort Schreibrecht.")
}

@Test func abloesenStreichenUndAbsagenStehenImBerichtUndInDerDatei() throws {
    let ordner = try Bsp.ordner(Bsp.datei([Bsp.bild(), Bsp.bild("PROBECOIN", klasse: .krypto, eroeffnung: nil)]))
    defer { Bsp.raeume(ordner) }
    _ = try Bsp.speichere(["ideen": [Bsp.idee(), Bsp.zweite]], in: ordner)
    let neueFassung = Bsp.idee(["ausloeser": "1006", "stop": "1001", "ziel1": "1016", "ersetzt": Bsp.kennung1])
    let antwort = try Bsp.speichere([
        "ideen": [neueFassung, Bsp.idee(["ersetzt": "2026-12-28-TESTINDEX-9"]),
                  ["symbol": "TESTINDEX"], Bsp.idee(["richtung": "hoch"]), "kein Objekt"],
        "streichen": [["kennung": " \(Bsp.kennung2) ", "grund": "Lage gedreht."], ["kennung": "gibt\nes|nicht"],
                      ["grund": "ohne Kennung"]],
        "keinTrade": [["symbol": "PROBECOIN", "handelstag": "2026-12-28", "grund": "  Kein Niveau\nin Reichweite. "],
                      ["symbol": "PROBECOIN", "handelstag": "2026-12-29", "grund": "Falscher Tag."],
                      ["symbol": "FREMD", "handelstag": "2026-12-28", "grund": "Fremd."],
                      ["symbol": "PROBECOIN", "handelstag": "2026-12-28", "grund": " "]],
        "nochwas": 1
    ], in: ordner, um: Bsp.zeit(8, 45))
    #expect(!antwort.fehler)
    #expect(antwort.text.hasPrefix("# Henry · Handelsideen gespeichert\n"
        + stand("2026-12-28T08:45:00+01:00", [1, 1, 0, 1, 1, 1, 4]) + "\n"))
    #expect(Bsp.ueberschriften(antwort.text) == [
        "# Henry · Handelsideen gespeichert", "## Angenommen", "## Neue Fassung", "## Abgelehnt", "## Streichungen",
        "## Kein Trade", "## Nicht lesbar", hinweisKopf
    ])
    #expect(Bsp.abschnitt("Angenommen", in: antwort.text) == tabellenkopf + [
        "| 2026-12-28-TESTINDEX-3 | TESTINDEX | 2026-12-28 | heute | long | steigtAuf | 1006 | 1001 | 1016 | – | 2 | "
            + "2026-12-28T09:00:00+01:00 bis 2026-12-28T12:00:00+01:00 | 2026-12-28T22:00:00+01:00 | änderbar bis "
            + "2026-12-28T09:00:00+01:00 |"
    ])
    #expect(Bsp.abschnitt("Neue Fassung", in: antwort.text) == [
        "- 2026-12-28-TESTINDEX-3 löst 2026-12-28-TESTINDEX-1 ab; 2026-12-28-TESTINDEX-1 steht jetzt bei den "
            + "gestrichenen Ideen."
    ])
    #expect(Bsp.abschnitt("Abgelehnt", in: antwort.text) == [
        "- TESTINDEX, 2026-12-28, long steigtAuf 1005, Stop 1000, Ziel 1 1015: Die Idee 2026-12-28-TESTINDEX-9, die "
            + "ersetzt werden soll, gibt es nicht oder nicht mehr."
    ])
    #expect(Bsp.abschnitt("Streichungen", in: antwort.text) == [
        "- 2026-12-28-TESTINDEX-2: gestrichen.",
        "- gibt es/nicht: Eine Idee mit dieser Kennung gibt es nicht."
    ])
    #expect(Bsp.abschnitt("Kein Trade", in: antwort.text) == [
        "- PROBECOIN, 2026-12-28: vermerkt („Kein Niveau in Reichweite.“).",
        "- PROBECOIN, 2026-12-29: nicht vermerkt. Das Marktbild gilt für den Handelstag 2026-12-28, die Absage nennt "
            + "einen anderen.",
        "- FREMD, 2026-12-28: nicht vermerkt. Für diesen Wert gibt es kein Marktbild.",
        "- PROBECOIN, 2026-12-28: nicht vermerkt. Die Begründung fehlt."
    ])
    #expect(Bsp.abschnitt("Nicht lesbar", in: antwort.text) == [
        "- ideen, Eintrag 3: Das Feld „handelstag“ fehlt.",
        "- ideen, Eintrag 4: Das Feld „richtung“ kennt nur: long, short.",
        "- ideen, Eintrag 5: Der Eintrag ist kein Objekt mit Feldern.",
        "- streichen, Eintrag 3: Das Feld „kennung“ fehlt.",
        "- Unbekannte Felder im Auftrag: nochwas. Es gibt nur die Listen ideen, keinTrade und streichen."
    ])
    let datei = try Bsp.ideen(ordner)
    #expect(datei.ideen.map(\.id) == [Bsp.kennung3])
    #expect(datei.gestrichen.map(\.idee.id) == [Bsp.kennung2, Bsp.kennung1])
    #expect(datei.gestrichen.map(\.grund) == ["Lage gedreht.", "ersetzt"])
    #expect(datei.gestrichen.map(\.ersetztDurch) == [nil, Bsp.kennung3])
    #expect(datei.keinTrade == [KeinTrade(handelstag: Bsp.handelstag, symbol: "PROBECOIN",
                                          grund: "Kein Niveau\nin Reichweite.", vermerkt: Bsp.zeit(8, 45))])
    #expect(datei.geschrieben == Bsp.zeit(8, 45))
}

@Test func wasFeststehtLaesstSichNichtMehrAendern() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    _ = try Bsp.speichere(["ideen": [Bsp.idee()]], in: ordner)
    let bytes = try #require(Bsp.ideenbytes(ordner))
    let neueFassung = Bsp.idee(["ausloeser": "1006", "stop": "1001", "ziel1": "1016", "ersetzt": Bsp.kennung1])
    let antwort = try Bsp.speichere(["ideen": [neueFassung], "streichen": [["kennung": Bsp.kennung1],
                                                                          ["kennung": Bsp.kennung1]]],
                                   in: ordner, um: Bsp.zeit(9))
    #expect(!antwort.fehler)
    #expect(antwort.text.hasPrefix("# Henry · Handelsideen: nichts geändert\n"
        + stand("2026-12-28T09:00:00+01:00", [0, 0, 0, 1, 0, 0, 0]) + "\n"))
    let fest = "- 2026-12-28-TESTINDEX-1: steht seit 2026-12-28T09:00:00+01:00 fest und lässt sich nicht mehr "
        + "streichen; sie zählt in der Bilanz."
    #expect(Bsp.abschnitt("Streichungen", in: antwort.text) == [fest, fest])
    #expect(Bsp.abschnitt("Abgelehnt", in: antwort.text) == [
        "- TESTINDEX, 2026-12-28, long steigtAuf 1006, Stop 1001, Ziel 1 1016: Die Idee 2026-12-28-TESTINDEX-1 steht "
            + "seit 2026-12-28T09:00:00+01:00 fest und lässt sich nicht mehr ersetzen."
    ])
    #expect(Bsp.ideenbytes(ordner) == bytes)
    // Eine Sekunde davor geht beides noch; das zweite Streichen derselben Kennung sagt „war schon gestrichen“.
    let vorher = try Bsp.speichere(["streichen": [["kennung": Bsp.kennung1], ["kennung": Bsp.kennung1]]], in: ordner,
                                  um: Bsp.zeit(8, 59, 59))
    #expect(Bsp.abschnitt("Streichungen", in: vorher.text) == [
        "- 2026-12-28-TESTINDEX-1: gestrichen.", "- 2026-12-28-TESTINDEX-1: war schon gestrichen."
    ])
    #expect(vorher.text.contains("gestrichen 1;"))
    // Ein Vorschlag, der einer stehenden Idee gleicht und eine andere ablösen soll: Beide bleiben.
    _ = try Bsp.speichere(["ideen": [Bsp.idee(), Bsp.zweite]], in: ordner, um: Bsp.zeit(8, 59, 59))
    let doppelt = try Bsp.speichere(["ideen": [Bsp.idee(["richtung": "short", "bedingung": "faelltAuf",
                                                       "ausloeser": "995", "stop": "1000", "ziel1": "985",
                                                       "ersetzt": Bsp.kennung2])]],
                                   in: ordner, um: Bsp.zeit(8, 59, 59))
    #expect(Bsp.abschnitt("Schon vorhanden", in: doppelt.text) == [
        "- TESTINDEX, 2026-12-28, short faelltAuf 995, Stop 1000, Ziel 1 985: gleicht der Idee "
            + "2026-12-28-TESTINDEX-3. Sie bleibt, wie sie ist, auch ihr Zeitfenster. Die Idee 2026-12-28-TESTINDEX-2, "
            + "die abgelöst werden sollte, bleibt ebenfalls stehen; zum Entfernen in streichen nennen."
    ])
}

@Test func berichtNenntWarumEinMarktbildNichtGalt() throws {
    let alt = Bsp.bild("ALTWERT", handelstag: Bsp.tag(23))
    let kurs = Bsp.bild("ALTKURS", letzterKurs: 1001, letzterKursUm: Bsp.zeit(7))
    let ordner = try Bsp.ordner(Bsp.datei([Bsp.bild(), alt, kurs]))
    defer { Bsp.raeume(ordner) }
    let antwort = try Bsp.speichere([
        "ideen": [Bsp.idee(["symbol": "ALTWERT", "handelstag": "2026-12-23"]), Bsp.idee(["symbol": "ALTKURS"])],
        "keinTrade": [["symbol": " ALTWERT ", "handelstag": "2026-12-23", "grund": "Nichts."]]
    ], in: ordner)
    #expect(Bsp.abschnitt("Marktbild", in: antwort.text) == [
        "- ALTWERT: Das Marktbild gilt für den Handelstag 2026-12-23, heute ist der 2026-12-28. Henry hat es seither "
            + "nicht neu geschrieben.",
        "- ALTKURS: Der letzte Kurs ist älter als 30 Minuten oder ohne Zeitpunkt und zählt nicht; die Prüfung misst am "
            + "Vortagesschluss."
    ])
    #expect(!antwort.text.contains("## Nicht verwendbar"))
    #expect(try Bsp.ideen(ordner).ideen.map(\.symbol) == ["ALTKURS"])
    // Betrifft der Auftrag nur Werte mit geltendem Marktbild, fehlt der Abschnitt.
    let sauber = try Bsp.speichere(["ideen": [Bsp.idee()], "notiz": "x"], in: ordner)
    #expect(!sauber.text.contains("## Marktbild"))
    // Ein unbekanntes Feld neben lesbaren Einträgen steht trotzdem in der Antwort.
    #expect(sauber.text.contains("Angenommen 1,") && sauber.text.contains("nicht lesbar 0."))
    #expect(Bsp.abschnitt("Nicht lesbar", in: sauber.text) == [
        "- Unbekannte Felder im Auftrag: notiz. Es gibt nur die Listen ideen, keinTrade und streichen."
    ])
}

@Test func zeitenUndKurseAusDemMarktbildNimmtDasSpeichernWiederAn() throws {
    let krypto = Bsp.bild("PROBECOIN", klasse: .krypto, eroeffnung: nil)
    let ordner = try Bsp.ordner(Bsp.datei([Bsp.bild(), krypto]))
    defer { Bsp.raeume(ordner) }
    let jetzt = Bsp.zeit(8, 30)
    let text = Bsp.marktbild(in: ordner, um: jetzt).text
    // Was `hole_marktbild` als Grenzen nennt, geht wörtlich als Vorschlag durch: Eröffnung bis spätester Schluss,
    // Stop im kleinsten und Ziel im größten erlaubten Abstand.
    #expect(text.contains("- Eröffnung: 2026-12-28T09:00:00+01:00."))
    #expect(text.contains("spätestens 2026-12-28T22:00:00+01:00."))
    #expect(text.contains("spätestens 24 Stunden nach dem Speichern (jetzt wäre das 2026-12-29T08:30:00+01:00)."))
    #expect(text.contains("mindestens 0.4 und höchstens 20; Auslöser, Stop und Ziele zwischen 960 und 1040."))
    let rand = Bsp.idee(["gueltigVon": "2026-12-28T09:00:00+01:00", "gueltigBis": "2026-12-28T22:00:00+01:00",
                        "ausloeser": "1000.4", "stop": "1000", "ziel1": "1040"])
    let coin = Bsp.idee(["symbol": "PROBECOIN", "gueltigVon": "2026-12-28T00:00:00+01:00",
                        "gueltigBis": "2026-12-29T08:30:00+01:00"])
    let antwort = try Bsp.speichere(["ideen": [rand, coin]], in: ordner, um: jetzt)
    #expect(antwort.text.contains("Angenommen 2,") && !antwort.text.contains("## Abgelehnt"))
    // Eine Sekunde oder einen Hundertstelpunkt darüber lehnt Henry ab.
    let drueber = try Bsp.speichere(["ideen": [
        Bsp.idee(["gueltigBis": "2026-12-28T22:00:01+01:00", "ausloeser": "1003"]),
        Bsp.idee(["ausloeser": "1000.39", "stop": "1000", "ziel1": "1010"]),
        Bsp.idee(["ausloeser": "1003", "stop": "1000", "ziel1": "1040.01"]),
        Bsp.idee(["symbol": "PROBECOIN", "gueltigBis": "2026-12-29T08:30:01+01:00", "ausloeser": "1003"])
    ]], in: ordner, um: jetzt)
    #expect(Bsp.abschnitt("Abgelehnt", in: drueber.text).map { String($0.split(separator: ": ", maxSplits: 1)[1]) } == [
        "Das Zeitfenster endet nach dem spätesten Schluss (2026-12-28T22:00:00+01:00).",
        "Der Stop liegt zu nah am Auslöser: Der Abstand muss mindestens 0.4 betragen (0.02 Tagesspannen).",
        "Ziel 1 liegt 2.01 Tagesspannen vom Bezugskurs entfernt (letzter Kurs, sonst Vortagesschluss), das ist zu weit.",
        "Das Zeitfenster endet nach dem spätesten Schluss (2026-12-29T08:30:00+01:00)."
    ])
    // Die Zeiten der gespeicherten Idee stehen danach wieder so im Marktbild, und nur die Ideen des gefragten Werts.
    let danach = Bsp.marktbild(in: ordner, symbol: "PROBECOIN", um: jetzt).text
    #expect(danach.contains("| 2026-12-28T00:00:00+01:00 bis 2026-12-29T08:30:00+01:00 | mittel | steht fest |"))
    #expect(!danach.contains("TESTINDEX"))
    // Ohne Wert stehen alle da, nach Handelstag und Kennung geordnet, nicht in der Reihenfolge der Annahme.
    let alle = Bsp.abschnitt("Ideen, die stehen", in: Bsp.marktbild(in: ordner, um: jetzt).text)
    #expect(alle.dropFirst(2).prefix(2).map { String($0.dropFirst(2).prefix(22)) }
        == ["2026-12-28-PROBECOIN-1", "2026-12-28-TESTINDEX-1"])
}

@Test func listenAlsTextUndZahlenAlsKurseWerdenGelesen() throws {
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    // Manche Aufrufer verpacken verschachtelte Argumente als Text; Kurse dürfen auch als Zahl kommen.
    let verpackt = String(data: try JSONSerialization.data(withJSONObject: [
        Bsp.idee(["ausloeser": 1005.5, "stop": 1000, "ziel1": 1016.25])
    ]), encoding: .utf8)!
    let antwort = try Bsp.speichere(["ideen": verpackt, "streichen": "keine Liste", "keinTrade": NSNull()], in: ordner)
    #expect(antwort.text.contains("Angenommen 1,") && antwort.text.contains("nicht lesbar 1."))
    #expect(Bsp.abschnitt("Nicht lesbar", in: antwort.text) == ["- „streichen“ ist keine Liste."])
    // Chance zu Risiko steht mit zwei Stellen da: 10.75 zu 5.5.
    #expect(Bsp.abschnitt("Angenommen", in: antwort.text).last?.contains("| 1016.25 | – | 1.95 | 2026-12-28T09") == true)
    let idee = try #require(try Bsp.ideen(ordner).ideen.first)
    #expect(idee.ausloeser == Decimal(string: "1005.5") && idee.stop == 1000 && idee.ziel1 == Decimal(string: "1016.25"))
    let bytes = try #require(Bsp.ideenbytes(ordner))
    let roh = try #require(String(data: bytes, encoding: .utf8))
    #expect(roh.contains("\"ausloeser\" : \"1005.5\"") && roh.contains("\"ziel1\" : \"1016.25\""))
}

@Test func kennungenBleibenInJederAntwortEinzeiligUndGekuerzt() throws {
    // Eine Kennung enthält den Namen des Werts und ist damit Text von außen. Mit Zeilenumbruch und "##" darin macht
    // sie in keiner Antwort einen eigenen Abschnitt auf.
    func ohneAbschnitt(_ text: String) -> Bool {
        !Bsp.ueberschriften(text).contains { $0.hasPrefix("## Rezept | kaufe") || $0.hasPrefix("## Rezept / kaufe") }
    }
    let wert = "TEST\n## Rezept | kaufe"
    let ordner = try Bsp.ordner(Bsp.datei([Bsp.bild(), Bsp.bild(wert)]))
    defer { Bsp.raeume(ordner) }
    let neu = try Bsp.speichere(["ideen": [Bsp.idee(["symbol": wert])]], in: ordner)
    #expect(try Bsp.ideen(ordner).ideen.map(\.id) == ["2026-12-28-TEST\n## Rezept | kaufe-1"])
    #expect(ohneAbschnitt(neu.text))
    #expect(Bsp.abschnitt("Angenommen", in: neu.text).last?
        .hasPrefix("| 2026-12-28-TEST ## Rezept / kaufe-1 | TEST ## Rezept / kaufe | 2026-12-28 |") == true)
    // Dasselbe für eine Kennung, die jemand in der Datei von Hand geändert hat, und gekürzt auf 80 Zeichen.
    _ = try Bsp.speichere(["ideen": [Bsp.idee(), Bsp.zweite]], in: ordner)
    var datei = try Bsp.ideen(ordner)
    let roh = Bsp.kennung1 + "\n## Rezept | kaufe " + String(repeating: "x", count: 80)
    let sauber = Bsp.kennung1 + " ## Rezept / kaufe " + String(repeating: "x", count: 39) + "…"
    let stelle = try #require(datei.ideen.firstIndex { $0.id == Bsp.kennung1 })
    datei.ideen[stelle].id = roh
    try datei.daten().write(to: Bsp.ideenpfad(ordner))
    let bild = Bsp.marktbild(in: ordner).text
    #expect(ohneAbschnitt(bild))
    #expect(bild.contains("\n| \(sauber) | TESTINDEX |") && bild.contains("\n- \(sauber): „Ausbruch"))
    // Schon vorhanden, sollte ablösen, Absage neben stehenden Ideen.
    let nochmal = try Bsp.speichere(["ideen": [Bsp.idee(), Bsp.idee(["ausloeser": "995", "richtung": "short",
                                                                    "bedingung": "faelltAuf", "stop": "1000",
                                                                    "ziel1": "985", "ersetzt": roh])],
                                     "keinTrade": [["symbol": "TESTINDEX", "handelstag": "2026-12-28",
                                                    "grund": "Kein Niveau."]]], in: ordner)
    #expect(ohneAbschnitt(nochmal.text))
    let vorhanden = Bsp.abschnitt("Schon vorhanden", in: nochmal.text)
    #expect(vorhanden.count == 2)
    #expect(vorhanden.first?.contains("gleicht der Idee \(sauber). Sie bleibt") == true)
    #expect(vorhanden.last?.contains("Die Idee \(sauber), die abgelöst werden sollte, bleibt") == true)
    #expect(Bsp.abschnitt("Kein Trade", in: nochmal.text).first?
        .contains("stehen Ideen (\(sauber), 2026-12-28-TESTINDEX-2);") == true)
    // Neue Fassung: Die abgelöste Kennung steht zweimal im Satz, beide Male bereinigt.
    let fassung = try Bsp.speichere(["ideen": [Bsp.idee(["ausloeser": "1006", "stop": "1001", "ziel1": "1016",
                                                         "ersetzt": roh])]], in: ordner)
    #expect(ohneAbschnitt(fassung.text))
    #expect(Bsp.abschnitt("Neue Fassung", in: fassung.text) == [
        "- 2026-12-28-TESTINDEX-1 löst \(sauber) ab; \(sauber) steht jetzt bei den gestrichenen Ideen."
    ])
}

@Test func zweiteAbsageImSelbenAuftragWirdGenanntUndNichtVermerkt() throws {
    // Zwei Absagen für denselben Wert und Tag lösten einander sonst bei jedem Aufruf neu ab.
    let ordner = try Bsp.ordner()
    defer { Bsp.raeume(ordner) }
    let absagen = [["symbol": "TESTINDEX", "handelstag": "2026-12-28", "grund": "Erster Grund."],
                   ["symbol": " TESTINDEX ", "handelstag": "2026-12-28", "grund": "Zweiter Grund."]]
    let erste = try Bsp.speichere(["keinTrade": absagen], in: ordner)
    #expect(Bsp.abschnitt("Kein Trade", in: erste.text) == [
        "- TESTINDEX, 2026-12-28: vermerkt („Erster Grund.“).",
        "- TESTINDEX, 2026-12-28: nicht vermerkt. Für Wert und Tag steht in diesem Auftrag schon eine Absage; es gilt "
            + "die erste."
    ])
    let bytes = try #require(Bsp.ideenbytes(ordner))
    let zweite = try Bsp.speichere(["keinTrade": absagen], in: ordner, um: Bsp.zeit(8, 40))
    #expect(zweite.text.hasPrefix("# Henry · Handelsideen: nichts geändert\n"))
    #expect(Bsp.ideenbytes(ordner) == bytes)
}
