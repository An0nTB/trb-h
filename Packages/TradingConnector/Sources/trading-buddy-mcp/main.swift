import ConnectorKern
import Foundation
import MCP
import TradingCore
import TradingIdeas

/// Werkzeuge und Vorlagen, die Claude Desktop angezeigt bekommt. Alle lesen nur, bis auf `speichere_handelsideen`:
/// Es schreibt die geprüften Handelsideen in eine eigene Datei im Export-Ordner (Doc 02 Nr. 89).
enum Katalog {
    static let zeitraum: [String: Value] = [
        "monat": text("Kalendermonat JJJJ-MM, z. B. 2025-05"),
        "woche": text("Ein beliebiger Tag der gewünschten Woche (Montag bis Sonntag), JJJJ-MM-TT"),
        "kw": text("ISO-Kalenderwoche JJJJ-Www, z. B. 2026-W40 (Montag bis Sonntag)"),
        "von": text("Erster Tag JJJJ-MM-TT, nur zusammen mit bis"),
        "bis": text("Letzter Tag JJJJ-MM-TT (einschließlich), nur zusammen mit von"),
        "konto": text("Konto über Endziffern, Broker oder „demo“/„echtgeld“; nur nötig, wenn es mehrere gibt. Demo- und Echtgeld-Konten nie zusammenzählen"),
        "waehrung": text("Nur Trades dieser Währung ohne Umrechnung, z. B. USD; ohne Angabe alles in Kontowährung (EZB-Kurs)")
    ]
    static let nurLesen = Tool.Annotations(readOnlyHint: true, openWorldHint: false)
    /// Schreibt, aber nur dazu: Gestrichene Ideen bleiben in der Datei vermerkt, Trades, Regeln und Konten fasst das
    /// Werkzeug nicht an, und derselbe Auftrag ein zweites Mal ändert nichts.
    static let schreibtIdeen = Tool.Annotations(readOnlyHint: false, destructiveHint: false, idempotentHint: true,
                                                openWorldHint: false)

    /// Felder eines Vorschlags für `speichere_handelsideen`. Kurse als Text, damit keine Stelle verloren geht.
    static let idee: [String: Value] = [
        "symbol": text("Wert, geschrieben wie im Marktbild"),
        "handelstag": text("Handelstag aus dem Marktbild, JJJJ-MM-TT"),
        "richtung": text("Richtung des Trades", werte: Ideenrichtung.allCases.map(\.rawValue)),
        "art": text("Art der Idee", werte: Ideenart.allCases.map(\.rawValue)),
        "bedingung": text("steigtAuf: der Kurs erreicht den Auslöser von unten; faelltAuf: von oben",
                          werte: Ausloesebedingung.allCases.map(\.rawValue)),
        "ausloeser": text("Kurs des Auslösers als Text mit Dezimalpunkt, z. B. 18532.5"),
        "gueltigVon": text("Beginn des Zeitfensters mit Zeitzone, z. B. 2026-12-28T09:00:00+01:00"),
        "gueltigBis": text("Ende des Zeitfensters mit Zeitzone"),
        "stop": text("Stop als Text mit Dezimalpunkt"),
        "ziel1": text("Erstes Ziel als Text mit Dezimalpunkt"),
        "ziel2": text("Zweites Ziel hinter dem ersten, wahlweise"),
        "begruendung": text("Höchstens drei Sätze mit Bezug auf benannte Niveaus oder Termine, höchstens 500 Zeichen"),
        "verfaelltWenn": text("Wann die Idee verfällt, höchstens 500 Zeichen"),
        "konfidenz": text("Konfidenz in drei Stufen", werte: Konfidenz.allCases.map(\.rawValue)),
        "ueberTermin": .object(["type": .string("boolean"),
                                "description": .string("true nur, wenn das Zeitfenster bewusst über einen wichtigen Termin läuft")]),
        "hinweis": text("Der Pflichtsatz im Wortlaut: \(Handelsidee.pflichtsatz)"),
        "ersetzt": text("Kennung einer noch änderbaren Idee desselben Werts und Handelstags, die dieser Vorschlag ablöst")
    ]
    static let ideePflicht = ["symbol", "handelstag", "richtung", "art", "bedingung", "ausloeser", "gueltigVon",
                              "gueltigBis", "stop", "ziel1", "begruendung", "verfaelltWenn", "konfidenz", "hinweis"]

