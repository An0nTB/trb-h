import Foundation
import GRDB
import TradingCore

// Speicherung des Playbooks (Migration v7): Setup-Karten mit Kriterien für alle Konten, abgehakte
// Kriterien je Trade. Das Setup eines Trades steht in `journal.setup`.

struct SetupZeile: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "setup"
    var id: Int64?
    var name: String
    var stopRegel: String?
    var zielRegel: String?
    var marktumfeld: String?
    var notiz: String?
    var status: String
    var statusSeit: Date
    var maxTradesJeTag: Int?
    var haltedauer: String?
    var pruefungNachTrades: Int?

    init(_ s: Setup) {
        id = s.id
        name = s.name
        stopRegel = s.stopRegel
        zielRegel = s.zielRegel
        marktumfeld = s.marktumfeld
        notiz = s.notiz
        status = s.status.rawValue
        statusSeit = s.statusSeit
        maxTradesJeTag = s.maxTradesJeTag
        haltedauer = s.haltedauer?.rawValue
        pruefungNachTrades = s.pruefungNachTrades
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func modell(_ kriterien: [Kriterium]) throws -> Setup {
        guard let s = Setup.Status(rawValue: status) else { throw SpeicherFehler.unbekannterWert(status) }
        let dauer = try haltedauer.map { text in
            guard let h = Setup.Haltedauer(rawValue: text) else { throw SpeicherFehler.unbekannterWert(text) }
            return h
        }
        return Setup(id: id, name: name, kriterien: kriterien, stopRegel: stopRegel, zielRegel: zielRegel,
                     marktumfeld: marktumfeld, notiz: notiz, status: s, statusSeit: statusSeit,
                     maxTradesJeTag: maxTradesJeTag, haltedauer: dauer, pruefungNachTrades: pruefungNachTrades)
    }
}

struct KriteriumZeile: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "kriterium"
    var setupId: Int64
    var kennung: String
    var text: String
    var position: Int
}

struct HakenZeile: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "haken"
    var kontoId: Int64
    var ticket: String
    var kennung: String
}

extension Journal {
    /// Alle Setup-Karten, nach Name sortiert, Kriterien in ihrer Reihenfolge.
    public func playbook() throws -> [Setup] {
        try lies { db in
            let kriterien = Dictionary(grouping: try KriteriumZeile.order(Column("position")).fetchAll(db),
                                       by: \.setupId)
            return try SetupZeile.order(Column("name")).fetchAll(db).map { z in
                try z.modell((kriterien[z.id!] ?? []).map { Kriterium(id: $0.kennung, text: $0.text) })
            }
        }
    }

