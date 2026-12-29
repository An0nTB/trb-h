import Foundation
import Testing
import TradingCore
@testable import ConnectorKern

/// Achte ChatGPT-Prüfung vom 29.12.2026: der Regelabschnitt der Erweiterung zu einem Stand des Exports, nach dem
/// noch Zeiten liegen. I12: Der Satz „Mitgezählt wie in der App“ zählt nur Trades ohne EZB-Kurs, deren Einstieg
/// gekommen ist (V14, V20). I3: Die Firmenzeile rechnet nur mit Trades, deren Schluss gekommen ist. I4: Die
/// Disziplin des Berichts (Regeltreue im Score) zählt wie der Regelsatz nur Trades, deren Einstieg gekommen ist.
/// Jeder Test `r8I<Nr>…` war vor der Korrektur rot; Kontrollen (Name endet auf „Kontrolle“) prüfen den Fall
/// daneben, der vorher schon stimmte. Zu I9 (Hinweis auf automatische Käufe) steht hier nur die Kontrolle: Der
/// Befund wird nicht gebaut. Nur erfundene Daten.

private let r8Utc = TimeZone(identifier: "UTC")!
private func r8Zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }

private func r8Zeilen(_ text: String, mit wort: String) -> String {
    text.split(separator: "\n").filter { $0.contains(wort) }.joined(separator: " ⏎ ")
}

/// Die Datei, wie die Erweiterung sie liest: einmal durch JSON und mit der Tageslage des Nutzers.
private func r8Gelesen(_ datei: JournalExport) throws -> JournalExport {
    let daten = try datei.json()
    return try JournalExport.lese(daten).mitTageslage()
}

// MARK: I9 Sparplan-Kauf hinter einem Verkauf (nur Kontrolle)

private func r8Buchung(_ id: String, _ iso: String, _ seite: Side, wert: String, zu preis: Decimal,
                       sparplan: Bool = false) -> Ausfuehrung {
    Ausfuehrung(id: id, zeit: r8Zeit(iso), kennung: "DE000TEST0" + wert, name: "Testwert " + wert, seite: seite,
                menge: 1, preis: preis, betrag: seite == .buy ? -preis : preis, waehrung: "EUR", sparplan: sparplan)
}

/// 15.10.2026: Sparplan-Ausführung A1 um 08:00 zu 100, verkauft um `verkaufUm` zu 101; eigener Kauf B2 um 09:00 zu
/// 100, offen. Regel: höchstens eine offene Position. Trades und offene Einträge entstehen wie in der App aus der
/// Positionsbildung und `OffenerTrade.sammle`; der Export schreibt dieselbe Liste.
private func r8I9Anfrage(exportUm: String, verkaufUm: String = "2026-10-15T14:30:00") throws -> Anfrage {
    let bildung = Positionsbildung.bilde([
        r8Buchung("TEST-KA", "2026-10-15T08:00:00", .buy, wert: "A1", zu: 100, sparplan: true),
        r8Buchung("TEST-KB", "2026-10-15T09:00:00", .buy, wert: "B2", zu: 100),
        r8Buchung("TEST-VA", verkaufUm, .sell, wert: "A1", zu: 101)])
    let offen = OffenerTrade.sammle(auszug: [], kaeufe: bildung.offeneKaeufe, hand: [], geschlossen: [],
                                    geplant: { _ in nil })
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: bildung.trades, regeln: Handelsregeln(maxOffenePositionen: 1),
                                         offen: offen)
    let datei = JournalExport(konten: [konto], zeitzone: r8Utc, erstellt: r8Zeit(exportUm))
    return try Anfrage.lies(["monat": "2026-10"], export: try r8Gelesen(datei))
}

/// Kontrolle: Sobald der Verkauf gekommen ist, stimmt der Hinweis. Export um 15:00 (Verkauf 14:30) und Export um
/// 12:00 mit Verkauf um 10:00: Offen ist nur B2, die Sparplan-Ausführung steht hinter einem Trade des Zeitraums.
/// Liegt der Verkauf nach dem Stand des Exports, nennt der Hinweis weiter „jetzt offene Käufe 0“ (I9, bekannte
/// Grenze, nicht gebaut).
@Test func r8I9NachDemVerkaufKontrolle() throws {
    let spaeter = try r8I9Anfrage(exportUm: "2026-10-15T15:00:00")
    #expect(spaeter.offenJetzt.positionen == 1)
    let textSpaeter = Ausgabe.auswertung(spaeter)
    #expect(textSpaeter.contains("Betroffen: Trades im Zeitraum 1, jetzt offene Käufe 0."),
            "\(r8Zeilen(textSpaeter, mit: "jetzt offene Käufe"))")
    let frueher = try r8I9Anfrage(exportUm: "2026-10-15T12:00:00", verkaufUm: "2026-10-15T10:00:00")
    #expect(frueher.offenJetzt.positionen == 1)
    let textFrueher = Ausgabe.auswertung(frueher)
    #expect(textFrueher.contains("Betroffen: Trades im Zeitraum 1, jetzt offene Käufe 0."),
            "\(r8Zeilen(textFrueher, mit: "jetzt offene Käufe"))")
}

