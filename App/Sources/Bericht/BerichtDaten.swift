import Foundation
import TradingCore
import TradingRates
import TradingStore

// Monats-, Wochen- und Jahresbericht als PDF (Doc 18 F11, Doc 32, Entscheidung 47 vom 02.10.2026; Wochenbericht
// Tim 02.10.2026, Frage 4, Doc 47; Jahresbericht Tim 02.10.2026, Paket A6). Gerechnet wird in TradingCore
// (`Zeitraumbericht`); die Dateien unter Bericht/ holen nur die Eingaben und zeichnen.

/// Welche Spanne der Bericht abdeckt; bestimmt Titel, Vergleichsname und Dateiname.
enum BerichtArt: Equatable {
    case monat
    /// Kalenderjahr, 1. Januar bis 31. Dezember.
    case jahr(Int)
    /// ISO-Kalenderwoche (Montag bis Sonntag).
    case woche(jahr: Int, nummer: Int)
    /// Frei gewählte Tage.
    case zeitraum
    /// Steuer-Orientierung für ein Kalenderjahr in deutscher Zeit (eigenes PDF, `SteuerAnlage`).
    case steuer(Int)

    var istJahr: Bool {
        if case .jahr = self { true } else { false }
    }
}

/// Kopfangaben des PDFs neben dem `Zeitraumbericht`. Die Kontonummer steht höchstens mit den letzten
/// vier Stellen drin, weil das PDF zum Weitergeben gedacht ist.
struct BerichtKontext {
    var art: BerichtArt
    var zeitraum: Zeitspanne
    /// Erster und letzter Tag der Spanne in der Zeitzone des Nutzers.
    var erster: Journaltag
    var letzter: Journaltag
    /// z. B. „Monatsbericht März 2026“ oder „Wochenbericht KW 40/2026“.
    var titel: String
    /// z. B. „XTB · Konto …1234“.
    var konto: String
    var waehrung: String
    var zeitzone: TimeZone
    var erstellt: Date
    var regelnHinterlegt: Bool
    /// Trade Republic und Scalable ja, MetaTrader, XTB und Krypto-Börsen nein, sonst unbekannt.
    var brokerFuehrtSteuerAb: Bool?
    /// Letzter Tag mit EZB-Referenzkursen; `nil`, wenn keine geladen sind.
    var ezbBis: Journaltag?
    /// Anzeigewährung der App, wenn sie von der Kontowährung abweicht. Der Bericht bleibt in Kontowährung
    /// und sagt das dann ausdrücklich (Doc 52, H10).
    var anzeigewaehrung: String?
    /// Lose hinter der Krypto-Zeile der Steuer-Orientierung; `nil`, wenn das Konto keine Krypto-Ausführungen hat
    /// und die Zeile je Trade gerechnet ist.
    var kryptoLose: Int?

    /// Broker und höchstens die letzten vier Stellen der Kontonummer.
    static func kontoText(broker: String, kontonummer: String) -> String {
        let nummer = kontonummer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nummer.isEmpty else { return broker }
        let ende = String(nummer.suffix(4))
        return broker + " · " + String(localized: "Konto …\(ende)")
    }

    /// „28.09.2026“, unabhängig von der Zeitzone des Geräts.
    static func datum(_ tag: Journaltag) -> String {
        String(format: "%02d.%02d.%d", tag.tag, tag.monat, tag.jahr)
    }

    /// z. B. „28.09.2026 bis 04.10.2026“.
    var spanneText: String {
        String(localized: "\(Self.datum(erster)) bis \(Self.datum(letzter))")
    }

    /// Dateiname ohne Kontonummer, z. B. „Henry Monatsbericht 2026-03.pdf“ oder „Henry Wochenbericht 2026-W40.pdf“.
    var dateiname: String {
        switch art {
        case .monat:
            String(format: "Henry Monatsbericht %04d-%02d.pdf", erster.jahr, erster.monat)
        case let .jahr(jahr):
            String(format: "Henry Jahresbericht %04d.pdf", jahr)
        case let .woche(jahr, nummer):
            String(format: "Henry Wochenbericht %04d-W%02d.pdf", jahr, nummer)
        case .zeitraum:
            String(format: "Henry Bericht %04d-%02d-%02d bis %04d-%02d-%02d.pdf",
                   erster.jahr, erster.monat, erster.tag, letzter.jahr, letzter.monat, letzter.tag)
        case let .steuer(jahr):
            String(format: "Henry Steuer-Orientierung %04d.pdf", jahr)
        }
    }

