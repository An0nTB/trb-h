import Foundation
import Testing
@testable import TradingCore

/// Paket „Bewertung und Zählung“ (Tim 28.12.2026, Doc 02 Nr. 115): Ein Eintrag mit Uhrzeit in der Zukunft, aus
/// einem Import oder aus dem Altbestand, ist noch kein Einstieg. Tagesstand und Prüfung zählen ihn erst, wenn seine
/// Zeit da ist, wie die Lampen zu offenen Positionen (Doc 02 Nr. 108). Nur erfundene Daten.

private func zeit(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso + "Z")! }
private let utc = TimeZone(secondsFromGMT: 0)!
/// UTC−7 ohne Sommerzeit: Der Tag beginnt dort um 07:00 UTC.
private let phoenix = TimeZone(identifier: "America/Phoenix")!
private let mittag = zeit("2026-10-15T12:00:00")
private let nachmittag = zeit("2026-10-15T15:00:00")
private let tag = zeit("2026-10-15T00:00:00")

/// Geschlossener Trade am 15.10. in einem eigenen Wert.
private func trade(_ id: String, von: String, bis: String, gewinn: Decimal = 10) -> Trade {
    Trade(id: id, symbol: "TEST" + id, side: .buy, lots: 1, openTime: zeit("2026-10-15T" + von),
          closeTime: zeit("2026-10-15T" + bis), openPrice: 100, closePrice: 100 + gewinn, profit: gewinn)
}

private func stand(_ trades: [Trade], regeln: Handelsregeln, offene: [OffenerTrade], jetzt: Date,
                   setups: [String: String] = [:], playbook: [Setup] = []) -> Regelpruefung.Tagesstand? {
    Regelpruefung.tagesstaende(trades, regeln: regeln, zeitzone: utc, setups: setups, playbook: playbook,
                               offene: offene, jetzt: jetzt).first { $0.tag == tag }
}

private func arten(_ trades: [Trade], regeln: Handelsregeln, offene: [OffenerTrade], jetzt: Date,
                   manuell: Set<String> = [], setups: [String: String] = [:], playbook: [Setup] = [],
                   an id: String) -> Set<Regelverstoss.Art> {
    let alle = Regelpruefung.pruefe(trades, regeln: regeln, zeitzone: utc, manuell: manuell, setups: setups,
                                    playbook: playbook, offene: offene, jetzt: jetzt)
    return Set(alle.filter { $0.trade == id }.map(\.art))
}

/// Drei Trades bis 11:00, dazu ein offener Hand-Trade mit Einstieg 14:00, Grenze drei Trades am Tag. Um 12:00 sind
/// es drei ohne Verstoß, um 15:00 vier mit Verstoß am vierten. Vorher standen schon um 12:00 vier und der Verstoß.
@Test func z115EintragInDerZukunftZaehltNochNichtAmTag() throws {
    let regeln = Handelsregeln(maxTradesJeTag: 3)
    let trades = [trade("A", von: "09:00:00", bis: "09:30:00"), trade("B", von: "10:00:00", bis: "10:30:00"),
                  trade("C", von: "11:00:00", bis: "11:30:00")]
    let offen = [OffenerTrade(id: "D", openTime: zeit("2026-10-15T14:00:00"))]
    let umZwoelf = try #require(stand(trades, regeln: regeln, offene: offen, jetzt: mittag))
    #expect(umZwoelf.trades == 3)
    #expect(umZwoelf.verstoesse == 0)
    #expect(arten(trades, regeln: regeln, offene: offen, jetzt: mittag, an: "D").isEmpty)
    let umDrei = try #require(stand(trades, regeln: regeln, offene: offen, jetzt: nachmittag))
    #expect(umDrei.trades == 4)
    #expect(umDrei.verstoesse == 1)
    #expect(arten(trades, regeln: regeln, offene: offen, jetzt: nachmittag, an: "D") == [.tradesJeTag])
}

