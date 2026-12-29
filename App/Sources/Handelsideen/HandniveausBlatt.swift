import SwiftUI
import TradingCore
import TradingIdeas

/// Niveaus von Hand (Doc 74 Abschnitt 3, Weg a): fünf Zahlen aus der eigenen Plattform für einen Handelstag. Sie
/// haben Vorrang vor den Tageskerzen und gelten nur für diesen Handelstag (`Handniveaus.handelstag`).
struct HandniveausBlatt: View {
    let wert: Ideenwert
    let plan: Marktbildbau.Tagesplan?
    @Environment(AppModell.self) private var modell
    @Environment(\.dismiss) private var schliessen
    @Environment(\.thema) private var thema
    @State private var dienst = Handelsideendienst.geteilt
    @State private var hoch: Decimal?
    @State private var tief: Decimal?
    @State private var schluss: Decimal?
    @State private var nachtHoch: Decimal?
    @State private var nachtTief: Decimal?
    @State private var fehler: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Abstand.kachelAbstand) {
            Text("Niveaus von Hand").font(Schrift.titel)
            if let plan {
                Text(verbatim: String(localized: "\(wert.symbol) für den \(HandelsideenFormat.tag(plan.handelstag)); Vortag ist der \(HandelsideenFormat.tag(plan.vortag))."))
                    .font(.callout)
                Form {
                    feld("Vortag Hoch", $hoch)
                    feld("Vortag Tief", $tief)
                    feld("Vortag Schluss", $schluss)
                    feld("Nacht Hoch (freiwillig)", $nachtHoch)
                    feld("Nacht Tief (freiwillig)", $nachtTief)
                }
                .formStyle(.grouped)
                Text("Die Zahlen aus deiner Plattform, in den Kursen dieses Werts. Sie gelten nur für diesen Handelstag.")
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
                if let fehler {
                    Text(verbatim: fehler).font(.callout)
                }
                knoepfe(plan)
            } else {
                Text("Für diesen Wert kennt Henry keinen Handelstag. Börse prüfen.")
                Button("Schließen") { schliessen() }
            }
        }
        .padding(Abstand.seitenrand)
        .onAppear(perform: fuelle)
        #if os(macOS)
        .frame(width: 440)
        #endif
    }

    private func feld(_ titel: LocalizedStringKey, _ wert: Binding<Decimal?>) -> some View {
        TextField(titel, value: wert, format: .number.precision(.fractionLength(0...8)))
            .multilineTextAlignment(.trailing)
    }

    private func knoepfe(_ plan: Marktbildbau.Tagesplan) -> some View {
        HStack {
            Button("Abbrechen", role: .cancel) { schliessen() }
                .keyboardShortcut(.cancelAction)
            if dienst.hand[wert.symbol] != nil {
                Button("Löschen", role: .destructive) {
                    dienst.setzeHand(nil, fuer: wert.symbol)
                    dienst.aktualisiere(modell)
                    schliessen()
                }
            }
            Spacer()
            Button("Sichern") { sichere(plan) }
                .keyboardShortcut(.defaultAction)
                .disabled(hoch == nil || tief == nil || schluss == nil)
        }
    }

    /// Vorhandene Eingabe für denselben Handelstag übernehmen; eine ältere zählt nicht und bleibt leer.
    private func fuelle() {
        guard let plan, let h = dienst.hand[wert.symbol], h.handelstag == plan.handelstag else { return }
        hoch = h.vortagHoch
        tief = h.vortagTief
        schluss = h.vortagSchluss
        nachtHoch = h.nachtHoch
        nachtTief = h.nachtTief
    }

    private func sichere(_ plan: Marktbildbau.Tagesplan) {
        guard let hoch, let tief, let schluss else { return }
        // Blieb das Blatt über 22:00 offen, gälte die Eingabe für einen vergangenen Handelstag und zählte still nicht.
        dienst.aktualisiere(modell)
        if let aktuell = dienst.letztesErgebnis(fuer: wert.symbol)?.plan?.handelstag, aktuell != plan.handelstag {
            fehler = String(localized: "Der Handelstag hat gewechselt. Bitte das Blatt schließen und neu öffnen.")
            return
        }
        let niveaus = Handniveaus(handelstag: plan.handelstag, vortagHoch: hoch, vortagTief: tief,
                                  vortagSchluss: schluss, nachtHoch: nachtHoch, nachtTief: nachtTief)
        guard niveaus.istStimmig else {
            fehler = String(localized: "Die Zahlen passen nicht zusammen: Hoch nicht unter Tief, Schluss dazwischen, alles über null, Nacht Hoch nicht unter Nacht Tief.")
            return
        }
        dienst.setzeHand(niveaus, fuer: wert.symbol)
        dienst.aktualisiere(modell)
        schliessen()
    }
}

/// Schalter der Funktion in den Einstellungen, Reiter Claude (Doc 02 Nr. 96 und 130: für alle, ab Werk aus).
struct HandelsideenSchalter: View {
    @Environment(AppModell.self) private var modell
    @Environment(\.thema) private var thema
    @State private var dienst = Handelsideendienst.geteilt

    var body: some View {
        Toggle("Handelsideen", isOn: an)
        Text("Reiter unter Markt: Henry rechnet das Marktbild, Claude schreibt Ideen, Henry prüft jede Idee, bevor sie erscheint. Ausgeschaltet nimmt Henry keine Ideen an.")
            .font(Schrift.beschriftung)
            .foregroundStyle(thema.textSchwach)
    }

    private var an: Binding<Bool> {
        Binding(get: { dienst.eingeschaltet }, set: { neu in
            dienst.setzeEingeschaltet(neu)
            dienst.aktualisiere(modell)
        })
    }
}
