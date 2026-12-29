import Foundation
import TradingCore
import TradingQuotes

/// Ergebnis eines Abrufs von Minutenkerzen über mehrere Trades.
struct Minutenabruf: Equatable {
    /// Trades, für die Kerzen geholt und gespeichert wurden.
    var geladen = 0
    /// Trades ohne freie Minutenkurse (CFD, Devisen, ISIN) oder ohne Uhrzeit.
    var ohneQuelle = 0
    /// Trades, deren Fenster noch nicht vorbei ist (Ausstieg + 1 Stunde); später erneut abrufen.
    var nochOffen = 0
    /// Trades, für die die Quelle keine Kerzen lieferte (etwa IEX ohne Umsatz); gespeicherte Kerzen bleiben.
    var ohneKerzen = 0
    /// Fehler je Journal-Symbol, etwa „Schlüssel fehlt“.
    var fehler: [String: String] = [:]
}

/// Minutenkerzen für die Ausstiegsanalyse (Doc 39, Paket B2): holt je Trade das Fenster vom Einstieg bis eine
/// Stunde nach dem Ausstieg und übergibt die Kerzen dem Ausstiegsdienst (Paket B3). Krypto über Binance ohne
/// Schlüssel, US-Aktien über Alpaca mit dem Schlüssel der Echtzeitkurse. Auf Knopfdruck und automatisch nach
/// Start und Import (`Minutenautomatik`), nur bei eingeschalteten Kursen.
extension Kursdienst {
    /// - Parameter kontowaehrung: Währung des Kontos der Trades; sie wählt für einen Hand-Trade das Paar
    ///   (`Trade.kerzenschluessel`).
    func ladeMinutenkerzen(fuer trades: [Trade], kontowaehrung: String? = nil,
                           jetzt: Date = Date()) async -> Minutenabruf {
        var ergebnis = Minutenabruf()
        guard aktiv else { return ergebnis }
        let lader = Minutenkerzen.lader(schluessel: schluesselbund, abruf: abruf)
        var erster = true
        for trade in trades.sorted(by: { $0.openTime < $1.openTime }) {
            // Zuordnung, Speicher und Fehler laufen unter dem Schlüssel des Trades, nicht unter dem bloßen Symbol:
            // „BTC“ gegen USDT lud sonst das Euro-Paar (siebte ChatGPT-Prüfung 28.12.2026, H1). Kerzen in einer
            // anderen Währung als der des Trades werden nicht geladen. Liegen unter dem Schlüssel schon Kerzen in
            // einer anderen Währung (nach einem Wechsel der eigenen Zuordnung), läse der Trade auch die neuen nicht
            // (`Trade.kerzenLesbar`): Dann lädt er nichts dazu, statt bei jedem Anlass neu abzurufen (achte
            // ChatGPT-Prüfung 29.12.2026, I1).
            let schluessel = trade.kerzenschluessel(kontowaehrung: kontowaehrung)
            guard let ziel = zuordnung(fuer: schluessel).zuordnung.flatMap(Minutenlader.zuordnung(aus:)),
                  trade.kerzenPassen(ziel),
                  trade.kerzenLesbar(Ausstiegsdienst.geteilt.waehrungen(schluessel)),
                  let fenster = Minutenlader.fenster(trade, nachlauf: Ausstiegsdienst.nachlauf)
            else { ergebnis.ohneQuelle += 1; continue }
            guard fenster.bis <= jetzt else { ergebnis.nochOffen += 1; continue }
            if ergebnis.fehler[schluessel] != nil { continue }
            // Eine Sekunde Abstand hält die freien Abrufgrenzen (wie der Verlaufslader).
            if !erster { try? await Task.sleep(for: .seconds(1)) }
            erster = false
            do {
                let kerzen = try await lader.lade(ziel, von: fenster.von, bis: fenster.bis, jetzt: jetzt)
                // Ohne Kerzen nichts ersetzen: Sonst löscht eine leere Antwort gespeicherte Kerzen dieses Fensters,
                // etwa aus dem MT4-Import (Gegencheck P1).
                guard !kerzen.isEmpty else { ergebnis.ohneKerzen += 1; continue }
                // Die Währung der Zuordnung geht mit in den Speicher: Unter „AAPL“ liegen sonst Dollar-Kerzen, die
                // auch ein Trade in Euro mit demselben Kürzel liest (achte ChatGPT-Prüfung 29.12.2026, I1). Der Export
                // nennt daraus das geladene Paar (I7).
                try await Ausstiegsdienst.geteilt.uebernimm(kerzen, symbol: schluessel,
                                                           quelle: quellenname(ziel.quelle),
                                                           fenster: DateInterval(start: fenster.von, end: fenster.bis),
                                                           waehrung: ziel.waehrung)
                ergebnis.geladen += 1
            } catch {
                ergebnis.fehler[schluessel] = (error as? Verlaufsfehler)?.description ?? error.localizedDescription
            }
        }
        return ergebnis
    }
}
