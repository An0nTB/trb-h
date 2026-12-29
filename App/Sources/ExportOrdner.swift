#if os(macOS)
import Foundation
import TradingCore
import TradingNews
import TradingQuotes
import TradingRates
import TradingStore

/// Ordner, in den die App Daten für den Claude-Connector schreibt.
/// Der Nutzer wählt ihn einmal; die App merkt sich den Zugriff als
/// Security-scoped Bookmark, damit er nach einem Neustart erhalten bleibt.
enum ExportOrdner {
    static let schluessel = "exportOrdnerLesezeichen"

    /// Merkt sich den Ordner aus dem Auswahldialog.
    static func merke(_ url: URL) throws {
        let zugriff = url.startAccessingSecurityScopedResource()
        defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
        let daten = try url.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(daten, forKey: schluessel)
    }

    static func gemerkterOrdner() -> URL? {
        guard let daten = UserDefaults.standard.data(forKey: schluessel) else { return nil }
        var veraltet = false
        guard let url = try? URL(
            resolvingBookmarkData: daten, options: .withSecurityScope,
            relativeTo: nil, bookmarkDataIsStale: &veraltet)
        else { return nil }
        if veraltet { try? merke(url) }
        return url
    }

    /// Exportdatei für den Connector aus allen Konten des Journals, mit dem Stop aus dem Journal
    /// wie in der App (`Trade.mitJournal`), dem geplanten Risiko (`mitRisiko`), den übrigen Journalangaben,
    /// den Review-Zielen, den Handelsregeln, dem Best-Exit aus `bestExit` (Schlüssel wie `ausstieg`),
    /// den Tagesnotizen, den verpassten Trades, den Tageskerzen geladener Kurse, den EZB-Kursen für Trades in
    /// fremder Währung und den Ausstiegsanalysen aus `ausstieg` (Konto nach `ausstiegskonto` → Trade-ID → Analyse,
    /// damit gleiche Tickets in zwei Konten nicht dieselbe Analyse bekommen). Ohne Kontonamen und Rohzeilen;
    /// von der Kontonummer nur die letzten vier Stellen, damit Claude die Konten unterscheiden kann
    /// (mehr nur, wenn zwei Konten desselben Brokers auf dieselben vier Stellen enden). `anzeigewaehrung` ist die
    /// Anzeigewährung der Einstellungen, damit Claude die Summen der App nennen kann (Vierter Gegencheck H21).
    /// `kerzenquellen` nennt je Journal-Symbol die Herkunft der Minutenkerzen („MT4“, „Binance“); sie geht mit
    /// einem Hinweis zu Bid oder USDT an jede Ausstiegsanalyse (Doc 59 B9). Das Beispielkonto trägt `beispiel`,
    /// damit der Connector seine erfundenen Trades nicht neben echte Kurse stellt (Doc 59 B2). Playbook-Karten und
    /// abgehakte Kriterien je Trade gehen mit, damit der Review prüfen kann, ob ein Trade nach Plan lief; dazu je
    /// Konto Echtgeld oder Demo (E1) und je Karte Standard-Risiko (E8) und Stand des Kill-Kriteriums (E7).
    /// `scoreRichtwerte` sind die Richtwerte des Scores aus den Einstellungen; in die Datei gehen sie nur, wenn der
    /// Nutzer sie geändert hat (Doc 02 Nr. 78).
    static func export(_ journal: Journal, zeitzone: TimeZone,
                       ausstieg: [String: [String: Ausstiegsanalyse]] = [:],
                       bestExit: [String: [String: BestExit]] = [:],
                       kerzenquellen: [String: String] = [:],
                       anzeigewaehrung: String? = nil,
                       scoreRichtwerte: Leistungsscore.Richtwerte? = nil) throws -> JournalExport {
        let alle = try journal.konten()
        let konten = try alle.map { konto in
            let eintraege = try journal.journaleintraege(konto: konto)
            let andere = alle.filter { $0.broker == konto.broker }.map(\.kontonummer)
            let stellen = JournalExport.endziffern(konto.kontonummer, neben: andere)
            let quellen = try journal.risikoquellen(konto: konto)
            let erwartungen = try journal.markterwartungen(konto: konto)
            let bestand = try journal.tradeBestand(konto: konto, zeitzone: zeitzone)
            let trades = bestand.auswertbareTrades.map { t in
                var mitJournal = t.mitJournal(eintraege[t.id])
                if mitJournal.markterwartung == nil { mitJournal.markterwartung = erwartungen[t.id] }
                return mitRisiko(mitJournal, quellen: quellen)
            }
            let nummer = String(konto.kontonummer.suffix(stellen))
            let analysen = ausstieg[ausstiegskonto(konto.broker, nummer)] ?? [:]
            let besteAusstiege = bestExit[ausstiegskonto(konto.broker, nummer)] ?? [:]
            return JournalExport.Kontodaten(
                broker: konto.broker, kontonummer: nummer, waehrung: konto.waehrung,
                trades: trades,
                geloeschteOrders: try journal.geloeschteOrders(konto: konto).map(\.cancelledAt),
                journal: eintraege.mapValues(\.angaben),
                ziele: try journal.ziele(konto: konto),
                regeln: try journal.handelsregeln(konto: konto),
                ausstieg: trades.compactMap { t in
                    analysen[t.id].map { a in
                        // Herkunft und Hinweis unter dem Schlüssel, unter dem die Kerzen des Trades liegen (H1).
                        let schluessel = t.kerzenschluessel(kontowaehrung: konto.waehrung)
                        let quelle = kerzenquellen[schluessel]
                        return JournalExport.Ausstieg(a, quelle: quelle,
                                                      hinweis: quelle.flatMap { kerzenhinweis(symbol: schluessel, quelle: $0) },
                                                      bestExit: besteAusstiege[t.id])
                    }
                },
                beispiel: Beispieldaten.istBeispiel(konto),
                checklisten: try journal.checklisten(konto: konto).mapValues { $0.erfuellt.sorted() },
                kontoart: konto.kontoart,
                offen: try offeneRegelpositionen(journal, konto: konto, geschlossen: Set(bestand.trades.map(\.id)),
                                                 quellen: quellen))
        }
        // Tonfall aus den Einstellungen (AP11, `Ton`); ohne Wahl gilt in der App „bro“.
        let ton = Ton.aktuell.rawValue
        // Tagesnotizen und verpasste Trades gelten für alle Konten; Bilder bleiben auf dem Mac.
        let notizen = try journal.tagesnotizen(von: Journaltag(jahr: 1970, monat: 1, tag: 1)!,
                                               bis: Journaltag(jahr: 2999, monat: 12, tag: 31)!)
        let verpasst = try journal.verpassteTrades(von: .distantPast, bis: .distantFuture)
        var daten = JournalExport(konten: konten, zeitzone: zeitzone, ton: ton,
                                  tagesnotizen: notizen.map(JournalExport.Notiz.init),
                                  verpassteTrades: verpasst.map(JournalExport.Verpasst.init),
                                  nachrichten: nachrichten(journal), kursverlauf: kursverlauf(),
                                  referenzkurse: referenzkurse(konten, anzeigewaehrung: anzeigewaehrung),
                                  anzeigewaehrung: anzeigewaehrung, scoreRichtwerte: scoreRichtwerte)
        // Karten mit Standard-Risiko (E8) und dem Stand des Kill-Kriteriums je Kontoart (E7); die Prüfung braucht
        // die fertigen Konten mit geplantem Risiko und den EZB-Kursen der Datei.
        let setups = try journal.playbook()
        let risiken = try journal.standardRisikoJeSetup()
        let pruefungen = daten.setuppruefungen(setups)
        let karten = setups.map { JournalExport.Playbookkarte($0, standardRisiko: risiken[$0.name], pruefung: pruefungen) }
        daten.playbook = karten.isEmpty ? nil : karten.sorted { $0.name < $1.name }
        return daten
    }

