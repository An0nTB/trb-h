import SwiftUI
import TradingCore
import TradingStore

/// Knopf „Trade eintragen“ mit eigenem Blatt, für die Kopfzeile der Trades. Gibt es offene Hand-Trades, öffnet
/// das Menü daneben einen davon zum Bearbeiten oder Schließen.
struct TradeEintragenKnopf: View {
    @Environment(AppModell.self) private var modell
    @State private var neu = false
    @State private var bearbeitung: TradeEntwurf?

    var body: some View {
        let offene = modell.offeneHandtrades
        Group {
            if offene.isEmpty {
                Button("Trade eintragen") { neu = true }
            } else {
                Menu("Trade eintragen") {
                    Section("Offene Trades schließen") {
                        ForEach(offene, id: \.ticket) { offen in
                            Button(Self.titel(offen.trade)) { bearbeitung = modell.handEntwurf(ticket: offen.ticket) }
                        }
                    }
                } primaryAction: {
                    neu = true
                }
                .fixedSize()
            }
        }
        .buttonStyle(.borderedProminent)
        .sheet(isPresented: $neu) { TradeEintragenBlatt() }
        .sheet(item: $bearbeitung) { entwurf in TradeEintragenBlatt(bearbeite: entwurf) }
    }

    static func titel(_ trade: ManuellerTrade) -> String {
        "\(trade.symbol) · \(Format.richtung(trade.markterwartung)) · \(Format.datum(trade.einstieg))"
    }
}

