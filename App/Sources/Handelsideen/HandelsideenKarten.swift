import SwiftUI
import TradingCore
import TradingIdeas

/// Marktbild eines Werts (Doc 74 P4): Niveaus, die Henry selbst rechnet. Keine Zahl darin kommt aus dem Modell.
struct MarktbildKarte: View {
    let ergebnis: Marktbildbau.Ergebnis
    let handeingabe: () -> Void
    @Environment(\.thema) private var thema

    var body: some View {
        Karte(verbatim: titel) {
            VStack(alignment: .leading, spacing: Abstand.kachelAbstand) {
                if let bild = ergebnis.bild {
                    Kapsel(text: HandelsideenFormat.quelle(bild))
                    Grid(alignment: .leading, horizontalSpacing: Abstand.kachelAbstand, verticalSpacing: Abstand.raster) {
                        ForEach(HandelsideenFormat.zeilen(bild), id: \.titel) { zeile in
                            GridRow {
                                Text(verbatim: zeile.titel).foregroundStyle(thema.textSchwach)
                                Text(verbatim: zeile.wert).monospacedDigit()
                            }
                        }
                    }
                    .font(.callout)
                }
                if let luecke = ergebnis.luecke {
                    Text(verbatim: HandelsideenFormat.luecke(luecke))
                        .font(.callout)
                        .foregroundStyle(ergebnis.bild == nil ? thema.text : thema.textSchwach)
                }
                if ergebnis.plan != nil {
                    Button("Niveaus von Hand …", systemImage: "pencil", action: handeingabe)
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private var titel: String {
        guard let tag = ergebnis.plan?.handelstag else { return ergebnis.wert.symbol }
        return "\(ergebnis.wert.symbol) · \(HandelsideenFormat.tag(tag))"
    }
}

/// Die geprüften Ideen aus der Datei der Erweiterung, mit „kein Trade“ und Pflichtsatz an jeder Idee.
struct IdeenKarte: View {
    let anzeige: Ideenanzeige
    let fehler: String?
    @Environment(\.thema) private var thema

    var body: some View {
        Karte("Ideen") {
            VStack(alignment: .leading, spacing: Abstand.kachelAbstand) {
                if let fehler {
                    Label {
                        Text(verbatim: fehler)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.callout)
                }
                if anzeige.aktuell.isEmpty && anzeige.keinTrade.isEmpty {
                    Text("Noch keine Ideen. „Analyse holen“ öffnet Claude; Henry prüft jede Idee, bevor sie hier steht.")
                        .font(.callout)
                        .foregroundStyle(thema.textSchwach)
                }
                ForEach(anzeige.aktuell) { zeile in
                    IdeeZeile(zeile: zeile)
                    Divider()
                }
                ForEach(Array(anzeige.keinTrade.enumerated()), id: \.offset) { _, eintrag in
                    Text(verbatim: HandelsideenFormat.keinTrade(eintrag)).font(.callout)
                }
                if anzeige.frueher > 0 {
                    Text("\(anzeige.frueher) frühere Ideen warten auf die Bilanz.")
                        .font(Schrift.beschriftung)
                        .foregroundStyle(thema.textSchwach)
                }
            }
        }
    }
}

/// Eine Idee im festen Schema (Doc 74 P5).
private struct IdeeZeile: View {
    let zeile: Ideenanzeige.Zeile
    @Environment(\.thema) private var thema

    var body: some View {
        let idee = zeile.idee
        VStack(alignment: .leading, spacing: Abstand.raster) {
            HStack(spacing: Abstand.raster * 2) {
                Text(verbatim: idee.symbol).font(.headline)
                Text(verbatim: HandelsideenFormat.kopf(idee))
                if idee.horizont == .folgetag { Kapsel(text: String(localized: "Folgetag")) }
                Kapsel(text: String(localized: "Probe, noch nicht bewertet"))
                Spacer(minLength: 0)
                Text(verbatim: HandelsideenFormat.stand(zeile.stand))
                    .font(Schrift.beschriftung)
                    .foregroundStyle(thema.textSchwach)
            }
            Text(verbatim: HandelsideenFormat.ausloeser(idee)).font(.callout)
            Text(verbatim: HandelsideenFormat.niveaus(idee)).font(.callout).monospacedDigit()
            Text(verbatim: idee.begruendung).font(.callout)
            Text(verbatim: String(localized: "Verfällt, wenn: \(idee.verfaelltWenn)"))
                .font(.callout)
                .foregroundStyle(thema.textSchwach)
            Text("Einschätzungen von Claude sind keine Anlageberatung und können falsch sein.")
                .font(Schrift.beschriftung)
                .foregroundStyle(thema.textSchwach)
        }
        .textSelection(.enabled)
    }
}
