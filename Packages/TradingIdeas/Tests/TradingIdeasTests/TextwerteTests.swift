import Foundation
import Testing
@testable import TradingIdeas

private struct Kursprobe: Codable, Equatable {
    @Kurstext var kurs: Decimal
    @KurstextOptional var ziel: Decimal?
}

private struct Zeitprobe: Codable, Equatable {
    @Zeittext var zeit: Date
    @ZeittextOptional var ende: Date?
}

private func lies<T: Decodable>(_ typ: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(typ, from: Data(json.utf8))
}

private func schreibe<T: Encodable>(_ wert: T) throws -> String { try H.json(wert) }

@Test func kurseStehenAlsTextInDerDateiUndKommenGenauZurueck() throws {
    let probe = Kursprobe(kurs: H.d("18532.35"), ziel: H.d("0.00001234"))
    let json = try schreibe(probe)
    #expect(json == #"{"kurs":"18532.35","ziel":"0.00001234"}"#)
    #expect(try lies(Kursprobe.self, json) == probe)
}

@Test func kurstextSchreibtOhneNullenAmEnde() {
    // Dieselbe Zahl steht immer gleich in der Datei, wie auch immer sie entstanden ist.
    #expect(Kurstext.schreibe(H.d("1000.50")) == "1000.5")
    #expect(Kurstext.schreibe(H.d("1000.00")) == "1000")
    #expect(Kurstext.schreibe(H.d("0.10")) == "0.1")
    #expect(Kurstext.schreibe(H.d("0.000010")) == "0.00001")
    #expect(Kurstext.schreibe(100) == "100")
    #expect(Kurstext.schreibe(1_000_000) == "1000000")
    #expect(Kurstext.schreibe(0) == "0")
    #expect(Kurstext.schreibe(H.d("-2.50")) == "-2.5")
    #expect(Kurstext.schreibe(-1000) == "-1000")
    #expect(Kurstext.schreibe(H.d("-100.0")) == "-100")
    #expect(Kurstext.schreibe(Decimal(sign: .plus, exponent: -3, significand: 1_500)) == "1.5")
    #expect(Kurstext.schreibe(Decimal(sign: .plus, exponent: 2, significand: 15)) == "1500")
    #expect(Kurstext.schreibe(H.d("1.5") * 2) == "3")
}

@Test func leeresKursfeldStehtNichtInDerDateiUndFehlendesIstLeer() throws {
    #expect(try schreibe(Kursprobe(kurs: 5, ziel: nil)) == #"{"kurs":"5"}"#)
    #expect(try lies(Kursprobe.self, #"{"kurs":"5"}"#).ziel == nil)
    #expect(try lies(Kursprobe.self, #"{"kurs":"5","ziel":null}"#).ziel == nil)
}

@Test func kursAlsZahlWirdOhneBinaerresteGelesen() throws {
    #expect(try lies(Kursprobe.self, #"{"kurs":3.133}"#).kurs == H.d("3.133"))
    #expect(try lies(Kursprobe.self, #"{"kurs":24100.35,"ziel":0.00001234}"#) == Kursprobe(kurs: H.d("24100.35"),
                                                                                             ziel: H.d("0.00001234")))
    #expect(try lies(Kursprobe.self, #"{"kurs":1000}"#).kurs == 1000)
}

@Test func kurstextLiestNurEindeutigeSchreibweisen() {
    #expect(Kurstext.lies("18532.5") == H.d("18532.5"))
    #expect(Kurstext.lies(" 0.25 ") == H.d("0.25"))
    #expect(Kurstext.lies("-3") == -3)
    // Alles, bei dem `Decimal(string:)` still nur den Anfang nähme, ist kein Kurs.
    for falsch in ["", "-", ".5", "5.", "18.532,5", "18,532.5", "18,5", "1.2.3", "12abc", "1e3", "+5", "5-", "1 000",
                   "١٢", "1²"] {
        #expect(Kurstext.lies(falsch) == nil, "\(falsch)")
    }
}

@Test func unlesbarerKursIstEinLesefehler() {
    #expect(throws: DecodingError.self) { try lies(Kursprobe.self, #"{"kurs":"18.532,5"}"#) }
    #expect(throws: DecodingError.self) { try lies(Kursprobe.self, #"{"kurs":true}"#) }
    #expect(throws: DecodingError.self) { try lies(Kursprobe.self, #"{"ziel":"5"}"#) }
}

@Test func zeitenStehenAlsWeltzeitInDerDateiUndKommenGenauZurueck() throws {
    let probe = Zeitprobe(zeit: H.zeit(9), ende: H.zeit(22))
    let json = try schreibe(probe)
    #expect(json == #"{"ende":"2026-12-28T21:00:00Z","zeit":"2026-12-28T08:00:00Z"}"#)
    #expect(try lies(Zeitprobe.self, json) == probe)
    #expect(try schreibe(Zeitprobe(zeit: H.zeit(9), ende: nil)) == #"{"zeit":"2026-12-28T08:00:00Z"}"#)
    #expect(try lies(Zeitprobe.self, #"{"zeit":"2026-12-28T08:00:00Z"}"#).ende == nil)
}

