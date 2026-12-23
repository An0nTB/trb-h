import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

@Test func ideendateiKommtGenauZurueck() throws {
    let krypto = H.idee(id: "2026-12-28-TESTCOIN/EUR-1", symbol: "TESTCOIN/EUR", klasse: .krypto,
                        schluss: H.am(2026, 12, 29, 8, 30))
    var mitZiel2 = H.idee()
    mitZiel2.ziel2 = 1025
    let datei = Ideendatei(geschrieben: H.zeit(8, 31), ideen: [mitZiel2, krypto],
                           keinTrade: [KeinTrade(handelstag: H.handelstag, symbol: "TESTWERT",
                                                 grund: "Kein Niveau in Reichweite.", vermerkt: H.zeit(8, 31))])
    let daten = try datei.daten()
    let text = try H.text(daten)
    #expect(text.contains("TESTCOIN/EUR"))
    #expect(!text.contains("\\/"))
    #expect(try Ideendatei.lies(daten) == datei)
    #expect(Ideendatei.dateiname == "trading-buddy-handelsideen.json")
}

@Test func eineIdeeStehtMitTextKursenUndWeltzeitInDerDatei() throws {
    let json = try H.json(H.idee())
    let erwartet = #"{"angenommen":"2026-12-28T07:30:00Z","art":"ausbruch","ausloeser":"1005","#
        + #""bedingung":"steigtAuf","begruendung":"Ausbruch über das Vortageshoch.","#
        + #""gueltigBis":"2026-12-28T11:00:00Z","gueltigVon":"2026-12-28T08:00:00Z","handelstag":"2026-12-28","#
        + #""hinweis":"Einschätzungen von Claude sind keine Anlageberatung und können falsch sein.","#
        + #""horizont":"heute","id":"2026-12-28-TESTINDEX-1","klasse":"index","konfidenz":"mittel","#
        + #""richtung":"long","schluss":"2026-12-28T21:00:00Z","stop":"1000","symbol":"TESTINDEX","#
        + #""ueberTermin":false,"verfaelltWenn":"der Kurs unter 995 fällt","ziel1":"1015"}"#
    #expect(json == erwartet)
}

@Test func dateiOhneKeinTradeUndNeueresFormat() throws {
    let ohne = #"{"format":1,"geschrieben":"2026-12-28T07:31:00Z","ideen":[]}"#
    let datei = try Ideendatei.lies(Data(ohne.utf8))
    #expect(datei.keinTrade.isEmpty)
    #expect(datei.ideen.isEmpty)
    #expect(datei.geschrieben == H.zeit(8, 31))
    // Ein neueres Format wird nicht geraten, auch wenn die Felder zufällig passen.
    let neuer = #"{"format":2,"geschrieben":"2026-12-28T07:31:00Z","ideen":[],"mehr":true}"#
    #expect(throws: Ideendatei.Dateifehler.neueresFormat(2)) { try Ideendatei.lies(Data(neuer.utf8)) }
    #expect(Ideendatei.Dateifehler.neueresFormat(2).errorDescription
        == "Die Datei mit den Handelsideen hat das Format 2. Diese Fassung liest bis Format 1.")
}

@Test func dateiMitUnlesbarerIdeeIstEinLesefehlerStattEinesHalbenErgebnisses() throws {
    // Einzeilig geschrieben, damit die Probe nicht an den Leerzeichen der mehrzeiligen Fassung hängt.
    let gut = try H.json(Ideendatei(geschrieben: H.zeit(8, 31), ideen: [H.idee()]))
    #expect(gut.contains(#""stop":"1000""#))
    #expect(try Ideendatei.lies(Data(gut.utf8)).ideen == [H.idee()])
    let kaputt = gut.replacingOccurrences(of: #""stop":"1000""#, with: #""stop":"1.000,5""#)
    #expect(throws: DecodingError.self) { try Ideendatei.lies(Data(kaputt.utf8)) }
    #expect(throws: DecodingError.self) { try Ideendatei.lies(Data("{}".utf8)) }
}

@Test func vorschlagAusClaudesJsonWirdGelesenUndGeprueft() throws {
    // So kann ein Vorschlag ankommen: Kurse als Zahlen, Zeiten mit Zeitzone, ohne `ueberTermin`.
    let json = """
    {"symbol":"TESTINDEX","handelstag":"2026-12-28","richtung":"long","art":"ausbruch","bedingung":"steigtAuf",
     "ausloeser":1005,"gueltigVon":"2026-12-28T09:00:00+01:00","gueltigBis":"2026-12-28T12:00:00+01:00",
     "stop":1000.0,"ziel1":"1015","begruendung":"Ausbruch über das Vortageshoch.",
     "verfaelltWenn":"der Kurs unter 995 fällt","konfidenz":"mittel",
     "hinweis":"Einschätzungen von Claude sind keine Anlageberatung und können falsch sein."}
    """
    let vorschlag = try JSONDecoder().decode(Ideenvorschlag.self, from: Data(json.utf8))
    #expect(vorschlag == H.vorschlag())
    let ergebnis = Ideenpruefung.pruefe([vorschlag], bestand: [], vergebeneKennungen: [],
                                        marktbilder: ["TESTINDEX": H.bild()], jetzt: H.zeit(8, 30))
    #expect(ergebnis.abgelehnt.isEmpty)
    #expect(ergebnis.angenommen == [H.idee()])
    // Ohne Hinweis ist der Vorschlag lesbar, wird aber abgelehnt.
    let ohneHinweis = json.replacingOccurrences(
        of: #""hinweis":"Einschätzungen von Claude sind keine Anlageberatung und können falsch sein.""#,
        with: #""ueberTermin":true"#)
    let zweiter = try JSONDecoder().decode(Ideenvorschlag.self, from: Data(ohneHinweis.utf8))
    #expect(zweiter.ueberTermin)
    #expect(zweiter.hinweis.isEmpty)
    #expect(Ideenpruefung.pruefe([zweiter], bestand: [], vergebeneKennungen: [], marktbilder: ["TESTINDEX": H.bild()],
                                 jetzt: H.zeit(8, 30)).abgelehnt
        == [Ideenpruefung.Ablehnung(vorschlag: zweiter, gruende: [.pflichtsatzFehlt])])
    // Eine unbekannte Richtung oder eine Zeit ohne Zeitzone ist ein Lesefehler.
    for (alt, neu) in [(#""richtung":"long""#, #""richtung":"rauf""#), ("09:00:00+01:00", "09:00:00")] {
        let kaputt = json.replacingOccurrences(of: alt, with: neu)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Ideenvorschlag.self, from: Data(kaputt.utf8)) }
    }
}
