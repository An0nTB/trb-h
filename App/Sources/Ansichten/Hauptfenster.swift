import SwiftUI
import TradingCore
import TradingStore

/// Bereiche der App (Doc 10, Aufbau A): Seitenleiste am Mac und iPad, Tab-Leiste am iPhone.
enum Bereich: String, Identifiable, Hashable {
    case uebersicht, trades, kennzahlen, fehlermuster, kalender, tag, steuer, nachrichten, kurschart, boersenuhr, positionsrechner, importieren, konten, einstellungen, mehr, ziele, lernen, ausstieg, analyse, handelsideen

    var id: String { rawValue }

    /// Seitenleiste, Abschnitt „Journal“.
    static let journal: [Bereich] = [.uebersicht, .tag, .trades, .kennzahlen, .fehlermuster, .ausstieg, .ziele, .kalender, .steuer]
    /// Seitenleiste, Abschnitt „Markt“ (Börsenuhr nach Tims Wunsch vom 01.10.2026, Positionsrechner aus #47, Analyse
    /// nach Tims Wunsch vom 05.10.2026; nicht in Aufbau A gezeichnet). Handelsideen nach Tims Auftrag vom 23.12.2026
    /// (Doc 74, Doc 02 Nr. 89 bis 96).
    static let markt: [Bereich] = [.nachrichten, .kurschart, .analyse, .handelsideen, .boersenuhr, .positionsrechner]
    /// Seitenleiste, Abschnitt „Daten“.
    static let daten: [Bereich] = [.importieren, .konten]
    /// Seitenleiste, Abschnitt „Wissen“ (Lernbereich, Stand-Doc 40).
    static let wissen: [Bereich] = [.lernen]
    /// Tab-Leiste am iPhone.
    static let tabs: [Bereich] = [.uebersicht, .trades, .kennzahlen, .kalender, .mehr]
    /// Einträge unter „Mehr“ am iPhone.
    static let unterMehr: [Bereich] = [.tag, .fehlermuster, .ausstieg, .ziele, .steuer, .nachrichten, .kurschart, .analyse, .handelsideen, .boersenuhr, .positionsrechner, .importieren, .konten, .lernen, .einstellungen]

    var titel: LocalizedStringKey {
        switch self {
        case .uebersicht: "Übersicht"
        case .trades: "Trades"
        case .kennzahlen: "Auswertung"
        case .fehlermuster: "Fehlermuster"
        case .ziele: "Ziele"
        case .ausstieg: "Ausstieg"
        case .kalender: "Kalender"
        case .tag: "Tag"
        case .steuer: "Steuer"
        case .nachrichten: "Nachrichten"
        case .kurschart: "Kurschart"
        case .analyse: "Analyse"
        case .handelsideen: "Handelsideen"
        case .boersenuhr: "Börsenuhr"
        case .positionsrechner: "Positionsrechner"
        case .importieren: "Import"
        case .konten: "Konten und Kosten"
        case .einstellungen: "Einstellungen"
        case .mehr: "Mehr"
        case .lernen: "Lernen"
        }
    }

    var symbol: String {
        switch self {
        case .uebersicht: "square.grid.2x2"
        case .trades: "list.bullet.rectangle"
        case .kennzahlen: "chart.bar.xaxis"
        case .fehlermuster: "exclamationmark.triangle"
        case .ziele: "target"
        case .ausstieg: "scope"
        case .kalender: "calendar"
        case .tag: "sun.max"
        case .steuer: "percent"
        case .nachrichten: "newspaper"
        case .kurschart: "chart.xyaxis.line"
        case .analyse: "text.magnifyingglass"
        case .handelsideen: "lightbulb"
        case .boersenuhr: "clock"
        case .positionsrechner: "plus.forwardslash.minus"
        case .importieren: "square.and.arrow.down"
        case .konten: "building.columns"
        case .einstellungen: "gear"
        case .mehr: "ellipsis"
        case .lernen: "book"
        }
    }
}

/// Wurzel des Hauptfensters: wählt zwischen Seitenleiste und Tab-Leiste und zeigt Fehler.
struct Hauptfenster: View {
    @Environment(AppModell.self) private var modell
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var breite
    #endif

