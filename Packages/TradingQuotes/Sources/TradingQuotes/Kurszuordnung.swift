import Foundation

/// Welche Quelle den Kurs für ein Symbol aus dem Journal liefert.
/// Die App speichert Zuordnungen als JSON; der Nutzer kann Vorschläge ändern und eigene anlegen.
public struct Kurszuordnung: Sendable, Equatable, Codable {
    /// Symbol so, wie es im Journal steht, etwa "BTC/EUR", "AAPL.US" oder "de40".
    public var journalSymbol: String
    /// `Kursquelle.id`, etwa "kraken".
    public var quelle: String
    /// Symbol in der Schreibweise der Quelle.
    public var quellSymbol: String
    /// Gesetzt, wenn der Kurs nur eine Näherung ist, etwa ein Basiswert statt des CFD-Kurses des Brokers.
    /// Die App zeigt den Text neben dem Kurs.
    public var naeherung: String?

    public init(journalSymbol: String, quelle: String, quellSymbol: String, naeherung: String? = nil) {
        self.journalSymbol = journalSymbol
        self.quelle = quelle
        self.quellSymbol = quellSymbol
        self.naeherung = naeherung
    }

    /// Währung, in der die Quelle den Kurs zu dieser Zuordnung nennt (`Kurszuordner.kurswaehrung`).
    public var waehrung: String? { Kurszuordner.kurswaehrung(quelle: quelle, quellSymbol: quellSymbol) }

    /// Warum der Kurs dieser Zuordnung eine Position in `positionswaehrung` nicht bewerten darf; `nil` heißt, er
    /// darf (`Kurszuordner.sperre`).
    public func sperre(positionswaehrung: String?) -> Kurssperre? {
        Kurszuordner.sperre(quelle: quelle, quellSymbol: quellSymbol, positionswaehrung: positionswaehrung)
    }
}

/// Warum ein Kurs eine offene Position nicht bewerten darf (Tim 27.12.2026, Doc 02 Nr. 109): Bewertet wird nur mit
/// einem Kurs in der Währung der Position.
public enum Kurssperre: Sendable, Equatable {
    /// Der Kurs lautet auf eine andere Währung als die Position.
    case andereWaehrung(kurs: String, position: String)
    /// Aus Quelle und Quellsymbol ergibt sich keine Währung; ohne sie gibt es keinen Vergleich.
    case waehrungUnbekannt(position: String)
}

/// Vorschlag für ein Journal-Symbol: eine Zuordnung oder der Grund, warum es keinen freien Kurs gibt.
public enum Zuordnungsvorschlag: Sendable, Equatable {
    case zuordnung(Kurszuordnung)
    case ohneQuelle(grund: String)
}

/// Schlägt Zuordnungen nach einfachen Regeln vor. Was nicht eindeutig ist, bekommt keinen Vorschlag;
/// der Nutzer ordnet es selbst zu (dann mit Hinweis „Näherung“, wenn es ein Basiswert ist).
public enum Kurszuordner {
    /// Bekannte Krypto-Kürzel. Bewusst kurz: Nur was Kraken sicher führt, bekommt einen Vorschlag.
    static let krypto: Set<String> = ["BTC", "ETH", "SOL", "XRP", "ADA", "DOT", "LTC", "DOGE", "LINK", "AVAX",
                                      "BCH", "XLM", "ATOM", "UNI", "MATIC", "POL", "TRX", "ETC", "XTZ", "ALGO"]
    /// Gegenwährungen, in denen Krypto-Paare gehandelt werden.
    static let gegenwaehrungen = ["USDT", "USDC", "EUR", "USD", "GBP", "CHF", "BTC", "ETH"]

    public static let grundCFD = "CFD oder Devisenpaar des Brokers: Jeder Broker stellt eigene Kurse, ein freier neutraler Kurs fehlt (R1). Eine eigene Zuordnung auf den Basiswert ist möglich und gilt als Näherung."
    public static let hinweisKryptoCFD = "Krypto-CFD des Brokers, Kurs von Kraken als Näherung."
    public static let grundUnbekannt = "Symbol nicht eindeutig erkannt. Bitte selbst zuordnen."
    public static let grundISIN = "ISIN ohne Börsenkürzel. Bitte das Kürzel selbst zuordnen (US-Aktien über Alpaca); deutsche Kurse sind noch nicht angebunden."