/// Formular „Trade eintragen“ nach der Vorlage des Browser-Journals (Doc 02 Nr. 63): Zeit, Asset, Markterwartung,
/// Abrechnung (Schein oder direkt), Setup, Zeiteinheit, Größe und Kurse, Stop als Kurs oder Risiko, Gebühren, Konto,
/// Plan eingehalten, Gedanken. Kein Chart-Link; nur geschlossene Trades. Mit einem Entwurf aus
/// `AppModell.handEntwurf` bearbeitet es einen von Hand eingetragenen Trade im selben Konto.
struct TradeEintragenBlatt: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema
    @Environment(\.dismiss) private var schliessen
    @State private var entwurf: TradeEntwurf
    @State private var hebelprodukt: Hebelprodukt?
    @State private var fehler: String?
    @State private var vorbelegt = false
    @State private var loeschfrage = false

    init(bearbeite entwurf: TradeEntwurf? = nil) {
        _entwurf = State(initialValue: entwurf ?? TradeEntwurf())
    }

    var body: some View {
        NavigationStack {
            Form {
                zeitAbschnitt
                assetAbschnitt
                setupAbschnitt
                ausfuehrungAbschnitt
                risikoAbschnitt
                kontoAbschnitt
                reviewAbschnitt
                ergebnisAbschnitt
            }
            .formStyle(.grouped)
            .navigationTitle(entwurf.bearbeitet ? LocalizedStringKey("Trade bearbeiten") : LocalizedStringKey("Neuer Trade"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(entwurf.bearbeitet ? LocalizedStringKey("Änderungen sichern") : LocalizedStringKey("Trade sichern")) {
                        sichern()
                    }
                    .disabled(!entwurf.speicherbar)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
        .onAppear(perform: vorbelegen)
    }

    // MARK: Abschnitte

    private var zeitAbschnitt: some View {
        Section("Zeit") {
            DatePicker("Einstieg", selection: $entwurf.einstieg, displayedComponents: [.date, .hourAndMinute])
            Toggle("Trade noch offen", isOn: $entwurf.offen)
            if entwurf.offen {
                hinweis("Ohne Exit. Zum Schließen später über das Menü an „Trade eintragen“ öffnen, den Schalter ausschalten und den Exit eintragen.")
            } else {
                ausstiegZeilen
            }
        }
    }

    @ViewBuilder private var ausstiegZeilen: some View {
        Toggle("Ausstiegszeit bekannt", isOn: $entwurf.ausstiegBekannt)
        if entwurf.ausstiegBekannt {
            DatePicker("Ausstieg", selection: $entwurf.ausstieg, in: entwurf.einstieg...,
                       displayedComponents: [.date, .hourAndMinute])
        } else {
            hinweis("Ohne Ausstiegszeit zählt der Schluss nur mit Datum: Die Haltedauer fehlt. Die Uhrzeit des Einstiegs zählt weiter, etwa bei Stunde und Trade-Nummer am Tag.")
        }
    }

    private var assetAbschnitt: some View {
        Section("Asset") {
            HStack {
                TextField("Asset", text: $entwurf.symbol, prompt: Text("SAP, DAX, Gold …"))
                    .onSubmit(pruefeHebelprodukt)
                if !modell.bekannteSymbole.isEmpty {
                    Menu("Bekannte") {
                        ForEach(modell.bekannteSymbole, id: \.self) { symbol in
                            Button(symbol) {
                                entwurf.symbol = symbol
                                pruefeHebelprodukt()
                            }
                        }
                    }
                    .fixedSize()
                }
            }
            if let hebelprodukt {
                hinweisText(Self.hebelText(hebelprodukt))
            }
            Picker("Richtung (Markterwartung)", selection: $entwurf.markterwartung) {
                Text("Long").tag(Side.buy)
                Text("Short").tag(Side.sell)
            }
            .pickerStyle(.segmented)
            Picker("Abrechnung", selection: $entwurf.schein) {
                Text("Schein gekauft").tag(true)
                Text("Direkt gehandelt").tag(false)
            }
            .pickerStyle(.segmented)
            if entwurf.schein {
                hinweis("Knock-out, Optionsschein, Zertifikat: Gewinn bei steigendem Scheinpreis, auch bei Short.")
            } else {
                hinweis("Aktie, CFD, Future: Short dreht das Vorzeichen.")
            }
            if !entwurf.schein {
                Picker("Assetklasse", selection: $entwurf.produktart) {
                    Text("Ohne Angabe").tag(Produktart.unbekannt)
                    ForEach(Produktartformat.waehlbar, id: \.self) { art in
                        Text(verbatim: Produktartformat.titel(art)).tag(art)
                    }
                }
            }
        }
        .onChange(of: entwurf.symbol) { _, _ in
            if hebelprodukt != nil, Hebelprodukt.erkenne(entwurf.symbol) == nil { hebelprodukt = nil }
        }
    }

    private var setupAbschnitt: some View {
        Section("Setup") {
            Picker("Setup", selection: $entwurf.setup) {
                Text("Ohne").tag("")
                ForEach(setupNamen, id: \.self) { name in
                    Text(verbatim: name).tag(name)
                }
            }
            Picker("Zeiteinheit", selection: $entwurf.zeiteinheit) {
                Text("Ohne").tag("")
                ForEach(TradeEntwurf.zeiteinheiten, id: \.self) { einheit in
                    Text(verbatim: einheit).tag(einheit)
                }
            }
        }
    }

    private var ausfuehrungAbschnitt: some View {
        Section("Ausführung") {
            zahlFeld("Größe", hilfe: "Stück bzw. € je Punkt", $entwurf.groesse)
            zahlFeld("Entry", hilfe: entwurf.schein ? "Kaufkurs des Scheins" : "Einstiegskurs", $entwurf.einstiegskurs)
            if !entwurf.offen {
                zahlFeld("Exit", hilfe: entwurf.schein ? "Verkaufskurs des Scheins, 0 bei Knock-out" : "Ausstiegskurs",
                         $entwurf.ausstiegskurs)
            }
            zahlFeld("Gebühren", hilfe: "Summe aller Gebühren, positiv", $entwurf.gebuehren)
        }
    }

    private var risikoAbschnitt: some View {
        Section("Stop") {
            Picker("Stop als", selection: $entwurf.stopArt) {
                Text("Kurs").tag(TradeEntwurf.StopArt.kurs)
                Text("Risiko in \(waehrung)").tag(TradeEntwurf.StopArt.risiko)
            }
            .pickerStyle(.segmented)
            switch entwurf.stopArt {
            case .kurs:
                zahlFeld("Stop-Kurs", hilfe: "optional", $entwurf.stopKurs)
            case .risiko:
                zahlFeld("Risiko", hilfe: "optional, ergibt R und den Stop", $entwurf.risiko)
            }
            if entwurf.eigenesRisiko == nil {
                hinweisText(standardRisikoText)
            }
        }
    }

    private var kontoAbschnitt: some View {
        Section("Konto") {
            if entwurf.bearbeitet {
                // Das Konto bleibt beim Bearbeiten; ein anderes hieße löschen und neu eintragen.
                LabeledContent("Konto", value: kontoText)
            } else {
                kontoWahl
            }
            hinweis("Beträge in der Währung des Kontos.")
        }
    }

    @ViewBuilder private var kontoWahl: some View {
        Picker("Konto", selection: $entwurf.kontowahl) {
            ForEach(modell.konten, id: \.id) { konto in
                if let id = konto.id {
                    Text(verbatim: "\(konto.broker) · \(konto.kontoname)").tag(TradeEntwurf.Kontowahl.bestehend(id))
                }
            }
            Text("Neues Konto für Handeinträge").tag(TradeEntwurf.Kontowahl.neu)
        }
        if entwurf.kontowahl == .neu {
            TextField("Name des Kontos", text: $entwurf.neuerKontoname, prompt: Text("z. B. Comdirect Depot"))
            Picker("Währung", selection: $entwurf.neueWaehrung) {
                ForEach(TradeEntwurf.waehrungen, id: \.self) { code in
                    Text(verbatim: code).tag(code)
                }
            }
        } else {
            LabeledContent("Währung", value: waehrung)
        }
    }

    private var reviewAbschnitt: some View {
        Section("Review") {
            Toggle("Plan eingehalten", isOn: $entwurf.planEingehalten)
            TextField("Gedanken", text: $entwurf.gedanken,
                      prompt: Text("Was war die Idee, wie hast du dich gefühlt, was würdest du anders machen?"),
                      axis: .vertical)
                .lineLimit(3...8)
        }
    }

    private var ergebnisAbschnitt: some View {
        Section("Ergebnis") {
            if let netto = entwurf.netto {
                LabeledContent("Netto nach Gebühren") {
                    Text(verbatim: Format.geld(netto, waehrung))
                        .foregroundStyle(netto < 0 ? thema.verlust : thema.text)
                }
                LabeledContent("Ergebnis in R", value: rText)
            } else if entwurf.offen {
                hinweis("Offen: Das Ergebnis steht nach dem Schließen.")
            } else {
                hinweis("Ergebnis erscheint, sobald Größe, Entry und Exit stehen.")
            }
            ForEach(entwurf.hinderungsgruende, id: \.self) { grund in
                Text(verbatim: grund)
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.verlust)
            }
            if let fehler {
                Text(verbatim: fehler)
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.verlust)
            }
            if entwurf.bearbeitet {
                Button("Trade löschen", role: .destructive) { loeschfrage = true }
                    .confirmationDialog("Diesen Trade löschen?", isPresented: $loeschfrage, titleVisibility: .visible) {
                        Button("Trade löschen", role: .destructive) { loesche() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Der von Hand eingetragene Trade verschwindet samt Journal, Tags und Bildern. Das lässt sich nicht rückgängig machen.")
                    }
            }
        }
    }

    // MARK: Bausteine

    private func zahlFeld(_ titel: LocalizedStringKey, hilfe: LocalizedStringKey, _ wert: Binding<Decimal?>) -> some View {
        LabeledContent {
            TextField(titel, value: wert, format: .number.precision(.fractionLength(0...6)))
                .multilineTextAlignment(.trailing)
                .labelsHidden()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(titel)
                Text(hilfe)
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
            }
        }
    }

    private func hinweis(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Schrift.beschriftung)
            .foregroundStyle(thema.textSchwach)
    }

    private func hinweisText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Schrift.beschriftung)
            .foregroundStyle(thema.textSchwach)
    }

    // MARK: Werte

    /// Setups aus dem Playbook, dazu ein Name aus einem früheren Eintrag, falls die Karte fehlt.
    private var setupNamen: [String] {
        var namen = modell.playbook.map(\.name)
        if !entwurf.setup.isEmpty, !namen.contains(entwurf.setup) { namen.append(entwurf.setup) }
        return namen
    }

    private var kontoText: String {
        guard case .bestehend(let id) = entwurf.kontowahl, let konto = modell.konten.first(where: { $0.id == id })
        else { return "–" }
        return "\(konto.broker) · \(konto.kontoname) · \(konto.waehrung)"
    }

    /// Währung des gewählten Kontos, bei neuem Konto die gewählte.
    private var waehrung: String {
        if case .bestehend(let id) = entwurf.kontowahl, let konto = modell.konten.first(where: { $0.id == id }) {
            return konto.waehrung
        }
        return entwurf.neueWaehrung
    }

    private var standardRisiko: (betrag: Decimal, herkunft: Risikoherkunft)? {
        modell.standardRisiko(setup: entwurf.setup, kontowahl: entwurf.kontowahl,
                              neuerKontoname: entwurf.neuerKontoname, neueWaehrung: entwurf.neueWaehrung)
    }

    private var standardRisikoText: String {
        // Der Plan am Trade gilt vor dem Standard von Setup und Konto, in der Vorschau wie im Journal danach (E15).
        if let plan = entwurf.planRisiko {
            let betrag = Format.betrag(plan, waehrung)
            return String(
                localized: "Ohne Risiko aus einem Stop rechnet Henry mit dem geplanten Risiko des Trades: \(betrag) (angenommen).")
        }
        guard let standard = standardRisiko else {
            return String(localized: "Ohne Risiko aus einem Stop und ohne Standard-Risiko bleibt R offen.")
        }
        let betrag = Format.betrag(standard.betrag, waehrung)
        return standard.herkunft == .setup
            ? String(localized: "Ohne Risiko aus einem Stop rechnet Henry mit dem Standard-Risiko des Setups: \(betrag) (angenommen).")
            : String(localized: "Ohne Risiko aus einem Stop rechnet Henry mit dem Standard-Risiko des Kontos: \(betrag) (angenommen).")
    }

    private var rText: String {
        let r = entwurf.rWert(standardRisiko: standardRisiko?.betrag)
        guard r != nil else { return "–" }
        let text = Format.r(r)
        return entwurf.eigenesRisiko == nil ? String(localized: "\(text) (angenommen)") : text
    }

    static func hebelText(_ produkt: Hebelprodukt) -> String {
        let richtung = Format.richtung(produkt.markterwartung)
        return String(localized: "Erkannt: Hebelprodukt \(richtung) auf \(produkt.basiswert). Abrechnung und Richtung sind vorgestellt.")
    }

    // MARK: Handlungen

    private func vorbelegen() {
        guard !vorbelegt else { return }
        vorbelegt = true
        guard !entwurf.bearbeitet else { return }
        if let id = modell.konto?.id { entwurf.kontowahl = .bestehend(id) }
    }

    private func loesche() {
        guard let ticket = entwurf.ticket else { return }
        do {
            try modell.loescheHandtrade(ticket: ticket)
            schliessen()
        } catch {
            fehler = Importlesung.fehlertext(error)
        }
    }

    private func pruefeHebelprodukt() {
        hebelprodukt = entwurf.uebernimmHebelprodukt()
    }

    private func sichern() {
        guard let trade = entwurf.trade, entwurf.speicherbar else { return }
        do {
            try modell.speichereManuellenTrade(trade, angaben: entwurf.angaben, kontowahl: entwurf.kontowahl,
                                               neuerKontoname: entwurf.neuerKontoname, waehrung: entwurf.neueWaehrung,
                                               ticket: entwurf.ticket)
            schliessen()
        } catch {
            fehler = Importlesung.fehlertext(error)
        }
    }
}
