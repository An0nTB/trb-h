import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Fünfte ChatGPT-Prüfung vom 24.12.2026 (main d60af74): Texte der Erweiterung (F13 bis F16). Die Zahlen stimmten in
/// allen vier Befunden; falsch war, was der Text daneben behauptet. Jeder Test rechnet den Fall des Berichts nach,
/// Kontrollen zeigen den Fall daneben. Nur erfundene Daten.

private let utc = TimeZone(identifier: "UTC")!
private let erstellt = ISO8601DateFormatter().date(from: "2026-12-01T20:00:00Z")!
private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private func zahl(_ text: String) -> Decimal { Decimal(string: text)! }

private func trade(_ id: String, _ auf: String, _ zu: String, _ ergebnis: Decimal, waehrung: String? = nil) -> Trade {
    Trade(id: id, symbol: waehrung == nil ? "BTC/EUR" : "ETH/\(waehrung!)", side: .buy, lots: 1,
          openTime: zeit("2026-10-15T\(auf):00"), closeTime: zeit("2026-10-15T\(zu):00"), openPrice: 2000,
          closePrice: 2000 + ergebnis, profit: ergebnis, produktart: .krypto, waehrung: waehrung)
}

/// EUR-Konto mit einem Kurs von 1,25 USD je EUR am 15.10.2026.
private func datei(_ trades: [Trade], regeln: Handelsregeln? = nil, journal: [String: Journalangaben] = [:],
                   karten: [String] = []) throws -> JournalExport {
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: trades, journal: journal, regeln: regeln)
    let kurse = [JournalExport.Tageskurse(tag: try #require(Journaltag("2026-10-15")), kurse: ["USD": zahl("1.25")])]
    return JournalExport(konten: [konto], zeitzone: utc, erstellt: erstellt, referenzkurse: kurse,
                         playbook: karten.map { JournalExport.Playbookkarte(name: $0) })
}

private func oktober(_ export: JournalExport, waehrung: String? = nil) throws -> Anfrage {
    var argumente = ["monat": "2026-10"]
    argumente["waehrung"] = waehrung
    return try Anfrage.lies(argumente, export: export)
}

// MARK: F13 Der einzige Verstoß liegt außerhalb der Antwort

private func f13Datei() throws -> JournalExport {
    try datei([trade("TEST-BTC", "10:00", "11:00", 10), trade("TEST-ETH", "12:00", "13:00", 5, waehrung: "USD")],
              journal: ["TEST-ETH": Journalangaben(regeltreue: false)])
}

/// Keine Grenzen am Konto. ETH/USD ist im Journal als nicht regeltreu markiert, die Antwort in EUR zeigt nur BTC.
/// Sie nennt, dass ein weiterer Trade des Kontos einen Verstoß trägt (V3).
@Test func r5F13AntwortNenntDenVerstossAusserhalb() throws {
    let text = Ausgabe.auswertung(try oktober(try f13Datei(), waehrung: "EUR"))
    // Ohne Grenzen am Konto kann der Verstoß nur die Markierung im Journal sein; der Satz nennt sie.
    #expect(text.contains("Im Zeitraum tragen weitere Trades des Kontos einen Verstoß, die diese Antwort nicht zeigt: 1 "
        + "(Im Journal „nicht regeltreu“)."))
    // Der Abschnitt steht da und urteilt nur über den gezeigten Trade; „keine Regeln“ allein wäre zu wenig.
    #expect(text.contains("## Eigene Handelsregeln"))
    #expect(text.contains("Regeln: keine Grenzen eingetragen."))
    #expect(text.contains("Kein Verstoß an den 1 Trades dieser Antwort."))
    #expect(!text.contains("- Handelsregeln: keine in der App eingetragen."))
}

/// Kontrolle: Ohne die Markierung im Journal gibt es weder Regeln noch Verstöße, innen wie außen. Der Abschnitt
/// fehlt, und die Datenlage sagt, dass keine Regeln eingetragen sind.
@Test func r5F13OhneVerstossAusserhalbBleibtDerAbschnittWeg() throws {
    let export = try datei([trade("TEST-BTC", "10:00", "11:00", 10), trade("TEST-ETH", "12:00", "13:00", 5, waehrung: "USD")])
    let text = Ausgabe.auswertung(try oktober(export, waehrung: "EUR"))
    #expect(!text.contains("## Eigene Handelsregeln"))
    #expect(!text.contains("weitere Trades des Kontos"))
    #expect(text.contains("- Handelsregeln: keine in der App eingetragen."))
}

