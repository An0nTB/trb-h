import Foundation
import Testing
import TradingCore
@testable import TradingStore

/// Sparplan-Ausführungen und Gutschriften sind keine Einstiege (Doc 02 Nr. 88, 23.12.2026), hier im Speicher: Das
/// Merkmal „Ertrag“ hat keine Spalte und kommt beim Laden aus der Gutschrift neben dem Kauf.
/// CSV-Testdateien aus den TradingCore-Tests (synthetisch, nicht kopiert, nur gelesen).
private func text(_ pfad: String) throws -> String {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("TradingCore/Tests/TradingCoreTests/Fixtures/\(pfad).csv")
    return try String(contentsOf: url, encoding: .utf8)
}

@Test func nr88ErtraegeTragenDasMerkmalNachDemLaden() throws {
    let journal = try Journal.imSpeicher()
    let bericht = try text("Krypto/Coinbase/coinbase_v4")
    try journal.importiereCSV(datei: Data(bericht.utf8), dateiname: "coinbase_v4.csv", kontonummer: "Depot")
    let konto = try #require(try journal.konten().first)
    let gespeichert = try journal.kontobewegungen(konto: konto)
    // Staking Income, Rewards Income und Learning Reward: Käufe zum Marktwert, kein Einstieg.
    #expect(gespeichert.ausfuehrungen.filter(\.ertrag).map { String($0.id.suffix(7)) }
            == ["0000008", "0000009", "0000010"])
    #expect(gespeichert.ausfuehrungen.filter(\.automatisch).count == 3)
    // Was der Speicher liefert, ist auch im Merkmal das, was der Importer gelesen hat.
    let original = try CoinbaseCSV.lies(bericht)
    #expect(gespeichert.ausfuehrungen.sorted { $0.id < $1.id }.map(\.ertrag)
            == original.ausfuehrungen.sorted { $0.id < $1.id }.map(\.ertrag))
}

@Test func nr88ErtragBleibtAmGeschlossenenTradeKeinEinstieg() throws {
    // Learning Reward am 13.03.2026 (20 GRT), am 14.03. verkauft. Die App liest geschlossene Trades über
    // `tradeBestand`: Auch dort trägt der Kauf das Merkmal, sonst zählte die Gutschrift nach dem Verkauf wieder als
    // Einstieg, solange offen aber nicht.
    let verkauf = "syn000000000000000000016,2026-03-14 10:00:00 UTC,Sell,GRT,-20,EUR,€0.20,-€4.00,-€4.00,€0.00,"
        + "Sold 20 GRT for €4.00 EUR"
    var bericht = try text("Krypto/Coinbase/coinbase_v4")
    if !bericht.hasSuffix("\n") { bericht += "\n" }
    let journal = try Journal.imSpeicher()
    try journal.importiereCSV(datei: Data((bericht + verkauf + "\n").utf8), dateiname: "coinbase.csv",
                              kontonummer: "Depot")
    let konto = try #require(try journal.konten().first)
    let utc = try #require(TimeZone(secondsFromGMT: 0))
    let trades = try journal.tradeBestand(konto: konto, zeitzone: utc).trades
    let grt = try #require(trades.first { $0.id.hasSuffix("0000016") })
    #expect(grt.lose?.map(\.automatisch) == [true])
    // Der Tag der Gutschrift (13.03.) ist kein Handelstag. Der Tag des Verkaufs hat einen Tagesstand ohne Einstieg.
    let staende = Regelpruefung.tagesstaende([grt], regeln: Handelsregeln(maxTradesJeTag: 1), zeitzone: utc)
    #expect(staende.map(\.trades) == [0])
    #expect(staende.map(\.ohneEinstieg) == [0])
    // Derselbe Trade wie aus den Kontobewegungen, aus denen die App die offenen Käufe bildet.
    let bewegungen = try journal.kontobewegungen(konto: konto)
    let bildung = Positionsbildung.bilde(bewegungen.ausfuehrungen, kapitalmassnahmen: bewegungen.kapitalmassnahmen)
    let derselbe = try #require(bildung.trades.first { $0.id == grt.id })
    #expect(derselbe.lose == grt.lose)
}

@Test func nr88ErneuterImportEinesErtragsIstBekannt() throws {
    let journal = try Journal.imSpeicher()
    let bericht = try text("Krypto/Coinbase/coinbase_v4")
    try journal.importiereCSV(datei: Data(bericht.utf8), dateiname: "erster.csv", kontonummer: "Depot")
    // Derselbe Bericht noch einmal gezogen: eine andere Datei mit denselben Vorgängen. Der gespeicherte Kauf trägt
    // kein Merkmal „Ertrag“, der neu gelesene schon; das ist keine Abweichung.
    let zweiter = bericht.replacingOccurrences(of: "User,SYNTHETISCH,0000", with: "User,SYNTHETISCH,0001")
    #expect(zweiter != bericht)
    let ergebnis = try journal.importiereCSV(datei: Data(zweiter.utf8), dateiname: "zweiter.csv", kontonummer: "Depot")
    #expect(ergebnis.status == .gespeichert)
    #expect(ergebnis.csv.ausfuehrungenNeu == 0)
    #expect(ergebnis.csv.ausfuehrungenBekannt == 11)
}

@Test func nr88SparplanAusDemSpeicherIstKeinEinstieg() throws {
    // Trade Republic: eine Sparplan-Ausführung (tr-0006) neben zwei eigenen Käufen. Offen sind Bitcoin und der Fonds.
    let journal = try Journal.imSpeicher()
    try journal.importiereCSV(datei: Data(try text("R2/trade_republic_2026_komma").utf8), dateiname: "tr.csv",
                              kontonummer: "Depot")
    let konto = try #require(try journal.konten().first)
    let bewegungen = try journal.kontobewegungen(konto: konto)
    #expect(bewegungen.ausfuehrungen.filter(\.automatisch).map(\.id) == ["tr-0006"])
    let bildung = Positionsbildung.bilde(bewegungen.ausfuehrungen, kapitalmassnahmen: bewegungen.kapitalmassnahmen)
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in nil })
    #expect(offen.map(\.id) == ["tr-0005", "tr-0006"])
    #expect(offen.map(\.automatisch) == [nil, true])
}