    var body: some View {
        Group {
            if let startfehler = modell.startfehler, modell.journal == nil {
                // Journal-Datei beschädigt oder aus neuerer Version (AP9 #225): Ausweg statt leerer Seiten
                StartfehlerView(fehler: startfehler)
            } else {
                seiten
            }
        }
        .alert("Fehler", isPresented: fehlerSichtbar) {
            Button("OK") { modell.fehler = nil }
        } message: {
            Text(verbatim: modell.fehler ?? "")
        }
        .fragBradBlatt() // Frag Henry (Doc 31): an der Wurzel, damit es auch in der Tab-Leiste am iPhone wirkt
        .hilfeBlaetter() // Hilfe › Erste Schritte, Problem melden (Nachtpaket AP11)
        .aktualisierungsHinweis() // neue Version für Tester, höchstens einmal am Tag geprüft (Doc 51)
        .erweiterungsHinweis() // Erweiterung mit anderem Rechenkern als die App (E9)
        .startmeldung(modell) // nach dem Ausweg: wo die alte Datei liegt
        // Handelsideen H3 (Doc 74): Marktbild-Datei für die Erweiterung jede Minute; läuft je Programm einmal.
        .task { await Handelsideendienst.geteilt.laufe(modell) }
    }

    @ViewBuilder private var seiten: some View {
        #if os(iOS)
        if breite == .compact {
            TabLeiste()
        } else {
            Seitenleiste()
        }
        #else
        Seitenleiste()
        #endif
    }

    private var fehlerSichtbar: Binding<Bool> {
        Binding(get: { modell.fehler != nil }, set: { if !$0 { modell.fehler = nil } })
    }
}

/// Mac und iPad: Seitenleiste mit den Abschnitten Journal und Daten, Konto-Zeile unten.
struct Seitenleiste: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema

    var body: some View {
        NavigationSplitView {
            // Konto-Zeile unter der List statt als safeAreaInset: Der Inset ließ AppKit die Seitenleiste bei jedem
            // Layout-Pass neu messen (Startabsturz 02.10.2026, Update-Constraints-Schleife; Befund Codex und AP11).
            VStack(spacing: 0) {
                List(selection: auswahl) {
                    Section("Journal") {
                        ForEach(Bereich.journal) { bereich in
                            Label(bereich.titel, systemImage: bereich.symbol)
                                .listItemTint(thema.akzent)
                                .tag(bereich)
                                .inNeuemFenster(bereich) // P12 Eigene Fenster
                        }
                    }
                    Section("Markt") {
                        ForEach(Bereich.markt) { bereich in
                            Label(bereich.titel, systemImage: bereich.symbol)
                                .listItemTint(thema.akzent)
                                .tag(bereich)
                                .inNeuemFenster(bereich) // P12 Eigene Fenster
                        }
                    }
                    Section("Daten") {
                        ForEach(Bereich.daten) { bereich in
                            // Ohne .badge: Mit dem Modifier ließen sich „Import“ und „Konten und Kosten“ am Mac nicht
                            // mehr anklicken (Tim 04.10.2026). Die Zahl wartender Dateien (Doc 55 J21) steht im Label.
                            Label {
                                HStack {
                                    Text(bereich.titel)
                                    Spacer(minLength: 0)
                                    if bereich == .importieren, wartendeDateien > 0 {
                                        Text(verbatim: "\(wartendeDateien)")
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: bereich.symbol)
                            }
                            .listItemTint(thema.akzent)
                            .tag(bereich)
                            .inNeuemFenster(bereich) // P12 Eigene Fenster
                        }
                    }
                    Section("Wissen") {
                        ForEach(Bereich.wissen) { bereich in
                            Label(bereich.titel, systemImage: bereich.symbol)
                                .listItemTint(thema.akzent)
                                .tag(bereich)
                                .inNeuemFenster(bereich) // P12 Eigene Fenster
                        }
                    }
                }
                .listStyle(.sidebar)
                Divider()
                KontoZeile()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .navigationTitle("Henry")
            .navigationSplitViewColumnWidth(min: 180, ideal: Abstand.seitenleiste)
        } detail: {
            BereichInhalt(bereich: modell.bereich)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(thema.grund)
        }
        #if os(macOS)
        .frame(minWidth: 900, minHeight: 600)
        #endif
    }

    private var auswahl: Binding<Bereich?> {
        Binding(get: { modell.bereich }, set: { if let bereich = $0 { modell.bereich = bereich } })
    }

    /// Dateien aus dem Import-Ordner, die auf eine Antwort warten (Import-Ordner-Thread, Doc 45).
    private var wartendeDateien: Int {
        #if os(macOS)
        Importordner.geteilt.rueckfragen.count
        #else
        0
        #endif
    }
}

/// Konto-Zeile unten in der Seitenleiste: Konto wählen, Währung und Anzahl Trades.
struct KontoZeile: View {
    @Environment(AppModell.self) private var modell
    @AppStorage(Ton.schluessel) private var ton = Ton.henry

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.raster / 2) {
            if modell.konten.isEmpty {
                Label("Noch kein Konto", systemImage: "building.columns")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Auswahlknopf("Konto", anzeige: kontoText, auswahl: kontoAuswahl, mitHintergrund: false) {
                    ForEach(modell.konten, id: \.id) { konto in
                        Text(verbatim: kontoName(konto)).tag(konto.id)
                    }
                }
                Text(verbatim: "\(modell.waehrung) · \(String(localized: "\(modell.alleTrades.count) Trades"))") // Plural über den Katalog (Doc 52 H13)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if modell.beispielkonto != nil {
                    // Beispieldaten für Tester: mit einem Klick fort, echte Konten bleiben (Hauptthread 03.10.2026).
                    Button("Beispieldaten entfernen", systemImage: "trash") {
                        do {
                            try modell.entferneBeispieldaten()
                        } catch {
                            modell.fehler = String(localized: "Beispieldaten: \(error.localizedDescription)")
                        }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help(ton.text("Entfernt das Beispielkonto und seine Tagesnotiz; eigene Konten bleiben unverändert.",
                                   henry: "Das Beispielkonto geht. Eigene Konten bleiben, wo sie sind."))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Abstand.kachelAbstand)
        .padding(.vertical, Abstand.raster * 2)
    }

    private var kontoAuswahl: Binding<Int64?> {
        Binding(get: { modell.konto?.id }, set: { modell.waehleKonto($0) })
    }

    private var kontoText: String {
        modell.konto.map(kontoName) ?? ""
    }

    /// Demo- und Paper-Konten tragen den Zusatz, damit niemand Demo-Zahlen für Echtgeld hält (E1).
    private func kontoName(_ konto: Konto) -> String {
        let name = "\(konto.broker) · \(konto.kontoname)"
        return konto.kontoart == .demo ? name + " · " + String(localized: "Demo") : name
    }
}

#if os(iOS)
/// iPhone: Tab-Leiste Übersicht, Trades, Kennzahlen, Kalender, Mehr (Doc 10, Abschnitt 8).
struct TabLeiste: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema

    var body: some View {
        TabView(selection: tabAuswahl) {
            ForEach(Bereich.tabs) { bereich in
                Tab(bereich.titel, systemImage: bereich.symbol, value: bereich) {
                    NavigationStack {
                        BereichInhalt(bereich: bereich)
                            .background(thema.grund)
                    }
                }
            }
        }
    }

    /// Bereiche ohne eigenen Tab (Fehlermuster, Import, Konten, Einstellungen) liegen unter „Mehr“.
    private var tabAuswahl: Binding<Bereich> {
        Binding(get: { Bereich.tabs.contains(modell.bereich) ? modell.bereich : .mehr },
                set: { modell.bereich = $0 })
    }
}
#endif

