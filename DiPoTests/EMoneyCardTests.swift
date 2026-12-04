import XCTest
import SwiftData
@testable import DiPo

/// Reading e-money cards (DiPo/EMoneyCard.swift): each card's commands,
/// answered from a script instead of a chip, and the checks that keep a
/// misread figure off the screen. Then the wallet side: which saved card a
/// read is, what DiPo hasn't logged, and that a bank's message never lands
/// on an e-money card. Fictional figures and numbers.
@MainActor
final class EMoneyCardTests: XCTestCase {

    // MARK: A card in a script

    /// Answers each command with the first rule whose hex prefix it starts
    /// with; anything else gets 6A 82 (file not found), as a real card would.
    @MainActor
    private final class ScriptedCard: APDUChannel {
        let rules: [(String, String)]
        var sent: [String] = []
        init(_ rules: [(String, String)]) { self.rules = rules }

        func send(_ apdu: APDU) async throws -> APDUResponse {
            let cmd = EMoneyCardReader.hex(apdu.bytes)
            sent.append(cmd)
            let answer = rules.first { cmd.hasPrefix($0.0) }?.1 ?? "6A82"
            let bytes = Self.bytes(answer)
            return APDUResponse(data: Array(bytes.dropLast(2)), sw1: bytes[bytes.count - 2], sw2: bytes[bytes.count - 1])
        }

        static func bytes(_ hex: String) -> [UInt8] {
            let h = Array(hex.replacingOccurrences(of: " ", with: ""))
            return stride(from: 0, to: h.count, by: 2).map { UInt8(String(h[$0...$0 + 1]), radix: 16)! }
        }
    }

    /// A card that moves away after `answers` commands.
    @MainActor
    private final class SlippingCard: APDUChannel {
        var answers: Int
        init(answers: Int) { self.answers = answers }
        func send(_ apdu: APDU) async throws -> APDUResponse {
            guard answers > 0 else { throw URLError(.cannotConnectToHost) }
            answers -= 1
            return APDUResponse(data: [], sw1: 0x90, sw2: 0x00)
        }
    }

    private var now: Date { wib(2026, 12, 3, 15) }

