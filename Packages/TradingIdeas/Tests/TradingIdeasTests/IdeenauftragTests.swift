import Foundation
import Testing
import TradingCore
@testable import TradingIdeas

// Was ein Lauf an das Werkzeug `speichere_handelsideen` übergibt, und was beim Lesen daraus wird.

/// Die Felder von `H.vorschlag()`, so wie Claude sie schickt: Kurse auch als Zahl, Zeiten mit Abstand zur Weltzeit.
private let vorschlagFelder: [(name: String, wert: String)] = [
    ("symbol", #""TESTINDEX""#), ("handelstag", #""2026-12-28""#), ("richtung", #""long""#), ("art", #""ausbruch""#),
    ("bedingung", #""steigtAuf""#), ("ausloeser", "1005"), ("gueltigVon", #""2026-12-28T09:00:00+01:00""#),
    ("gueltigBis", #""2026-12-28T12:00:00+01:00""#), ("stop", "1000.0"), ("ziel1", #""1015""#),
    ("begruendung", #""Ausbruch über das Vortageshoch.""#), ("verfaelltWenn", #""der Kurs unter 995 fällt""#),
    ("konfidenz", #""mittel""#),
    ("hinweis", #""Einschätzungen von Claude sind keine Anlageberatung und können falsch sein.""#),
]

/// Ein Vorschlag als JSON-Objekt. `ohne` lässt ein Feld weg; `setze` tauscht den Wert eines Feldes (als JSON
/// geschrieben) oder hängt ein weiteres Feld an.
private func vorschlagJson(ohne: String? = nil, setze: [String: String] = [:]) -> String {
    let bekannt = Set(vorschlagFelder.map(\.name))
    var felder = vorschlagFelder.filter { $0.name != ohne }.map { (name: $0.name, wert: setze[$0.name] ?? $0.wert) }
    let weitere = setze.filter { !bekannt.contains($0.key) }.sorted { $0.key < $1.key }
    felder += weitere.map { (name: $0.key, wert: $0.value) }
    return "{" + felder.map { "\"\($0.name)\":\($0.wert)" }.joined(separator: ",") + "}"
}

private func lies(_ json: String) throws -> Ideenauftrag { try Ideenauftrag.lies(Data(json.utf8)) }

/// Lesefehler eines Auftrags mit einem guten Vorschlag und dahinter einem geänderten. Der gute muss bleiben.
private func fehlerAmZweiten(ohne: String? = nil, setze: [String: String] = [:]) throws -> [Ideenauftrag.Lesefehler] {
    let auftrag = try lies(#"{"ideen":["# + vorschlagJson() + "," + vorschlagJson(ohne: ohne, setze: setze) + "]}")
    #expect(auftrag.ideen == [.init(vorschlag: H.vorschlag())])
    return auftrag.lesefehler
}

private func amZweiten(_ meldung: String) -> [Ideenauftrag.Lesefehler] {
    [.init(liste: "ideen", nummer: 2, meldung: meldung)]
}

@Test func auftragMitAllenDreiListenWirdGelesen() throws {
    let ersatz = vorschlagJson(setze: ["ersetzt": #"" 2026-12-28-TESTINDEX-1 ""#, "kommentar": #""egal""#])
    let zweiter = vorschlagJson(setze: ["symbol": #""TESTWERT""#])
    let absage = #"{"symbol":"TESTCOIN/EUR","handelstag":"2026-12-28","grund":"Kein Niveau in Reichweite."}"#
    let streichen = #"[{"kennung":"2026-12-28-TESTINDEX-2","grund":"Die Lage ist anders."},{"kennung":"K-3"}]"#
    let json = #"{"ideen":["# + ersatz + "," + zweiter + #"],"keinTrade":["# + absage + #"],"streichen":"#
        + streichen + "}"
    let auftrag = try lies(json)
    // `ersetzt` steht im selben Objekt wie die Felder des Vorschlags; Felder, die es nicht gibt, stören nicht.
    #expect(auftrag.ideen == [.init(vorschlag: H.vorschlag(), ersetzt: "2026-12-28-TESTINDEX-1"),
                              .init(vorschlag: H.vorschlag(symbol: "TESTWERT"))])
    #expect(auftrag.keinTrade == [.init(symbol: "TESTCOIN/EUR", handelstag: H.handelstag,
                                        grund: "Kein Niveau in Reichweite.")])
    #expect(auftrag.streichen == [.init(kennung: "2026-12-28-TESTINDEX-2", grund: "Die Lage ist anders."),
                                  .init(kennung: "K-3")])
    #expect(auftrag.lesefehler.isEmpty)
    #expect(auftrag.unbekannteFelder.isEmpty)
    #expect(!auftrag.istLeer)
}

@Test func auftragOhneListenIstLeer() throws {
    #expect(try lies("{}") == Ideenauftrag())
    #expect(try lies("{}").istLeer)
    #expect(try lies(#"{"ideen":null,"keinTrade":[],"streichen":null}"#) == Ideenauftrag())
    // Ein leeres `ersetzt` heißt: neue Idee.
    for wert in [#""""#, #""  ""#, "null"] {
        let auftrag = try lies(#"{"ideen":["# + vorschlagJson(setze: ["ersetzt": wert]) + "]}")
        #expect(auftrag.ideen == [.init(vorschlag: H.vorschlag())])
        #expect(auftrag.lesefehler.isEmpty)
    }
    #expect(Ideenauftrag.ohneRand(" K-1\n") == "K-1")
    #expect(Ideenauftrag.ohneRand(" \n") == nil)
    // Kein Objekt ist kein Auftrag.
    #expect(throws: DecodingError.self) { try lies("[]") }
    #expect(throws: DecodingError.self) { try lies("7") }
    #expect(throws: DecodingError.self) { try lies("kein json") }
}

@Test func listeImAuftragDarfAlsTextMitJsonKommen() throws {
    // Manche Aufrufer verpacken verschachtelte Argumente als Text.
    func alsText(_ json: String) -> String { "\"" + json.replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    let streichen = try lies(#"{"streichen":"# + alsText(#"[{"kennung":"K-1","grund":"weg"}]"#) + "}")
    #expect(streichen.streichen == [.init(kennung: "K-1", grund: "weg")])
    #expect(streichen.lesefehler.isEmpty)
    let ideen = try lies(#"{"ideen":"# + alsText("[" + vorschlagJson() + #","kaputt"]"#) + "}")
    #expect(ideen.ideen == [.init(vorschlag: H.vorschlag())])
    #expect(ideen.lesefehler == [.init(liste: "ideen", nummer: 2, meldung: "Der Eintrag ist kein Objekt mit Feldern.")])
    // Text ohne Liste darin, ein Objekt, eine Zahl: Das ist keine Liste, und der Auftrag gilt nicht als leer.
    for wert in [#""alle""#, #""{}""#, #"{"kennung":"K-1"}"#, "5", "true"] {
        let auftrag = try lies(#"{"streichen":"# + wert + "}")
        #expect(auftrag.streichen.isEmpty)
        #expect(auftrag.lesefehler == [.init(liste: "streichen", nummer: 0, meldung: "„streichen“ ist keine Liste.")])
        #expect(!auftrag.istLeer)
    }
}

@Test func unlesbarerEintragImAuftragKostetNurSichSelbst() throws {
    let json = #"{"streichen":["K-0",{"kennung":"K-1"},{"grund":"ohne Kennung"},null,{"kennung":7},"#
        + #"{"kennung":"K-2","grund":"zuletzt"}],"keinTrade":[{"symbol":"TESTWERT","handelstag":"28.12.2026","#
        + #""grund":"x"},{"symbol":"TESTWERT","handelstag":"2026-12-28"}]}"#
    let auftrag = try lies(json)
    #expect(auftrag.streichen == [.init(kennung: "K-1"), .init(kennung: "K-2", grund: "zuletzt")])
    #expect(auftrag.keinTrade.isEmpty)
    // Die Nummer zählt die Stelle in der Liste ab 1, auch über unlesbare Einträge hinweg.
    #expect(auftrag.lesefehler == [
        .init(liste: "keinTrade", nummer: 1,
              meldung: "Das Feld „handelstag“ ist nicht lesbar. Kein Journaltag: 28.12.2026"),
        .init(liste: "keinTrade", nummer: 2, meldung: "Das Feld „grund“ fehlt."),
        .init(liste: "streichen", nummer: 1, meldung: "Der Eintrag ist kein Objekt mit Feldern."),
        .init(liste: "streichen", nummer: 3, meldung: "Das Feld „kennung“ fehlt."),
        .init(liste: "streichen", nummer: 4, meldung: "Der Eintrag ist leer."),
        .init(liste: "streichen", nummer: 5, meldung: "Das Feld „kennung“ hat nicht die erwartete Form."),
    ])
    #expect(!auftrag.istLeer)
    // Nur unlesbare Einträge: nichts zu tun, aber nicht leer.
    let nurKaputt = try lies(#"{"ideen":[5]}"#)
    #expect(nurKaputt.ideen.isEmpty)
    #expect(nurKaputt.lesefehler == [.init(liste: "ideen", nummer: 1, meldung: "Der Eintrag ist kein Objekt mit Feldern.")])
    #expect(!nurKaputt.istLeer)
}

@Test func lesefehlerAmVorschlagNenntDasFeld() throws {
    for feld in ["symbol", "handelstag", "richtung", "stop", "gueltigBis", "begruendung", "konfidenz"] {
        #expect(try fehlerAmZweiten(ohne: feld) == amZweiten("Das Feld „\(feld)“ fehlt."))
    }
    #expect(try fehlerAmZweiten(setze: ["gueltigVon": #""2026-12-28T09:00:00""#])
        == amZweiten("Das Feld „gueltigVon“ ist nicht lesbar. Keine Zeit mit Zeitzone: 2026-12-28T09:00:00"))
    #expect(try fehlerAmZweiten(setze: ["stop": #""1.000,5""#])
        == amZweiten("Das Feld „stop“ ist nicht lesbar. Kein Kurs: 1.000,5"))
    #expect(try fehlerAmZweiten(setze: ["stop": "true"]) == amZweiten("Das Feld „stop“ hat nicht die erwartete Form."))
    #expect(try fehlerAmZweiten(setze: ["stop": "null"]) == amZweiten("Das Feld „stop“ ist leer."))
    #expect(try fehlerAmZweiten(setze: ["handelstag": #""28.12.2026""#])
        == amZweiten("Das Feld „handelstag“ ist nicht lesbar. Kein Journaltag: 28.12.2026"))
    #expect(try fehlerAmZweiten(setze: ["ersetzt": "5"]) == amZweiten("Das Feld „ersetzt“ hat nicht die erwartete Form."))
}

@Test func lesefehlerAmVorschlagNenntDieErlaubtenWerte() throws {
    let erlaubt = ["richtung": "long, short", "art": "ausbruch, ruecklauf, umkehr, spanne",
                   "bedingung": "steigtAuf, faelltAuf", "konfidenz": "niedrig, mittel, hoch"]
    for (feld, werte) in erlaubt {
        let meldung = amZweiten("Das Feld „\(feld)“ kennt nur: \(werte).")
        // Ein unbekanntes Wort und eine Zahl statt des Worts ergeben denselben Satz.
        #expect(try fehlerAmZweiten(setze: [feld: #""rauf""#]) == meldung)
        #expect(try fehlerAmZweiten(setze: [feld: "5"]) == meldung)
    }
    // Ohne `hinweis` und `ueberTermin` bleibt der Vorschlag lesbar; die Prüfung lehnt ihn dann ab.
    let ohneHinweis = try lies(#"{"ideen":["# + vorschlagJson(ohne: "hinweis") + "]}")
    #expect(ohneHinweis.lesefehler.isEmpty)
    #expect(ohneHinweis.ideen.first?.vorschlag.hinweis == "")
}

@Test func unbekannteFelderImAuftragWerdenGenannt() throws {
    let auftrag = try lies(#"{"x":1,"ideeen":[],"streichen":[{"kennung":"K-1"}]}"#)
    #expect(auftrag.unbekannteFelder == ["ideeen", "x"])
    #expect(auftrag.streichen == [.init(kennung: "K-1")])
    #expect(auftrag.lesefehler.isEmpty)
    // Nur ein vertippter Listenname: Der Auftrag ist leer, und das Feld steht da.
    let vertippt = try lies(#"{"idee":{"symbol":"TESTINDEX"}}"#)
    #expect(vertippt.unbekannteFelder == ["idee"])
    #expect(vertippt.istLeer)
}
