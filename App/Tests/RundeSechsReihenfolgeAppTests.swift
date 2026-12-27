import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Sechste ChatGPT-Prüfung vom 27.12.2026, Paket 2 (G8): „Letzte Trades“ auf der Übersicht und die Trades hinter
/// einer Auswahl stehen in der Schlussfolge des Kerns, neueste zuerst. Erfundene Depot-Datei im Journal im Speicher.
@MainActor @Suite struct RundeSechsReihenfolgeAppTests {
    private typealias T = AppTestdaten

    private static let kopf =
        "date;time;status;reference;description;assetType;type;isin;shares;price;amount;fee;tax;currency"

    /// Eine Zeile der Depot-Datei für Wert `n`: Kauf oder Verkauf von einem Stück.
    private static func zeile(_ tag: String, _ uhrzeit: String, ref: String, wert n: Int, kauf: Bool,
                              zu preis: Int) -> String {
        let art = kauf ? "Buy" : "Sell", betrag = kauf ? "-\(preis),00" : "\(preis),00"
        return "\(tag);\(uhrzeit);Executed;\(ref);Testwert \(n);Security;\(art);DE000TEST09\(n);1;\(preis),00;"
            + "\(betrag);0,00;0,00;EUR"
    }

    /// Sechs Werte, je ein Stück zu 100 am 13.10. gekauft. Verkäufe am 15.10.: Wert 1 nur mit Datum zu 110, Wert 2
    /// um 02:00 UTC zu 90, die Werte 3 bis 6 um 08:00, 09:00, 10:00 und 11:00 UTC zu 100.
    private static let zeilen: [String] = {
        var zeilen = (1...6).map { zeile("2026-10-13", "12:00:00", ref: "APPT920\($0)", wert: $0, kauf: true, zu: 100) }
        zeilen.append(zeile("2026-10-15", "00:00:00", ref: "APPT9301", wert: 1, kauf: false, zu: 110))
        zeilen.append(zeile("2026-10-15", "02:00:00", ref: "APPT9302", wert: 2, kauf: false, zu: 90))
        for (n, stunde) in [(3, "08"), (4, "09"), (5, "10"), (6, "11")] {
            zeilen.append(zeile("2026-10-15", "\(stunde):00:00", ref: "APPT930\(n)", wert: n, kauf: false, zu: 100))
        }
        return zeilen
    }()

    private func modell(zone: TimeZone) throws -> AppModell {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false, testZeitzone: zone)
        let csv = ([Self.kopf] + Self.zeilen + [""]).joined(separator: "\n")
        _ = try m.importiereCSV(daten: Data(csv.utf8), dateiname: "appt-runde6-reihenfolge.csv",
                                kontonummer: "TEST-DEPOT-0000", kontoname: "Depot", waehrung: "EUR", zeitzone: T.utc)
        return m
    }

    /// In UTC−7 steht der Verkauf nur mit Datum am Tagesbeginn des Nutzers (07:00 UTC), nach dem Verkauf um 02:00
    /// UTC. Unter den letzten fünf steht er an fünfter Stelle mit +10; vorher stand dort der Verkauf von 02:00 mit −10.
    @Test func letzteTradesFolgenDemKalenderDesNutzers() throws {
        let phoenix = try #require(TimeZone(identifier: "America/Phoenix"))
        let m = try modell(zone: phoenix)
        let letzte = Array(m.tradesNeuesteZuerst.prefix(5))
        #expect(letzte.map(\.id) == ["APPT9306", "APPT9305", "APPT9304", "APPT9303", "APPT9301"])
        #expect(letzte.last?.netProfit == 10)
        #expect(m.tradesNeuesteZuerst.map(\.id) == Trade.neuesteZuerst(m.trades, zeitzone: phoenix).map(\.id))
        #expect(m.fehler == nil)
    }

    /// Kontrolle in UTC: Der Verkauf nur mit Datum steht um 00:00 vor dem von 02:00 und fällt aus den letzten fünf.
    @Test func letzteTradesInUTCKontrolle() throws {
        let m = try modell(zone: T.utc)
        let letzte = Array(m.tradesNeuesteZuerst.prefix(5))
        #expect(letzte.map(\.id) == ["APPT9306", "APPT9305", "APPT9304", "APPT9303", "APPT9302"])
        #expect(m.fehler == nil)
    }
}