    /// Jetzt offene Positionen eines Kontos wie `AppModell.offeneRegelpositionen`, damit der Connector offene
    /// Positionen prüft wie die Regel-Ampel (Codex-Review 17.10.2026).
    static func offeneRegelpositionen(_ journal: Journal, konto: Konto, geschlossen: Set<String>,
                                      quellen: Risikoquellen) throws -> [OffenerTrade] {
        let bewegungen = try journal.kontobewegungen(konto: konto)
        let kaeufe = Positionsbildung.bilde(bewegungen.ausfuehrungen,
                                            kapitalmassnahmen: bewegungen.kapitalmassnahmen).offeneKaeufe
        let hand = try journal.offeneManuelleTrades(konto: konto).map { (ticket: $0.ticket, trade: $0.trade) }
        return OffenerTrade.sammle(auszug: try journal.offenePositionenLetzterAuszug(konto: konto)?.positionen ?? [],
                                   kaeufe: kaeufe, hand: hand, geschlossen: geschlossen,
                                   geplant: { quellen.wirksam(ticket: $0)?.betrag })
    }

    /// Trade mit seinem geplanten Risiko (Doc 02 Nr. 64): Angabe am Trade, sonst Standard des Setups, sonst des
    /// Kontos (`Risikoquellen.wirksam`). Ein echter Stop gewinnt im Kern (`Trade.risk`). Der Betrag steht in
    /// Kontowährung und geht an alle Trades: Der Connector rechnet damit bei Trades in fremder Währung erst nach dem
    /// Angleich in die Kontowährung, wie die App (`AppModell.gleicheWaehrungenAn`), und lässt es in einer Abfrage
    /// je Fremdwährung weg (`Anfrage.lies`).
    static func mitRisiko(_ trade: Trade, quellen: Risikoquellen) -> Trade {
        trade.mitGeplantemRisiko(quellen.wirksam(ticket: trade.id)?.betrag)
    }