    static let werkzeuge = [
        Tool(name: "henry_status",
             description: "Prüft die Verbindung zu Henry: Version der Erweiterung, Rechenkern gegen die App (Warnung bei Abweichung), Export-Ordner, Zeitpunkt des letzten Exports, Konten mit Echtgeld oder Demo, Trades und Stand der Setup-Prüfung (Kill-Kriterium), mit Hinweis, was zu tun ist, wenn Daten fehlen oder veraltet sind. Aufrufen bei „Henry-Status“, „Verbindung prüfen“ oder wenn ein anderes Werkzeug keine Daten findet.",
             inputSchema: schema([:]), annotations: nurLesen),
        Tool(name: "hole_datenstand",
             description: "Welche Konten und welcher Zeitraum in Henry vorliegen. Zuerst aufrufen, wenn unklar ist, welche Daten es gibt.",
             inputSchema: schema([:]), annotations: nurLesen),
        Tool(name: "hole_auswertung",
             description: "Auswertung einer Woche (auch Kalenderwoche), eines Monats oder freier Tage wie der Wochenbericht der App: Kennzahlen mit Vorzeitraum, Ergebnis je Tag, Kosten, Symbole, Fehlermuster, Verstöße gegen die eigenen Handelsregeln (auch Setup-Grenzen, Monatsverlust, Prozent vom Kontostand) und Prop-Firm-Grenzen, Stand der Setup-Prüfung (Kill-Kriterium), Muster mit Zufallsprüfung, auffällige Trades, Ausstieg (MAE und MFE aus Kerzen der App), Plan und verpasste Trades, Ziele früherer Reviews mit Istwert, Steuer-Orientierung je Topf seit Jahresbeginn, dazu das Rezept für die Antwort. Für Fragen wie „Wie lief mein Mai?“. Ohne Zeitraum gilt der letzte Monat mit Trades.",
             inputSchema: schema(zeitraum), annotations: nurLesen),
        Tool(name: "hole_aufschluesselung",
             description: "Kennzahlen je Gruppe: Symbol, Produktart (laut Broker), Richtung, Wochentag, Stunde, Trade-Nummer am Tag, Ergebnis des vorherigen Trades, Haltedauer oder eigene Journalangaben (Setup, Regeltreue, Zustand).",
             inputSchema: schema(zeitraum.merging(
                 ["dimension": text("Wonach aufgeteilt wird", werte: Aufschluesselung.alleWerte)]) { $1 },
                 pflicht: ["dimension"]),
             annotations: nurLesen),
        Tool(name: "hole_trades",
             description: "Einzelne Trades eines Zeitraums mit Journalangaben (Setup, Regeltreue, Zustand, Grund), Produktart, Einstieg, Ausstieg, Stop, Ziel, Playbook-Checkliste und, wenn die App Kerzen hat, MAE und MFE, für den Review nach Plan oder eigener Fehler; wahlweise nur bestimmte Tickets, ein Symbol oder die Trades eines Fehlermusters, sortiert nach bestem oder schlechtestem Ergebnis.",
             inputSchema: schema(zeitraum.merging([
                 "auswahl": text("Sortierung, Vorgabe chronologisch", werte: Tradeauswahl.allCases.map(\.rawValue)),
                 "muster": text("Nur Trades dieses Fehlermusters", werte: Fehlermuster.allCases.map(\.rawValue)),
                 "ticket": text("Nur diese Tickets (erste Spalte der Trade-Liste), mehrere mit Komma; ohne Zeitraum gelten ihre Monate"),
                 "symbol": text("Nur Trades dieses Symbols, z. B. BTCUSD"),
                 "anzahl": .object(["type": .string("integer"),
                                    "description": .string("Höchstens so viele Trades, 1 bis 50, Vorgabe 10")])
             ]) { $1 }),
             annotations: nurLesen),
        Tool(name: "hole_notizen",
             description: "Tagesnotizen (Plan vor dem Handel, Rückblick, Verfassung) und verpasste Trades mit Grund im Wortlaut, je Tag mit Trades und Netto des Kontos.",
             inputSchema: schema(zeitraum), annotations: nurLesen),
        Tool(name: "hole_nachrichten",
             description: "Überschriften und Anrisse der Nachrichten aus Henry (RSS-Quellen, Alpaca, Marketaux) der letzten Tage, zuerst zur eigenen Merkliste, mit Quelle und Link, dazu das Rezept für die Zusammenfassung. Nur, wenn die Nachrichten in der App eingeschaltet sind.",
             inputSchema: schema([
                 "tage": .object(["type": .string("integer"),
                                  "description": .string("Wie viele Tage zurück, 1 bis 7, Vorgabe 1")]),
                 "begriff": text("Nur Meldungen zu diesem Begriff der Merkliste oder Symbol; Symbole wie im Journal (AAPL.US, BTC/EUR, BTCUSD) finden auch das Basis-Symbol und bei Krypto den Namen; Index-CFDs (DE40.c, US500, NAS100, US30, UK100, JP225, EU50, FRA40) finden den Indexnamen")
             ]),
             annotations: nurLesen),
        Tool(name: "hole_kursanalyse",
             description: "Kursanalyse eines Werts aus den Tageskerzen der App: Veränderung über Woche, Monat, Quartal und Jahr, Schwankung, Tagesspanne, Abstand zum 52-Wochen-Hoch und -Tief, größter Rückgang, dazu die eigenen Trades im Wert und das Rezept, als Grundlage für Einschätzungen und Szenarien.",
             inputSchema: schema([
                 "symbol": text("Symbol wie im Journal, z. B. BTCUSD oder AAPL"),
                 "monate": .object(["type": .string("integer"),
                                    "description": .string("Zeitraum der eigenen Trades in Monaten, 1 bis 12, Vorgabe 12; die Kennzahlen gelten immer für 12 Monate")])
             ], pflicht: ["symbol"]),
             annotations: nurLesen),
        Tool(name: "hole_tiefenanalyse",
             description: "Tiefenanalyse eines Zeitraums mit denselben Rechnungen wie die Seite „Auswertung“ der App: Ergebnis in R (Ø Gewinn und Verlust, Erwartungswert, Verluste über 1 R), stärkste und schwächste Felder Wochentag × Stunde, Stärken und Schwächen nach Wochentag, Stunde, Haltedauer, Symbol, Monat und Setup, Kosten der Fehlermuster, größter Rückgang und Serien, Leistungsscore 0 bis 100 und Best-Exit (feste Ziele in R gegen den tatsächlichen Ausstieg, aus den Minutenkerzen der App), dazu das Rezept. Für Fragen wie „Wann und womit verdiene oder verliere ich?“. Ohne Zeitraum gilt der letzte Monat mit Trades.",
             inputSchema: schema(zeitraum), annotations: nurLesen),
        Tool(name: "hole_marktbild",
             description: "Marktbild für Handelsideen (Probe), wie Henry es gerechnet hat: je Wert Hoch, Tief und Schluss des Vortags, Nacht-Spanne, letzter Kurs, Eröffnung, Pivot-Niveaus, mittlere Tagesspanne und Schnitte, dazu wichtige Termine, die Ideen, die schon stehen, was Henrys Prüfung zulässt, und das Rezept. Vor Handelsideen immer zuerst aufrufen; Kurse und Niveaus nur von hier. Für Fragen wie „Welche Handelsideen gibt es für heute?“.",
             inputSchema: schema(["symbol": text("Nur dieser Wert, geschrieben wie in Henry; ohne Angabe alle Werte")]),
             annotations: nurLesen),
        Tool(name: "speichere_handelsideen",
             description: "Übergibt Handelsideen an Henry (Probe). Henry prüft jeden Vorschlag gegen sein Marktbild (Stop und Ziel auf der richtigen Seite, Chance zu Risiko, Abstände, Zeitfenster, Termine, höchstens zwei Ideen je Wert und Handelstag) und schreibt nur, was die Prüfung besteht, in die Datei trading-buddy-handelsideen.json im Export-Ordner. Schreibt nichts anderes: keine Trades, Regeln oder Konten, keine Order. Ablösen und Streichen geht nur, solange eine Idee noch nicht feststeht; gestrichene Ideen bleiben in der Datei vermerkt. Vorher hole_marktbild aufrufen.",
             inputSchema: schema([
                 "ideen": liste("Vorschläge, höchstens zwei je Wert und Handelstag", schema(idee, pflicht: ideePflicht)),
                 "keinTrade": liste("Werte ohne Idee, je mit einem Satz Begründung", schema([
                     "symbol": text("Wert, geschrieben wie im Marktbild"),
                     "handelstag": text("Handelstag aus dem Marktbild, JJJJ-MM-TT"),
                     "grund": text("Ein Satz, warum es für diesen Wert keine Idee gibt, höchstens 500 Zeichen")
                 ], pflicht: ["symbol", "handelstag", "grund"])),
                 "streichen": liste("Ideen, die noch änderbar sind und wegfallen sollen", schema([
                     "kennung": text("Kennung der Idee aus dem Marktbild, z. B. 2026-12-28-DE40-1"),
                     "grund": text("Warum die Idee wegfällt")
                 ], pflicht: ["kennung"]))
             ]),
             annotations: schreibtIdeen)
    ]