    /// Name der gleich langen Spanne davor, für die Kennzahl-Kacheln.
    var vergleichsname: String {
        switch art {
        case .monat: String(localized: "Vormonat")
        case .jahr, .steuer: String(localized: "Vorjahr")
        case .woche: String(localized: "Vorwoche")
        case .zeitraum: String(localized: "Vorzeitraum")
        }
    }

    /// „in diesem Monat“, „in diesem Jahr“, „in dieser Woche“ oder „in diesem Zeitraum“.
    var inDerSpanne: String {
        switch art {
        case .monat: String(localized: "in diesem Monat")
        case .jahr, .steuer: String(localized: "in diesem Jahr")
        case .woche: String(localized: "in dieser Woche")
        case .zeitraum: String(localized: "in diesem Zeitraum")
        }
    }
}

extension AppModell {
    /// Monatsbericht für den Kalendermonat von `monat` (Zeitzone des Nutzers).
    func monatsbericht(_ monat: Date, jetzt: Date = Date()) -> (bericht: Zeitraumbericht, kontext: BerichtKontext) {
        let zeitraum = Zeitspanne.monat(mit: monat, zeitzone: zeitzone)
        return bericht(zeitraum, art: .monat,
                       titel: String(localized: "Monatsbericht \(Format.monat(zeitraum.von))"), jetzt: jetzt)
    }

    /// Wochenbericht für die ISO-Kalenderwoche (Montag bis Sonntag), in die `datum` fällt.
    func wochenbericht(_ datum: Date, jetzt: Date = Date()) -> (bericht: Zeitraumbericht, kontext: BerichtKontext) {
        let zeitraum = Zeitspanne.woche(mit: datum, zeitzone: zeitzone)
        guard let kw = zeitraum.kalenderwoche(zeitzone: zeitzone) else {
            return bericht(zeitraum, art: .zeitraum, titel: String(localized: "Bericht"), jetzt: jetzt)
        }
        return bericht(zeitraum, art: .woche(jahr: kw.jahr, nummer: kw.woche),
                       titel: String(localized: "Wochenbericht KW \(kw.woche)/\(String(kw.jahr))"), jetzt: jetzt)
    }

    /// Jahresbericht für das Kalenderjahr `jahr` (Zeitzone des Nutzers). Verglichen wird mit dem Vorjahr.
    func jahresbericht(_ jahr: Int, jetzt: Date = Date()) -> (bericht: Zeitraumbericht, kontext: BerichtKontext)? {
        guard let zeitraum = Zeitspanne.tage(von: DateComponents(year: jahr, month: 1, day: 1),
                                             bis: DateComponents(year: jahr, month: 12, day: 31), zeitzone: zeitzone)
        else { return nil }
        return bericht(zeitraum, art: .jahr(jahr), titel: String(localized: "Jahresbericht \(String(jahr))"), jetzt: jetzt)
    }

