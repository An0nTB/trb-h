import Foundation

/// Ausführung (Fill) bei Brokern, die Käufe und Verkäufe einzeln exportieren,
/// etwa Trade Republic und Scalable (R2, Schicht 2). Trades entstehen daraus erst
/// durch die Positionsbildung.
public struct Ausfuehrung: Sendable, Equatable {
    /// Kennung des Brokers für den Vorgang (transaction_id, reference).
    public var id: String
    public var zeit: Date
    /// Sekundenbruchteil der Zeit laut Quelle in Nanosekunden (0 bis 999.999.999); 0, wenn die Quelle keinen nennt.
    /// Nur Merkmal der Reihenfolge: `zeit` bleibt auf der ganzen Sekunde, damit zwei Käufe derselben Sekunde ein
    /// Einstieg bleiben. Die Positionsbildung ordnet gleiche Sekunden danach (siebte ChatGPT-Prüfung 28.12.2026,
    /// HÜ1: Zwei Käufe derselben Sekunde gingen sonst nach der Kennung des Vorgangs ab statt nach der Börsenzeit).
    public var bruchteil: Int
    /// Broker liefert nur das Datum (Uhrzeit 00:00:00); zählt nicht für Auswertungen nach Uhrzeit.
    public var nurDatum: Bool
    /// ISIN oder Symbol; Käufe und Verkäufe werden darüber zusammengeführt.
    public var kennung: String
    public var name: String
    public var seite: Side
    /// Stückzahl, immer positiv.
    public var menge: Decimal
    public var preis: Decimal
    /// Kassenwirkung ohne Kosten laut Broker: negativ beim Kauf, positiv beim Verkauf.
    /// Grundlage für das Ergebnis, weil der Preis gerundet sein kann.
    public var betrag: Decimal
    /// Gebühr, als Kassenwirkung meist negativ.
    public var gebuehr: Decimal
    /// Steuer, negativ als Abzug, positiv als Erstattung.
    public var steuer: Decimal
    public var waehrung: String
    public var sparplan: Bool
    /// Gutschrift ohne eigene Order: Staking, Belohnung, Ertrag in Stücken. Der Importer bucht sie als Kauf zum
    /// Marktwert und stellt eine Geldbewegung gleicher Höhe daneben (`Kontobewegungen.ertragskennung`). Das
    /// Merkmal wird nicht gespeichert: Beim Laden erkennt der Speicher den Ertrag an dieser Geldbewegung
    /// (`Kontobewegungen.kennzeichneErtraege`), auch bei Daten aus einer älteren App.
    public var ertrag: Bool
    public var produktart: Produktart
    /// Zelltexte der Originalzeile (Regel 9: Rohzeile aufbewahren).
    public var rohzeile: [String]

    public init(id: String, zeit: Date, bruchteil: Int = 0, nurDatum: Bool = false, kennung: String, name: String,
                seite: Side,
                menge: Decimal, preis: Decimal, betrag: Decimal, gebuehr: Decimal = 0, steuer: Decimal = 0,
                waehrung: String, sparplan: Bool = false, ertrag: Bool = false, produktart: Produktart = .unbekannt,
                rohzeile: [String] = []) {
        self.id = id
        self.zeit = zeit
        self.bruchteil = bruchteil
        self.nurDatum = nurDatum
        self.kennung = kennung
        self.name = name
        self.seite = seite
        self.menge = menge
        self.preis = preis
        self.betrag = betrag
        self.gebuehr = gebuehr
        self.steuer = steuer
        self.waehrung = waehrung
        self.sparplan = sparplan
        self.ertrag = ertrag
        self.produktart = produktart
        self.rohzeile = rohzeile
    }

    /// Kauf ohne eigene Entscheidung am Tag der Buchung: Sparplan-Ausführung oder Gutschrift. Er ist kein Einstieg:
    /// Er zählt nicht bei „Trades je Tag“ und der Setup-Grenze, wird an keiner Grenze geprüft und zählt nicht beim
    /// Fehlermuster „Überhandeln“. Im Bestand und unter den offenen Positionen bleibt er (Tim 23.12.2026, Doc 02
    /// Nr. 88).
    public var automatisch: Bool { sparplan || ertrag }
}
