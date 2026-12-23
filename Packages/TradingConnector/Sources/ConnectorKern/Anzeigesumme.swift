import Foundation
import TradingCore

/// Summen in der Anzeigewährung der App (Vierter Gegencheck H21): Übersicht und Kennzahlen der App summieren in
/// ihr, der Connector rechnet in Kontowährung. Damit Claude dieselbe Zahl nennen kann wie die App, steht das Netto
/// des Zeitraums in der Anzeigewährung im Kopf jeder Antwort. Regeln, Ziele und Prop-Firm bleiben wie in der App in
/// Kontowährung.
public struct Anzeigesumme: Sendable, Equatable {
    public var waehrung: String
    public var netto: Decimal
    /// Trades, die in die Summe eingehen, und Trades ohne Kurs, die fehlen.
    public var trades: Int
    public var ohneKurs: Int
}

extension Anfrage {
    /// Netto des Zeitraums in der Anzeigewährung, umgerechnet wie in der App: jeder Trade aus seiner Währung mit dem
    /// EZB-Referenzkurs am Schlusstag. `nil` ohne gewählte Anzeigewährung, wenn sie die Währung dieser Antwort ist,
    /// wenn die Antwort ausdrücklich nur eine Fremdwährung zeigt, oder ohne Kurse in der Datei.
    /// Mit `waehrung` gleich der Kontowährung nur die Trades dieser Währung wie der Rest der Antwort; die App zählt
    /// in ihrer Summe alle Währungen, das sagt dann der Satz im Kopf (ChatGPT-Prüfung 23.12.2026, D13).
    public var anzeigesumme: Anzeigesumme? {
        guard let ziel = export.anzeigewaehrung, ziel != konto.waehrung, konto.waehrung == kontowaehrung,
              let kurse = export.angleichskurse else { return nil }
        // Trades ohne eigene Währung stehen in Kontowährung; ausdrücklich setzen, sonst gälten sie als Zielwährung.
        let kalender = kalender
        let imZeitraum = tradesInOriginalwaehrung.filter { zeitraum.enthaelt($0, kalender: kalender) }.map { trade in
            var t = trade
            t.waehrung = trade.waehrung(kontowaehrung: kontowaehrung)
            return t
        }
        let angleich = Waehrungsangleich(imZeitraum, kontowaehrung: ziel, kurse: kurse)
        return Anzeigesumme(waehrung: ziel, netto: Kennzahlen(trades: angleich.trades).netto,
                            trades: angleich.trades.count, ohneKurs: angleich.ohneKurs.count)
    }

    /// Trades dieser Antwort vor jeder Umrechnung, für Nebenrechnungen, die selbst umrechnen (Anzeigesumme im Kopf,
    /// Steuer-Orientierung): ohne `waehrung` alle Trades des Kontos, mit `waehrung` nur die in dieser Währung
    /// (`konto.trades` ist dann nicht umgerechnet). So gilt die Wahl für die ganze Antwort (D13).
    var tradesInOriginalwaehrung: [Trade] { waehrungGewaehlt ? konto.trades : alleTrades }

    /// Zeigt die Antwort wegen `waehrung` nur einen Teil des Kontos? Dann weichen Summen über alle Währungen (App,
    /// Steuerseite) von denen dieser Antwort ab, und die Texte sagen es.
    var nurEineWaehrungGewaehlt: Bool { waehrungGewaehlt && !andereWaehrungen.isEmpty }
}

extension Ausgabe {
    /// Satz für den Kopf; leer ohne `Anfrage.anzeigesumme`.
    static func anzeigehinweis(_ anfrage: Anfrage) -> String {
        guard let s = anfrage.anzeigesumme else { return "" }
        let kurs = "(EZB-Referenzkurs am Schlusstag, Näherung"
            + (s.ohneKurs > 0 ? "; \(s.ohneKurs) Trades ohne Kurs fehlen)" : ")")
        let alleAnderen = "Alle anderen Beträge hier in \(anfrage.konto.waehrung). "
        guard anfrage.nurEineWaehrungGewaehlt else {
            return "Die App zeigt Summen in \(s.waehrung) (Anzeigewährung): netto im Zeitraum \(Format.zahl(s.netto)) "
                + "\(s.waehrung) aus \(s.trades) Trades \(kurs). " + alleAnderen
        }
        // Die Summe der App enthält auch die Trades der anderen Währungen; hier steht nur der Teil dieser Antwort.
        return "Die App zeigt Summen in \(s.waehrung) (Anzeigewährung). Die Trades dieser Antwort, nur die in "
            + "\(anfrage.konto.waehrung), ergeben darin netto im Zeitraum \(Format.zahl(s.netto)) \(s.waehrung) aus "
            + "\(s.trades) Trades \(kurs); die Summe der App zählt dazu die Trades in anderen Währungen. " + alleAnderen
    }
}
