import SwiftUI
import TradingClock
import TradingCore
import TradingIdeas

/// Reiter „Handelsideen“ unter Markt (Paket H3, Doc 74, Doc 02 Nr. 89 bis 96): Werteliste, Marktbild je Wert,
/// Niveaus von Hand, die geprüften Ideen aus Claude und der Knopf „Analyse holen“. Henry rechnet, Claude schätzt
/// ein; jede Idee hat Henry geprüft, bevor sie hier steht. Bilanz und Auflösung folgen mit Paket H4.
struct HandelsideenView: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema
    @State private var dienst = Handelsideendienst.geteilt
    @State private var neuerWert = ""
    @State private var meldung: String?
    @State private var handFuer: Ideenwert?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Abstand.kachelAbstand) {
                Kopfzeile("Handelsideen", untertitel: untertitel) {
                    if dienst.eingeschaltet && Self.amMac { analyseKnopf }
                }
                HandelsideenHinweis()
                if !Self.amMac {
                    Platzhalter(titel: "Handelsideen gibt es vorerst nur am Mac", symbol: Bereich.handelsideen.symbol,
                                text: "Claude liest das Marktbild über die Erweiterung in Claude Desktop, und die gibt es nur am Mac.")
                } else if let meldung {
                    Text(verbatim: meldung).font(.callout).foregroundStyle(thema.textSchwach)
                }
                if !Self.amMac {
                    EmptyView()
                } else if dienst.eingeschaltet {
                    eingeschaltet
                } else {
                    Platzhalter(titel: "Handelsideen sind ausgeschaltet", symbol: Bereich.handelsideen.symbol,
                                text: "Einschalten unter Einstellungen › Claude. Dann rechnet Henry das Marktbild und zeigt die geprüften Ideen.")
                    Button("Einschalten") {
                        dienst.setzeEingeschaltet(true)
                        dienst.aktualisiere(modell)
                    }
                }
            }
            .padding(Abstand.seitenrand)
        }
        .task { dienst.aktualisiere(modell) }
        .sheet(item: $handFuer) { wert in
            HandniveausBlatt(wert: wert, plan: dienst.ergebnisse.first { $0.wert.symbol == wert.symbol }?.plan)
        }
    }

    /// Am iPhone und iPad gibt es weder Export-Ordner noch Erweiterung (H3 nur am Mac). Als Wert und nicht als
    /// `#if`, damit die Texte im macOS-Bau stehen und der Textkatalog sie kennt.
    static let amMac: Bool = {
        #if os(macOS)
        true
        #else
        false
        #endif
    }()

    private var untertitel: String? {
        let tage = Set(dienst.ergebnisse.compactMap { $0.plan?.handelstag })
        guard tage.count == 1, let tag = tage.first else { return nil }
        return HandelsideenFormat.tag(tag)
    }

    @ViewBuilder private var eingeschaltet: some View {
        #if os(macOS)
        if ExportOrdner.gemerkterOrdner() == nil {
            Label("Noch kein Export-Ordner: Claude sieht das Marktbild erst, wenn einer gewählt ist.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
        }
        #endif
        werteKarte
        ForEach(dienst.ergebnisse, id: \.wert.symbol) { ergebnis in
            MarktbildKarte(ergebnis: ergebnis) { handFuer = ergebnis.wert }
        }
        IdeenKarte(anzeige: dienst.anzeige, fehler: dienst.ideenfehler)
        if let stand = dienst.dateistand {
            Text(verbatim: stand).font(Schrift.beschriftung).foregroundStyle(thema.textSchwach)
        }
    }

    // MARK: Werte

    private var werteKarte: some View {
        Karte("Werte") {
            VStack(alignment: .leading, spacing: Abstand.kachelAbstand) {
                if let werte = dienst.werte, !werte.isEmpty {
                    ForEach(werte) { wert in WertZeile(wert: wert, boersen: boersen) }
                } else {
                    Text("Noch keine Werte. Der Vorschlag nimmt die Werte deiner Trades der letzten 30 Tage, offene Positionen und die Merkliste, höchstens acht.")
                        .font(.callout)
                        .foregroundStyle(thema.textSchwach)
                    Button("Vorschlag übernehmen") { uebernimmVorschlag() }
                        .disabled(vorschlag.isEmpty)
                }
                HStack(spacing: Abstand.kachelAbstand) {
                    TextField("Wert, etwa DE40", text: $neuerWert)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                        .onSubmit(nimmAuf)
                    Button("Wert hinzufügen", action: nimmAuf)
                        .disabled(neuerWert.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("Schreib den Namen so wie in deinem Journal. Niveaus von Hand haben Vorrang vor Tageskerzen.")
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
            }
        }
    }

    /// Nur Börsen mit Handelstagen; Krypto rund um die Uhr und Forex als Wochensitzung zählen wie „ohne Börse“.
    private var boersen: [Boerse] {
        let jetzt = Date()
        return (modell.boersen.verfuegbar?.boersen ?? []).filter { Marktbildbau.taugt($0, um: jetzt) }
    }

    private var vorschlag: [String] {
        Marktbildbau.vorschlagsliste(
            trades: modell.alleTrades.map { (symbol: $0.symbol, zeit: $0.closeTime) },
            positionen: modell.offenePositionen.map(\.symbol),
            merkliste: modell.nachrichten.aktiveEintraege.filter { $0.art == .symbol }.map(\.begriff),
            jetzt: Date())
    }

    private func uebernimmVorschlag() {
        dienst.setzeWerte(vorschlag.map(Marktbildbau.vorschlag))
        dienst.aktualisiere(modell)
    }

    private func nimmAuf() {
        switch dienst.nimmAuf(neuerWert) {
        case .aufgenommen:
            neuerWert = ""
            meldung = nil
            dienst.aktualisiere(modell)
        case .name(let fehler): meldung = HandelsideenFormat.namensfehler(fehler)
        case .doppelt: meldung = String(localized: "Dieser Wert steht schon in der Liste.")
        case .voll: meldung = String(localized: "Höchstens acht Werte, damit ein Lauf lesbar bleibt.")
        }
    }

    // MARK: Analyse holen

    private var hatMarktbild: Bool { dienst.ergebnisse.contains { $0.bild != nil } }

    @ViewBuilder private var analyseKnopf: some View {
        Button("Analyse holen", systemImage: "bubble.left.and.text.bubble.right") { holeAnalyse() }
            .disabled(!hatMarktbild)
            .help("Öffnet Claude mit der Bitte um Handelsideen. Claude liest das Marktbild über die Erweiterung, Henry prüft jede Idee.")
    }

    private func holeAnalyse() {
        let text = HandelsideenFormat.frage
        #if os(macOS)
        guard ExportOrdner.gemerkterOrdner() != nil else {
            meldung = String(localized: "Erst einen Export-Ordner wählen, sonst sieht Claude das Marktbild nicht.")
            return
        }
        if let projekt = ClaudeProjekt.ziel {
            meldung = ClaudeProjekt.oeffne(projekt, text: text)
                ? String(localized: "Frage kopiert, in Claude mit ⌘V einfügen und senden.")
                : String(localized: "Claude Desktop ist auf diesem Mac nicht installiert. Die Frage liegt in der Zwischenablage. Installiere Claude Desktop, nur dort liest Claude dein Journal.")
        } else if !FragBradOeffner.oeffneClaude(text) {
            FragBradOeffner.kopiere(text)
            meldung = String(localized: "Claude Desktop ist auf diesem Mac nicht installiert. Die Frage liegt in der Zwischenablage. Installiere Claude Desktop, nur dort liest Claude dein Journal.")
        }
        #else
        FragBradOeffner.kopiere(text)
        meldung = String(localized: "Die Frage liegt in der Zwischenablage.")
        #endif
    }
}

/// Pflichtsatz und Kennzeichnung der Probe im Kopf des Reiters (Doc 02 Nr. 62, Doc 74 P9 und P10).
struct HandelsideenHinweis: View {
    @Environment(\.thema) private var thema

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.raster) {
            Text("Einschätzungen von Claude sind keine Anlageberatung und können falsch sein.")
                .font(.callout)
                .fontWeight(.semibold)
            Text("Probe, noch nicht bewertet: Bis 50 ausgelöste Ideen aufgelöst sind oder bis 31.03.2027 sind die Ideen ein Versuch auf Papier. Liegt der Erwartungswert dann bei 0 R oder darunter, zeigt Henry keine Einstiege mehr.")
                .font(Schrift.beschriftung)
                .foregroundStyle(thema.textSchwach)
        }
    }
}