// MARK: I12 „Noch nicht geprüft“ und „Mitgezählt wie in der App“ über denselben Trade

/// Ein Stück zu 100 gekauft und zu `nach` verkauft, ohne Kosten; ohne `waehrung` in der Währung des Kontos.
private func r8Trade(_ id: String, _ auf: String, _ zu: String, symbol: String, waehrung: String? = nil,
                     nach: Decimal = 101) -> Trade {
    Trade(id: id, symbol: symbol, side: .buy, lots: 1, openTime: r8Zeit(auf), closeTime: r8Zeit(zu), openPrice: 100,
          closePrice: nach, profit: nach - 100, waehrung: waehrung)
}

/// EUR-Konto ohne EZB-Kurse in der Datei, 15.10.2026, höchstens ein Trade je Tag: ein Trade von 09:00 bis 09:30 und
/// einer von 14:00 bis 14:30, je +1. `usdZuerst` legt fest, welcher von beiden in USD (ohne Kurs) lautet.
private func r8I12Anfrage(exportUm: String, usdZuerst: Bool = false) throws -> Anfrage {
    let trades = [r8Trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T09:30:00",
                          symbol: usdZuerst ? "ETH/USD" : "ETH/EUR", waehrung: usdZuerst ? "USD" : nil),
                  r8Trade("TEST-B", "2026-10-15T14:00:00", "2026-10-15T14:30:00",
                          symbol: usdZuerst ? "ETH/EUR" : "ETH/USD", waehrung: usdZuerst ? nil : "USD")]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: Handelsregeln(maxTradesJeTag: 1))
    let datei = JournalExport(konten: [konto], zeitzone: r8Utc, erstellt: r8Zeit(exportUm))
    return try Anfrage.lies(["monat": "2026-10"], export: try r8Gelesen(datei))
}

/// Export um 12:00: A (EUR) ist geprüft, B (USD ohne Kurs, Einstieg 14:00) noch nicht. Der Regelsatz sagt das
/// richtig: 1 geprüft, 1 noch nicht geprüft. Der Satz zu den Trades ohne EZB-Kurs zählte B trotzdem als
/// „mitgezählt“ („Sie zählen bei Anzahl und Verstößen“; er nahm alle Trades ohne Kurs des Zeitraums), obwohl B in
/// der Zahl der geprüften Trades fehlt. Jetzt: kein mitgezählter Trade ohne Kurs, der Satz entfällt.
@Test func r8I12SatzOhneKursZaehltKeinenUngeprueftenTrade() throws {
    let anfrage = try r8I12Anfrage(exportUm: "2026-10-15T12:00:00")
    // Voraussetzungen des Falls, schon vorher richtig.
    let ohneKurs: [String] = anfrage.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-B"])
    let verletzt: [String] = anfrage.kontoverstoesse.map { $0.trade }
    #expect(verletzt.isEmpty, "Verstöße an \(verletzt)")
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Kein Verstoß im Zeitraum (1 Trades geprüft)."), "\(r8Zeilen(text, mit: "geprüft"))")
    #expect(text.contains("Noch nicht geprüft: 1 Trades mit Einstieg nach dem Stand des Exports"),
            "\(r8Zeilen(text, mit: "geprüft"))")
    // Der einzige Trade ohne Kurs ist noch nicht geprüft und steht nicht als mitgezählt da. Vorher: „Mitgezählt
    // wie in der App: 1 Trades in anderer Währung ohne EZB-Kurs am Schlusstag, davon 0 mit Verstoß.“
    #expect(!text.contains("Mitgezählt wie in der App"), "\(r8Zeilen(text, mit: "Mitgezählt"))")
}