/// Inhalt eines Bereichs, gleich für Seitenleiste und Tab-Leiste.
struct BereichInhalt: View {
    let bereich: Bereich
    @Environment(AppModell.self) private var modell

    var body: some View {
        switch bereich {
        case .uebersicht: UebersichtView()
        case .trades: TradesView()
        case .kennzahlen: KennzahlenView()
        case .fehlermuster: FehlermusterView()
        case .ziele: ZieleView()
        case .ausstieg: AusstiegView() // Ausstiegsanalyse B3 (Doc 39, Stand-Doc 42)
        case .kalender: KalenderView()
        case .tag: TagView() // Paket P7 (#65); dauerhafte Ablage folgt mit TradingStore v8
        case .steuer: SteuerView()
        case .nachrichten: NachrichtenView()
        case .kurschart: KurschartView() // Kurse-Thread, Stand-Doc 20 Abschnitt 11
        case .analyse: AnalyseView() // Wert wählen, Frag Henry „Wert analysieren“ (Tim 05.10.2026)
        case .handelsideen: HandelsideenView() // Handelsideen H3 (Doc 74)
        case .boersenuhr: BoersenuhrView()
        case .positionsrechner:
            // Kontostand kennt die App nicht (die Kapitalkurve startet bei 0), der Nutzer trägt ihn ein.
            PositionsrechnerView(kontogroesse: nil, waehrung: modell.waehrung)
        case .importieren: ImportView()
        case .konten: KontenView()
        case .einstellungen: EinstellungenView()
        case .mehr: MehrListe()
        case .lernen: LernenView() // Lernbereich Trading-Wissen (Stand-Doc 40)
        }
    }
}

/// „Mehr“ am iPhone: Liste der Bereiche ohne eigenen Tab.
struct MehrListe: View {
    var body: some View {
        List(Bereich.unterMehr) { bereich in
            NavigationLink(value: bereich) {
                Label(bereich.titel, systemImage: bereich.symbol)
            }
        }
        .navigationTitle("Mehr")
        .navigationDestination(for: Bereich.self) { bereich in
            BereichInhalt(bereich: bereich)
        }
    }
}