    /// EZB-Referenzkurse aus dem Zwischenspeicher von TradingRates, nur für die Tage und Währungen der Trades in
    /// fremder Währung; der Connector rechnet damit wie die App in die Kontowährung um. Ohne Speicher keine Kurse.
    private static func referenzkurse(_ konten: [JournalExport.Kontodaten],
                                      anzeigewaehrung: String?) -> [JournalExport.Tageskurse] {
        guard let inhalt = Kursspeicher(datei: Kursspeicher.standardDatei()).lies() else { return [] }
        return JournalExport.referenzkursauszug(Referenzkurse(kurse: inhalt.kurse), fuer: konten,
                                                anzeigewaehrung: anzeigewaehrung)
    }

    /// Was an den Minutenkerzen anders ist als an den Fills, wie die Seite „Ausstieg“ es nennt: MetaTrader liefert den
    /// Geldkurs (Bid) des Brokers, Binance führt kein USD und rechnet in USDT (Doc 59 B9). `nil`, wenn nichts zu sagen ist.
    static func kerzenhinweis(symbol: String, quelle: String) -> String? {
        var teile: [String] = []
        if quelle.contains("MT4") {
            teile.append("MetaTrader-Kurse des eigenen Brokers, Geldkurs (Bid); Abweichung um den Spread möglich.")
        }
        if quelle.localizedCaseInsensitiveContains("binance"), let naeherung = Minutenlader.zuordnung(fuer: symbol)?.naeherung {
            teile.append(naeherung)
        }
        return teile.isEmpty ? nil : teile.joined(separator: " ")
    }

    /// Tageskerzen aus dem Zwischenspeicher der Kurse (TradingQuotes, A1) unter dem Journal-Symbol, für
    /// `hole_kursanalyse` im Connector. Die laufende Kerze kommt mit `laufend` mit. Ohne Speicher keine Reihen.
    private static func kursverlauf() -> [JournalExport.Kursreihe] {
        guard let stand = Verlaufsspeicher(datei: Verlaufsspeicher.standardDatei()).lies() else { return [] }
        return stand.verlaeufe.values.map { v in
            JournalExport.Kursreihe(
                symbol: v.journalSymbol, quelle: v.quelle, waehrung: v.waehrung ?? "unbekannt", stand: v.geladen,
                kerzen: v.kerzen.compactMap { k in
                    Journaltag(k.handelstag).map {
                        Kerze(tag: $0, open: k.eroeffnung, high: k.hoch, low: k.tief, close: k.schluss,
                              volumen: k.volumen, laufend: !k.abgeschlossen)
                    }
                },
                naeherung: v.naeherung)
        }
    }