/// Über das ganze Konto steht der Verstoß in der Tabelle der Regeln.
@Test func r5F13GanzesKontoKontrolle() throws {
    let text = Ausgabe.auswertung(try oktober(try f13Datei()))
    #expect(text.contains("## Eigene Handelsregeln"))
    #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 2"))
}

// MARK: F14 Nur Firmenregeln: kein „Kein Verstoß“ über dem Firmenverstoß

/// 30 Trades ETH/USD mit je −4,20 USD (−3,36 EUR) im Abstand von zwei Minuten: nach 29 Trades −97,44 EUR, nach 30
/// −100,80 EUR.
private func f14Trades() -> [Trade] {
    let start = zeit("2026-10-15T09:00:00")
    return (0..<30).map { i in
        Trade(id: "TEST-\(String(format: "%02d", i))", symbol: "ETH/USD", side: .buy, lots: 1,
              openTime: start.addingTimeInterval(Double(i) * 120),
              closeTime: start.addingTimeInterval(Double(i) * 120 + 60),
              openPrice: 2000, closePrice: zahl("1995.8"), profit: zahl("-4.2"), produktart: .krypto, waehrung: "USD")
    }
}

private let f14Firma = PropFirmRegeln(name: "Beispiel-Firma", startkapital: 10000, zeitzone: "UTC", maxTagesverlust: 100)

/// Firmen-Tagesgrenze 100 EUR, sonst keine Regel. Der 30. Trade reißt die Grenze. Der Abschnitt nennt als einzige
/// Regel die der Firma: Er darf nicht „Kein Verstoß an den 30 Trades“ sagen und zwei Zeilen später den Firmenverstoß
/// nennen. Das Urteil nimmt die Regeln der Firma aus und sagt das, ohne eigene Grenzen zu behaupten.
@Test func r5F14KeinWiderspruchBeiNurFirmenregel() throws {
    let export = try datei(f14Trades(), regeln: Handelsregeln(propFirm: f14Firma))
    let text = Ausgabe.auswertung(try oktober(export, waehrung: "USD"))
    #expect(text.contains("Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1."))
    #expect(!text.contains("Kein Verstoß an den 30 Trades dieser Antwort."))
    #expect(text.contains("Ohne die Regeln der Prop-Firm: kein Verstoß an den 30 Trades dieser Antwort."))
    #expect(!text.contains("Eigene Regeln ohne die der Prop-Firm"))
    // Über das ganze Konto (umgerechnet in EUR) derselbe Verstoß und derselbe Zuschnitt des Urteils.
    let ganz = Ausgabe.auswertung(try oktober(export))
    #expect(ganz.contains("Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1."))
    #expect(!ganz.contains("Kein Verstoß im Zeitraum"))
    #expect(ganz.contains("Ohne die Regeln der Prop-Firm: kein Verstoß im Zeitraum (30 Trades geprüft)."))
}

/// Dazu eine eigene Grenze von 29 Trades je Tag: Der 30. Trade verletzt beide Regeln. Die Tabelle zählt den
/// Verstoß gegen die eigene Grenze und sagt, dass die der Firma in ihr nicht mitzählen.
@Test func r5F14TabelleSagtDassDieFirmenregelNichtMitzaehlt() throws {
    let export = try datei(f14Trades(), regeln: Handelsregeln(maxTradesJeTag: 29, propFirm: f14Firma))
    let text = Ausgabe.auswertung(try oktober(export))
    #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 30"))
    #expect(text.contains("Die Regeln der Prop-Firm zählen in dieser Tabelle und in „Ohne Verstoß“ nicht mit; zu "
        + "ihnen steht unten eine eigene Zeile."))
    #expect(text.contains("Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1."))
}

/// Kontrolle ohne Firmenregel: Das Urteil bleibt der kurze Satz, und der Hinweis auf die Firma fehlt.
@Test func r5F14OhneFirmenregelBleibtDerSatzKontrolle() throws {
    let ohne = Ausgabe.auswertung(try oktober(try datei(f14Trades(), regeln: Handelsregeln(maxTradesJeTag: 30))))
    #expect(ohne.contains("Kein Verstoß im Zeitraum (30 Trades geprüft)."))
    let mit = Ausgabe.auswertung(try oktober(try datei(f14Trades(), regeln: Handelsregeln(maxTradesJeTag: 29))))
    #expect(mit.contains("Trades mit mindestens einem Verstoß: 1 von 30"))
    #expect(!ohne.contains("Prop-Firm") && !mit.contains("Prop-Firm"))
}

