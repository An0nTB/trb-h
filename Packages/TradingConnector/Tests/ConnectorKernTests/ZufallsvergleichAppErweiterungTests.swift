import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// App und Erweiterung rechnen aus denselben Daten dieselben Zahlen, auch mit Buchungen nur mit Datum und westlich
/// von UTC, wo die Erweiterung solche Buchungen rückt (`mitTageslage`). Geprüft an erfundenen Zufallsfällen mit
/// festem Startwert: Jeder Lauf erzeugt dieselben Fälle. Anlass: ChatGPT-Prüfung 23.12.2026, D9 und D10.

/// Zufallszahlen mit festem Startwert (linearer Kongruenzgenerator), damit der Test auf jedem Rechner gleich läuft.
private struct Zufall {
    var stand: UInt64

    /// Ganze Zahl von 0 bis unter `n`.
    mutating func bis(_ n: Int) -> Int {
        stand = stand &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((stand >> 33) % UInt64(n))
    }
}

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let zehnterOktober = zeit("2026-10-10T00:00:00")

/// Drei bis neun Käufe und Verkäufe in zwei Werten vom 13. bis 16.10.2026, ein Drittel nur mit Datum, die übrigen
/// zu vollen Stunden. Darunter 00:00 UTC mit Uhrzeit und die Stunden, auf die ein Tagesbeginn westlich von UTC fällt.
private func buchungen(_ z: inout Zufall) -> [Ausfuehrung] {
    var liste: [Ausfuehrung] = []
    var bestand: [String: Decimal] = [:]
    for i in 0..<(3 + z.bis(7)) {
        let name = ["X", "Y"][z.bis(2)]
        let tag = 13 + z.bis(4)
        let nurDatum = z.bis(3) == 0
        let stunde = [0, 1, 2, 3, 4, 5, 7, 9, 12, 15, 20, 22, 23][z.bis(13)]
        let wann = zeit(String(format: "2026-10-%02dT%02d:00:00", tag, nurDatum ? 0 : stunde))
        let kaufen = (bestand[name] ?? 0) == 0 || z.bis(2) == 0
        let menge = kaufen ? Decimal(1 + z.bis(3)) : min(Decimal(1 + z.bis(3)), bestand[name] ?? 0)
        let preis = Decimal(90 + z.bis(21))
        liste.append(Ausfuehrung(id: "TEST-\(kaufen ? "K" : "S")\(i)", zeit: wann, nurDatum: nurDatum,
                                 kennung: "TEST0000-" + name, name: name, seite: kaufen ? .buy : .sell, menge: menge,
                                 preis: preis, betrag: (kaufen ? -1 : 1) * menge * preis, waehrung: "EUR"))
        bestand[name, default: 0] += kaufen ? menge : -menge
    }
    return liste
}

/// Was die Regelprüfung und die Zählungen je Tag aus einem Konto machen, als Text zum Vergleichen. Zeiten in Minuten
/// seit dem 10.10.2026.
private func ergebnis(_ datei: JournalExport, _ zone: TimeZone, _ regeln: Handelsregeln) -> [String] {
    let konto = datei.konten[0]
    let offen = konto.offen ?? []
    func minuten(_ d: Date) -> Int { Int(d.timeIntervalSince(zehnterOktober) / 60) }
    let verstoesse = Regelpruefung.pruefe(konto.trades, regeln: regeln, zeitzone: zone, offene: offen,
                                          jetzt: datei.erstellt)
    let staende = Regelpruefung.tagesstaende(konto.trades, regeln: regeln, zeitzone: zone, offene: offen,
                                             jetzt: datei.erstellt)
    var zeilen = verstoesse.map { "Verstoß \($0.trade) \($0.art.rawValue) \(minuten($0.tag))" }.sorted()
    zeilen += staende.map {
        "Tag \(minuten($0.tag)) \($0.trades) \($0.netto) \($0.verlusteInFolge) \($0.verstoesse) \($0.tiefststand)"
    }
    zeilen += Tiefenanalyse.tradesJeTag(konto.trades, zeitzone: zone).punkte.map {
        "Eröffnungen \($0.tag) \($0.trades) \($0.netto)"
    }
    zeilen += Fehlermuster.tradesJeTag(konto.trades, zeitzone: zone).map { "Einstiege \(minuten($0.key)) \($0.value)" }
        .sorted()
    return zeilen
}

@Test func dateiDerAppUndErweiterungZaehlenInZufallsfaellenGleich() throws {
    let regeln = Handelsregeln(maxTagesverlust: 20, maxTradesJeTag: 2, stoppNachVerlusten: 1, maxRisikoJeTrade: 15,
                               maxMonatsverlust: 30, maxOffenePositionen: 1, maxOffenesRisiko: 50)
    // Vier Zonen westlich von UTC (eine mit halber Stunde), zwei östlich.
    let zonen = ["America/Puerto_Rico", "America/Los_Angeles", "Pacific/Honolulu", "America/St_Johns",
                 "Europe/Berlin", "Asia/Tokyo"].map { TimeZone(identifier: $0)! }
    var zufall = Zufall(stand: 20_261_223)
    var abweichungen: [String] = []
    var gerueckt = 0
    var mitVerstoss = 0
    for lauf in 0..<600 {
        let liste = buchungen(&zufall)
        let zone = zonen[lauf % zonen.count]
        let bildung = Positionsbildung.bilde(liste)
        // Jeder zweite Fall mit Stop unter allen Kursen: Dann zählt das Risiko aus dem Stop je Kauf.
        let trades = bildung.trades.map { trade in
            var t = trade
            if lauf % 2 == 0 { t.stopLoss = 85 }
            return t
        }
        var konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                             trades: trades, regeln: regeln)
        konto.offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                          geplant: { _ in 10 })
        let app = JournalExport(konten: [konto], zeitzone: zone, erstellt: zeit("2026-10-20T14:00:00"))
        // Der Weg der Erweiterung: Datei lesen, Buchungen nur mit Datum rücken (`Exportdatei.lade`).
        let erweiterung = try JournalExport.lese(try app.json()).mitTageslage().mitPositionenWieImExport()
        if erweiterung.konten[0].trades != trades { gerueckt += 1 }
        let inDerApp = ergebnis(app, zone, regeln)
        if inDerApp.contains(where: { $0.hasPrefix("Verstoß") }) { mitVerstoss += 1 }
        guard inDerApp != ergebnis(erweiterung, zone, regeln) else { continue }
        let fall = liste.map { "\($0.id) \($0.zeit) \($0.nurDatum ? "Datum" : "Uhrzeit") \($0.name) \($0.menge)" }
        abweichungen.append("Lauf \(lauf), \(zone.identifier): \(fall.joined(separator: "; "))")
    }
    #expect(abweichungen.isEmpty, "\(abweichungen.count) Fälle weichen ab, zum Beispiel \(abweichungen.prefix(2))")
    // Der Vergleich prüft etwas: Viele Dateien werden gerückt (224), und die meisten Fälle haben Verstöße (567).
    #expect(gerueckt > 100)
    #expect(mitVerstoss > 300)
}