    /// Meldungen der letzten Tage aus dem Zwischenspeicher der Nachrichtenseite, mit den passenden Begriffen der
    /// Merkliste (gleiche Zuordnung wie die Seite). Nur wenn die Nachrichten eingeschaltet sind; ohne Zwischenspeicher
    /// keine Meldungen. Der Nachrichtendienst schreibt den Export nach jedem Abruf neu.
    private static func nachrichten(_ journal: Journal, jetzt: Date = .now) -> [JournalExport.Meldung] {
        guard UserDefaults.standard.bool(forKey: Nachrichtendienst.schluesselAktiv) else { return [] }
        let seit = jetzt.addingTimeInterval(-Double(JournalExport.nachrichtenTage) * 86_400)
        let meldungen = Zwischenspeicher(datei: Nachrichtendienst.zwischenspeicherDatei).lies(jetzt: jetzt)
            .filter { $0.zeit >= seit }
        let eintraege = ((try? journal.merkliste()) ?? []).filter { $0.status == .aktiv }
        let gruppen = Zuordnung.gruppiert(meldungen, nach: eintraege.map(Nachrichtendienst.begriff))
        var begriffe: [String: [String]] = [:]
        for eintrag in eintraege {
            let name = eintrag.anzeigename.isEmpty ? eintrag.begriff : eintrag.anzeigename
            for m in gruppen[Nachrichtendienst.begriff(eintrag)] ?? [] { begriffe[m.id, default: []].append(name) }
        }
        return meldungen.map { m in
            JournalExport.Meldung(titel: m.titel, anriss: m.anriss, quelle: m.quelle, link: m.link.absoluteString,
                                  zeit: m.zeit, symbole: m.symbole, merkliste: begriffe[m.id] ?? [])
        }
    }

    /// Schreibt `trading-buddy-export.json` in den gewählten Ordner, nach jedem Import und beim Start.
    /// Gibt den Stand als Text für die Einstellungen zurück.
    /// Die Ausstiegsanalysen kommen aus dem letzten Lauf von `aktualisiereAusstieg`, im ersten Schreiben nur für
    /// Trades, zu denen dieser Lauf noch passt (`ohneUeberholteAnalysen`); ändern sie sich oder fehlte eine, schreibt
    /// der neue Lauf die Datei ein zweites Mal.
    @discardableResult @MainActor
    static func schreibe(_ journal: Journal?, zeitzone: TimeZone = .current) -> String {
        guard let journal else { return String(localized: "Export: Journal nicht geöffnet") }
        guard let ordner = gemerkterOrdner() else {
            return UserDefaults.standard.data(forKey: schluessel) == nil
                ? String(localized: "Export: noch kein Ordner gewählt")
                : String(localized: "Export: Ordner nicht erreichbar, bitte neu wählen")
        }
        guard ordner.startAccessingSecurityScopedResource() else {
            return String(localized: "Export: kein Zugriff auf \(ordner.path)")
        }
        defer { ordner.stopAccessingSecurityScopedResource() }
        do {
            let anzeige = UserDefaults.standard.string(forKey: AppModell.anzeigewaehrungSchluessel)
            let quellen = Dictionary(Ausstiegsdienst.geteilt.bestand.map { ($0.symbol, $0.quellen.joined(separator: ", ")) },
                                     uniquingKeysWith: { erste, _ in erste })
            let voll = try export(journal, zeitzone: zeitzone, ausstieg: ausstieg, bestExit: bestExit,
                                  kerzenquellen: quellen, anzeigewaehrung: anzeige,
                                  scoreRichtwerte: ScoreRichtwerteAblage.lies())
            // Analysen des letzten Laufs nur, wo er zum Journal und zu den Kerzen von jetzt passt; die übrigen trägt
            // der Lauf unten mit dem zweiten Schreiben nach (siebte ChatGPT-Prüfung 28.12.2026, H15).
            let dienst = Ausstiegsdienst.geteilt
            let stand = ausstiegStand
            let daten = ohneUeberholteAnalysen(
                voll, letzterLauf: stand?.trades ?? [:],
                kerzenGleich: stand?.kerzen == dienst.stand && stand?.bestand == dienst.bestand,
                kurseGleich: stand?.kurse == voll.angleichskurse)
            if daten == voll { nachtraegeInFolge = 0 }
            try daten.json().write(to: ordner.appending(path: JournalExport.dateiname), options: .atomic)
            let jeKonto = Dictionary(daten.konten.map { (ausstiegskonto($0.broker, $0.kontonummer), $0.trades) },
                                     uniquingKeysWith: { erste, _ in erste })
            let waehrungen = Dictionary(daten.konten.map { (ausstiegskonto($0.broker, $0.kontonummer), $0.waehrung) },
                                        uniquingKeysWith: { erste, _ in erste })
            aktualisiereAusstieg(jeKonto, waehrungen: waehrungen, kurse: daten.angleichskurse, journal: journal,
                                 zeitzone: zeitzone, nachtragen: daten != voll)
            let trades = daten.konten.reduce(0) { $0 + $1.trades.count }
            return String(localized: "Export: \(trades) Trades aus \(daten.konten.count) Konten, \(Date.now.formatted(date: .omitted, time: .shortened))")
        } catch {
            return String(localized: "Export: Fehler \(error.localizedDescription)")
        }
    }