    static let vorlagen = [
        Prompt(name: "status", title: "Henry-Status",
               description: "Prüfen, ob Claude Henrys Daten bekommt", arguments: []),
        Prompt(name: "monatsauswertung", title: "Monatsauswertung",
               description: "Monat nach Henrys Rezept auswerten",
               arguments: [.init(name: "monat", description: "JJJJ-MM, leer für den letzten Monat mit Trades")]),
        Prompt(name: "wochenauswertung", title: "Wochenauswertung",
               description: "Woche nach Henrys Rezept auswerten",
               arguments: [.init(name: "datum", description: "Ein Tag der Woche, JJJJ-MM-TT, leer für die letzte abgeschlossene Woche")]),
        Prompt(name: "nachrichten", title: "Nachrichten zusammenfassen",
               description: "Nachrichten zur Merkliste und zum Markt zusammenfassen",
               arguments: [.init(name: "tage", description: "1 bis 7, leer für die letzten 24 Stunden")]),
        Prompt(name: "handelsideen", title: "Handelsideen",
               description: "Handelsideen nach Henrys Marktbild und Rezept (Probe)",
               arguments: [.init(name: "wert", description: "Ein Wert wie in Henry, leer für alle Werte")])
    ]

    static func schema(_ eigenschaften: [String: Value], pflicht: [String] = []) -> Value {
        .object([
            "type": .string("object"),
            "properties": .object(eigenschaften),
            "required": .array(pflicht.map { .string($0) })
        ])
    }