    private func wib(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date {
        DateComponents(calendar: EMoneyCardReader.wib, year: y, month: m, day: d, hour: h, minute: mi, second: s).date!
    }

    private func be(_ v: Int, _ n: Int) -> String {
        (0..<n).reversed().map { String(format: "%02X", (v >> ($0 * 8)) & 0xFF) }.joined()
    }

    private func le(_ v: Int, _ n: Int) -> String {
        (0..<n).map { String(format: "%02X", (v >> ($0 * 8)) & 0xFF) }.joined()
    }

    // MARK: Commands

    func testCommandsAreShapedByTheBook() {
        XCTAssertEqual(EMoneyCardReader.hex(APDU.select([0x11, 0x22]).bytes), "00A40400021122" + "00")
        XCTAssertEqual(EMoneyCardReader.hex(APDU(cla: 0x00, ins: 0xB0, p1: 0x81, p2: 0, le: 0x8E).bytes), "00B081008E")
        XCTAssertEqual(EMoneyCardReader.hex(APDU(cla: 0x80, ins: 0x32, p1: 0, p2: 3, data: [0, 0, 0, 0]).bytes),
                       "8032000304" + "00000000", "no Le when none is sent")
        XCTAssertEqual(EMoneyCardReader.hex(APDU(cla: 0x90, ins: 0xAF, p1: 0, p2: 0, le: 0).bytes), "90AF000000")
    }

    // MARK: Mandiri e-money

    private func mandiriLog(_ date: Date, amount: Int, topUp: Bool, terminal: String) -> String {
        let c = EMoneyCardReader.wib.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let bcd = [c.day!, c.month!, c.year! - 2000, c.hour!, c.minute!, c.second!]
            .map { String(format: "%02d", $0) }.joined()
        let term = terminal.utf8.map { String(format: "%02X", $0) }.joined()
            .padding(toLength: 14, withPad: "0", startingAt: 0)
        return bcd + "00" + term + (topUp ? "0100" : "0200") + le(amount, 4) + "00000000"
    }

    func testMandiriBalanceNumberAndHistory() async {
        let card = ScriptedCard([
            ("00A40400" + "08A000000018300001", "9000"),
            ("00B20104", "00".times(12) + be(76_500, 4) + "9000"),
            ("00B3", "6032980012344417" + "00".times(55) + "9000"),
            ("00D10000", mandiriLog(wib(2026, 12, 2, 18, 5), amount: 18_000, topUp: false, terminal: "GTCKNR") + "9000"),
            ("00D10100", mandiriLog(wib(2026, 12, 1, 19, 30), amount: 100_000, topUp: true, terminal: "ATM") + "9000"),
            ("00D10200", "00".times(24) + "9000"),
        ])
        let (read, log) = await EMoneyCardReader.read(card, first: .mandiri, now: now)
        XCTAssertEqual(read?.issuer, .mandiri)
        XCTAssertEqual(read?.balance, 76_500)
        XCTAssertEqual(read?.number, "6032980012344417")
        XCTAssertEqual(read?.history.count, 2)
        XCTAssertEqual(read?.history.first?.date, wib(2026, 12, 2, 18, 5))
        XCTAssertEqual(read?.history.first?.amount, 18_000)
        XCTAssertEqual(read?.history.first?.kind, .payment)
        XCTAssertEqual(read?.history.first?.place, "GTCKNR")
        XCTAssertEqual(read?.history.last?.kind, .topUp)
        XCTAssertEqual(read?.history.map(\.id), [0, 1])
        XCTAssertTrue(log.first?.hasPrefix("> 00A40400") ?? false)
        XCTAssertTrue(log.contains { $0.hasPrefix("< ") && $0.hasSuffix("9000") })
    }

    /// Older cards: no record 1, the balance from a direct read, little-endian.
    func testMandiriFallsBackToTheDirectBalance() async {
        let card = ScriptedCard([
            ("00A40400" + "080000000000000001", "9000"),
            ("00B50000", le(50_000, 4) + "000000000000" + "9000"),
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: nil, now: now)
        XCTAssertEqual(read?.issuer, .mandiri)
        XCTAssertEqual(read?.balance, 50_000)
        XCTAssertNil(read?.number, "no details answered")
        XCTAssertEqual(read?.history, [])
    }

    /// Figures that cannot be true are dropped, not shown.
    func testAnUnbelievableBalanceOrNumberIsDropped() async {
        let card = ScriptedCard([
            ("00A40400" + "08A000000018300001", "9000"),
            ("00B20104", "00".times(12) + "7FFFFFFF" + "9000"),
            ("00B50000", le(25_000_000, 4) + "9000"),
            ("00B3", "1234567812345678" + "9000"),
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .mandiri, now: now)
        XCTAssertEqual(read?.issuer, .mandiri, "still a Mandiri card")
        XCTAssertNil(read?.balance, "Rp 2 billion and Rp 25 juta are both beyond any card")
        XCTAssertNil(read?.number, "not a Mandiri e-money number")
    }

    // MARK: Flazz

    private func flazzLog(_ date: Date, amount: Int, payment: Bool, place: String) -> String {
        var rec = [UInt8](repeating: 0, count: 60)
        rec[0] = payment ? 0x04 : 0x01
        rec[6] = UInt8(amount >> 16 & 0xFF); rec[7] = UInt8(amount >> 8 & 0xFF); rec[8] = UInt8(amount & 0xFF)
        for (i, b) in place.utf8.prefix(8).enumerated() { rec[30 + i] = b }
        let t = UInt32(date.timeIntervalSince1970)
        rec[38] = UInt8(t >> 24 & 0xFF); rec[39] = UInt8(t >> 16 & 0xFF); rec[40] = UInt8(t >> 8 & 0xFF); rec[41] = UInt8(t & 0xFF)
        return EMoneyCardReader.hex(rec)
    }

    func testFlazzBalanceAndHistory() async {
        let card = ScriptedCard([
            ("00A40400" + "0BA0000000180F0000018001", "9000"),
            ("00A4010002" + "0200", "9000"),
            ("00B081008E", "00".times(142) + "9000"),
            ("8032000304", "00" + be(123_400, 3) + "9000"),
            ("00B08400", flazzLog(wib(2026, 11, 30, 8, 10), amount: 7_000, payment: true, place: "KRL MRI") + "9000"),
            ("00B0840F", flazzLog(wib(2026, 11, 29, 9), amount: 50_000, payment: false, place: "BCA") + "9000"),
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .flazz, now: now)
        XCTAssertEqual(read?.issuer, .flazz)
        XCTAssertEqual(read?.balance, 123_400)
        XCTAssertEqual(read?.history.map(\.amount), [7_000, 50_000])
        XCTAssertEqual(read?.history.first?.place, "KRL MRI")
        XCTAssertEqual(read?.history.first?.date, wib(2026, 11, 30, 8, 10))
        XCTAssertEqual(read?.history.last?.kind, .topUp)
    }

    /// A Flazz card that won't open its purse is still a Flazz card, with
    /// no balance: better than a guessed one.
    func testAFlazzWithoutItsPurseHasNoBalance() async {
        let card = ScriptedCard([("00A40400" + "0BA0000000180F0000018001", "9000")])
        let (read, _) = await EMoneyCardReader.read(card, first: .flazz, now: now)
        XCTAssertEqual(read?.issuer, .flazz)
        XCTAssertNil(read?.balance)
    }

    // MARK: TapCash

    func testTapCashBalanceAndHistory() async {
        let paid = wib(2026, 12, 1, 7, 45)
        let seconds = Int(paid.timeIntervalSince(EMoneyCardReader.tapcashEpoch))
        let card = ScriptedCard([
            ("00A40400" + "06112233445566", "9000"),
            ("9032030000", "0000" + be(123_456, 3) + "9000"),
            ("903201000101", "01" + be(3_500, 3) + be(seconds, 4) + "00".times(8) + "9000"),
            ("903201000102", "03" + be(20_000, 3) + be(seconds - 86_400, 4) + "00".times(8) + "9000"),
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .tapcash, now: now)
        XCTAssertEqual(read?.issuer, .tapcash)
        XCTAssertEqual(read?.balance, 123_456)
        XCTAssertEqual(read?.history.first?.date, paid)
        XCTAssertEqual(read?.history.first?.amount, 3_500)
        XCTAssertEqual(read?.history.first?.kind, .payment)
        XCTAssertEqual(read?.history.last?.kind, .topUp)
    }

    // MARK: Brizzi

    private func brizziLog(_ date: Date, amount: Int, topUp: Bool) -> String {
        let c = EMoneyCardReader.wib.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        var rec = [UInt8](repeating: 0, count: 32)
        rec[16] = UInt8(c.hour!); rec[17] = UInt8(c.minute!); rec[18] = UInt8(c.second!)
        rec[19] = UInt8(c.day!); rec[20] = UInt8(c.month!); rec[21] = UInt8(c.year! - 2000)
        rec[22] = topUp ? 0xEC : 0xEB
        rec[23] = UInt8(amount & 0xFF); rec[24] = UInt8(amount >> 8 & 0xFF); rec[25] = UInt8(amount >> 16 & 0xFF)
        return EMoneyCardReader.hex(rec)
    }

    /// DESFire's own commands, and a log that arrives in two frames.
    func testBrizziBalanceAndAHistoryInFrames() async {
        let card = ScriptedCard([
            ("905A000003010000", "9100"),
            ("906C00000100", le(50_000, 4) + "9100"),
            ("90BB0000", brizziLog(wib(2026, 12, 2, 12), amount: 15_000, topUp: false) + "91AF"),
            ("90AF", brizziLog(wib(2026, 11, 28, 10), amount: 100_000, topUp: true) + "9100"),
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertEqual(read?.issuer, .brizzi)
        XCTAssertEqual(read?.balance, 50_000)
        XCTAssertEqual(read?.history.map(\.amount), [15_000, 100_000])
        XCTAssertEqual(read?.history.map(\.kind), [.payment, .topUp])
    }

    func testABrizziThatRefusesTheValueIsNotABrizzi() async {
        let card = ScriptedCard([("905A0000", "9100"), ("906C0000", "000000" + "91AE")])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertNil(read)
    }

    /// A DESFire card that remembers which application is selected, as a
    /// Brizzi does: the same ReadRecords answers differently in each.
    @MainActor
    private final class DesfireCard: APDUChannel {
        /// Per application (its three AID bytes in hex), command prefix to answer.
        let apps: [String: [(String, String)]]
        var current = ""
        var sent: [String] = []
        init(_ apps: [String: [(String, String)]]) { self.apps = apps }

        func send(_ apdu: APDU) async throws -> APDUResponse {
            let cmd = EMoneyCardReader.hex(apdu.bytes)
            sent.append(cmd)
            var answer = "6A82"
            if apdu.cla == 0x90, apdu.ins == 0x5A {
                let aid = EMoneyCardReader.hex(apdu.data)
                if apps[aid] != nil { current = aid; answer = "9100" } else { answer = "91A0" }
            } else if apdu.cla == 0x90 {
                answer = apps[current]?.first { cmd.hasPrefix($0.0) }?.1 ?? "919D"
            }
            let bytes = ScriptedCard.bytes(answer)
            return APDUResponse(data: Array(bytes.dropLast(2)), sw1: bytes[bytes.count - 2], sw2: bytes[bytes.count - 1])
        }
    }

    /// The layout tapMoney reads: the date first, then the time, both BCD,
    /// and the balance the entry left at bytes 26 to 29.
    private func brizziRecord(_ date: Date, amount: Int, topUp: Bool, after: Int) -> String {
        let c = EMoneyCardReader.wib.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func bcd(_ v: Int) -> UInt8 { UInt8((v / 10) << 4 | (v % 10)) }
        var rec = [UInt8](repeating: 0, count: 32)
        rec[16] = bcd(c.day!); rec[17] = bcd(c.month!); rec[18] = bcd(c.year! - 2000)
        rec[19] = bcd(c.hour!); rec[20] = bcd(c.minute!); rec[21] = bcd(c.second!)
        rec[22] = topUp ? 0xEC : 0xEB
        rec[23] = UInt8(amount & 0xFF); rec[24] = UInt8(amount >> 8 & 0xFF); rec[25] = UInt8(amount >> 16 & 0xFF)
        for i in 0..<4 { rec[26 + i] = UInt8(after >> (8 * i) & 0xFF) }
        return EMoneyCardReader.hex(rec)
    }

    /// The card from the report: application 000001 answers, its value file
    /// refuses to be read without BRI's key (91 9D), and the log is in
    /// application 000002. The balance comes from the newest entry.
    func testABrizziThatLocksItsValueGivesTheBalanceItsLogLeft() async {
        let card = DesfireCard([
            "010000": [("906C", "919D"), ("90BB", "919D")],
            "020000": [("90BB00000701",
                        brizziRecord(wib(2026, 12, 2, 12, 30), amount: 15_000, topUp: false, after: 85_000)
                        + brizziRecord(wib(2026, 11, 28, 10), amount: 100_000, topUp: true, after: 100_000)
                        + "9100")],
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertEqual(read?.issuer, .brizzi)
        XCTAssertEqual(read?.balance, 85_000)
        XCTAssertEqual(read?.history.map(\.amount), [15_000, 100_000])
        XCTAssertEqual(read?.history.map(\.kind), [.payment, .topUp])
        XCTAssertEqual(read?.history.first?.date, wib(2026, 12, 2, 12, 30))
        // Read-only: it selected, read and asked, and never authenticated.
        XCTAssertFalse(card.sent.contains { $0.hasPrefix("900A") || $0.hasPrefix("901A") || $0.hasPrefix("90AA") })
    }

    /// Entries whose balances don't follow from one another are not a
    /// balance: the entries are still shown, the balance is left unknown.
    func testALogThatContradictsItselfGivesNoBalance() async {
        let card = DesfireCard([
            "010000": [("90BB00000701",
                        brizziRecord(wib(2026, 12, 2, 12), amount: 15_000, topUp: false, after: 700_000)
                        + brizziRecord(wib(2026, 11, 28, 10), amount: 100_000, topUp: true, after: 100_000)
                        + "9100")],
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertEqual(read?.issuer, .brizzi)
        XCTAssertNil(read?.balance)
        XCTAssertEqual(read?.history.count, 2)
    }

    /// Data file 0 of a Brizzi: "BRI", the 16 digits in BCD, then padding
    /// to the 23 bytes asked for. A fictional number.
    private var brizziFile0: String {
        "425249" + "6013500000001234" + String(repeating: "00", count: 12)
    }

    /// The card from the second report: it names itself in 000001, and every
    /// value file and log in 000001, 000002 and 000003 wants BRI's key. It is
    /// a Brizzi that is locked, not a card DiPo doesn't know, and nothing
    /// was tried that needs a key.
    func testABrizziThatLocksEverythingIsStillABrizzi() async {
        let card = DesfireCard([
            "010000": [("90BD", brizziFile0 + "9100"), ("906C", "919D"), ("90BB", "919D")],
            "020000": [("90BB", "919D")],
            "030000": [("906C", "91AE"), ("90BB", "91AE")],
        ])
        let (read, log) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertEqual(read?.issuer, .brizzi)
        XCTAssertEqual(read?.locked, true)
        XCTAssertNil(read?.balance)
        XCTAssertEqual(read?.number, "6013500000001234")
        XCTAssertTrue(read?.history.isEmpty ?? false)
        XCTAssertFalse(card.sent.contains { $0.hasPrefix("900A") || $0.hasPrefix("901A") || $0.hasPrefix("90AA") })
        let report = EMoneyWallet.report(read, log: log, tag: "test")
        XCTAssertTrue(report.contains("card: brizzi"))
        XCTAssertTrue(report.contains("locked: yes"))
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertNotEqual(loc("emoney.locked"), "emoney.locked")
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertNotEqual(loc("emoney.locked"), "emoney.locked")
        }
    }

    /// Some cards keep the value file free to read in 000003, not 000001.
    func testTheBalanceIsAskedInEveryApplication() async {
        let card = DesfireCard([
            "010000": [("90BD", brizziFile0 + "9100"), ("906C", "919D"), ("90BB", "919D")],
            "020000": [("90BB", "919D")],
            "030000": [("906C0000010000", le(64_000, 4) + "9100"), ("90BB", "91AE")],
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertEqual(read?.issuer, .brizzi)
        XCTAssertEqual(read?.balance, 64_000)
        XCTAssertEqual(read?.locked, false)
    }

    /// A DESFire card with an application 000001 that names nothing and
    /// gives nothing is somebody else's card.
    func testAQuietDesfireCardIsNotABrizzi() async {
        let card = DesfireCard(["010000": []])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertNil(read)
    }

    /// A card that keeps its application as 000016 is read the same way.
    func testTheOtherBrizziApplication() async {
        let card = DesfireCard([
            "160000": [("906C0000010000", le(42_000, 4) + "9100")],
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: .brizzi, now: now)
        XCTAssertEqual(read?.balance, 42_000)
    }

    /// Time first in plain bytes (10:11:12 on 2 December 2026) also reads as
    /// a date first (10 November 2012, 02:12:26). The reading that dates the
    /// entry nearer today wins.
    func testAnAmbiguousDateTakesTheRecentReading() {
        var rec = [UInt8](repeating: 0, count: 32)
        rec[16] = 10; rec[17] = 11; rec[18] = 12
        rec[19] = 2; rec[20] = 12; rec[21] = 26
        rec[22] = 0xEB; rec[23] = 0x98; rec[24] = 0x3A
        let records = EMoneyCardReader.brizziRecords(rec, now: now)
        XCTAssertEqual(records.first?.entry.date, wib(2026, 12, 2, 10, 11, 12))
        XCTAssertEqual(records.first?.entry.amount, 15_000)
    }

    /// The number is kept only when it reads as sixteen digits of a Brizzi.
    func testTheBrizziNumber() {
        XCTAssertEqual(EMoneyCardReader.brizziNumber([0x60, 0x13, 0x50, 0x00, 0x00, 0x00, 0x12, 0x34]),
                       "6013500000001234")
        XCTAssertNil(EMoneyCardReader.brizziNumber([0x12, 0x34, 0x56, 0x78, 0x90, 0x12, 0x34, 0x56]))
        XCTAssertNil(EMoneyCardReader.brizziNumber([0x60, 0x13, 0xAB, 0x00, 0x00, 0x00, 0x12, 0x34]))
    }

    // MARK: JakCard

    func testJakCardBalance() async {
        let card = ScriptedCard([
            ("00A404000E315449432E494341534830310101", "9000"),
            ("904C000004", be(123_456, 4) + "9000"),
        ])
        let (read, _) = await EMoneyCardReader.read(card, first: nil, now: now)
        XCTAssertEqual(read?.issuer, .jakcard)
        XCTAssertEqual(read?.balance, 123_456)
    }

    // MARK: Any card

    func testAnUnknownCardComesBackWithItsLog() async {
        let (read, log) = await EMoneyCardReader.read(ScriptedCard([]), first: nil, now: now)
        XCTAssertNil(read)
        XCTAssertFalse(log.isEmpty, "the report needs what was tried")
    }

    /// The card iOS recognised is asked first.
    func testTheRecognisedCardIsTriedFirst() async {
        let card = ScriptedCard([])
        _ = await EMoneyCardReader.read(card, first: .tapcash, now: now)
        XCTAssertEqual(card.sent.first, "00A4040006112233445566" + "00")
    }

    /// A card taken away mid-read ends the read; it does not hang or crash.
    func testACardTakenAwayEndsTheRead() async {
        let (read, log) = await EMoneyCardReader.read(SlippingCard(answers: 1), first: .mandiri, now: now)
        XCTAssertEqual(read?.issuer, .mandiri, "selected, then gone")
        XCTAssertNil(read?.balance)
        XCTAssertTrue(log.contains("< (no answer)"))
    }

    func testOnlyBelievableEntriesAreKept() {
        func e(_ d: Date, _ a: Double) -> EMoneyEntry { EMoneyEntry(id: 9, date: d, amount: a, kind: .payment) }
        var entries = [
            e(wib(2026, 12, 1), 5_000),
            e(wib(2026, 12, 2), 0),             // nothing paid
            e(wib(2009, 6, 1), 5_000),          // before these cards
            e(wib(2027, 1, 1), 5_000),          // after today
            e(wib(2026, 12, 1), 5_000),         // the same entry read twice
            e(wib(2026, 12, 2), 25_000_000),    // beyond any card
        ]
        entries += (1...12).map { e(wib(2026, 10, $0), Double($0) * 1_000) }
        let kept = EMoneyCardReader.believable(entries, now: now)
        XCTAssertEqual(kept.count, EMoneyCardReader.historyLimit)
        XCTAssertEqual(kept.first?.date, wib(2026, 12, 1))
        XCTAssertEqual(kept.filter { $0.date == wib(2026, 12, 1) }.count, 1)
        XCTAssertEqual(kept.map(\.id), Array(0..<10))
        XCTAssertEqual(kept.map(\.date), kept.map(\.date).sorted(by: >))
    }

    func testDatesThatAreNotDatesAreRejected() {
        XCTAssertNil(EMoneyCardReader.bcdDate(day: 0x31, month: 0x02, year: 0x26, hour: 0, minute: 0, second: 0))
        XCTAssertNil(EMoneyCardReader.bcdDate(day: 0x1A, month: 0x02, year: 0x26, hour: 0, minute: 0, second: 0))
        XCTAssertEqual(EMoneyCardReader.bcdDate(day: 0x02, month: 0x12, year: 0x26, hour: 0x18, minute: 0x05, second: 0),
                       wib(2026, 12, 2, 18, 5))
    }

    // MARK: Building the release

    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent() }

    /// iOS hands over only cards whose application Info.plist lists, and
    /// release.yml writes that list. It must be the reader's own.
    func testTheReleaseListsEveryPurseApplication() throws {
        let release = try String(contentsOf: root.appendingPathComponent(".github/workflows/release.yml"), encoding: .utf8)
        XCTAssertTrue(release.contains("com.apple.developer.nfc.readersession.iso7816.select-identifiers"))
        let listed = try XCTUnwrap(release.components(separatedBy: "for aid in ").dropFirst().first)
            .components(separatedBy: "; do").first!
            .replacingOccurrences(of: "\\", with: " ")
            .split(whereSeparator: \.isWhitespace).map(String.init)
        XCTAssertEqual(listed, EMoneyIssuer.allAIDs)
        XCTAssertEqual(EMoneyIssuer.matching(aid: "a000000018300001"), .mandiri)
        XCTAssertEqual(EMoneyIssuer.matching(aid: "315449432E494341534830310101"), .jakcard)
        XCTAssertNil(EMoneyIssuer.matching(aid: "A0000000031010"))
    }

    func testTheAppMayReadTags() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("DiPo/DiPo.entitlements"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        XCTAssertEqual(plist?["com.apple.developer.nfc.readersession.formats"] as? [String], ["TAG"],
                       "TAG only: NDEF is refused at upload")
        let project = try String(contentsOf: root.appendingPathComponent("DiPo.xcodeproj/project.pbxproj"), encoding: .utf8)
        XCTAssertTrue(project.contains("INFOPLIST_KEY_NFCReaderUsageDescription"))
    }

    // MARK: The wallet

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    override func tearDownWithError() throws { container = nil }

    private func read(_ issuer: EMoneyIssuer = .mandiri, balance: Double? = 76_500, number: String? = nil,
                      history: [EMoneyEntry] = []) -> EMoneyRead {
        EMoneyRead(issuer: issuer, balance: balance, number: number, history: history)
    }

    private func saved(_ read: EMoneyRead, order: Int = 0) -> BankCard {
        let c = EMoneyWallet.newCard(from: read, sortOrder: order)
        context.insert(c)
        return c
    }

    private func bank(_ issuer: String) -> BankCard {
        let c = BankCard(holderName: "Budi", cardNumber: "552810••••••4321", balance: 0, expireDate: "12/30",
                         gradientStart: "#113C86", gradientEnd: "#0A2A63", sortOrder: 5)
        c.issuerID = issuer
        context.insert(c)
        return c
    }

    func testANewCardOpensAtItsBalanceWithTheNumberTrimmed() {
        let card = saved(read(number: "6032980012344417"))
        XCTAssertTrue(card.isDigitalWallet)
        XCTAssertEqual(card.walletProvider, "Mandiri e-money")
        XCTAssertEqual(card.holderName, "Mandiri e-money")
        XCTAssertEqual(card.cardNumber, "603298••••••4417", "never the middle digits")
        XCTAssertEqual(card.balance, 76_500, "the opening balance, not an income")
        XCTAssertEqual(card.currency, "IDR")
        XCTAssertEqual(card.issuerID, "mandiri")
        XCTAssertEqual(card.gradientStart, "#113C86")
        XCTAssertTrue(card.transactions.isEmpty)
        XCTAssertEqual(EMoneyIssuer.of(card), .mandiri)
        XCTAssertEqual(EMoneyWallet.masked("6032980012344417"), "6032 98•• •••• 4417")
    }

    func testWhichSavedCardARead() {
        let numbered = saved(read(number: "6032980012344417"))
        let plain = saved(read(), order: 1)
        _ = saved(read(.tapcash), order: 2)
        XCTAssertEqual(EMoneyWallet.candidates(for: read(number: "6032980012344417"), in: [numbered, plain]), [numbered])
        XCTAssertEqual(EMoneyWallet.candidates(for: read(number: "6032980099998888"), in: [numbered, plain]), [plain],
                       "another number is another card; one saved without a number may be it")
        XCTAssertEqual(EMoneyWallet.candidates(for: read(), in: [numbered, plain]).count, 2)
        XCTAssertTrue(EMoneyWallet.candidates(for: read(.flazz), in: [numbered, plain]).isEmpty)
    }

    func testWhatDiPoHasNotLogged() {
        let card = saved(read())
        let logged = TxRecord(name: "GTCKNR", date: wib(2026, 12, 2, 19), amount: -18_000, type: "tx.type.purchase",
                              icon: "GT", iconBgHex: TxCategory.transport.iconBg, category: .transport, currency: "IDR")
        card.transactions.append(logged)
        let history = [
            EMoneyEntry(id: 0, date: wib(2026, 12, 2, 18, 5), amount: 18_000, kind: .payment),   // logged above
            EMoneyEntry(id: 1, date: wib(2026, 12, 2, 7), amount: 5_500, kind: .payment),
            EMoneyEntry(id: 2, date: wib(2026, 12, 1, 19), amount: 100_000, kind: .topUp),       // money moved in
            EMoneyEntry(id: 3, date: wib(2026, 11, 20, 7), amount: 18_000, kind: .payment),      // same amount, other day
        ]
        XCTAssertEqual(EMoneyWallet.unlogged(history, in: card.transactions).map(\.id), [1, 3])
    }

    func testTheGapIsTickedOnlyWhenItAddsUp() {
        let open = [
            EMoneyEntry(id: 0, date: wib(2026, 12, 2), amount: 18_000, kind: .payment),
            EMoneyEntry(id: 1, date: wib(2026, 12, 1), amount: 5_500, kind: .payment),
            EMoneyEntry(id: 2, date: wib(2026, 11, 30), amount: 7_000, kind: .payment),
        ]
        XCTAssertEqual(EMoneyWallet.preselected(open, difference: -23_500), [0, 1])
        XCTAssertEqual(EMoneyWallet.preselected(open, difference: -18_000), [0])
        XCTAssertEqual(EMoneyWallet.preselected(open, difference: -20_000), [], "no run of them adds up")
        XCTAssertEqual(EMoneyWallet.preselected(open, difference: 10_000), [], "nothing was spent")
    }

    func testAPaymentBecomesASpendingRowNamedInNoLanguage() {
        let e = EMoneyEntry(id: 0, date: wib(2026, 12, 2, 18, 5), amount: 18_000, kind: .payment, place: "GTCKNR")
        let tx = EMoneyWallet.transaction(for: e, issuer: .mandiri, category: .transport, currency: "IDR")
        XCTAssertEqual(tx.amount, -18_000)
        XCTAssertEqual(tx.name, "GTCKNR")
        XCTAssertEqual(tx.date, e.date)
        XCTAssertEqual(tx.category, .transport)
        XCTAssertEqual(tx.type, "tx.type.purchase")
        var unnamed = e; unnamed.place = nil
        XCTAssertEqual(EMoneyWallet.transaction(for: unnamed, issuer: .brizzi, category: .food, currency: "IDR").name,
                       "BRI Brizzi")
        XCTAssertEqual(EMoneyWallet.difference(23_500, issuer: .flazz, category: .transport, currency: "IDR").amount, -23_500)
    }

    /// A Livin' message names Mandiri; the Mandiri e-money card has no app
    /// and is never what it is about.
    func testABankMessageNeverLandsOnAnEMoneyCard() {
        let emoney = saved(read(number: "6032980012344321"))
        let account = bank("mandiri")
        XCTAssertNil(NotificationTx.issuer(of: emoney))
        let parsed = ParsedBankMessage(merchant: "Toko", amount: -50_000, currency: "IDR", date: now,
                                       accountTail: nil, issuerHint: "mandiri")
        XCTAssertEqual(BankMessageParser.matchCard(parsed, cards: [emoney, account]), account)
        let tailed = ParsedBankMessage(merchant: "Toko", amount: -50_000, currency: "IDR", date: now,
                                       accountTail: "4321", issuerHint: nil)
        XCTAssertEqual(BankMessageParser.matchCard(tailed, cards: [emoney, account]), account)
        let reading = NotificationTx.Reading(name: "Toko", amount: -50_000, currency: "IDR", category: .shopping,
                                             accountTail: nil, appIssuer: "mandiri", namedIssuer: nil)
        XCTAssertEqual(NotificationTx.card(for: reading, in: [emoney, account]), account)
    }

    /// The report keeps what the card said but not the middle of its number.
    func testTheReportHidesTheNumbersMiddle() {
        var r = read(number: "6032980012344417")
        r.log = ["> 00B300003F", "< 6032980012344417009000"]
        let report = EMoneyWallet.report(r, log: r.log, tag: "iso7816 A000000018300001")
        XCTAssertFalse(report.contains("980012344417"))
        XCTAssertFalse(report.contains("001234"))
        XCTAssertTrue(report.contains("603298"))
        XCTAssertTrue(report.contains("card: mandiri"))
    }

    /// A card DiPo didn't recognise has no number to go by: any long run of
    /// digits it answered is hidden, while DiPo's own commands stay whole.
    func testTheReportHidesLongNumbersFromUnknownCards() {
        let log = ["> 00A40400080000000000000001", "< 7012345678901234A19000", "< 0102039000"]
        let report = EMoneyWallet.report(nil, log: log, tag: "iso7816 0000000000000001")
        XCTAssertTrue(report.contains("> 00A40400080000000000000001"))
        XCTAssertTrue(report.contains("tag: iso7816 0000000000000001"))
        XCTAssertFalse(report.contains("345678901234"))
        XCTAssertTrue(report.contains("< 701234••••••1234A19000"))
        XCTAssertTrue(report.contains("< 0102039000"), "short answers stay as they were")
        XCTAssertTrue(report.contains("card: not recognised"))
    }

    // MARK: Words

    func testTheWordsInBothLanguages() {
        let keys = ["emoney.title", "emoney.entry_title", "emoney.entry_sub", "emoney.act_read", "emoney.idle_title",
                    "emoney.idle_body", "emoney.supported", "emoney.read_only", "emoney.unavailable",
                    "emoney.scan_alert", "emoney.scan_reading", "emoney.scan_done", "emoney.scan_partial",
                    "emoney.scan_many", "emoney.scan_lost", "emoney.scan_unknown", "emoney.scan_timeout",
                    "emoney.scan_failed", "emoney.scan_button", "emoney.scan_again", "emoney.unknown_title",
                    "emoney.unknown_body", "emoney.which", "emoney.which_new", "emoney.not_this_card",
                    "emoney.balance_unknown", "emoney.read_at", "emoney.history", "emoney.history_none",
                    "emoney.payment", "emoney.top_up", "emoney.on_card", "emoney.in_dipo", "emoney.spent",
                    "emoney.added", "emoney.matched", "emoney.no_history_spent", "emoney.no_history_added",
                    "emoney.unlogged", "emoney.unlogged_sub", "emoney.log_as", "emoney.sum_matches",
                    "emoney.log_one", "emoney.log_many", "emoney.log_gap", "emoney.match", "emoney.save",
                    "emoney.copy_report", "emoney.report_copied", "emoney.report_note"]
        for lang in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(lang) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(lang) \(key)") }
                for key in ["emoney.read_at", "emoney.sum_matches", "emoney.log_gap"] {
                    XCTAssertTrue(loc(key).contains("%@"), "\(lang) \(key)")
                }
                XCTAssertTrue(loc("emoney.log_many").contains("%d"))
            }
        }
    }
}

private extension String {
    func times(_ n: Int) -> String { String(repeating: self, count: n) }
}