    /// Die Datei für das erste Schreiben eines Anstoßes: `daten` ohne Ausstiegsanalyse und Best-Exit der Trades, zu
    /// denen der letzte Lauf nicht mehr passt. Vorher stand ein Trade mit neuem Plan oder neuem Stop bis zum zweiten
    /// Schreiben neben Best-Exit und Analyse zum alten, etwa 1 R am Trade neben 2 R im Best-Exit (siebte
    /// ChatGPT-Prüfung 28.12.2026, H15). Ein Eintrag bleibt, wenn der Trade dem des letzten Laufs gleicht
    /// (`letzterLauf`: Schlüssel `ausstiegskonto` → Trades), die Kerzen dieselben sind und, bei einem Trade in fremder
    /// Währung ohne Risiko aus einem Stop, auch die EZB-Kurse: Nur ihn rechnet `bestExits` nach dem Angleich. Ein
    /// fehlender Eintrag liest sich in der Erweiterung wie ein Trade ohne Kerzen, bis das zweite Schreiben ihn bringt.
    static func ohneUeberholteAnalysen(_ daten: JournalExport, letzterLauf: [String: [Trade]],
                                       kerzenGleich: Bool, kurseGleich: Bool) -> JournalExport {
        var ergebnis = daten
        for i in ergebnis.konten.indices {
            let konto = ergebnis.konten[i]
            guard let eintraege = konto.ausstieg else { continue }
            // Je ID alle Trades: Gleiche Listen geben so immer gleiche Gruppen, auch in anderer Reihenfolge der IDs.
            let lauf = letzterLauf[ausstiegskonto(konto.broker, konto.kontonummer)] ?? []
            let vorher = Dictionary(grouping: lauf) { $0.id }
            let jetzt = Dictionary(grouping: konto.trades) { $0.id }
            let waehrung = konto.waehrung.uppercased()
            let bleibt = eintraege.filter { eintrag in
                guard kerzenGleich, let trades = jetzt[eintrag.tradeID], vorher[eintrag.tradeID] == trades else {
                    return false
                }
                return kurseGleich || trades.allSatisfy {
                    $0.stopRisiko != nil || $0.waehrung(kontowaehrung: waehrung) == waehrung
                }
            }
            ergebnis.konten[i].ausstieg = bleibt.isEmpty ? nil : bleibt
        }
        return ergebnis
    }

