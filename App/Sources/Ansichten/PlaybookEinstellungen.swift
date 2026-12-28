import SwiftUI
import TradingCore
import TradingStore

/// Reiter „Playbook“ der Einstellungen (Doc 18 F3, Doc 23; Migration v7 aus AP9 #59): eine Karte je Setup mit
/// Kriterien, Stop- und Zielregel, Marktumfeld, Notiz und Status (Test, Aktiv, Pausiert). Karten gelten für alle
/// Konten; die Häkchen je Trade setzt du im Inspektor der Trade-Liste. Entwurf mit Speichern und Verwerfen wie
/// bei „Regeln“, weil die Karten in der Datenbank liegen und die Speicherung Namen und Kriterien prüft.
struct PlaybookEinstellungen: View {
    @AppStorage(Ton.schluessel) private var ton = Ton.henry
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema
    /// Gewählte Karte (Datenbank-ID) oder `nil` für eine neue Karte.
    @State private var auswahl: Int64?
    @State private var entwurf = Setup(name: "")
    /// Stand der Karte beim Laden; der Vergleich damit schaltet Speichern und Verwerfen frei.
    @State private var basis = Setup(name: "")
    @State private var meldung: String?
    @State private var meldungIstFehler = false
    @State private var loeschenBestaetigen = false
    /// Standard-Risiko der Karte (Doc 02 Nr. 64); eigener Wert in der Datenbank, gespeichert mit der Karte.
    @State private var risiko: Decimal?
    @State private var risikoBasis: Decimal?
    /// Kill-Kriterium der Karten über alle Konten (E7), gelesen beim Laden und nach dem Speichern.
    @State private var pruefungen: [Setuppruefung] = []

    var body: some View {
        Group {
            Section {
                Picker("Karte", selection: $auswahl) {
                    Text("Neue Karte").tag(Int64?.none)
                    ForEach(modell.playbook, id: \.id) { karte in
                        Text(verbatim: karte.name).tag(karte.id)
                    }
                }
                hinweis("Eine Karte je Setup: Bedingungen für den Einstieg, Stop- und Zielregel. Der Name verbindet die Karte mit dem Feld „Setup“ im Journal; im Inspektor der Trade-Liste hakst du die Kriterien je Trade ab.")
            }
            Section("Setup") {
                TextField("Name", text: $entwurf.name, prompt: Text("z. B. Ausbruch"))
                Picker("Status", selection: $entwurf.status) {
                    ForEach(Setup.Status.allCases, id: \.self) { status in
                        Text(verbatim: Setupformat.status(status)).tag(status)
                    }
                }
                .pickerStyle(.segmented)
                hinweis(verbatim: statusHinweis)
            }
            kriterienAbschnitt
            Section("Regeln der Karte") {
                textfeld("Stop-Regel", optional(\.stopRegel), prompt: "z. B. unter das Tief der Signalkerze")
                textfeld("Ziel-Regel", optional(\.zielRegel), prompt: "z. B. 2 R oder das Vortageshoch")
                textfeld("Marktumfeld", optional(\.marktumfeld), prompt: "z. B. nur im Trend, nicht vor Zahlen")
                textfeld("Notiz", optional(\.notiz), prompt: "Beispiele, Beobachtungen")
            }
            grenzenAbschnitt
            risikoAbschnitt
            knopfzeile
        }
        .onAppear(perform: laden)
        .onChange(of: auswahl) { laden() }
        .onChange(of: modell.playbook) {
            // Karte von anderer Stelle gelöscht: zurück auf „Neue Karte“.
            if let auswahl, !modell.playbook.contains(where: { $0.id == auswahl }) { self.auswahl = nil }
        }
    }