    /// Legt eine Karte an (`id` ist `nil`) oder ersetzt die gespeicherte mit dieser `id` samt Kriterien.
    /// Gibt die Karte so zurück, wie sie gespeichert ist.
    ///
    /// Ein neuer Name wird auch in die Journaleinträge und verpassten Trades der Karte übernommen
    /// (`uebernimmNamen`), damit Trades beim Umbenennen nicht ihre Karte verlieren. Abgelehnt werden: leerer
    /// oder schon vergebener Name, leere oder doppelte Kriterien-Kennung, leerer Kriterientext, eine `id`, die
    /// es nicht gibt.
    @discardableResult
    public func speichereSetup(_ setup: Setup) throws -> Setup {
        let name = setup.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw SpeicherFehler.ungueltigerWert("Setup ohne Namen") }
        guard name == setup.name else {
            throw SpeicherFehler.ungueltigerWert("Setup-Name „\(setup.name)“ beginnt oder endet mit Leerraum")
        }
        let kennungen = setup.kriterien.map(\.id)
        if kennungen.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw SpeicherFehler.ungueltigerWert("Kriterium ohne Kennung in „\(name)“")
        }
        if Set(kennungen).count != kennungen.count {
            throw SpeicherFehler.ungueltigerWert("Kriterium doppelt in „\(name)“")
        }
        if setup.kriterien.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            throw SpeicherFehler.ungueltigerWert("Kriterium ohne Text in „\(name)“")
        }
        if let n = setup.maxTradesJeTag, n <= 0 {
            throw SpeicherFehler.ungueltigerWert("Trades je Tag in „\(name)“ muss größer als 0 sein")
        }
        if let n = setup.pruefungNachTrades, n <= 0 {
            throw SpeicherFehler.ungueltigerWert("Prüfung nach Trades in „\(name)“ muss größer als 0 sein")
        }
        return try schreibe { db in
            // In der Reihenfolge des Playbooks (`playbook()`), Stand vor dem Speichern.
            let alle = try SetupZeile.order(Column("name")).fetchAll(db)
            let andere = alle.filter { $0.id != setup.id }
            if andere.contains(where: { $0.name == name }) {
                throw SpeicherFehler.ungueltigerWert("Setup „\(name)“ gibt es schon")
            }
            // Regelprüfung und Kill-Kriterium vergleichen Setup-Namen ohne Groß- und Kleinschreibung
            // (`Setup.schluessel`); „Day“ und „day“ wären dort dieselbe Karte (ChatGPT-Gegenprüfung, Befund 23).
            // Zwei solche Karten aus der Zeit davor bleiben änderbar, solange der Name bei seinem Schlüssel
            // bleibt: Die Dublette gab es schon, sie entsteht nicht neu (ChatGPT-Nachprüfung ab29cd3, N21).
            let schluessel = Setup.schluessel(name)
            let bisher = setup.id.flatMap { id in alle.first { $0.id == id } }
            let schluesselBleibt = bisher.map { Setup.schluessel($0.name) == schluessel } ?? false
            if !schluesselBleibt, let gleich = andere.first(where: { Setup.schluessel($0.name) == schluessel }) {
                throw SpeicherFehler.ungueltigerWert(
                    "Setup „\(gleich.name)“ gibt es schon (Groß- und Kleinschreibung zählt nicht)")
            }
            var zeile = SetupZeile(setup)
            if let id = setup.id {
                guard let alt = bisher else {
                    throw SpeicherFehler.ungueltigerWert("Setup \(id) gibt es nicht")
                }
                try zeile.update(db)
                if alt.name != name {
                    try Self.uebernimmNamen(db, von: alt, nach: name, alle: alle)
                }
                try KriteriumZeile.filter(Column("setupId") == id).deleteAll(db)
            } else {
                try zeile.insert(db)
            }
            let id = zeile.id!
            for (n, k) in setup.kriterien.enumerated() {
                try KriteriumZeile(setupId: id, kennung: k.id, text: k.text, position: n).insert(db)
            }
            // Neu gelesen, damit Zeiten genau so zurückkommen wie gespeichert (auf die Millisekunde).
            guard let gespeichert = try SetupZeile.fetchOne(db, key: id) else {
                throw SpeicherFehler.ungueltigerWert("Setup wurde nicht gespeichert")
            }
            return try gespeichert.modell(setup.kriterien)
        }
    }

    /// Schreibt den neuen Namen einer Karte in die Journaleinträge und verpassten Trades, die zu ihr gehören.
    /// Genau wie der alte Name geschrieben: immer. Anders geschrieben („day“ oder „day “ zur Karte „Day“,
    /// verglichen über `Setup.schluessel`): wenn die Karte für diese Schreibweise gilt, also keine andere Karte
    /// genau so heißt und sie unter Karten gleicher Schreibweise (Altbestand) die erste des Playbooks ist. Ohne
    /// das behielte der Trade den alten Namen und verlöre mit der Karte ihr Standard-Risiko und ihre Grenzen
    /// (ChatGPT-Nachprüfung ab29cd3, N13). `alle`: die Karten vor dem Umbenennen in Playbook-Reihenfolge.
    private static func uebernimmNamen(_ db: Database, von alt: SetupZeile, nach neu: String,
                                       alle: [SetupZeile]) throws {
        let schluessel = Setup.schluessel(alt.name)
        let gleiche = alle.filter { Setup.schluessel($0.name) == schluessel }
        let istErste = gleiche.first?.id == alt.id
        let andereNamen = Set(gleiche.filter { $0.id != alt.id }.map(\.name))
        for tabelle in [Journaleintrag.databaseTableName, VerpasstZeile.databaseTableName] {
            let schreibweisen = try String.fetchAll(
                db, sql: "SELECT DISTINCT setup FROM \(tabelle) WHERE setup IS NOT NULL")
            for geschrieben in schreibweisen where Setup.schluessel(geschrieben) == schluessel {
                guard geschrieben == alt.name || (istErste && !andereNamen.contains(geschrieben)) else { continue }
                try db.execute(sql: "UPDATE \(tabelle) SET setup = ? WHERE setup = ?", arguments: [neu, geschrieben])
            }
        }
    }

    /// Entfernt eine Karte samt Kriterien. Journaleinträge behalten den Setup-Namen und ihre Häkchen;
    /// in der Auswertung erscheinen sie dann unter „Setup ohne Karte“.
    public func loescheSetup(id: Int64) throws {
        try schreibe { db in _ = try SetupZeile.deleteOne(db, key: id) }
    }

    /// Checklisten eines Kontos, Schlüssel ist das Ticket. Nur Trades mit Setup im Journal; passt direkt
    /// als `checklisten` in `PlaybookAuswertung`.
    public func checklisten(konto: Konto) throws -> [String: Checkliste] {
        try lies { db in
            let haken = Dictionary(grouping: try HakenZeile.filter(Column("kontoId") == konto.id!).fetchAll(db),
                                   by: \.ticket)
            let eintraege = try Journaleintrag.filter(Column("kontoId") == konto.id! && Column("setup") != nil)
                .fetchAll(db)
            var ergebnis: [String: Checkliste] = [:]
            for e in eintraege {
                ergebnis[e.ticket] = Checkliste(setup: e.setup!, erfuellt: Set((haken[e.ticket] ?? []).map(\.kennung)))
            }
            return ergebnis
        }
    }

    /// Setzt Setup und abgehakte Kriterien eines Trades. Schreibt das Setup in den Journaleintrag (legt ihn
    /// bei Bedarf an, andere Felder bleiben) und ersetzt die bisherigen Häkchen. Eine Karte zum Namen und
    /// eine Position zum Ticket muss es nicht geben, das Konto schon.
    public func setzeCheckliste(_ checkliste: Checkliste, konto: Konto, ticket: String,
                                jetzt: Date = Date()) throws {
        let setup = checkliste.setup.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !setup.isEmpty else { throw SpeicherFehler.ungueltigerWert("Checkliste ohne Setup") }
        if checkliste.erfuellt.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw SpeicherFehler.ungueltigerWert("Häkchen ohne Kennung")
        }
        guard let kontoId = konto.id else { throw SpeicherFehler.ungueltigerWert("Konto ohne ID") }
        try schreibe { db in
            guard try Konto.exists(db, key: kontoId) else {
                throw SpeicherFehler.ungueltigerWert("Konto \(kontoId) gibt es nicht")
            }
            var eintrag = try Journaleintrag.fetchOne(db, key: ["kontoId": kontoId, "ticket": ticket])
                ?? Journaleintrag(kontoId: kontoId, ticket: ticket)
            eintrag.setup = setup
            eintrag.geaendertAm = jetzt
            try eintrag.save(db)
            try HakenZeile.filter(Column("kontoId") == kontoId && Column("ticket") == ticket).deleteAll(db)
            for kennung in checkliste.erfuellt.sorted() {
                try HakenZeile(kontoId: kontoId, ticket: ticket, kennung: kennung).insert(db)
            }
        }
    }
}