    /// Bericht über `zeitraum` und alle Trades des gewählten Kontos, unabhängig vom Zeitraum- und
    /// Instrumentfilter der Oberfläche. Tagesnotizen und verpasste Trades gelten für alle Konten, wie auf
    /// der Tagesseite.
    func bericht(_ zeitraum: Zeitspanne, art: BerichtArt, titel: String,
                 jetzt: Date = Date()) -> (bericht: Zeitraumbericht, kontext: BerichtKontext) {
        // Mit geplantem Risiko auch für Fremdwährungs-Trades, wie in der App (ChatGPT-Review bd63baa, 3).
        let trades = alleTradesMitRisiko
        let notizen = (try? journal?.tagesnotizen(von: ersterNotiztag(zeitraum, trades: trades),
                                                  bis: letzterNotiztag(zeitraum, trades: trades))) ?? []
        let verpasst = (try? journal?.verpassteTrades(von: zeitraum.von, bis: zeitraum.bis)) ?? []
        var bericht = Zeitraumbericht(trades: trades, zeitraum: zeitraum, zeitzone: zeitzone,
                                      kontowaehrung: waehrung, regeln: regeln, manuell: manuellVerletzt,
                                      setups: setupsJeTicket, playbook: playbook, offene: offeneRegelpositionen,
                                      jetzt: jetzt, ziele: ziele, notizen: notizen, verpasst: verpasst,
                                      geloeschteOrders: alleGeloeschten.map(\.cancelledAt), kurse: ezb.kurse)
        var kontext = berichtKontext(zeitraum, art: art, titel: titel, zeitzone: zeitzone, jetzt: jetzt)
        if let steuer = topfsummenBisEnde(zeitraum, jahr: bericht.steuerjahr) {
            bericht.steuerBisEnde = steuer.toepfe
            kontext.kryptoLose = steuer.lose
        }
        return (bericht, kontext)
    }

    /// Erster Tag, dessen Notiz der Bericht über `zeitraum` braucht: der erste Tag des Zeitraums oder der früheste
    /// Eröffnungstag eines der `trades`, der in ihm schließt. „Plan vor dem Handel“ liest den Plan am Eröffnungstag
    /// (`Planwirkung`); mit den Notizen nur des Zeitraums stand ein Trade, der davor mit Plan eröffnet, unter „ohne
    /// Plan“ (sechste ChatGPT-Prüfung 27.12.2026, G6).
    func ersterNotiztag(_ zeitraum: Zeitspanne, trades: [Trade]) -> Journaltag {
        let anfang = Journaltag(zeitraum.von, zeitzone: zeitzone)
        let imZeitraum = trades.filter { zeitraum.enthaelt($0, zeitzone: zeitzone) }
        let eroeffnet = Planwirkung.tage(fuer: imZeitraum, zeitzone: zeitzone)
        return eroeffnet.min().map { min($0, anfang) } ?? anfang
    }

    /// Letzter Tag, dessen Notiz der Bericht über `zeitraum` braucht: der letzte Tag des Zeitraums oder der späteste
    /// Eröffnungstag eines der `trades`, der in ihm schließt. Dahinter liegt der nur, wenn Einstieg und Schluss in
    /// verschiedenen Kalendern stehen (Schluss nur mit Datum, Einstieg mit Uhrzeit um Mitternacht); die Erweiterung
    /// liest die Notiz jedes Eröffnungstags (`Anfrage.notizenZumPlan`), die App las sie nur bis zum Ende des
    /// Zeitraums.
    func letzterNotiztag(_ zeitraum: Zeitspanne, trades: [Trade]) -> Journaltag {
        let ende = Journaltag(zeitraum.bis.addingTimeInterval(-1), zeitzone: zeitzone)
        let imZeitraum = trades.filter { zeitraum.enthaelt($0, zeitzone: zeitzone) }
        let eroeffnet = Planwirkung.tage(fuer: imZeitraum, zeitzone: zeitzone)
        return eroeffnet.max().map { max($0, ende) } ?? ende
    }

    /// Verlusttöpfe des Steuerjahrs bis zum Ende von `zeitraum` mit der Krypto-Zeile aus den Losen der Haltefrist,
    /// wie Steuerseite und Steuer-PDF (Doc 02 Nr. 67); `lose` ist ihre Anzahl. `nil` ohne Krypto-Ausführungen:
    /// Dann bleiben die Töpfe des Kerns.
    ///
    /// Der Kern rechnet die Zeile je Trade zum Kurs am Schlusstag. Bei Krypto in fremder Währung stand im Monats-
    /// und Jahresbericht deshalb ein anderer Gewinn als auf der Steuerseite, für denselben Verkauf
    /// (ChatGPT-Nachprüfung 23.12.2026, N4). Ein Verkauf nur mit Datum zählt mit seinem Buchungstag wie die Trades
    /// des Berichts (`Zeitspanne.bisEndeGeschlossen`). Das Merkmal trägt das Los selbst: Vorher galt jedes Los als
    /// „nur Datum“, dessen Verkaufszeit irgendeine Buchung ohne Uhrzeit des Kontos trug. Westlich von UTC rückte so
    /// ein Krypto-Verkauf mit Uhrzeit um 00:00 UTC in den Folgemonat, sobald eine Aktie am selben Tag nur mit
    /// Datum verkauft war (ChatGPT-Prüfung 23.12.2026, D17).
    func topfsummenBisEnde(_ zeitraum: Zeitspanne, jahr: Int) -> (toepfe: [Topfsumme], lose: Int)? {
        guard hatKrypto else { return nil }
        let kalender = berichtKalender
        let lose = kryptoJahr(jahr).lose.filter { los in
            let schluss = los.verkaufNurDatum
                ? Trade.tagesbeginn(los.verkaufzeit, nurDatum: true, kalender: kalender) : los.verkaufzeit
            return schluss < zeitraum.bis
        }
        let trades = alleTrades.filter { zeitraum.bisEndeGeschlossen($0, kalender: kalender) }
        return (topfsummen(trades, jahr: jahr, lose: lose), lose.count)
    }