/// Kontrollen: Export um 20:00, beide Einstiege sind gekommen. B ist der zweite Trade des Tages und trägt den
/// Verstoß; der Satz nennt zu Recht einen mitgezählten Trade ohne Kurs mit Verstoß. Und umgekehrt um 12:00: Lautet
/// der Trade von 09:00 in USD und der von 14:00 in EUR, ist der Trade ohne Kurs geprüft und zu Recht mitgezählt.
@Test func r8I12BeideGekommenUndUsdZuerstKontrolle() throws {
    let abends = try r8I12Anfrage(exportUm: "2026-10-15T20:00:00")
    let verletzt: [String] = abends.kontoverstoesse.map { $0.trade }
    #expect(verletzt == ["TEST-B"])
    let textAbends = Ausgabe.auswertung(abends)
    #expect(textAbends.contains("Trades mit mindestens einem Verstoß: 1 von 2"),
            "\(r8Zeilen(textAbends, mit: "Verstoß"))")
    #expect(textAbends.contains("Mitgezählt wie in der App: 1 Trades in anderer Währung ohne EZB-Kurs am "
        + "Schlusstag, davon 1 mit Verstoß."), "\(r8Zeilen(textAbends, mit: "Mitgezählt"))")
    #expect(!textAbends.contains("Noch nicht geprüft"))

    let umgekehrt = try r8I12Anfrage(exportUm: "2026-10-15T12:00:00", usdZuerst: true)
    let ohneKurs: [String] = umgekehrt.ohneKurs.map { $0.id }
    #expect(ohneKurs == ["TEST-A"])
    let textUmgekehrt = Ausgabe.auswertung(umgekehrt)
    #expect(textUmgekehrt.contains("Kein Verstoß im Zeitraum (1 Trades geprüft)."),
            "\(r8Zeilen(textUmgekehrt, mit: "geprüft"))")
    #expect(textUmgekehrt.contains("Noch nicht geprüft: 1 Trades mit Einstieg nach dem Stand des Exports"),
            "\(r8Zeilen(textUmgekehrt, mit: "geprüft"))")
    #expect(textUmgekehrt.contains("Mitgezählt wie in der App: 1 Trades in anderer Währung ohne EZB-Kurs am "
        + "Schlusstag, davon 0 mit Verstoß."), "\(r8Zeilen(textUmgekehrt, mit: "Mitgezählt"))")
}

// MARK: I3 Firmenzeile und ein Verlust, dessen Schluss noch nicht da ist

/// EUR-Konto, 15.10.2026: Kauf 14:00 zu 100, Verkauf 14:30 zu 80 (−20). Eigene Grenze „Risiko je Trade“ 10, Firma
/// mit Start 1.000 und höchstem Tagesverlust 10 (Tageswechsel 00:00 UTC).
private func r8I3Anfrage(exportUm: String) throws -> Anfrage {
    let firma = PropFirmRegeln(name: "Testfirma", startkapital: 1000, zeitzone: "UTC", maxTagesverlust: 10)
    let verlust = r8Trade("TEST-T", "2026-10-15T14:00:00", "2026-10-15T14:30:00", symbol: "ETH/EUR", nach: 80)
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR",
                                         trades: [verlust],
                                         regeln: Handelsregeln(maxRisikoJeTrade: 10, propFirm: firma))
    let datei = JournalExport(konten: [konto], zeitzone: r8Utc, erstellt: r8Zeit(exportUm))
    return try Anfrage.lies(["monat": "2026-10"], export: try r8Gelesen(datei))
}

/// Export um 12:00: Weder Kauf noch Verkauf sind gekommen. Die eigenen Regeln nennen den Trade „noch nicht
/// geprüft“, und die Firmenzeile meldet keinen Verstoß: 0 Trades geprüft, einer mit Schluss nach dem Stand. Vorher
/// stand unter „Noch nicht geprüft: 1“ die Zeile „Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1. Tages- und
/// Gesamtverlust nur auf realisierten Salden …“.
@Test func r8I3FirmenzeileMeldetKuenftigenVerlustNochNicht() throws {
    let anfrage = try r8I3Anfrage(exportUm: "2026-10-15T12:00:00")
    let firma: [String] = anfrage.bericht().propFirmVerstoesse.map { $0.trade }
    #expect(firma.isEmpty, "Verstöße an \(firma)")
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Noch nicht geprüft: 1 Trades mit Einstieg nach dem Stand des Exports"),
            "\(r8Zeilen(text, mit: "geprüft"))")
    #expect(!text.contains("Prop-Firm-Regeln, Trades mit Verstoß"), "\(r8Zeilen(text, mit: "Prop-Firm"))")
    #expect(text.contains("Prop-Firm-Regeln: kein Verstoß im Zeitraum (0 Trades geprüft). Noch nicht geprüft: 1 "
        + "Trades mit Schluss nach dem Stand des Exports (15.10.2026 12:00). Sie zählen, sobald ihre Zeit da ist."),
            "\(r8Zeilen(text, mit: "Prop-Firm"))")
}