/// Auch ein geschlossener Trade aus einem Import kann Zeiten in der Zukunft tragen. Sein Einstieg um 14:00 und sein
/// Schluss um 14:30 zählen um 12:00 nicht: Der Tag steht mit einem Trade und dessen Ergebnis da.
@Test func z115GeschlossenerTradeMitEinstiegInDerZukunft() throws {
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let trades = [trade("A", von: "09:00:00", bis: "09:30:00"), trade("B", von: "14:00:00", bis: "14:30:00")]
    let umZwoelf = try #require(stand(trades, regeln: regeln, offene: [], jetzt: mittag))
    #expect(umZwoelf.trades == 1)
    #expect(umZwoelf.netto == 10)
    #expect(arten(trades, regeln: regeln, offene: [], jetzt: mittag, an: "B").isEmpty)
    let umDrei = try #require(stand(trades, regeln: regeln, offene: [], jetzt: nachmittag))
    #expect(umDrei.trades == 2)
    #expect(umDrei.netto == 20)
    #expect(arten(trades, regeln: regeln, offene: [], jetzt: nachmittag, an: "B") == [.tradesJeTag])
}

/// Die Grenze der Setup-Karte zählt wie die des Kontos: ein Trade mit „Day“ um 09:00, ein offener um 14:00.
@Test func z115SetupGrenzeZaehltNurBisJetzt() throws {
    let karten = [Setup(name: "Day", maxTradesJeTag: 1)]
    let setups = ["A": "Day", "D": "Day"]
    let trades = [trade("A", von: "09:00:00", bis: "09:30:00")]
    let offen = [OffenerTrade(id: "D", openTime: zeit("2026-10-15T14:00:00"))]
    let umZwoelf = try #require(stand(trades, regeln: Handelsregeln(), offene: offen, jetzt: mittag, setups: setups,
                                      playbook: karten))
    #expect(umZwoelf.tradesJeSetup == [Setup.schluessel("Day"): 1])
    #expect(arten(trades, regeln: Handelsregeln(), offene: offen, jetzt: mittag, setups: setups, playbook: karten,
                  an: "D").isEmpty)
    let umDrei = try #require(stand(trades, regeln: Handelsregeln(), offene: offen, jetzt: nachmittag,
                                    setups: setups, playbook: karten))
    #expect(umDrei.tradesJeSetup == [Setup.schluessel("Day"): 2])
    #expect(arten(trades, regeln: Handelsregeln(), offene: offen, jetzt: nachmittag, setups: setups,
                  playbook: karten, an: "D") == [.tradesJeSetup])
}

/// Tages- und Monatsverlust messen am Einstieg: Nach −200 um 10:00 bei Grenze 100 ist der Einstieg um 14:00 ein
/// Verstoß, aber erst, wenn er war.
@Test func z115VerlustgrenzenErstAmEinstiegDerWar() {
    let regeln = Handelsregeln(maxTagesverlust: 100, maxMonatsverlust: 100)
    let trades = [trade("A", von: "09:00:00", bis: "10:00:00", gewinn: -200)]
    let offen = [OffenerTrade(id: "D", openTime: zeit("2026-10-15T14:00:00"))]
    #expect(arten(trades, regeln: regeln, offene: offen, jetzt: mittag, an: "D").isEmpty)
    #expect(arten(trades, regeln: regeln, offene: offen, jetzt: nachmittag, an: "D") == [.tagesverlust, .monatsverlust])
}

/// Was je Trade gilt (hier die Journal-Markierung „nicht regeltreu“), steht am ersten Einstieg des Trades und kommt
/// mit ihm: um 12:00 weder Verstoß noch Prüftag, um 15:00 beides.
@Test func z115VerstossJeTradeKommtMitDemEinstieg() {
    let trades = [trade("B", von: "14:00:00", bis: "14:30:00")]
    #expect(arten(trades, regeln: Handelsregeln(), offene: [], jetzt: mittag, manuell: ["B"], an: "B").isEmpty)
    #expect(Regelpruefung.jeTradeGeprueft(trades, am: tag, zeitzone: utc, jetzt: mittag).isEmpty)
    #expect(arten(trades, regeln: Handelsregeln(), offene: [], jetzt: nachmittag, manuell: ["B"], an: "B") == [.manuell])
    #expect(Regelpruefung.jeTradeGeprueft(trades, am: tag, zeitzone: utc, jetzt: nachmittag).map(\.id) == ["B"])
}