/// Ein Wert der Liste: Name, Wertklasse, Börse, Entfernen.
private struct WertZeile: View {
    let wert: Ideenwert
    let boersen: [Boerse]
    @Environment(AppModell.self) private var modell
    @State private var dienst = Handelsideendienst.geteilt

    var body: some View {
        HStack(spacing: Abstand.kachelAbstand) {
            Text(verbatim: wert.symbol)
                .font(.body.monospaced())
                .frame(minWidth: 90, alignment: .leading)
            Picker("Wertklasse", selection: klasse) {
                ForEach(Wertklasse.allCases, id: \.self) { k in
                    Text(verbatim: HandelsideenFormat.klasse(k)).tag(k)
                }
            }
            .fixedSize()
            Picker("Börse", selection: boerse) {
                Text("ohne Börse").tag(String?.none)
                ForEach(boersen) { b in Text(verbatim: b.name).tag(String?.some(b.id)) }
            }
            .fixedSize()
            Spacer(minLength: 0)
            Button("Entfernen", systemImage: "minus.circle") {
                dienst.entferne(wert.symbol)
                dienst.aktualisiere(modell)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
    }

    private var klasse: Binding<Wertklasse> {
        Binding(get: { wert.klasse }, set: { neu in
            var w = wert
            w.klasse = neu
            if neu == .krypto { w.boerse = nil }
            dienst.aendere(w)
            dienst.aktualisiere(modell)
        })
    }

    private var boerse: Binding<String?> {
        Binding(get: { wert.boerse }, set: { neu in
            var w = wert
            w.boerse = neu
            dienst.aendere(w)
            dienst.aktualisiere(modell)
        })
    }
}