/// Kontrolle: Export um 15:00, der Verlust ist realisiert. Die Firmenzeile meldet den Tagesverlust wie vorher, und
/// kein Satz nennt einen Trade „noch nicht geprüft“.
@Test func r8I3FirmenzeileNachDemSchlussKontrolle() throws {
    let anfrage = try r8I3Anfrage(exportUm: "2026-10-15T15:00:00")
    let firma: [String] = anfrage.bericht().propFirmVerstoesse.map { $0.trade }
    #expect(firma == ["TEST-T"])
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Prop-Firm-Regeln, Trades mit Verstoß: Tagesverlust 1. Tages- und Gesamtverlust nur auf "
        + "realisierten Salden, offene Verluste fehlen; maßgeblich ist die Prüfung der Firma."),
            "\(r8Zeilen(text, mit: "Prop-Firm"))")
    #expect(!text.contains("Noch nicht geprüft"), "\(r8Zeilen(text, mit: "geprüft"))")
}

// MARK: I4 Disziplin des Berichts und der Regelsatz über dieselben Trades

/// 15.10.2026, Grenze 1 Trade je Tag: A 09:00 bis 09:30 und B 10:00 bis 10:30 je +1, C 14:00 bis 14:30 mit +50.
private func r8I4Anfrage(exportUm: String) throws -> Anfrage {
    let trades = [r8Trade("TEST-A", "2026-10-15T09:00:00", "2026-10-15T09:30:00", symbol: "ETH/EUR"),
                  r8Trade("TEST-B", "2026-10-15T10:00:00", "2026-10-15T10:30:00", symbol: "ETH/EUR"),
                  r8Trade("TEST-C", "2026-10-15T14:00:00", "2026-10-15T14:30:00", symbol: "ETH/EUR", nach: 150)]
    let konto = JournalExport.Kontodaten(broker: "Beispielbank", kontonummer: "0000", waehrung: "EUR", trades: trades,
                                         regeln: Handelsregeln(maxTradesJeTag: 1))
    let datei = JournalExport(konten: [konto], zeitzone: r8Utc, erstellt: r8Zeit(exportUm))
    return try Anfrage.lies(["monat": "2026-10"], export: try r8Gelesen(datei))
}

/// Export um 12:00: Der Regelsatz nennt „1 von 2“ und „Ohne Verstoß: 1 Trades, netto 1,00“. Die Disziplin desselben
/// Berichts, aus der die Regeltreue im Score kommt, zählt dieselben zwei Trades: 1 regeltreu, 1 mit Verstoß, netto
/// regeltreu 1. Vorher zählte sie C als regeltreu: 2 von 3, netto 51.
@Test func r8I4DisziplinDesBerichtsZaehltWieDerRegelsatz() throws {
    let anfrage = try r8I4Anfrage(exportUm: "2026-10-15T12:00:00")
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Trades mit mindestens einem Verstoß: 1 von 2"), "\(r8Zeilen(text, mit: "Verstoß"))")
    #expect(text.contains("Ohne Verstoß: 1 Trades, netto 1,00"), "\(r8Zeilen(text, mit: "Ohne Verstoß"))")
    let d = anfrage.bericht().disziplin
    #expect(d.regeltreu == 1, "regeltreu \(d.regeltreu) von \(d.punkte.count)")
    #expect(d.verletzt == 1)
    #expect(d.quote == Decimal(1) / Decimal(2))
    #expect(d.nettoRegeltreu == 1, "Netto regeltreu \(d.nettoRegeltreu)")
}

/// Kontrolle: Export um 20:00, alle drei Einstiege sind gekommen. B und C tragen den Verstoß; Regelsatz und
/// Disziplin nennen 2 von 3.
@Test func r8I4DisziplinDesBerichtsNachAllenEinstiegenKontrolle() throws {
    let anfrage = try r8I4Anfrage(exportUm: "2026-10-15T20:00:00")
    let text = Ausgabe.auswertung(anfrage)
    #expect(text.contains("Trades mit mindestens einem Verstoß: 2 von 3"), "\(r8Zeilen(text, mit: "Verstoß"))")
    let d = anfrage.bericht().disziplin
    #expect(d.regeltreu == 1)
    #expect(d.verletzt == 2)
    #expect(d.nettoRegeltreu == 1)
    #expect(d.nettoVerletzt == 51)
}