// MARK: F15 Zwei Leerzeichen im Kartennamen

/// Karte „ohne  Angabe“ mit zwei Leerzeichen an A (+10), B ohne Setup (−5). Die Antwort kürzt Leerräume; die beiden
/// Zeilen dürfen danach nicht denselben Namen tragen (V2).
@Test func r5F15GekuerzteLeerraeumeGebenKeinenDoppeltenNamen() throws {
    let export = try datei([trade("TEST-A", "09:00", "10:00", 10), trade("TEST-B", "11:00", "12:00", -5)],
                           journal: ["TEST-A": Journalangaben(setup: "ohne  Angabe")], karten: ["ohne  Angabe"])
    let text = Ausgabe.aufschluesselung(try oktober(export), nach: .journal(.setup))
    let namen = text.split(separator: "\n").filter { $0.hasPrefix("| ") && !$0.hasPrefix("| ---") }
        .map { $0.split(separator: "|")[0].trimmingCharacters(in: .whitespaces) }
    #expect(namen.count == 3)
    #expect(Set(namen).count == namen.count)
    #expect(namen == ["Setup", "„ohne Angabe“", "ohne Angabe"])
}

/// Namen der Zeilen einer Tabelle (erste Spalte), ohne die Trennzeile.
private func zeilennamen(_ text: String) -> [String] {
    text.split(separator: "\n").filter { $0.hasPrefix("| ") && !$0.hasPrefix("| ---") }
        .map { $0.split(separator: "|")[0].trimmingCharacters(in: .whitespaces) }
}

/// Zwei Setups, die sich nur in Leerzeichen unterscheiden, sind in der App zwei Gruppen: „A  B“ (+10) im Oktober,
/// „A B“ (−5) im Oktober und (+7) im November. Gekürzt hießen beide „A B“. Wer gekürzt heißt wie in der App,
/// behält den Namen; der andere trägt „(2)“ und steht dahinter, und ein Satz nennt ihn und erklärt die Nummer.
@Test func r5F15ZweiSetupsDieGekuerztGleichHeissenTragenEineNummer() throws {
    let november = Trade(id: "TEST-C", symbol: "BTC/EUR", side: .buy, lots: 1, openTime: zeit("2026-11-16T09:00:00"),
                         closeTime: zeit("2026-11-16T10:00:00"), openPrice: 2000, closePrice: 2007, profit: 7,
                         produktart: .krypto)
    let export = try datei([trade("TEST-A", "09:00", "10:00", 10), trade("TEST-B", "11:00", "12:00", -5), november],
                           journal: ["TEST-A": Journalangaben(setup: "A  B"), "TEST-B": Journalangaben(setup: "A B"),
                                     "TEST-C": Journalangaben(setup: "A B")])
    let text = Ausgabe.aufschluesselung(try oktober(export), nach: .journal(.setup))
    #expect(zeilennamen(text) == ["Setup", "A B", "A B (2)"])
    #expect(text.contains("| A B (2) | 1 | 10,00 |"))
    #expect(text.contains("| A B | 1 | -5,00 |"))
    #expect(text.contains("Die Nummer bei „A B (2)“ hat die Erweiterung angehängt: Ohne sie hieße das Setup in der "
        + "Tabelle wie ein anderes. Was beide unterscheidet (Leerraum, ein senkrechter Strich oder Text hinter dem "
        + "40. Zeichen), zeigt die Tabelle nicht; in der App stehen sie getrennt."))
    // Dieselben Namen in der Auswertung des Monats.
    let auswertung = Ausgabe.auswertung(try oktober(export))
    #expect(auswertung.contains("| A B (2) | 1 | 10,00 |") && auswertung.contains("| A B | 1 | -5,00 |"))
    // Im November handelt nur „A B“. Es heißt wie im Oktober, und ohne Nummer in der Tabelle fehlt der Satz.
    let spaeter = Ausgabe.aufschluesselung(try Anfrage.lies(["monat": "2026-11"], export: export), nach: .journal(.setup))
    #expect(zeilennamen(spaeter) == ["Setup", "A B"])
    #expect(spaeter.contains("| A B | 1 | 7,00 |"))
    #expect(!spaeter.contains("hat die Erweiterung angehängt"))
}