    /// Ausstiegsanalysen (Doc 39, B4) zum Stand `ausstiegStand`, für den nächsten Export; je Konto, weil
    /// Tickets nur innerhalb eines Kontos eindeutig sind (Befund G25, Doc 49).
    @MainActor private static var ausstieg: [String: [String: Ausstiegsanalyse]] = [:]
    /// Best-Exit (`BestExit`) aus denselben Minutenkerzen, je Konto wie `ausstieg`.
    @MainActor private static var bestExit: [String: [String: BestExit]] = [:]

    /// Schlüssel eines Kontos im Export: Broker und die exportierten Endziffern (`JournalExport.endziffern`
    /// macht sie je Broker eindeutig).
    static func ausstiegskonto(_ broker: String, _ nummer: String) -> String { broker + "\u{1F}" + nummer }
    @MainActor private static var ausstiegStand: Ausstiegsstand?
    @MainActor private static var ausstiegLaeuft = false
    /// Während eines Laufs kam ein neuer Export: danach noch einmal mit dessen Trades rechnen.
    @MainActor private static var ausstiegNachlauf = false
    /// Wie oft in Folge ein Lauf nur geschrieben hat, um weggelassene Analysen nachzutragen (`nachtragen`). Mehr als
    /// einmal heißt: Zwei Exporte desselben Journals tragen nicht dieselben Trades, kein Lauf passt je zu seinem
    /// eigenen zweiten Schreiben. Dann hört der Nachtrag auf, statt dass Schreiben und Rechnen sich endlos anstoßen.
    @MainActor private static var nachtraegeInFolge = 0

    /// Wozu die Analysen passen: Kerzenspeicher, Trades und die EZB-Kurse der Datei (Best-Exit rechnet einen Trade
    /// in fremder Währung mit geplantem Risiko nach dem Angleich). Gleich bleibt gleich, dann rechnet nichts neu.
    private struct Ausstiegsstand: Equatable {
        var kerzen: Int
        var bestand: [Kerzenbestand]
        var trades: [String: [Trade]]
        var kurse: Referenzkurse?
    }

    /// Rechnet die Ausstiegsanalysen im Hintergrund wie die Seite „Ausstieg“ (`Ausstiegsdienst`, Minutenkerzen
    /// auf dem Mac) und schreibt den Export neu, wenn sich etwas geändert hat. Liest die Kerzen nur, wenn sich
    /// Speicher oder Trades seit dem letzten Lauf geändert haben, nicht bei jedem Nachrichtenabruf.
    /// - Parameter nachtragen: Das erste Schreiben hat Analysen weggelassen (`ohneUeberholteAnalysen`): Dann schreibt
    ///   der Lauf auch, wenn er dieselben Analysen wie der letzte ergibt, sonst fehlten sie der Datei weiter (H15).
    @MainActor
    private static func aktualisiereAusstieg(_ trades: [String: [Trade]], waehrungen: [String: String],
                                             kurse: Referenzkurse?, journal: Journal, zeitzone: TimeZone,
                                             nachtragen: Bool) {
        guard !ausstiegLaeuft else {
            ausstiegNachlauf = true
            return
        }
        ausstiegLaeuft = true
        ausstiegNachlauf = false
        Task { @MainActor in
            let dienst = Ausstiegsdienst.geteilt
            await dienst.ladeBestand()
            let stand = Ausstiegsstand(kerzen: dienst.stand, bestand: dienst.bestand, trades: trades, kurse: kurse)
            guard stand != ausstiegStand else {
                ausstiegLaeuft = false
                if ausstiegNachlauf { schreibe(journal, zeitzone: zeitzone) }
                return
            }
            var neu: [String: [String: Ausstiegsanalyse]] = [:]
            var neuBest: [String: [String: BestExit]] = [:]
            for (konto, liste) in trades {
                let waehrung = waehrungen[konto] ?? ""
                let analysen = await dienst.analysen(liste, kontowaehrung: waehrungen[konto])
                if !analysen.isEmpty { neu[konto] = analysen }
                let mitAnalyse = liste.filter { analysen[$0.id] != nil }
                let besteAusstiege = await Task.detached {
                    ExportOrdner.bestExits(mitAnalyse, kontowaehrung: waehrung, kurse: kurse)
                }.value
                if !besteAusstiege.isEmpty { neuBest[konto] = besteAusstiege }
            }
            ausstiegStand = stand
            ausstiegLaeuft = false
            let geaendert = neu != ausstieg || neuBest != bestExit || ausstiegNachlauf
            if geaendert || (nachtragen && nachtraegeInFolge < 1) {
                nachtraegeInFolge = geaendert ? 0 : nachtraegeInFolge + 1
                ausstieg = neu
                bestExit = neuBest
                schreibe(journal, zeitzone: zeitzone)
            }
        }
    }

