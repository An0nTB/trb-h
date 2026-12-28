import Foundation

/// Bringt die Beträge aller Trades eines Kontos in die Kontowährung (Doc 40, W1–W3), bevor Kennzahlen,
/// Regeln, Kapitalverlauf oder Monatsbericht summieren. Umgerechnet wird mit den Referenzkursen am Schlusstag
/// wie in der Steuer-Orientierung (Näherung). Kurse (Einstieg, Ausstieg, Stop) bleiben in der Kurswährung;
/// der Wert je Kurspunkt und damit `risk` und R folgen dem umgerechneten Ergebnis. `geplantesRisiko` steht schon
/// in Kontowährung und bleibt, wie es ist; R aus dem geplanten Risiko daher nur auf angeglichenen Trades rechnen.
/// Ein umgerechneter Trade behält seine Kurswährung und sein Ergebnis darin (`Trade.kurswaehrung`,
/// `Trade.nettoVorAngleich`); nach einem zweiten Angleich (Anzeigewährung) bleiben es die der ersten Umrechnung.
public struct Waehrungsangleich: Sendable, Equatable {
    /// Alle Trades in Kontowährung, Reihenfolge wie übergeben, ohne `ohneKurs`.
    public var trades: [Trade]
    /// IDs der umgerechneten Trades.
    public var umgerechnet: Set<String>
    /// Trades in fremder Währung ohne Kurs am Schlusstag: nicht in `trades`, damit keine Summe sie
    /// als Kontowährung zählt.
    public var ohneKurs: [Trade]
    /// Fremde Währungen in den übergebenen Trades, sortiert.
    public var fremdwaehrungen: [String]

    /// IDs aus `ohneKurs`. Die Regelprüfung zählt diese Trades mit, rechnet aber nicht mit ihren Beträgen
    /// (Dritter Gegencheck G1, Doc 49).
    public var ohneKursIDs: Set<String> { Set(ohneKurs.map(\.id)) }

    /// - Parameter zeitzone: bestimmt den Kurstag. Vorgabe deutsche Zeit wie bei der EZB und der
    ///   Steuer-Orientierung; App, Bericht und Connector übergeben keine andere, damit derselbe Trade überall
    ///   denselben Kurs bekommt (Dritter Gegencheck G6, Doc 49).
    public init(_ trades: [Trade], kontowaehrung: String, kurse: Referenzkurse?,
                zeitzone: TimeZone = Steuerorientierung.deutscheZeit) {
        let konto = kontowaehrung.uppercased()
        var angeglichen: [Trade] = []
        var umgerechnet: Set<String> = []
        var ohneKurs: [Trade] = []
        var fremd: Set<String> = []
        for t in trades {
            let waehrung = t.waehrung(kontowaehrung: konto)
            guard waehrung != konto else { angeglichen.append(t); continue }
            fremd.insert(waehrung)
            // Ohne Kurse rechnet ein leerer Satz: Gleichgesetztes (USDT wie USD) bleibt so umrechenbar (G5).
            let satz = kurse ?? Referenzkurse(kurse: [:])
            guard let faktor = satz.umrechnen(1, von: waehrung, nach: konto, am: t.closeTime, zeitzone: zeitzone)
            else { ohneKurs.append(t); continue }
            var u = t
            u.profit = t.profit * faktor
            u.wertJePunkt = t.wertJePunkt.map { $0 * faktor }
            u.commission = t.commission * faktor
            u.swap = t.swap * faktor
            u.taxes = t.taxes * faktor
            u.waehrung = nil
            u.kurswaehrung = t.kurswaehrung ?? waehrung
            u.nettoVorAngleich = t.nettoVorAngleich ?? t.netProfit
            angeglichen.append(u)
            umgerechnet.insert(t.id)
        }
        self.trades = angeglichen
        self.umgerechnet = umgerechnet
        self.ohneKurs = ohneKurs
        fremdwaehrungen = fremd.sorted()
    }

    /// Die übergebenen Trades so, dass ihr R stimmt, in derselben Reihenfolge: Grundlage für alles, was je Trade in R
    /// rechnet und nicht summiert (Best-Exit). Ein Trade in Kontowährung und ein Trade mit Risiko aus einem Stop
    /// bleiben, wie sie sind; dort ist R ein Verhältnis in einer Währung. Ein Trade in fremder Währung ohne Risiko aus
    /// einem Stop kommt in der Fassung nach dem Angleich, weil sein geplantes Risiko in Kontowährung steht; ohne Kurs
    /// am Schlusstag bleibt er roh und verliert das geplante Risiko, statt ein R aus zwei Währungen zu tragen
    /// (sechste ChatGPT-Prüfung 27.12.2026, G9). Trades, die dieser Angleich nicht kennt, bleiben unverändert;
    /// gedacht ist der Aufruf mit Trades aus der Menge, die der Angleich bekam. Ein fremder Trade in einer dritten
    /// Währung trüge sonst weiter ein R aus zwei Währungen.
    public func fuerR(_ roh: [Trade]) -> [Trade] {
        let angeglichen = Dictionary(trades.map { ($0.id, $0) }, uniquingKeysWith: { erster, _ in erster })
        let ohne = ohneKursIDs
        return roh.map { t in
            if t.stopRisiko != nil { return t }
            if umgerechnet.contains(t.id), let u = angeglichen[t.id] { return u }
            return ohne.contains(t.id) ? t.mitGeplantemRisiko(nil) : t
        }
    }
}