    public static func vorschlag(fuer journalSymbol: String) -> Zuordnungsvorschlag {
        let symbol = journalSymbol.trimmingCharacters(in: .whitespaces).uppercased()
        if let paar = kryptoPaar(symbol) {
            // Kleingeschrieben heißt MetaTrader, also ein Krypto-CFD des Brokers: Börsenkurs nur als Näherung.
            let naeherung = istMetaTraderSymbol(journalSymbol) ? hinweisKryptoCFD : nil
            return .zuordnung(Kurszuordnung(journalSymbol: journalSymbol, quelle: "kraken",
                                            quellSymbol: paar.basis + "/" + paar.gegen, naeherung: naeherung))
        }
        if krypto.contains(symbol) {
            // Krypto ohne Gegenwährung (Bitpanda, Trade Republic): Konten in Euro.
            return .zuordnung(Kurszuordnung(journalSymbol: journalSymbol, quelle: "kraken", quellSymbol: symbol + "/EUR"))
        }
        if symbol.hasSuffix(".US") {
            let ticker = String(symbol.dropLast(3))
            if istTicker(ticker) {
                return .zuordnung(Kurszuordnung(journalSymbol: journalSymbol, quelle: "alpaca", quellSymbol: ticker))
            }
        }
        if istISIN(symbol) { return .ohneQuelle(grund: grundISIN) }
        if istMetaTraderSymbol(journalSymbol) { return .ohneQuelle(grund: grundCFD) }
        return .ohneQuelle(grund: grundUnbekannt)
    }

    /// Schlüssel, unter dem eine offene Position ihre Zuordnung und ihren Kurs sucht. In aller Regel das Symbol
    /// selbst. Die Krypto-Importe nennen das Symbol nach dem Basiswert („BTC“) und führen die Gegenwährung getrennt;
    /// ein Kürzel ohne Gegenwährung heißt hier wie beim Vorschlag das Euro-Paar. Lautet die Position auf eine
    /// andere Währung, trägt der Schlüssel sie: „BTC“ in USDT sucht unter „BTC/USDT“ und bekommt den Vorschlag
    /// Kraken „BTC/USDT“. Vorher suchte jede Position unter „BTC“ und bekam den Euro-Kurs: Stück mal Euro-Kurs
    /// gegen einen Einstand in USDT, die Summe mit dem Zeichen der Positionswährung (sechste ChatGPT-Prüfung
    /// 27.12.2026, G7; Tim 27.12.2026, Doc 02 Nr. 109).
    /// - Parameter waehrung: Währung, auf die der Einstand lautet; `nil`, wenn die App sie nicht kennt (Ticket aus
    ///   einem MetaTrader-Auszug). Für einen Hand-Trade gibt die App die Kontowährung mit (Doc 02 Nr. 113).
    public static func kursschluessel(symbol: String, waehrung: String?) -> String {
        let kuerzel = symbol.trimmingCharacters(in: .whitespaces).uppercased()
        guard let gegen = gross(waehrung), gegen != "EUR", gegen != kuerzel, krypto.contains(kuerzel) else {
            return symbol
        }
        return kuerzel + "/" + gegen
    }

    /// Währung, in der eine Quelle den Kurs zu einem Quellsymbol nennt: bei Kraken („BTC/USDT“) und Coinbase
    /// („BTC-USDT“) die Gegenwährung hinter dem Trennzeichen, bei Binance („BTCUSDT“) der Gegenwert am Ende des
    /// Symbols (`binanceGegenwert`), bei Alpaca immer US-Dollar. `nil`, wenn sie sich daraus nicht sicher ergibt.
    public static func kurswaehrung(quelle: String, quellSymbol: String) -> String? {
        let symbol = quellSymbol.trimmingCharacters(in: .whitespaces).uppercased()
        switch quelle {
        case "alpaca": return "USD"
        case "kraken": return hinter("/", in: symbol)
        case "coinbase": return hinter("-", in: symbol)
        case "binance": return binanceGegenwert(symbol)
        default: return nil
        }
    }

    /// Gegenwerte, auf die ein Binance-Paar ohne Trennzeichen enden kann, die längsten zuerst. Eine Auswahl: Was
    /// fehlt, bekommt keine Währung und damit keine Bewertung. „USD“ fehlt mit Absicht: Binance führt kein USD
    /// (`Minutenzuordnung`), auf „USD“ endet dort ein Stablecoin („BTCFDUSD“ lautet auf FDUSD).
    static let binanceGegenwerte = ["FDUSD", "USDT", "USDC", "TUSD", "BUSD", "DAI", "EUR", "GBP", "TRY", "BRL",
                                    "JPY", "PLN", "BTC", "ETH", "BNB"]