    static func liste(_ beschreibung: String, _ eintrag: Value) -> Value {
        .object(["type": .string("array"), "description": .string(beschreibung), "items": eintrag])
    }

    static func text(_ beschreibung: String, werte: [String]? = nil) -> Value {
        var feld: [String: Value] = ["type": .string("string"), "description": .string(beschreibung)]
        if let werte { feld["enum"] = .array(werte.map { .string($0) }) }
        return .object(feld)
    }
}

enum Ausfuehrung {
    /// Export-Ordner aus den Einstellungen der Erweiterung (manifest.json, user_config)
    static let exportOrdner = ProcessInfo.processInfo.environment["TB_EXPORT_DIR"]

    /// Argumente als Text; Zahlen werden umgewandelt.
    static func texte(_ argumente: [String: Value]?) -> [String: String] {
        (argumente ?? [:]).compactMapValues { wert in
            wert.stringValue ?? wert.intValue.map { String($0) } ?? wert.doubleValue.map(Anfrage.zahltext)
        }
    }

    /// Einstieg für jeden Werkzeugaufruf. Die Werkzeuge der Handelsideen brauchen die Exportdatei nicht, und
    /// `speichere_handelsideen` bekommt seine Argumente unverändert als JSON: Die Listen darin gingen in `texte`
    /// verloren. Weicht der Rechenkern der App ab, steht die Warnung auch vor diesen Antworten (E9).
    static func aufruf(_ name: String, _ argumente: [String: Value]?) -> CallTool.Result {
        guard name == "hole_marktbild" || name == "speichere_handelsideen" else {
            return werkzeug(name, texte(argumente))
        }
        Exportdatei.meldeStand(ordner: exportOrdner)
        let ergebnis: Ideenwerkzeug.Antwort
        if name == "hole_marktbild" {
            ergebnis = Ideenwerkzeug.marktbild(ordner: exportOrdner, symbol: texte(argumente)["symbol"])
        } else if let auftrag = try? JSONEncoder().encode(argumente ?? [:]) {
            ergebnis = Ideenwerkzeug.speichere(ordner: exportOrdner, auftrag: auftrag)
        } else {
            ergebnis = .init("FEHLER: Die Argumente lassen sich nicht lesen. Nichts gespeichert.", fehler: true)
        }
        guard case let .geladen(export) = Exportdatei.lade(ordner: exportOrdner) else {
            return antwort(ergebnis.text, fehler: ergebnis.fehler)
        }
        return antwort(Verbindungsstatus.mitVersionswarnung(ergebnis.text, export: export), fehler: ergebnis.fehler)
    }