/// Ein Tag, an dem bisher nur ein künftiger Eintrag steht, ist noch kein Handelstag: Die Ampel bleibt beim Tag davor.
@Test func z115TagNurMitKuenftigemEintragIstNochKeinHandelstag() {
    let regeln = Handelsregeln(maxTradesJeTag: 1)
    let gestern = Trade(id: "G", symbol: "TESTG", side: .buy, lots: 1, openTime: zeit("2026-10-14T09:00:00"),
                        closeTime: zeit("2026-10-14T10:00:00"), openPrice: 100, closePrice: 110, profit: 10)
    let offen = [OffenerTrade(id: "D", openTime: zeit("2026-10-15T14:00:00"))]
    let umZwoelf = Regelpruefung.tagesstaende([gestern], regeln: regeln, zeitzone: utc, offene: offen, jetzt: mittag)
    #expect(umZwoelf.map(\.tag) == [zeit("2026-10-14T00:00:00")])
    let umDrei = Regelpruefung.tagesstaende([gestern], regeln: regeln, zeitzone: utc, offene: offen, jetzt: nachmittag)
    #expect(Regelpruefung.letzterHandelstag(umDrei)?.tag == tag)
}

/// Eine Buchung nur mit Datum zählt mit ihrem Tag, wie bei den offenen Positionen (`jetztOffen`): die vom Tag, der
/// in UTC läuft, schon um 02:00 UTC, auch westlich von UTC; die vom Folgetag nicht.
@Test func z115KaufNurMitDatumZaehltMitSeinemTag() {
    let regeln = Handelsregeln(maxTradesJeTag: 5)
    let heute = OffenerTrade(id: "H", openTime: zeit("2026-10-15T00:00:00"), nurDatum: true)
    let morgen = OffenerTrade(id: "M", openTime: zeit("2026-10-16T00:00:00"), nurDatum: true)
    let jetzt = zeit("2026-10-15T02:00:00")
    for zone in [utc, phoenix] {
        let trades: [Int] = Regelpruefung.tagesstaende([], regeln: regeln, zeitzone: zone, offene: [heute, morgen],
                                                       jetzt: jetzt).map(\.trades)
        #expect(trades == [1])
    }
}

/// Kontrolle: Ohne Eintrag in der Zukunft ändert sich nichts. Vier Trades bis 11:30, Grenze drei: vier am Tag, der
/// vierte mit Verstoß, um 12:00 wie um 15:00.
@Test func z115OhneEintragInDerZukunftBleibtAllesGleich() throws {
    let regeln = Handelsregeln(maxTradesJeTag: 3)
    let trades = [trade("A", von: "09:00:00", bis: "09:30:00"), trade("B", von: "10:00:00", bis: "10:30:00"),
                  trade("C", von: "11:00:00", bis: "11:10:00"), trade("D", von: "11:20:00", bis: "11:30:00")]
    for jetzt in [mittag, nachmittag] {
        let s = try #require(stand(trades, regeln: regeln, offene: [], jetzt: jetzt))
        #expect(s.trades == 4)
        #expect(arten(trades, regeln: regeln, offene: [], jetzt: jetzt, an: "D") == [.tradesJeTag])
    }
}

