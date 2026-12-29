import Foundation
import GRDB
import Testing
import TradingCore
@testable import TradingStore

/// Siebte ChatGPT-Prüfung vom 28.12.2026, Befund HÜ1, Seite des Speichers: Migration v15 legt die Spalte
/// `ausfuehrung.bruchteil` an (Sekundenbruchteil in Nanosekunden, ohne Pflicht). Neue Importe füllen sie, das
/// Journal lädt zwei Käufe derselben Sekunde in der Reihenfolge der Börse. Alte Zeilen bleiben unberührt und laden
/// wie bisher; eine neue Datei mit denselben Vorgängen trägt den Bruchteil nach. Nur erfundene Daten, Zeiten in UTC.

private let folgeKopf =
    "\"txid\",\"ordertxid\",\"pair\",\"time\",\"type\",\"ordertype\",\"price\",\"cost\",\"fee\",\"vol\",\"margin\""

/// Eine Zeile des Kraken-Exports: ein Stück SOL gegen Euro, ohne Gebühr und ohne Margin.
private func folgeZeile(_ txid: String, _ zeit: String, _ typ: String, kurs: String) -> String {
    let felder = [txid, "O-" + txid, "SOL/EUR", zeit, typ, "limit", kurs, kurs, "0.00000", "1.00000000", "0.00000"]
    return felder.map { "\"" + $0 + "\"" }.joined(separator: ",")
}

private func folgeDatei(_ zeilen: [String]) -> Data {
    Data(([folgeKopf] + zeilen + [""]).joined(separator: "\n").utf8)
}

/// Kauf TZ um 09:00:00,1 zu 100, Kauf TA um 09:00:00,9 zu 101, Verkauf eines Stücks zu 105. Soll (FIFO): +5.
private let folgeDreiZeilen = [
    folgeZeile("TZ-TEST-0001", "2026-10-15 09:00:00.1000", "buy", kurs: "100.00000"),
    folgeZeile("TA-TEST-0002", "2026-10-15 09:00:00.9000", "buy", kurs: "101.00000"),
    folgeZeile("TS-TEST-0003", "2026-10-15 11:00:00.0000", "sell", kurs: "105.00000")]

private func folgeNetto(_ journal: Journal) throws -> [Decimal] {
    let konto = try #require(try journal.konten().first)
    return try journal.tradeBestand(konto: konto, zeitzone: TimeZone(secondsFromGMT: 0)!).trades.map(\.netProfit)
}

private func folgeBruchteile(_ journal: Journal) throws -> [String: Int?] {
    try journal.lies { db in
        let zeilen = try Row.fetchAll(db, sql: "SELECT vorgangId, bruchteil FROM ausfuehrung")
        return Dictionary(uniqueKeysWithValues: zeilen.map { ($0["vorgangId"] as String, $0["bruchteil"] as Int?) })
    }
}

/// War vor der Korrektur rot: Das Journal lieferte TA vor TZ (Kennung), der Verkauf nahm den Kauf zu 101: +4.
@Test func hue1JournalLaedtKaeufeDerselbenSekundeNachBoersenzeit() throws {
    let journal = try Journal.imSpeicher()
    let ergebnis = try journal.importiereCSV(datei: folgeDatei(folgeDreiZeilen), dateiname: "a.csv",
                                             kontonummer: "Krypto")
    #expect(ergebnis.status == .gespeichert)
    #expect(try journal.angewandteMigrationen().last == "v15 Reihenfolge in der Sekunde")
    let bruchteile = try folgeBruchteile(journal)
    #expect(bruchteile == ["TZ-TEST-0001": 100_000_000, "TA-TEST-0002": 900_000_000, "TS-TEST-0003": 0])
    let netto = try folgeNetto(journal)
    #expect(netto == [5], "Ergebnis: \(netto)")
    let konto = try #require(try journal.konten().first)
    let offen: [String] = Positionsbildung.bilde(try journal.kontobewegungen(konto: konto).ausfuehrungen).offen.map(\.id)
    #expect(offen == ["TA-TEST-0002"])
}