/// Zwei lange Namen mit denselben ersten 40 Zeichen: gekürzt gleich, also trägt der zweite die Nummer. Ein drittes
/// Setup heißt schon wie der nummerierte Name; die Nummer zählt dann weiter.
@Test func r5F15LangeNamenUndVergebeneNummern() throws {
    let anfang = String(repeating: "x", count: 40)
    let anzeige = Setupanzeige(Setupnamen(journal: [anfang + "1", anfang + "2", "D x", "D x (2)", "D  x",
                                                    " ohne  Angabe"]))
    #expect(anzeige.name(anfang + "1") == anfang + "…")
    #expect(anzeige.name(anfang + "2") == anfang + "… (2)")
    #expect(anzeige.name("D x") == "D x")
    #expect(anzeige.name("D x (2)") == "D x (2)")
    #expect(anzeige.name("D  x") == "D x (3)")
    #expect(anzeige.name("ohne  Angabe") == "„ohne Angabe“")
    #expect(anzeige.name(nil) == "ohne Angabe")
    #expect(anzeige.namen.count == 6)
    #expect(Set(anzeige.namen.values).count == anzeige.namen.count)
    #expect(anzeige.nummeriert == [anfang + "… (2)", "D x (3)"])
    #expect(anzeige.hinweis(["D x", "ohne Angabe"]) == nil)
    // Der Satz nennt nur den Namen mit angehängter Nummer, nicht das Setup, das von sich aus „D x (2)“ heißt.
    #expect(anzeige.hinweis(["D x (2)", "D x (3)"])?.hasPrefix("Die Nummer bei „D x (3)“ hat die Erweiterung") == true)
    // Ein Tabellenzeichen im Namen bricht die Zeile nicht: Es steht als „/“ da und trennt sich von „A/B“.
    let strich = Setupanzeige(Setupnamen(journal: ["A|B", "A/B"]))
    #expect(strich.name("A/B") == "A/B")
    #expect(strich.name("A|B") == "A/B (2)")
}

/// Die Tabelle „Stärken und Schwächen“ der Tiefenanalyse nennt Setups wie die Aufteilung: je zehn Trades „A B“
/// (+10) und „A  B“ (−10) am selben Tag zur selben Stunde. Nur die beiden Setups haben ein Netto ungleich 0.
@Test func r5F15TiefenanalyseNenntSetupsWieDieAufteilung() throws {
    let start = zeit("2026-10-15T09:00:00")
    var journal: [String: Journalangaben] = [:]
    let trades = (0..<20).map { i -> Trade in
        let id = "TEST-\(String(format: "%02d", i))"
        let gewinn = i < 10
        journal[id] = Journalangaben(setup: gewinn ? "A B" : "A  B")
        return Trade(id: id, symbol: "BTC/EUR", side: .buy, lots: 1, openTime: start.addingTimeInterval(Double(i) * 60),
                     closeTime: start.addingTimeInterval(Double(i) * 60 + 30), openPrice: 2000,
                     closePrice: gewinn ? 2010 : 1990, profit: gewinn ? 10 : -10, produktart: .krypto)
    }
    let text = Ausgabe.tiefenanalyse(try oktober(try datei(trades, journal: journal)))
    #expect(text.contains("| Setup | A B | stark | 10 | 100,00 |"))
    #expect(text.contains("| Setup | A B (2) | schwach | 10 | -100,00 |"))
    #expect(text.contains("Die Nummer bei „A B (2)“ hat die Erweiterung angehängt"))
}

// MARK: F16 Erklärungen zu R

/// ETH/USD +20 USD, geplantes Risiko des Kontos 10 EUR. Die Tiefenanalyse in USD zeigt kein R, weil der Plan in
/// Kontowährung steht und in dieser Antwort fehlt. „Weder Stop noch geplantes Risiko“ stimmt dafür nicht.
@Test func r5F16TiefenanalyseInFremderWaehrungNenntDenFehlendenPlan() throws {
    let eth = trade("TEST-ETH", "09:00", "10:00", 20, waehrung: "USD").mitGeplantemRisiko(10)
    let usd = Ausgabe.tiefenanalyse(try oktober(try datei([eth]), waehrung: "USD"))
    #expect(usd.contains("## Ergebnis in R"))
    #expect(!usd.contains("Kein Trade mit R: weder Stop noch geplantes Risiko."))
    #expect(!usd.contains("noch ein geplantes Risiko"))
    #expect(usd.contains("Kein Trade mit R: kein Risiko aus einem Stop. Ein geplantes Risiko lautet auf die "
        + "Kontowährung EUR und fehlt in dieser Antwort."))
}

