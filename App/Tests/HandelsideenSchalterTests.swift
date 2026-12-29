import Foundation
import Testing
@testable import Trading_Buddy

/// Vorgabe des Schalters „Handelsideen“ (Doc 02 Nr. 130): ab Werk aus; eine eigene Wahl und eine Werteliste aus
/// 0.4.2 oder früher, als die Vorgabe noch „an“ war, bleiben erhalten.
@Suite("Handelsideen: Schalter")
@MainActor
struct HandelsideenSchalterTests {
    /// Eigene Einstellungen je Test, danach wieder entfernt.
    private func mitSpeicher(_ pruefung: (UserDefaults) -> Void) {
        let name = "HandelsideenSchalterTests-\(UUID().uuidString)"
        let speicher = UserDefaults(suiteName: name)!
        defer { speicher.removePersistentDomain(forName: name) }
        pruefung(speicher)
    }

    @Test("Neue Installation: aus, bis der Nutzer einschaltet; die Wahl überlebt den Neustart")
    func abWerkAus() {
        mitSpeicher { speicher in
            let dienst = Handelsideendienst(speicher: speicher)
            #expect(!dienst.eingeschaltet)
            dienst.setzeEingeschaltet(true)
            #expect(Handelsideendienst(speicher: speicher).eingeschaltet)
        }
    }

    @Test("Update mit Werteliste ohne eigene Wahl: bleibt an")
    func bestandMitWertelisteBleibtAn() {
        mitSpeicher { speicher in
            Handelsideendienst(speicher: speicher).setzeWerte([Marktbildbau.vorschlag("DE40")])
            #expect(speicher.object(forKey: Handelsideendienst.schluesselAn) == nil)
            #expect(Handelsideendienst(speicher: speicher).eingeschaltet)
        }
    }

    @Test("Ausgeschaltet bleibt aus, auch mit Werteliste")
    func eigeneWahlGehtVor() {
        mitSpeicher { speicher in
            let dienst = Handelsideendienst(speicher: speicher)
            dienst.setzeWerte([Marktbildbau.vorschlag("DE40")])
            dienst.setzeEingeschaltet(false)
            #expect(!Handelsideendienst(speicher: speicher).eingeschaltet)
        }
    }
}