/// Ein Journal im Stand v14 mit drei Ausführungen: Die Migration ändert keine Zeile, die neue Spalte ist leer, und
/// das Journal rechnet wie zuvor (TA vor TZ, +4), bis eine Datei den Bruchteil nachträgt.
@Test func hue1JournalAusV14BehaeltAusfuehrungenUndRechnetWieBisher() throws {
    let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("V15-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: ordner) }
    let pfad = ordner.appendingPathComponent("journal.sqlite").path
    let alt = try DatabaseQueue(path: pfad)
    try Schema.migrator.migrate(alt, upTo: "v14 Kontoart und Regeln je Setup")
    try alt.write { db in
        let spalten = try db.columns(in: "ausfuehrung").map(\.name)
        #expect(!spalten.contains("bruchteil"))
        try db.execute(sql: """
            INSERT INTO konto (id, broker, kontonummer, kontoname, waehrung)
                VALUES (1, 'Kraken', 'Krypto', 'Krypto', 'EUR');
            INSERT INTO importlauf (id, kontoId, importer, importerVersion, dateiname, dateiHash, datei,
                                    art, stichtag, serverZeitzone, importiertAm)
                VALUES (1, 1, 'Kraken-CSV', '0.74.0', 'alt.csv', 'v14-test', X'00', 'transaktionen',
                        '2026-10-15 11:00:00.000', 'UTC', '2026-10-16 08:00:00.000');
            INSERT INTO ausfuehrung (kontoId, importlaufId, vorgangId, zeit, nurDatum, kennung, name, seite, menge,
                                     preis, betrag, gebuehr, steuer, waehrung, sparplan, rohzeile, produktart)
                VALUES (1, 1, 'TZ-TEST-0001', '2026-10-15 09:00:00.000', 0, 'SOL/EUR', 'SOL', 'buy', '1', '100',
                        '-100', '0', '0', 'EUR', 0, '["alt"]', 'krypto'),
                       (1, 1, 'TA-TEST-0002', '2026-10-15 09:00:00.000', 0, 'SOL/EUR', 'SOL', 'buy', '1', '101',
                        '-101', '0', '0', 'EUR', 0, '["alt"]', 'krypto'),
                       (1, 1, 'TS-TEST-0003', '2026-10-15 11:00:00.000', 0, 'SOL/EUR', 'SOL', 'sell', '1', '105',
                        '105', '0', '0', 'EUR', 0, '["alt"]', 'krypto');
            """)
    }
    try alt.close()

    let journal = try Journal(pfad: pfad, zeitzone: TimeZone(secondsFromGMT: 0)!)
    #expect(try journal.angewandteMigrationen().last == "v15 Reihenfolge in der Sekunde")
    let bruchteile = try folgeBruchteile(journal)
    #expect(bruchteile == ["TZ-TEST-0001": nil, "TA-TEST-0002": nil, "TS-TEST-0003": nil])
    let konto = try #require(try journal.konten().first)
    let geladen = try journal.kontobewegungen(konto: konto).ausfuehrungen
    #expect(geladen.map(\.id) == ["TA-TEST-0002", "TZ-TEST-0001", "TS-TEST-0003"])
    #expect(geladen.map(\.preis) == [101, 100, 105])
    #expect(geladen.allSatisfy { $0.bruchteil == 0 && $0.rohzeile == ["alt"] })
    #expect(try folgeNetto(journal) == [4])

    // Eine Datei von heute mit denselben Vorgängen: nichts Neues, keine Abweichung, der Bruchteil wird nachgetragen.
    let ergebnis = try journal.importiereCSV(datei: folgeDatei(folgeDreiZeilen), dateiname: "neu.csv",
                                             kontonummer: "Krypto")
    #expect(ergebnis.status == .gespeichert)
    #expect(ergebnis.csv.ausfuehrungenNeu == 0 && ergebnis.csv.ausfuehrungenBekannt == 3)
    let danach = try folgeBruchteile(journal)
    #expect(danach == ["TZ-TEST-0001": 100_000_000, "TA-TEST-0002": 900_000_000, "TS-TEST-0003": 0])
    let netto = try folgeNetto(journal)
    #expect(netto == [5], "Ergebnis: \(netto)")
    // Die Rohzeile des ersten Imports bleibt, wie sie war.
    #expect(try journal.kontobewegungen(konto: konto).ausfuehrungen.allSatisfy { $0.rohzeile == ["alt"] })
}

/// Der Bruchteil ordnet nur: Nennt eine spätere Datei einen anderen, ist das keine Abweichung, und der gespeicherte
/// bleibt. Ein anderer Kurs bleibt eine Abweichung und bricht den Import ab.
@Test func hue1AndererBruchteilIstKeineAbweichungAndererKursSchon() throws {
    let journal = try Journal.imSpeicher()
    try journal.importiereCSV(datei: folgeDatei(folgeDreiZeilen), dateiname: "a.csv", kontonummer: "Krypto")
    let andereBruchteile = [
        folgeZeile("TZ-TEST-0001", "2026-10-15 09:00:00.7000", "buy", kurs: "100.00000"),
        folgeZeile("TA-TEST-0002", "2026-10-15 09:00:00.2000", "buy", kurs: "101.00000"),
        folgeZeile("TS-TEST-0003", "2026-10-15 11:00:00.5000", "sell", kurs: "105.00000")]
    let zweiter = try journal.importiereCSV(datei: folgeDatei(andereBruchteile), dateiname: "b.csv",
                                            kontonummer: "Krypto")
    #expect(zweiter.status == .gespeichert && zweiter.csv.ausfuehrungenBekannt == 3)
    let bruchteile = try folgeBruchteile(journal)
    // Der Verkauf trug 0 („nicht genannt“) und bekommt den Wert der neuen Datei; die Käufe behalten ihren.
    #expect(bruchteile == ["TZ-TEST-0001": 100_000_000, "TA-TEST-0002": 900_000_000, "TS-TEST-0003": 500_000_000])
    #expect(try folgeNetto(journal) == [5])

    let andererKurs = [folgeZeile("TZ-TEST-0001", "2026-10-15 09:00:00.1000", "buy", kurs: "99.00000")]
    #expect(throws: SpeicherFehler.abweichenderDatensatz(tickets: ["TZ-TEST-0001"])) {
        try journal.importiereCSV(datei: folgeDatei(andererKurs), dateiname: "c.csv", kontonummer: "Krypto")
    }
}