/// Dazu ein zweiter Trade mit Stop 1.990 (Risiko 10 USD, +20 USD, 2 R): In USD hat einer von zwei Trades R. Die
/// Tabelle steht da, und ein Satz sagt, warum der andere keins hat. In Kontowährung haben beide R, der Satz fehlt.
@Test func r5F16TiefenanalyseInFremderWaehrungErklaertDieLuecke() throws {
    let plan = trade("TEST-ETH", "09:00", "10:00", 20, waehrung: "USD").mitGeplantemRisiko(10)
    let stop = Trade(id: "TEST-STOP", symbol: "ETH/USD", side: .buy, lots: 1, openTime: zeit("2026-10-15T11:00:00"),
                     closeTime: zeit("2026-10-15T12:00:00"), openPrice: 2000, closePrice: 2020, stopLoss: 1990,
                     profit: 20, produktart: .krypto, waehrung: "USD")
    let export = try datei([plan, stop])
    let usd = Ausgabe.tiefenanalyse(try oktober(export, waehrung: "USD"))
    #expect(usd.contains("| Trades mit R | 1 von 2 |"))
    #expect(usd.contains("Trades ohne Risiko aus einem Stop haben hier kein R: Ein geplantes Risiko lautet auf die "
        + "Kontowährung EUR und fehlt in dieser Antwort."))
    let eur = Ausgabe.tiefenanalyse(try oktober(export))
    #expect(eur.contains("| Trades mit R | 2 von 2, davon 1 angenommen |"))
    #expect(eur.contains("Angenommen heißt: ohne Risiko aus einem Stop, R aus dem in der App eingetragenen geplanten "
        + "Risiko."))
    #expect(!eur.contains("haben hier kein R"))
}

/// In Kontowährung rechnet derselbe Trade mit dem Plan: 16 EUR durch 10 EUR.
@Test func r5F16TiefenanalyseInKontowaehrungKontrolle() throws {
    let eth = trade("TEST-ETH", "09:00", "10:00", 20, waehrung: "USD").mitGeplantemRisiko(10)
    let eur = Ausgabe.tiefenanalyse(try oktober(try datei([eth])))
    #expect(!eur.contains("Kein Trade mit R"))
    #expect(eur.contains("1 von 1, davon 1 angenommen"))
}

/// Ticket mit nachgezogenem Stop am Einstand: 100 nach 120, Stop 100, Plan 10. R = 20 durch 10 aus dem Plan. Der
/// Trade hat einen Stop, nur kein Risiko daraus; „ohne Stop“ stimmt nicht.
@Test func r5F16StopAmEinstandHeisstNichtOhneStop() throws {
    let t = Trade(id: "TEST-1", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                  closeTime: zeit("2026-10-15T10:00:00"), openPrice: 100, closePrice: 120, stopLoss: 100, profit: 20)
        .mitGeplantemRisiko(10)
    let text = Ausgabe.auswertung(try oktober(try datei([t])))
    #expect(text.contains("1 von 1 Trades mit R"))
    #expect(!text.contains("Trades mit R ohne Stop"))
    #expect(text.contains("- Bei 1 von 1 Trades mit R kommt es nicht aus einem Stop, sondern aus dem geplanten Risiko "
        + "(in der App eingetragen, je Trade, Setup oder Konto): angenommenes R. Im Review so nennen."))
    #expect(text.contains("Ohne Risiko aus einem Stop (etwa kein Stop, ein Stop am Einstieg oder im Gewinn) rechnet R "
        + "aus dem geplanten Risiko, wenn eines eingetragen ist; sonst hat der Trade kein R."))
}

/// Dasselbe Ticket ohne Plan: Der Stop am Einstand ergibt kein Risiko, einen Plan gibt es nicht. Die Tiefenanalyse
/// sagt „weder ein Risiko aus einem Stop noch ein geplantes Risiko“, nicht „weder Stop“.
@Test func r5F16StopAmEinstandOhnePlanHatKeinR() throws {
    let t = Trade(id: "TEST-1", symbol: "X", side: .buy, lots: 1, openTime: zeit("2026-10-15T09:00:00"),
                  closeTime: zeit("2026-10-15T10:00:00"), openPrice: 100, closePrice: 120, stopLoss: 100, profit: 20)
    let text = Ausgabe.tiefenanalyse(try oktober(try datei([t])))
    #expect(text.contains("Kein Trade mit R: weder ein Risiko aus einem Stop noch ein geplantes Risiko."))
}
