import SwiftUI
import TradingCore

/// Ablage der Score-Richtwerte in den Einstellungen der App (Doc 02 Nr. 78): nur geänderte Werte, als JSON. Ohne
/// Eintrag gilt die Vorgabe des Kerns; ändert sie sich später, wirkt das bei allen, die nichts eingestellt haben.
enum ScoreRichtwerteAblage {
    static let schluessel = "score.richtwerte"

    /// Gespeicherte Richtwerte; die Vorgabe, wenn nichts gespeichert oder das Gespeicherte unbrauchbar ist.
    static func lies(_ speicher: UserDefaults = .standard) -> Leistungsscore.Richtwerte {
        guard let daten = speicher.data(forKey: schluessel),
              let werte = try? JSONDecoder().decode(Leistungsscore.Richtwerte.self, from: daten), werte.gueltig
        else { return .standard }
        return werte
    }

    static func sichere(_ werte: Leistungsscore.Richtwerte, in speicher: UserDefaults = .standard) {
        if werte == .standard || !werte.gueltig {
            speicher.removeObject(forKey: schluessel)
        } else if let daten = try? JSONEncoder().encode(werte) {
            speicher.set(daten, forKey: schluessel)
        }
    }
}

/// Texte und Einheiten zum Blatt „Richtwerte des Scores“.
enum ScoreRichtwerteText {
    /// Anteile (im Kern 0 bis 1) zeigt und liest das Blatt in Prozent, Verhältnisse als Zahl.
    static func inProzent(_ komponente: Leistungsscore.Komponente) -> Bool {
        switch komponente {
        case .trefferquote, .bestaendigkeit, .drawdown, .regeltreue: true
        case .payoff, .profitfaktor: false
        }
    }

    /// Was der Rohwert eines Teils ist, in einem Satz.
    static func rohwert(_ komponente: Leistungsscore.Komponente) -> String {
        switch komponente {
        case .trefferquote: String(localized: "Anteil der Gewinner an allen Trades, in Prozent.")
        case .payoff: String(localized: "Durchschnittlicher Gewinn geteilt durch durchschnittlichen Verlust.")
        case .profitfaktor: String(localized: "Summe der Gewinne geteilt durch Summe der Verluste.")
        case .bestaendigkeit: String(localized: "Anteil der Handelstage im Plus, in Prozent.")
        case .drawdown: String(localized: "Größter Rückgang in Prozent der Gewinne. Kleiner ist besser.")
        case .regeltreue: String(localized: "Anteil der Trades ohne Regelverstoß, in Prozent.")
        }
    }
}

/// Blatt „Richtwerte des Scores“ (Doc 02 Nr. 78): je Teil die Rohwerte, bei denen es 0, 50 oder 100 Punkte gibt;
/// dazwischen rechnet der Kern linear. Die Punkte je Zeile stehen fest, geändert wird der Rohwert. Gesichert wird
/// erst mit „Sichern“ und nur, wenn der Kern die Werte brauchbar nennt (`Leistungsscore.Richtwerte.gueltig`).
struct ScoreRichtwerteBlatt: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema
    @Environment(\.dismiss) private var schliessen
    @State private var entwurf = Leistungsscore.Richtwerte.standard
    @State private var geladen = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Der Score rechnet jeden Teil zwischen diesen Schwellen linear in 0 bis 100 Punkte um. Die Vorgaben sind Richtwerte und nicht an Daten belegt. Eigene Werte gelten für alle Konten und stehen im Export für Claude.")
                        .font(Schrift.beschriftung)
                        .foregroundStyle(thema.textSchwach)
                }
                ForEach(Leistungsscore.Komponente.allCases, id: \.self) { komponente in
                    abschnitt(komponente)
                }
                Section {
                    Button("Vorgabe wiederherstellen") { entwurf = .standard }
                        .disabled(entwurf == .standard)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Richtwerte des Scores")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { sichern() }
                        .disabled(!entwurf.gueltig)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
        .onAppear {
            if !geladen {
                entwurf = modell.scoreRichtwerte
                geladen = true
            }
        }
    }

    private func sichern() {
        guard entwurf.gueltig else { return }
        modell.scoreRichtwerte = entwurf
        schliessen()
    }

    private func abschnitt(_ komponente: Leistungsscore.Komponente) -> some View {
        Section {
            ForEach(entwurf[komponente].indices, id: \.self) { index in
                zeile(komponente, index)
            }
            if !Leistungsscore.Richtwerte.gueltig(entwurf[komponente]) {
                Text("Die Werte müssen von Zeile zu Zeile größer werden und dürfen nicht negativ sein.")
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.verlust)
            }
        } header: {
            Text(verbatim: ScoreNetz.name(komponente))
        } footer: {
            Text(verbatim: ScoreRichtwerteText.rohwert(komponente))
        }
    }

    /// Eine Schwelle: „50 Punkte bei“ und das Feld für den Rohwert, bei Anteilen mit Prozentzeichen.
    private func zeile(_ komponente: Leistungsscore.Komponente, _ index: Int) -> some View {
        let anker = entwurf[komponente]
        let punkte = Format.zahl(index < anker.count ? anker[index].punkte : nil, stellen: 0)
        let titel = String(localized: "\(punkte) Punkte bei")
        return LabeledContent {
            HStack {
                TextField(titel, value: rohwert(komponente, index), format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
                    .labelsHidden()
                if ScoreRichtwerteText.inProzent(komponente) {
                    Text(verbatim: "%").foregroundStyle(thema.textSchwach)
                }
            }
        } label: {
            Text(verbatim: titel)
        }
    }

    /// Rohwert einer Schwelle für das Eingabefeld: Anteile in Prozent (0,25 steht als 25), Verhältnisse unverändert.
    /// Ein geleertes Feld lässt den Wert stehen.
    private func rohwert(_ komponente: Leistungsscore.Komponente, _ index: Int) -> Binding<Decimal?> {
        let faktor: Decimal = ScoreRichtwerteText.inProzent(komponente) ? 100 : 1
        return Binding(
            get: {
                let anker = entwurf[komponente]
                return index < anker.count ? anker[index].x * faktor : nil
            },
            set: { neu in
                guard let neu, index < entwurf[komponente].count else { return }
                entwurf[komponente][index].x = neu / faktor
            })
    }
}