    private var kriterienAbschnitt: some View {
        Section("Kriterien") {
            ForEach($entwurf.kriterien, id: \.id) { $kriterium in
                HStack {
                    TextField("Bedingung", text: $kriterium.text, prompt: Text("z. B. Kurs über dem Tageshoch"))
                        .labelsHidden()
                    Button {
                        entwurf.kriterien.removeAll { $0.id == kriterium.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Kriterium entfernen")
                    .accessibilityLabel(Text("Kriterium entfernen")) // Doc 55 J15
                }
            }
            Button("Kriterium hinzufügen") { entwurf.kriterien.append(Kriterium(text: "")) }
            hinweis("Jedes Kriterium wird im Inspektor ein Häkchen je Trade. Umformulieren ist unschädlich; Entfernen und neu Anlegen verliert die alten Häkchen dieses Kriteriums.")
        }
    }

    /// Grenzen der Karte (E4, E5, E7; Tim 17.10.2026): zusätzlich zu den Regeln des Kontos.
    private var grenzenAbschnitt: some View {
        Section("Grenzen der Karte") {
            anzahlfeld("Höchstens Trades je Tag mit diesem Setup", $entwurf.maxTradesJeTag, standard: 3)
            Picker("Haltedauer", selection: $entwurf.haltedauer) {
                Text("Aus").tag(Setup.Haltedauer?.none)
                Text("Kein Wochenende").tag(Setup.Haltedauer?.some(.keinWochenende))
                Text("Gleicher Tag").tag(Setup.Haltedauer?.some(.gleicherTag))
            }
            .pickerStyle(.segmented)
            hinweis("Gilt zusätzlich zu den Regeln des Kontos. Gleicher Tag: am Eröffnungstag schließen. Kein Wochenende: über Nacht erlaubt, nicht über Samstag oder Sonntag. Offene Positionen zählen bis jetzt.")
            anzahlfeld("Prüfung nach Trades", $entwurf.pruefungNachTrades, standard: 50)
            hinweis("Kill-Kriterium: Nach so vielen Trades zählt der Erwartungswert in R nach Kosten. Ist er nicht über 0, geht das Setup nicht auf Echtgeld. Demo und Echtgeld zählen getrennt.")
            pruefstand
        }
    }

    /// Stand des Kill-Kriteriums der gewählten Karte je Kontoart, wie gespeichert. Eine zweite Altkarte gleicher
    /// Schreibweise hat keine Wirkung (`Setup.geltend`): Sie zeigt kein Urteil, sondern den Hinweis darauf. Vorher
    /// stand unter beiden Karten der eine Prüfstand ihres gemeinsamen Schlüssels, bei der zweiten also das Urteil
    /// der ersten nach deren Schwelle (sechste ChatGPT-Prüfung 27.12.2026, G10).
    @ViewBuilder private var pruefstand: some View {
        let eigene = pruefungen.filter { Setup.schluessel($0.setup) == Setup.schluessel(basis.name) }
        if auswahl != nil, let erste = Self.verdraengtVon(basis, in: modell.playbook) {
            hinweis("Diese Karte hat keine Wirkung: Die Karte „\(erste.name)“ heißt bis auf Groß- und Kleinschreibung gleich und steht im Playbook vor ihr. Grenzen, Standard-Risiko und Prüfung gelten von dort.")
        } else if auswahl != nil, basis.pruefungNachTrades != nil {
            if eigene.isEmpty {
                hinweis("Noch kein Trade mit diesem Setup.")
            }
            ForEach(eigene, id: \.kontoart) { p in
                LabeledContent(Self.kontoartText(p.kontoart)) {
                    Text(verbatim: Self.pruefText(p))
                        .foregroundStyle(p.nichtBestanden ? thema.verlust : p.faellig ? thema.warnung : thema.textSchwach)
                }
            }
        }
    }

    /// Die Karte, die statt `karte` gilt: die erste mit demselben Schlüssel in der Reihenfolge des Playbooks. `nil`,
    /// wenn `karte` selbst diese erste ist oder das Playbook keine Karte mit ihrem Schlüssel führt.
    static func verdraengtVon(_ karte: Setup, in playbook: [Setup]) -> Setup? {
        let schluessel = Setup.schluessel(karte.name)
        guard let erste = playbook.first(where: { Setup.schluessel($0.name) == schluessel }) else { return nil }
        return erste.id == karte.id ? nil : erste
    }

    static func kontoartText(_ art: String) -> String {
        Kontoart(rawValue: art) == .demo ? String(localized: "Demo/Paper") : String(localized: "Echtgeld")
    }

    /// „23 von 50 Trades · +0,12 R“, dazu fällig oder nicht bestanden; angenommenes R wird genannt.
    static func pruefText(_ p: Setuppruefung) -> String {
        var teile = [String(localized: "\(p.anzahl) von \(p.schwelle) Trades"), Format.r(p.erwartungswertR)]
        if p.anzahlRAngenommen > 0 {
            teile.append(String(localized: "\(p.anzahlRAngenommen) mit angenommenem R"))
        }
        if p.nichtBestanden {
            teile.append(String(localized: "nicht bestanden"))
        } else if p.faellig {
            teile.append(String(localized: "Prüfung fällig"))
        }
        return teile.joined(separator: " · ")
    }

    private var risikoAbschnitt: some View {
        Section("Geplantes Risiko") {
            LabeledContent("Standard-Risiko je Trade") {
                HStack {
                    TextField("Standard-Risiko je Trade", value: $risiko, format: .number.precision(.fractionLength(0...2)),
                              prompt: Text("kein Standard"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 160)
                        .labelsHidden()
                    if let waehrung = modell.konto?.waehrung {
                        Text(verbatim: waehrung).foregroundStyle(thema.textSchwach)
                    }
                }
            }
            hinweis("Gilt für Trades dieses Setups ohne Risiko aus einem Stop und ohne eigenes Risiko, in der Währung des jeweiligen Kontos; R ist dann als angenommen gekennzeichnet. Geht dem Standard des Kontos vor. Leer heißt kein Standard.")
        }
    }

    private var knopfzeile: some View {
        Section {
            HStack {
                Button("Verwerfen") {
                    laden()
                    meldung = nil
                }
                .disabled(!geaendert)
                if auswahl != nil {
                    Button("Karte löschen", role: .destructive) { loeschenBestaetigen = true }
                }
                Spacer()
                Button("Speichern", action: speichern)
                    .buttonStyle(.borderedProminent)
                    .disabled(!geaendert)
            }
            if let meldung {
                Text(verbatim: meldung)
                    .font(Schrift.beschriftung)
                    .foregroundStyle(meldungIstFehler ? thema.verlust : thema.textSchwach)
            }
        }
        .confirmationDialog("Karte „\(basis.name)“ löschen?", isPresented: $loeschenBestaetigen, titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: loeschen)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(verbatim: loeschenText)
        }
    }

    private var geaendert: Bool { entwurf != basis || risiko != risikoBasis }

    private var statusHinweis: String {
        let erklaerung = String(localized: "Test: in der Probephase, noch nicht fest im Plan. Aktiv: im Einsatz. Pausiert: ausgesetzt, Karte bleibt.")
        guard auswahl != nil else { return erklaerung }
        return erklaerung + " " + String(localized: "Status seit \(Format.datum(basis.statusSeit)).")
    }

    private var loeschenText: String {
        let anzahl = modell.anzahlTrades(setup: basis.name)
        if anzahl == 0 {
            return String(localized: "Kein Trade dieses Kontos trägt das Setup. Die Karte und ihre Kriterien verschwinden.")
        }
        return String(localized: "\(anzahl) Trades dieses Kontos tragen das Setup; sie behalten den Namen im Journal, nur die Karte und ihre Kriterien verschwinden.")
    }

    // MARK: Felder

    private func textfeld(_ titel: LocalizedStringKey, _ text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        TextField(titel, text: text, prompt: Text(prompt), axis: .vertical)
            .lineLimit(1...3)
    }

    /// Textfeld auf ein freiwilliges Feld: leer heißt `nil`.
    private func optional(_ feld: WritableKeyPath<Setup, String?>) -> Binding<String> {
        Binding(
            get: { entwurf[keyPath: feld] ?? "" },
            set: { entwurf[keyPath: feld] = $0.isEmpty ? nil : $0 }
        )
    }

    /// Schalter plus Zahlenfeld: aus heißt `nil` (keine Grenze), an setzt den Vorschlag ein.
    private func anzahlfeld(_ titel: LocalizedStringKey, _ wert: Binding<Int?>, standard: Int) -> some View {
        VStack(alignment: .leading, spacing: Abstand.raster) {
            Toggle(titel, isOn: Binding(get: { wert.wrappedValue != nil },
                                        set: { wert.wrappedValue = $0 ? standard : nil }))
            if wert.wrappedValue != nil {
                TextField(titel, value: wert, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 100)
                    .labelsHidden()
            }
        }
    }

    private func hinweis(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Schrift.beschriftung)
            .foregroundStyle(thema.textSchwach)
    }

    private func hinweis(verbatim text: String) -> some View {
        Text(verbatim: text)
            .font(Schrift.beschriftung)
            .foregroundStyle(thema.textSchwach)
    }

    // MARK: Laden, Speichern, Löschen

    private func laden() {
        let karte = modell.playbook.first { $0.id == auswahl } ?? Setup(name: "")
        entwurf = karte
        basis = karte
        risiko = auswahl == nil ? nil : modell.risikoquellen.setups[karte.name]
        risikoBasis = risiko
        meldung = nil
        pruefungen = modell.setuppruefungen()
    }

    private func speichern() {
        var karte = entwurf
        karte.name = karte.name.trimmingCharacters(in: .whitespacesAndNewlines)
        karte.kriterien = karte.kriterien
            .map { Kriterium(id: $0.id, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.text.isEmpty }
        let felder: [WritableKeyPath<Setup, String?>] = [\.stopRegel, \.zielRegel, \.marktumfeld, \.notiz]
        for feld in felder {
            let wert = karte[keyPath: feld]?.trimmingCharacters(in: .whitespacesAndNewlines)
            karte[keyPath: feld] = wert.flatMap { $0.isEmpty ? nil : $0 }
        }
        // Wechsel des Status zählt ab heute (R5: Wechsel mit Datum); eine neue Karte beginnt heute.
        if auswahl == nil || karte.status != basis.status { karte.statusSeit = Date() }
        do {
            let gespeichert = try modell.speichereSetup(karte)
            entwurf = gespeichert
            basis = gespeichert
            if let id = gespeichert.id, risiko != risikoBasis {
                try modell.setzeStandardRisiko(risiko.flatMap { $0 > 0 ? $0 : nil }, setupId: id)
                risiko = modell.risikoquellen.setups[gespeichert.name]
                risikoBasis = risiko
            }
            if auswahl != gespeichert.id {
                auswahl = gespeichert.id
            }
            pruefungen = modell.setuppruefungen()
            meldung = ton.text("Gespeichert. Die Kriterien stehen jetzt im Inspektor der Trade-Liste.",
                               henry: "Festgehalten. Die Kriterien stehen jetzt im Inspektor der Trade-Liste.")
            meldungIstFehler = false
        } catch {
            meldung = Regelfehler.text(error)
            meldungIstFehler = true
        }
    }

    private func loeschen() {
        do {
            try modell.loescheSetup(basis)
            auswahl = nil
            laden()
        } catch {
            meldung = Regelfehler.text(error)
            meldungIstFehler = true
        }
    }
}

/// Texte zum Setup-Status, in Einstellungen und Inspektor gleich.
enum Setupformat {
    static func status(_ status: Setup.Status) -> String {
        switch status {
        case .test: String(localized: "Test")
        case .aktiv: String(localized: "Aktiv")
        case .pausiert: String(localized: "Pausiert")
        }
    }
}