@Test func zeittextLiestNurZeitenMitZeitzone() {
    #expect(Zeittext.lies("2026-12-28T09:00:00+01:00") == H.zeit(9))
    #expect(Zeittext.lies("2026-12-28T08:00:00Z") == H.zeit(9))
    #expect(Zeittext.lies("2026-12-28T09:00:00.750+01:00") == H.zeit(9))
    #expect(Zeittext.lies("2026-12-28T03:00:00-05:00") == H.zeit(9))
    #expect(Zeittext.lies("2026-12-28T13:30:00+05:30") == H.zeit(9))
    #expect(Zeittext.lies("2026-12-28T08:00:00.123456789Z") == H.zeit(9))
    #expect(Zeittext.lies(" 2026-12-28T08:00:00Z ") == H.zeit(9))
    #expect(Zeittext.lies("2028-02-29T23:59:59Z") == H.am(2028, 3, 1, 0, 59, 59))
    // Ohne Zeitzone, in anderer Schreibweise oder mit einem Datum, das es nicht gibt: kein Zeitpunkt.
    for falsch in ["2026-12-28T09:00:00", "2026-12-28 09:00:00+01:00", "2026-12-28", "09:00", "morgen", "",
                   "2026-12-28T09:00:00+0100", "2026-12-28T09:00:00+01", "2026-12-28T09:00:00.Z", "2026-12-28T09:00Z",
                   "2026-12-28t09:00:00Z", "2026-12-28T09:00:00z", "2026-12-28T09:00:00ZZ", "2026-12-28T09:00:00+01:00Z",
                   "2026-02-30T09:00:00Z", "2027-02-29T09:00:00Z", "2026-13-01T09:00:00Z", "2026-00-10T09:00:00Z",
                   "2026-12-00T09:00:00Z", "2026-12-28T24:00:00Z", "2026-12-28T09:60:00Z", "2026-12-28T09:00:60Z",
                   "2026-12-28T09:00:00+24:00", "2026-12-28T09:00:00+01:60", "2026-12-28T09:00:00 +01:00",
                   "٢٠٢٦-12-28T09:00:00Z", "26-12-28T09:00:00Z", "2026-12-28T09:00:00.5", "2026-12-28T09:00:00,750Z",
                   "0000-01-01T00:00:00Z", "2026-12-32T09:00:00Z"] {
        #expect(Zeittext.lies(falsch) == nil, "\(falsch)")
    }
    #expect(throws: DecodingError.self) { try lies(Zeitprobe.self, #"{"zeit":"2026-12-28T09:00:00"}"#) }
    #expect(throws: DecodingError.self) { try lies(Zeitprobe.self, #"{"zeit":1798444800}"#) }
}

@Test func zeittextSchreibtWeltzeitMitFesterBreite() {
    #expect(Zeittext.schreibe(H.am(2027, 3, 5, 8, 4, 9)) == "2027-03-05T07:04:09Z")
    // Sommerzeit: 08:04 deutscher Zeit ist 06:04 Weltzeit. Mitternacht wechselt den Tag.
    #expect(Zeittext.schreibe(H.am(2027, 7, 5, 8, 4, 9)) == "2027-07-05T06:04:09Z")
    #expect(Zeittext.schreibe(H.am(2027, 1, 1, 0, 30)) == "2026-12-31T23:30:00Z")
    #expect(Zeittext.schreibe(H.zeit(9).addingTimeInterval(0.9)) == "2026-12-28T08:00:00Z")
    for zeit in [H.zeit(9), H.am(2027, 3, 28, 3, 30), H.am(2028, 2, 29, 23, 59, 59), H.am(1999, 12, 31, 23, 59, 59)] {
        #expect(Zeittext.lies(Zeittext.schreibe(zeit)) == zeit)
    }
}

@Test func zeittextHaeltNurVolleSekunden() {
    let mitBruch = H.zeit(9).addingTimeInterval(0.7)
    var probe = Zeitprobe(zeit: mitBruch, ende: mitBruch)
    #expect(probe.zeit == H.zeit(9))
    #expect(probe.ende == H.zeit(9))
    probe.zeit = mitBruch.addingTimeInterval(60)
    #expect(probe.zeit == H.zeit(9, 1))
    #expect(Zeittext.abgerundet(mitBruch) == H.zeit(9))
    #expect(Zeittext.aufgerundet(mitBruch) == H.zeit(9, 0, 1))
    #expect(Zeittext.aufgerundet(H.zeit(9)) == H.zeit(9))
}