    static func werkzeug(_ name: String, _ argumente: [String: String]) -> CallTool.Result {
        Exportdatei.meldeStand(ordner: exportOrdner)
        let geladen = Exportdatei.lade(ordner: exportOrdner)
        if name == "henry_status" { return antwort(Verbindungsstatus.text(geladen, ordner: exportOrdner)) }
        guard case let .geladen(export) = geladen else {
            return antwort(Exportdatei.meldung(geladen) ?? "Keine Daten", fehler: true)
        }
        // Weicht der Rechenkern der App ab, steht die Warnung vor jeder Antwort (E9).
        func mitWarnung(_ text: String, fehler: Bool = false) -> CallTool.Result {
            antwort(Verbindungsstatus.mitVersionswarnung(text, export: export), fehler: fehler)
        }
        do {
            switch name {
            case "hole_datenstand":
                return mitWarnung(Ausgabe.datenstand(export))
            case "hole_auswertung":
                return mitWarnung(Ausgabe.auswertung(try Anfrage.lies(argumente, export: export)))
            case "hole_aufschluesselung":
                guard let dimension = argumente["dimension"].flatMap(Aufschluesselung.init(rawValue:)) else {
                    let erlaubt = Aufschluesselung.alleWerte.joined(separator: ", ")
                    return mitWarnung("DIMENSION FEHLT: eine von \(erlaubt).", fehler: true)
                }
                return mitWarnung(Ausgabe.aufschluesselung(try Anfrage.lies(argumente, export: export), nach: dimension))
            case "hole_nachrichten":
                let tage = argumente["tage"].flatMap { Int($0) } ?? 1
                return mitWarnung(Ausgabe.nachrichten(export, tage: tage, begriff: argumente["begriff"]))
            case "hole_kursanalyse":
                let monate = argumente["monate"].flatMap { Int($0) } ?? 12
                return mitWarnung(Ausgabe.kursanalyse(export, symbol: argumente["symbol"] ?? "", monate: monate))
            case "hole_tiefenanalyse":
                return mitWarnung(Ausgabe.tiefenanalyse(try Anfrage.lies(argumente, export: export)))
            case "hole_notizen":
                return mitWarnung(Ausgabe.notizen(try Anfrage.lies(argumente, export: export)))
            case "hole_trades":
                let auswahl = argumente["auswahl"].flatMap(Tradeauswahl.init(rawValue:)) ?? .chronologisch
                let muster = argumente["muster"].flatMap(Fehlermuster.init(rawValue:))
                let anzahl = argumente["anzahl"].flatMap { Int($0) } ?? 10
                return mitWarnung(Ausgabe.trades(try Anfrage.lies(argumente, export: export), auswahl: auswahl,
                                                 muster: muster, anzahl: anzahl, symbol: argumente["symbol"]))
            default:
                return mitWarnung("Unbekanntes Werkzeug \(name)", fehler: true)
            }
        } catch let fehler as AnfrageFehler {
            return antwort(fehler.text, fehler: true)
        } catch {
            return antwort("FEHLER: \(error.localizedDescription)", fehler: true)
        }
    }

    static func vorlage(_ name: String, _ argumente: [String: String]?) -> GetPrompt.Result {
        let inhalt = switch name {
        case "wochenauswertung": Rezept.wochenvorlage(datum: argumente?["datum"])
        case "nachrichten": Rezept.nachrichtenvorlage(tage: argumente?["tage"])
        case "handelsideen": Rezept.handelsideenvorlage(wert: argumente?["wert"])
        case "status": "Prüfe mit henry_status, ob du Henrys Daten bekommst, und sag mir das Ergebnis in ein bis zwei Sätzen."
        default: Rezept.monatsvorlage(monat: argumente?["monat"].flatMap { $0.isEmpty ? nil : $0 })
        }
        return .init(description: nil, messages: [.user(.text(text: inhalt))])
    }

    static func antwort(_ text: String, fehler: Bool = false) -> CallTool.Result {
        .init(content: [.text(text: text, annotations: nil, _meta: nil)], isError: fehler)
    }
}

// Beim Start melden, damit die App die Version auch ohne Werkzeugaufruf sieht (E9).
Exportdatei.meldeStand(ordner: Ausfuehrung.exportOrdner)

let server = Server(
    name: "trading-buddy",
    version: Verbindungsstatus.connectorVersion,
    capabilities: .init(prompts: .init(listChanged: false), tools: .init(listChanged: false))
)

await server.withMethodHandler(ListTools.self) { _ in .init(tools: Katalog.werkzeuge) }
await server.withMethodHandler(CallTool.self) { Ausfuehrung.aufruf($0.name, $0.arguments) }
await server.withMethodHandler(ListPrompts.self) { _ in .init(prompts: Katalog.vorlagen) }
await server.withMethodHandler(GetPrompt.self) { Ausfuehrung.vorlage($0.name, $0.arguments) }

try await server.start(transport: StdioTransport())
await server.waitUntilCompleted()