    /// Gegenwert eines Binance-Symbols („BNBUSDT“ lautet auf USDT). Zuerst wie bisher über einen bekannten
    /// Basiswert, damit „ADAEUR“ ADA gegen Euro bleibt; sonst das Ende des Symbols aus `binanceGegenwerte`, auch
    /// hinter einem Basiswert, den die Liste `krypto` nicht führt. Vorher bekam ein solches Paar keine Währung, und
    /// eine eigene Zuordnung wie „SHIBUSDT“ für eine Position in USDT blieb ohne Bewertung (Durchsicht zu Paket 5).
    static func binanceGegenwert(_ symbol: String) -> String? {
        guard !symbol.contains("/"), !symbol.contains("-") else { return nil }
        if let paar = kryptoPaar(symbol) { return paar.gegen }
        // „BTCAEUR“ lautet auf den Stablecoin AEUR, nicht auf Euro. Eindeutig ist das nur hinter einem Basiswert,
        // den die Listen führen: „IOTAEUR“ ist IOTA gegen Euro und bleibt es (Durchsicht zu Paket 6).
        let vorAEUR = String(symbol.dropLast(4))
        if symbol.hasSuffix("AEUR"), krypto.contains(vorAEUR) || binanceGegenwerte.contains(vorAEUR) { return "AEUR" }
        return binanceGegenwerte.first { symbol.hasSuffix($0) && symbol.count > $0.count }
    }

    /// Darf ein Kurs aus `quelle` zu `quellSymbol` eine Position bewerten, deren Einstand auf `positionswaehrung`
    /// lautet? `nil` heißt ja. Ohne Angabe zur Position gibt es nichts zu vergleichen: Ein Ticket aus einem
    /// MetaTrader-Auszug und ein Hand-Trade rechnen mit der Kursbewegung, ihr Kurs gehört zum Symbol. Ergibt sich
    /// die Währung des Kurses nicht, wird nicht bewertet: Ein Betrag in der falschen Währung ist schlechter als
    /// keiner.
    public static func sperre(quelle: String, quellSymbol: String, positionswaehrung: String?) -> Kurssperre? {
        guard let position = gross(positionswaehrung) else { return nil }
        guard let kurs = kurswaehrung(quelle: quelle, quellSymbol: quellSymbol) else {
            return .waehrungUnbekannt(position: position)
        }
        return kurs == position ? nil : .andereWaehrung(kurs: kurs, position: position)
    }

    private static func gross(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces).uppercased(), !text.isEmpty else { return nil }
        return text
    }

    /// Der Teil hinter dem einen Trennzeichen eines Paars; `nil`, wenn es fehlt, doppelt steht oder ein Teil leer ist.
    private static func hinter(_ trenner: Character, in symbol: String) -> String? {
        let teile = symbol.split(separator: trenner, omittingEmptySubsequences: false)
        guard teile.count == 2, !teile[0].isEmpty, !teile[1].isEmpty else { return nil }
        return String(teile[1])
    }

    /// "BTC/EUR", "BTC-EUR", "BTCEUR", "BTCUSDT".
    static func kryptoPaar(_ symbol: String) -> (basis: String, gegen: String)? {
        let ohneTrenner = symbol.replacingOccurrences(of: "/", with: "").replacingOccurrences(of: "-", with: "")
        for gegen in gegenwaehrungen where ohneTrenner.hasSuffix(gegen) {
            let basis = String(ohneTrenner.dropLast(gegen.count))
            if krypto.contains(basis), basis != gegen { return (basis: basis, gegen: gegen) }
        }
        return nil
    }

    static func istTicker(_ text: String) -> Bool {
        (1...5).contains(text.count) && text.allSatisfy { $0.isASCII && ($0.isLetter || $0 == ".") }
    }

    static func istISIN(_ text: String) -> Bool {
        text.count == 12 && text.prefix(2).allSatisfy { $0.isASCII && $0.isLetter }
            && text.dropFirst(2).allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
            && text.last?.isNumber == true
    }

    /// MetaTrader schreibt Symbole klein, oft mit Endung des Brokers ("eurgbpc", "de40", "xauusd").
    static func istMetaTraderSymbol(_ text: String) -> Bool {
        !text.isEmpty && text == text.lowercased() && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }
    }
}