/// Ein Schluss mit Uhrzeit in der Zukunft ist noch nicht realisiert: Einstieg 09:00, Schluss 14:30 mit 50 Verlust.
/// Um 12:00 zählt der Trade am Tag, sein Ergebnis noch nicht. Vorher standen Netto, Tiefststand und der Verlust in
/// Folge schon um 12:00 im Tagesstand.
@Test func z115SchlussInDerZukunftZaehltNochNicht() throws {
    let trades = [trade("V", von: "09:00:00", bis: "14:30:00", gewinn: -50)]
    let umZwoelf = try #require(stand(trades, regeln: Handelsregeln(), offene: [], jetzt: mittag))
    #expect(umZwoelf.trades == 1)
    #expect(umZwoelf.netto == 0)
    #expect(umZwoelf.tiefststand == 0)
    #expect(umZwoelf.verlusteInFolge == 0)
    let umDrei = try #require(stand(trades, regeln: Handelsregeln(), offene: [], jetzt: nachmittag))
    #expect(umDrei.trades == 1)
    #expect(umDrei.netto == -50)
    #expect(umDrei.tiefststand == -50)
    #expect(umDrei.verlusteInFolge == 1)
}

/// Ein Tag, an dem nur ein Trade mit Zeiten in der Zukunft liegt, ist noch kein Handelstag. Vorher machte ihn der
/// gebuchte Schluss schon um 12:00 dazu, mit 0 Trades und dem Ergebnis des Trades.
@Test func z115TagNurMitKuenftigemTradeIstNochKeinHandelstag() {
    let gestern = Trade(id: "G", symbol: "TESTG", side: .buy, lots: 1, openTime: zeit("2026-10-14T09:00:00"),
                        closeTime: zeit("2026-10-14T10:00:00"), openPrice: 100, closePrice: 110, profit: 10)
    let trades = [gestern, trade("B", von: "14:00:00", bis: "14:30:00")]
    let umZwoelf = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(), zeitzone: utc, jetzt: mittag)
    #expect(umZwoelf.map(\.tag) == [zeit("2026-10-14T00:00:00")])
    let zwischen = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(), zeitzone: utc,
                                              jetzt: zeit("2026-10-15T14:15:00"))
    #expect(zwischen.last?.tag == tag)
    #expect(zwischen.last?.trades == 1)
    #expect(zwischen.last?.netto == 0)
    let umDrei = Regelpruefung.tagesstaende(trades, regeln: Handelsregeln(), zeitzone: utc, jetzt: nachmittag)
    #expect(Regelpruefung.letzterHandelstag(umDrei)?.tag == tag)
    #expect(umDrei.last?.netto == 10)
}

/// `geschlossenBis` für die Ampel: mit Uhrzeit ab der Zeit, ein Schluss nur mit Datum mit seinem Tag.
@Test func z115GeschlossenBisJetzt() {
    let mitZeit = [trade("A", von: "09:00:00", bis: "09:30:00"), trade("B", von: "09:00:00", bis: "14:30:00")]
    #expect(Regelpruefung.geschlossenBis(mittag, mitZeit, zeitzone: utc).map(\.id) == ["A"])
    #expect(Regelpruefung.geschlossenBis(nachmittag, mitZeit, zeitzone: utc).map(\.id) == ["A", "B"])
    let heute = Trade(id: "H", symbol: "TESTH", side: .buy, lots: 1, openTime: zeit("2026-10-14T00:00:00"),
                      closeTime: zeit("2026-10-15T00:00:00"), openPrice: 100, closePrice: 110, profit: 10,
                      nurDatum: true)
    let morgen = Trade(id: "M", symbol: "TESTM", side: .buy, lots: 1, openTime: zeit("2026-10-14T00:00:00"),
                       closeTime: zeit("2026-10-16T00:00:00"), openPrice: 100, closePrice: 110, profit: 10,
                       nurDatum: true)
    let frueh = zeit("2026-10-15T02:00:00")
    #expect(Regelpruefung.geschlossenBis(frueh, [heute, morgen], zeitzone: utc).map(\.id) == ["H"])
    #expect(Regelpruefung.geschlossenBis(frueh, [heute, morgen], zeitzone: phoenix).map(\.id) == ["H"])
}