    /// Best-Exit der Trades mit R aus den gespeicherten Minutenkerzen (Tradezella-Vergleich, Doc 02 Nr. 65),
    /// nach Trade-ID. Je Kerzenschlüssel (`Trade.kerzenschluessel`) in zeitlicher Reihenfolge wie `Ausstiegsdienst`:
    /// Jede Monatsdatei wird einmal gelesen und verworfen, sobald kein späterer Trade sie braucht. Ohne R, ohne
    /// Uhrzeit oder ohne Kerze fehlt der Trade.
    /// - Parameter kurse: EZB-Kurse der Export-Datei, mit denen auch die Erweiterung angleicht. Ohne Vorgabewert:
    ///   Kämen sie beim Aufruf nicht an, fehlten die Trades in fremder Währung im Export wieder still.
    static func bestExits(_ trades: [Trade], kontowaehrung: String, kurse: Referenzkurse?,
                          speicher: Zeitkerzenspeicher = Zeitkerzenspeicher()) -> [String: BestExit] {
        var ergebnis: [String: BestExit] = [:]
        // R aus dem Stop, oder angenommen aus dem geplanten Risiko (Kern 0.26.0). Das steht in Kontowährung: Ein Trade
        // in fremder Währung ohne Risiko aus einem Stop rechnet deshalb in der Fassung nach dem Angleich, wie ihn die
        // Erweiterung sieht (`Waehrungsangleich.fuerR`); ohne Kurs am Schlusstag fehlt er. Vorher fehlte er immer und
        // stand in der Erweiterung als „ohne Minutenkerzen“ (sechste ChatGPT-Prüfung 27.12.2026, G9).
        let konto = kontowaehrung.uppercased()
        let passend = Waehrungsangleich(trades, kontowaehrung: konto, kurse: kurse).fuerR(trades)
            .filter { !$0.nurDatum && $0.risk != nil }
        // Gelesen wird unter dem Schlüssel des Trades: „BTC“ gegen USDT unter „BTC/USDT“, nicht unter „BTC“ mit den
        // Euro-Kerzen (siebte ChatGPT-Prüfung 28.12.2026, H1). `passend` trägt die Währung nach dem Angleich als
        // `kurswaehrung`.
        let gruppen = Dictionary(grouping: passend) { $0.kerzenschluessel(kontowaehrung: konto) }
        for (symbol, gruppe) in gruppen {
            var geladen: [String: [Zeitkerze]] = [:]
            for trade in gruppe.sorted(by: { $0.openTime < $1.openTime }) {
                let bis = max(trade.openTime, trade.closeTime)
                let monate = Zeitkerzenspeicher.monate(von: trade.openTime.addingTimeInterval(-86_400), bis: bis)
                guard let erster = monate.first else { continue }
                geladen = geladen.filter { $0.key >= erster }
                var kerzen: [Zeitkerze] = []
                for monat in monate {
                    if geladen[monat] == nil { geladen[monat] = speicher.kerzen(symbol: symbol, monat: monat) }
                    kerzen += (geladen[monat] ?? []).filter {
                        $0.ende > trade.openTime && $0.beginn <= bis
                    }
                }
                if let best = BestExit(trade: trade, kerzen: kerzen) { ergebnis[trade.id] = best }
            }
        }
        return ergebnis
    }
}
#endif
