import Foundation
import TradingCore
import TradingQuotes

/// Holt Minutenkerzen für die Ausstiegsanalyse ohne Knopfdruck (Tim 05.10.2026, Option 1): beim Start und nach
/// jedem Import, auch dem stillen aus dem Import-Ordner. Beide laufen über `AppModell.laden()`; ein Abruf beginnt
/// für fällige Trades ohne erfolgreichen Abruf. Fehler bleiben still, die Trades ohne Kerzen kommen beim
/// nächsten Anlass wieder dran.
///
/// Eine geteilte Instanz wie `Ausstiegsdienst.geteilt`, damit `AppModell` nur eine Zeile braucht.
@MainActor
final class Minutenautomatik {
    static let geteilt = Minutenautomatik()

    /// Automatisch nur Trades, die höchstens so lange geschlossen sind; ältere holt weiter der Knopf.
    nonisolated static let hoechstalter: TimeInterval = 31 * 86_400

    /// Was die Automatik je erledigtem Trade merkt: neben der Kennung den Kerzenschlüssel und die Zeiten, also das,
    /// was den Abruf bestimmt. Vorher zählte nur die Kennung: Ein Hand-Trade, der im selben Lauf der App ein anderes
    /// Symbol oder andere Zeiten bekam, behält sein Ticket, galt als erledigt und blieb bis zum Neustart ohne Kerzen
    /// (achte ChatGPT-Prüfung 29.12.2026, I15).
    private struct Merker: Hashable {
        var id: String
        var schluessel: String
        var einstieg: Date
        var ausstieg: Date
    }

    /// Erfolgreich bearbeitete Trades je Konto; frühe und fehlgeschlagene Abrufe bleiben ausstehend.
    private var bekannt: [Int64: Set<Merker>] = [:]
    private var laeuft = false
    /// Während eines Abrufs kam ein neuer Anlass; danach noch einmal.
    private var nochmal = false

    /// Aufruf aus `AppModell.laden()`. Tut nichts ohne eingeschaltete Kurse und im Beispielkonto (#229).
    func stosseAn(_ modell: AppModell) {
        guard modell.kurse.aktiv, let konto = modell.konto, let kontoId = konto.id,
              !Beispieldaten.istBeispiel(konto) else { return }
        guard !laeuft else { nochmal = true; return }
        let trades = modell.alleTrades
        let waehrung = konto.waehrung
        laeuft = true
        Task {
            let dienst = Ausstiegsdienst.geteilt
            await dienst.ladeBestand()
            await rufeAb(kontoId: kontoId, trades: trades, jetzt: Date(), kontowaehrung: waehrung, vorhandene: { trades in
                Set(await dienst.analysen(trades, kontowaehrung: waehrung).keys)
            }, lade: { trades in
                let abruf = await modell.kurse.ladeMinutenkerzen(fuer: trades, kontowaehrung: waehrung)
                if abruf.geladen > 0 { modell.exportiere() }
            })
            laeuft = false
            if nochmal {
                nochmal = false
                stosseAn(modell)
            }
        }
    }

    /// Merkt erst vorhandene oder nach dem Abruf gespeicherte Kurse. Konto und Trades stammen vom Anlass,
    /// auch wenn während des Wartens das Konto wechselt. Die Aufrufe sind für Tests ohne Netz austauschbar.
    /// Gemerkt wird der Trade mit Kerzenschlüssel und Zeiten (`Merker`): Ein geänderter Trade ist wieder Kandidat.
    /// - Parameter kontowaehrung: Währung des Kontos; sie wählt für einen Hand-Trade den Kerzenschlüssel
    ///   (`Trade.kerzenschluessel`).
    func rufeAb(kontoId: Int64, trades: [Trade], jetzt: Date, kontowaehrung: String? = nil,
                vorhandene: @MainActor ([Trade]) async -> Set<String>, lade: @MainActor ([Trade]) async -> Void) async {
        let erledigt = bekannt[kontoId] ?? []
        let infrage = Self.kandidaten(trades, jetzt: jetzt).filter {
            !erledigt.contains(Self.merker($0, kontowaehrung: kontowaehrung))
        }
        guard !infrage.isEmpty else { return }
        let mitKerzen = await vorhandene(infrage)
        merke(infrage.filter { mitKerzen.contains($0.id) }, kontoId: kontoId, kontowaehrung: kontowaehrung)
        let fehlend = infrage.filter { !mitKerzen.contains($0.id) }
        guard !fehlend.isEmpty else { return }
        await lade(fehlend)
        let gespeichert = await vorhandene(fehlend)
        merke(fehlend.filter { gespeichert.contains($0.id) }, kontoId: kontoId, kontowaehrung: kontowaehrung)
    }

    private func merke(_ trades: [Trade], kontoId: Int64, kontowaehrung: String?) {
        let neu = trades.map { Self.merker($0, kontowaehrung: kontowaehrung) }
        bekannt[kontoId, default: []].formUnion(neu)
    }

    nonisolated private static func merker(_ trade: Trade, kontowaehrung: String?) -> Merker {
        Merker(id: trade.id, schluessel: trade.kerzenschluessel(kontowaehrung: kontowaehrung),
               einstieg: trade.openTime, ausstieg: trade.closeTime)
    }

    /// Dieselben Filter wie „Kurse abrufen“: Uhrzeit vorhanden, Fenster höchstens 31 Tage, Fenster vorbei
    /// (Ausstieg plus eine Stunde); dazu höchstens 31 Tage geschlossen. Die Quelle (Binance, Alpaca mit Schlüssel)
    /// prüft `Kursdienst.ladeMinutenkerzen`.
    nonisolated static func kandidaten(_ trades: [Trade], jetzt: Date) -> [Trade] {
        trades.filter { t in
            guard !t.nurDatum, jetzt.timeIntervalSince(t.closeTime) <= hoechstalter,
                  let fenster = Minutenlader.fenster(t, nachlauf: Ausstiegsdienst.nachlauf)
            else { return false }
            return fenster.bis <= jetzt && fenster.bis.timeIntervalSince(fenster.von) <= Minutenlader.hoechstdauer
        }
    }
}
