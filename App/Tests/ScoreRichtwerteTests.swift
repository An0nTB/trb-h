import Foundation
import Testing
import TradingCore
import TradingStore
@testable import Trading_Buddy

/// Richtwerte des Scores (Doc 02 Nr. 78): Ablage in den Einstellungen, Anstoß des Exports und der Export für die
/// Erweiterung. Eigene Einstellungen je Test (`UserDefaults(suiteName:)`), Journal im Arbeitsspeicher; mit
/// `nebenwirkungen: false` bleiben die Einstellungen des Nutzers unberührt.
@Suite @MainActor struct ScoreRichtwerteTests {
    private typealias T = AppTestdaten

    private func eigene() -> Leistungsscore.Richtwerte {
        var werte = Leistungsscore.Richtwerte.standard
        werte.trefferquote = [.init(T.d("0.3"), 0), .init(T.d("0.5"), 50), .init(T.d("0.7"), 100)]
        return werte
    }

    @Test func ablageMerktNurGeaenderteWerte() throws {
        let name = "TradingBuddyTests.ScoreRichtwerte.\(UUID().uuidString)"
        let speicher = try #require(UserDefaults(suiteName: name))
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        #expect(ScoreRichtwerteAblage.lies(speicher) == .standard)

        ScoreRichtwerteAblage.sichere(eigene(), in: speicher)
        #expect(ScoreRichtwerteAblage.lies(speicher) == eigene())

        // Die Vorgabe steht nicht in den Einstellungen: Ändert der Kern sie später, gilt die neue sofort.
        ScoreRichtwerteAblage.sichere(.standard, in: speicher)
        #expect(speicher.object(forKey: ScoreRichtwerteAblage.schluessel) == nil)
        #expect(ScoreRichtwerteAblage.lies(speicher) == .standard)

        // Unbrauchbare Werte werden nicht gesichert, Unlesbares gilt als Vorgabe.
        var kaputt = eigene()
        kaputt.payoff = [.init(2, 0), .init(1, 100)]
        ScoreRichtwerteAblage.sichere(eigene(), in: speicher)
        ScoreRichtwerteAblage.sichere(kaputt, in: speicher)
        #expect(speicher.object(forKey: ScoreRichtwerteAblage.schluessel) == nil)
        speicher.set(Data("kaputt".utf8), forKey: ScoreRichtwerteAblage.schluessel)
        #expect(ScoreRichtwerteAblage.lies(speicher) == .standard)
    }

    @Test func aenderungStoesstDenExportAn() throws {
        let m = AppModell(journal: try Journal.imSpeicher(), nebenwirkungen: false)
        #expect(m.scoreRichtwerte == .standard)
        let vorher = m.exportAnstoesse
        m.scoreRichtwerte = eigene()
        #expect(m.exportAnstoesse == vorher + 1)
        // Derselbe Wert noch einmal ist keine Änderung.
        m.scoreRichtwerte = eigene()
        #expect(m.exportAnstoesse == vorher + 1)
        m.scoreRichtwerte = .standard
        #expect(m.exportAnstoesse == vorher + 2)
    }

    #if os(macOS)
    @Test func exportTraegtNurGeaenderteRichtwerte() throws {
        let journal = try Journal.imSpeicher()
        _ = try journal.importiereCSV(datei: Data(T.scalable.utf8), dateiname: "appt-score-export.csv",
                                      kontonummer: "DE0012345678", kontowaehrung: "EUR", zeitzone: T.berlin)
        let ohne = try ExportOrdner.export(journal, zeitzone: T.berlin)
        #expect(ohne.scoreRichtwerte == nil)
        let vorgabe = try ExportOrdner.export(journal, zeitzone: T.berlin, scoreRichtwerte: .standard)
        #expect(vorgabe.scoreRichtwerte == nil)

        let export = try ExportOrdner.export(journal, zeitzone: T.berlin, scoreRichtwerte: eigene())
        #expect(export.scoreRichtwerte == eigene())
        // Über die Datei wie im Betrieb: Die Erweiterung liest dieselben Werte.
        let gelesen = try JournalExport.lese(try export.json())
        #expect(gelesen.wirksameScoreRichtwerte == eigene())
    }
    #endif
}