    /// Kopfangaben für `zeitraum`; Tage und Fuß in `zeitzone`.
    func berichtKontext(_ zeitraum: Zeitspanne, art: BerichtArt, titel: String, zeitzone: TimeZone,
                        jetzt: Date) -> BerichtKontext {
        let kontoText = konto.map { BerichtKontext.kontoText(broker: $0.broker, kontonummer: $0.kontonummer) }
        return BerichtKontext(art: art, zeitraum: zeitraum, erster: Journaltag(zeitraum.von, zeitzone: zeitzone),
                              letzter: Journaltag(zeitraum.bis.addingTimeInterval(-1), zeitzone: zeitzone), titel: titel,
                              konto: kontoText ?? String(localized: "Ohne Konto"), waehrung: waehrung,
                              zeitzone: zeitzone, erstellt: jetzt,
                              regelnHinterlegt: regelnAktiv,
                              brokerFuehrtSteuerAb: brokerFuehrtSteuerAb, ezbBis: ezb.letzterTag,
                              anzeigewaehrung: summenwaehrung == waehrung.uppercased() ? nil : summenwaehrung)
    }

    /// Kalenderjahre mit mindestens einem geschlossenen Trade des Kontos, neuestes zuerst. Buchungen nur mit Datum
    /// zählen mit ihrem Buchungstag wie im Bericht selbst (`Trade.schlussImKalender`): Mitternacht UTC läge
    /// westlich von UTC am Vorabend, das Menü böte dann ein Jahr oder eine Woche ohne diesen Trade an.
    var berichtJahre: [Int] {
        let kalender = berichtKalender
        return Set(alleTrades.map { kalender.component(.year, from: $0.schlussImKalender(kalender)) }).sorted(by: >)
    }

    /// Montage der Wochen mit mindestens einem geschlossenen Trade des Kontos, neueste zuerst.
    var berichtWochen: [Date] {
        let kalender = berichtKalender
        let montage = Set(alleTrades.map {
            Zeitspanne.woche(mit: $0.schlussImKalender(kalender), zeitzone: zeitzone).von
        })
        return montage.sorted(by: >)
    }

    private var berichtKalender: Calendar {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return kalender
    }
}

/// Fertiger Bericht samt Kopfangaben, wie ihn `BerichtPDF` zeichnet.
typealias BerichtErgebnis = (bericht: Zeitraumbericht, kontext: BerichtKontext)

extension AppModell {
    /// Bericht über frei gewählte Tage, `von` und `bis` einschließlich, in der Zeitzone des Nutzers.
    /// `nil`, wenn `bis` vor `von` liegt.
    func zeitraumbericht(von: Date, bis: Date, jetzt: Date = Date()) -> BerichtErgebnis? {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        let teile: Set<Calendar.Component> = [.year, .month, .day]
        guard let zeitraum = Zeitspanne.tage(von: kalender.dateComponents(teile, from: von),
                                             bis: kalender.dateComponents(teile, from: bis), zeitzone: zeitzone)
        else { return nil }
        return bericht(zeitraum, art: .zeitraum, titel: String(localized: "Bericht für Zeitraum"), jetzt: jetzt)
    }
}
