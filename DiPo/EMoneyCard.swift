import Foundation

// MARK: - E-money cards (kartu uang elektronik)
//
// Mandiri e-money, BCA Flazz, BNI TapCash, BRI Brizzi and Bank DKI's JakCard
// keep their balance on the card's own chip, not in an account: a toll gate
// or a station turnstile takes the fare off the card with no bank in between.
// So no app or notification ever tells DiPo what was spent on one. The card
// itself does: held to an iPhone, it answers a handful of read commands with
// its balance and, on most of them, its last few payments.
//
// This file is that conversation, with no CoreNFC in it, so every byte of it
// is tested against scripted card answers (EMoneyCardTests). The radio part is
// EMoneyScanner.
//
// No bank publishes these commands. The ones here are the community's: the
// byte layouts follow the open-source KUE Reader for Android
// (github.com/muhakmal/osp-kue-reader, Apache-2.0), rewritten. Because they
// are reverse-engineered, nothing a card answers is shown until it passes a
// check: a balance outside what a card may hold, a payment of zero, a date
// before these cards existed or after today, and the figure is dropped, not
// shown. A wrong balance is worse than "couldn't read the balance".
//
// Read-only. Every command below selects, reads a record or a file, or asks
// for the value. Nothing here can write, top up or take money off a card.

// MARK: One command and its answer

/// A command to the card, as ISO 7816-4 shapes it.
struct APDU: Equatable {
    var cla: UInt8
    var ins: UInt8
    var p1: UInt8
    var p2: UInt8
    var data: [UInt8] = []
    /// The answer's expected length (Le): -1 sends none, 0 asks for up to 256.
    var le: Int = -1

    /// SELECT by application id, as every reader starts.
    static func select(_ aid: [UInt8]) -> APDU {
        APDU(cla: 0x00, ins: 0xA4, p1: 0x04, p2: 0x00, data: aid, le: 0)
    }

    /// The command as bytes, for the card report and the tests.
    var bytes: [UInt8] {
        var out = [cla, ins, p1, p2]
        if !data.isEmpty { out += [UInt8(data.count)] + data }
        if le >= 0 { out.append(UInt8(le & 0xFF)) }
        return out
    }
}

/// What the card said back: its data and the two status bytes.
struct APDUResponse: Equatable {
    var data: [UInt8]
    var sw1: UInt8
    var sw2: UInt8

    /// 90 00: done.
    var ok: Bool { sw1 == 0x90 && sw2 == 0x00 }
    /// 91 00: done, from a MIFARE DESFire command wrapped in ISO 7816 (Brizzi).
    var desfireOK: Bool { sw1 == 0x91 && sw2 == 0x00 }
    /// 91 AF: done so far, more frames to come.
    var desfireMore: Bool { sw1 == 0x91 && sw2 == 0xAF }

    var bytes: [UInt8] { data + [sw1, sw2] }
}

/// Something that carries commands to a card: the NFC tag on a phone, a
/// script in the tests.
protocol APDUChannel {
    func send(_ apdu: APDU) async throws -> APDUResponse
}

// MARK: The cards

enum EMoneyIssuer: String, CaseIterable, Identifiable {
    case mandiri, flazz, tapcash, brizzi, jakcard

    var id: String { rawValue }

    /// The product's own name, as printed on the card. It is also what the
    /// wallet card keeps as its provider, so it is a name, not a word of the
    /// app's: it reads the same in both languages and is never translated.
    var name: String {
        switch self {
        case .mandiri: return "Mandiri e-money"
        case .flazz:   return "BCA Flazz"
        case .tapcash: return "BNI TapCash"
        case .brizzi:  return "BRI Brizzi"
        case .jakcard: return "JakCard"
        }
    }

    /// The bank behind it (`BankIssuer` id): its colours paint the card.
    var bankID: String {
        switch self {
        case .mandiri: return "mandiri"
        case .flazz:   return "bca"
        case .tapcash: return "bni"
        case .brizzi:  return "bri"
        case .jakcard: return "dki"
        }
    }

    /// The bank's card colours, as a card of that bank is painted.
    var gradient: (start: String, end: String) {
        let g = BankIssuer.all.first { $0.id == bankID }?.gradient
        return (g?.start ?? "#2A3330", g?.end ?? "#222827")
    }

    /// The ISO 7816 applications that hold the purse, the usual one first.
    /// Brizzi has none: it is a MIFARE DESFire card, spoken to in DESFire's
    /// own commands. These are also the ids iOS selects when the card comes
    /// near (Info.plist, written by release.yml), and a test keeps the two
    /// lists the same.
    var aids: [[UInt8]] {
        switch self {
        case .mandiri: return [[0xA0, 0x00, 0x00, 0x00, 0x18, 0x30, 0x00, 0x01],
                               [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01]]
        case .flazz:   return [[0xA0, 0x00, 0x00, 0x00, 0x18, 0x0F, 0x00, 0x00, 0x01, 0x80, 0x01]]
        case .tapcash: return [[0x11, 0x22, 0x33, 0x44, 0x55, 0x66]]
        // "1TIC.ICASH01" and two version bytes.
        case .jakcard: return [[0x31, 0x54, 0x49, 0x43, 0x2E, 0x49, 0x43, 0x41, 0x53, 0x48, 0x30, 0x31, 0x01, 0x01]]
        case .brizzi:  return []
        }
    }

    /// Every application id, as the hex Info.plist lists them.
    static var allAIDs: [String] { allCases.flatMap { $0.aids.map { EMoneyCardReader.hex($0) } } }

    /// The card iOS already opened, from the application it selected.
    static func matching(aid: String?) -> EMoneyIssuer? {
        guard let aid = aid?.uppercased() else { return nil }
        return allCases.first { $0.aids.map { EMoneyCardReader.hex($0) }.contains(aid) }
    }

    init?(walletProvider: String) {
        guard let match = Self.allCases.first(where: { $0.name == walletProvider }) else { return nil }
        self = match
    }

    /// The e-money card a wallet card stands for, if it stands for one.
    @MainActor
    static func of(_ card: BankCard) -> EMoneyIssuer? {
        card.isDigitalWallet ? EMoneyIssuer(walletProvider: card.walletProvider) : nil
    }
}

// MARK: What a card holds

/// One payment or top-up the card remembers.
struct EMoneyEntry: Equatable, Identifiable {
    enum Kind: Equatable { case payment, topUp }

    /// Its place in the card's list, newest first.
    var id: Int
    var date: Date
    /// Always positive; `kind` says which way it went.
    var amount: Double
    var kind: Kind
    /// The terminal's name, when the card keeps a readable one ("GT CIKUNIR").
    var place: String?

    var signed: Double { kind == .payment ? -amount : amount }
}

/// What one tap read.
struct EMoneyRead: Equatable {
    var issuer: EMoneyIssuer
    /// Nil when the card answered but gave no believable balance.
    var balance: Double?
    /// The 16 digits printed on the card, when the card gives them. Shown
    /// masked and used to find the card in the wallet; stored only the way
    /// every card number is (`CardNumber.stored`).
    var number: String?
    /// Newest first, believable entries only.
    var history: [EMoneyEntry] = []
    /// Each command and answer, for the card report.
    var log: [String] = []
    /// The card said what it is, but keeps its balance and its log behind
    /// the bank's key: nothing more can be read from it.
    var locked = false
}

// MARK: Reading

enum EMoneyCardReader {

    /// More than any card may hold: Bank Indonesia caps an unregistered card
    /// at Rp 2 juta and a registered one well under this.
    static let maxBalance: Double = 20_000_000
    /// How many of the card's entries are kept. Cards remember about ten.
    static let historyLimit = 10
    /// Nothing on a card is older than this.
    static let earliest = DateComponents(calendar: wib, year: 2010, month: 1, day: 1).date!

    /// Card clocks keep Jakarta time.
    static let wib: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    /// Reads whichever card is on the channel. `first` is the card iOS
    /// already recognised; the others are tried after it, so a card whose
    /// application iOS did not pick is still found. The log comes back
    /// either way: a card nobody recognised is the one a report is for.
    static func read(_ channel: APDUChannel, first: EMoneyIssuer?,
                     now: Date = .now) async -> (read: EMoneyRead?, log: [String]) {
        let order = (first.map { [$0] } ?? []) + EMoneyIssuer.allCases.filter { $0 != first }
        var log: [String] = []
        for issuer in order {
            if var hit = await read(issuer, channel, log: &log, now: now) {
                hit.log = log
                return (hit, log)
            }
        }
        return (nil, log)
    }

    static func read(_ issuer: EMoneyIssuer, _ channel: APDUChannel,
                     log: inout [String], now: Date) async -> EMoneyRead? {
        switch issuer {
        case .mandiri: return await mandiri(channel, &log, now)
        case .flazz:   return await flazz(channel, &log, now)
        case .tapcash: return await tapcash(channel, &log, now)
        case .brizzi:  return await brizzi(channel, &log, now)
        case .jakcard: return await jakcard(channel, &log, now)
        }
    }

    // MARK: Mandiri e-money

    static func mandiri(_ ch: APDUChannel, _ log: inout [String], _ now: Date) async -> EMoneyRead? {
        guard await selectAny(EMoneyIssuer.mandiri.aids, ch, &log) else { return nil }
        var read = EMoneyRead(issuer: .mandiri)

        // Record 1 holds the balance at bytes 12–15, big-endian; older cards
        // answer a direct balance read instead, little-endian.
        if let r = await send(APDU(cla: 0x00, ins: 0xB2, p1: 0x01, p2: 0x04, le: 0), ch, &log),
           r.ok, r.data.count >= 16 {
            read.balance = plausibleBalance(Double(int(r.data[12...15])))
        }
        if read.balance == nil,
           let r = await send(APDU(cla: 0x00, ins: 0xB5, p1: 0x00, p2: 0x00, le: 0x0A), ch, &log),
           r.ok, r.data.count >= 4 {
            read.balance = plausibleBalance(Double(int(r.data[0...3].reversed())))
        }

        // The card's details start with its number, eight bytes of BCD. A
        // Mandiri e-money number starts 6032; anything else is not trusted.
        if let r = await send(APDU(cla: 0x00, ins: 0xB3, p1: 0x00, p2: 0x00, le: 0x3F), ch, &log),
           r.ok, r.data.count >= 8, let digits = bcd(r.data[0..<8]), digits.hasPrefix("6032") {
            read.number = digits
        }

        // The log: 24-byte records, read one at a time until one comes back
        // empty. Date DDMMYY and time HHMMSS in BCD, the terminal's id in
        // ASCII, the kind ("0100" is a top-up), the amount little-endian.
        var entries: [EMoneyEntry] = []
        for i in 0..<32 {
            guard let r = await send(APDU(cla: 0x00, ins: 0xD1, p1: UInt8(i), p2: 0x00, le: 0), ch, &log),
                  r.ok, !r.data.isEmpty, r.data.contains(where: { $0 != 0 }), r.data.count % 24 == 0 else { break }
            for start in stride(from: 0, to: r.data.count, by: 24) {
                let rec = Array(r.data[start..<(start + 24)])
                guard let date = bcdDate(day: rec[0], month: rec[1], year: rec[2],
                                         hour: rec[3], minute: rec[4], second: rec[5]) else { continue }
                let kind: EMoneyEntry.Kind = (rec[14] == 0x01 && rec[15] == 0x00) ? .topUp : .payment
                entries.append(EMoneyEntry(id: 0, date: date, amount: Double(int(rec[16...19].reversed())),
                                           kind: kind, place: ascii(rec[7...13])))
            }
            if entries.count >= historyLimit { break }
        }
        read.history = believable(entries, now: now)
        return read
    }

    // MARK: BCA Flazz (the newer cards)

    static func flazz(_ ch: APDUChannel, _ log: inout [String], _ now: Date) async -> EMoneyRead? {
        guard await selectAny(EMoneyIssuer.flazz.aids, ch, &log) else { return nil }
        var read = EMoneyRead(issuer: .flazz)
        // Open the purse file, read its header, then ask for the value: the
        // balance is the three bytes after the first, big-endian.
        guard let file = await send(APDU(cla: 0x00, ins: 0xA4, p1: 0x01, p2: 0x00, data: [0x02, 0x00]), ch, &log),
              file.ok,
              let header = await send(APDU(cla: 0x00, ins: 0xB0, p1: 0x81, p2: 0x00, le: 0x8E), ch, &log),
              header.ok else { return read }
        if let r = await send(APDU(cla: 0x80, ins: 0x32, p1: 0x00, p2: 0x03, data: [0, 0, 0, 0]), ch, &log),
           r.data.count >= 4 {
            read.balance = plausibleBalance(Double(int(r.data[1...3])))
        }

        // The log: 60-byte records in two files. Kind 0x0400 is a payment;
        // the amount is three bytes at 6, the time Unix seconds at 38, the
        // terminal's name eight bytes at 30.
        var entries: [EMoneyEntry] = []
        for sfi: UInt8 in [0x84, 0x85] {
            for i in 0..<16 {
                guard let r = await send(APDU(cla: 0x00, ins: 0xB0, p1: sfi, p2: UInt8(i * 15), le: 0x3C), ch, &log),
                      r.ok, r.data.count >= 60 else { break }
                let rec = r.data
                let kind: EMoneyEntry.Kind = (rec[0] == 0x04 && rec[1] == 0x00) ? .payment : .topUp
                let seconds = TimeInterval(UInt32(int(rec[38...41])))
                entries.append(EMoneyEntry(id: 0, date: Date(timeIntervalSince1970: seconds),
                                           amount: Double(int(rec[6...8])), kind: kind, place: ascii(rec[30...37])))
            }
        }
        read.history = believable(entries, now: now)
        return read
    }

    // MARK: BNI TapCash

    /// TapCash counts its clock in seconds from the start of 1995, Jakarta time.
    static let tapcashEpoch = DateComponents(calendar: wib, year: 1995, month: 1, day: 1).date!

    static func tapcash(_ ch: APDUChannel, _ log: inout [String], _ now: Date) async -> EMoneyRead? {
        guard await selectAny(EMoneyIssuer.tapcash.aids, ch, &log) else { return nil }
        var read = EMoneyRead(issuer: .tapcash)
        if let r = await send(APDU(cla: 0x90, ins: 0x32, p1: 0x03, p2: 0x00, le: 0), ch, &log),
           r.ok, r.data.count >= 5 {
            read.balance = plausibleBalance(Double(int(r.data[2...4])))
        }
        // Ten 16-byte records: the kind (03 or 04 is a top-up), the amount
        // in three bytes, then the time.
        var entries: [EMoneyEntry] = []
        for i in 1...historyLimit {
            guard let r = await send(APDU(cla: 0x90, ins: 0x32, p1: 0x01, p2: 0x00, data: [UInt8(i)], le: 0), ch, &log),
                  r.ok, r.data.count >= 8 else { break }
            let rec = r.data
            let kind: EMoneyEntry.Kind = (rec[0] == 0x03 || rec[0] == 0x04) ? .topUp : .payment
            let date = tapcashEpoch.addingTimeInterval(TimeInterval(UInt32(int(rec[4...7]))))
            entries.append(EMoneyEntry(id: 0, date: date, amount: Double(int(rec[1...3])), kind: kind))
        }
        read.history = believable(entries, now: now)
        return read
    }

    // MARK: BRI Brizzi (MIFARE DESFire)
    //
    // Brizzi is a MIFARE DESFire card, spoken to in DESFire's own commands
    // wrapped in ISO 7816 (CLA 90). Its applications are 000001 (some cards
    // carry it as 000016) and 000002/000003. The balance is a value file,
    // but not every card lets it be read without BRI's key: a card from a
    // report answered GetValue with 91 9D (permission denied). Such a card
    // still gives its log, and each entry carries the balance it left, so
    // the newest entry says what is on the card. The layout and the order
    // of the applications follow the open-source tapMoney reader
    // (github.com/machfudn/tapMoney), rewritten. Nothing here authenticates,
    // and nothing ever will: the key is BRI's. A card that keeps its log
    // locked as well (91 AE in every application, from a second report)
    // gives only its name and number, and the sheet says it is locked.

    /// Its applications, as DESFire sends an AID: three bytes, low first.
    static let brizziApps: [[UInt8]] = [[0x01, 0x00, 0x00], [0x16, 0x00, 0x00]]
    /// Where the log may live, after the application already selected.
    static let brizziLogApps: [[UInt8]] = [[0x02, 0x00, 0x00], [0x03, 0x00, 0x00]]
    static let brizziFiles: [UInt8] = [0x00, 0x01, 0x02, 0x03]
    static let brizziLogFiles: [UInt8] = [0x01, 0x00, 0x02, 0x03]

    static func desfireSelect(_ aid: [UInt8], _ ch: APDUChannel, _ log: inout [String]) async -> Bool {
        guard let r = await send(APDU(cla: 0x90, ins: 0x5A, p1: 0, p2: 0, data: aid, le: 0), ch, &log) else {
            return false
        }
        return r.desfireOK || r.ok
    }

    static func brizzi(_ ch: APDUChannel, _ log: inout [String], _ now: Date) async -> EMoneyRead? {
        var base: [UInt8]?
        for aid in brizziApps {
            if await desfireSelect(aid, ch, &log) {
                base = aid
                break
            }
        }
        guard let base else { return nil }
        var read = EMoneyRead(issuer: .brizzi)

        // The number: data file 0, "BRI" and then the 16 digits at bytes 3
        // to 10. The file is free to read, so it says what the card is even
        // when everything else on it is locked.
        var saysBRI = false
        if let r = await send(APDU(cla: 0x90, ins: 0xBD, p1: 0, p2: 0,
                                   data: [0x00, 0, 0, 0, 0x17, 0, 0], le: 0), ch, &log),
           r.desfireOK {
            saysBRI = r.data.starts(with: brizziMark)
            if r.data.count >= 11 { read.number = brizziNumber(Array(r.data[3...10])) }
        }

        // Each application in turn, the one already selected first: the
        // balance from a value file the card lets be read without a key, and
        // the log. Cards differ in which application holds which, so a card
        // whose 000001 refuses is still asked in 000002 and 000003.
        var raw: [UInt8] = []
        apps: for (n, aid) in ([base] + brizziLogApps).enumerated() {
            if n > 0 {
                let selected = await desfireSelect(aid, ch, &log)
                if !selected { continue apps }
            }
            if read.balance == nil {
                read.balance = await desfireBalance(ch, &log)
            }
            if raw.isEmpty {
                for file in brizziLogFiles {
                    let bytes = await desfireRecords(file, ch, &log)
                    if !bytes.isEmpty, !brizziRecords(bytes, now: now).isEmpty {
                        raw = bytes
                        break
                    }
                }
            }
            if read.balance != nil && !raw.isEmpty { break apps }
        }
        let records = brizziRecords(raw, now: now)
        read.history = believable(records.map(\.entry), now: now)
        if read.balance == nil { read.balance = brizziBalance(records) }

        // Claimed as a Brizzi only when it said something a Brizzi says: an
        // office or campus DESFire card can carry an application 000001 too.
        // One that names itself but locks the rest is still a Brizzi, and
        // the sheet says it is locked rather than that it is unknown.
        if read.balance == nil && read.history.isEmpty {
            guard saysBRI || read.number != nil else { return nil }
            read.locked = true
        }
        return read
    }

    /// "BRI", at the start of a Brizzi's data file 0.
    static let brizziMark: [UInt8] = [0x42, 0x52, 0x49]

    /// The balance from the selected application's value files, asked with
    /// GetValue and no key: a file that needs one answers 91 9D or 91 AE and
    /// is passed over.
    static func desfireBalance(_ ch: APDUChannel, _ log: inout [String]) async -> Double? {
        for file in brizziFiles {
            guard let r = await send(APDU(cla: 0x90, ins: 0x6C, p1: 0, p2: 0, data: [file], le: 0), ch, &log)
            else { return nil }
            if r.desfireOK, r.data.count >= 4,
               let v = plausibleBalance(Double(int(r.data[0...3].reversed()))) {
                return v
            }
        }
        return nil
    }

    /// Every record of a file, in as many frames as the card sends.
    static func desfireRecords(_ file: UInt8, _ ch: APDUChannel, _ log: inout [String]) async -> [UInt8] {
        var raw: [UInt8] = []
        var frame = await send(APDU(cla: 0x90, ins: 0xBB, p1: 0, p2: 0, data: [file, 0, 0, 0, 0, 0, 0], le: 0),
                               ch, &log)
        var frames = 0
        while let f = frame, f.desfireOK || f.desfireMore, frames < 32 {
            raw += f.data
            frames += 1
            guard f.desfireMore else { break }
            frame = await send(APDU(cla: 0x90, ins: 0xAF, p1: 0, p2: 0, le: 0), ch, &log)
        }
        return raw
    }

    /// The card's 16 digits, kept only when they read as a Brizzi number.
    static func brizziNumber(_ bytes: [UInt8]) -> String? {
        guard let digits = bcd(bytes), digits.count == 16,
              digits.hasPrefix("6013") || digits.hasPrefix("5221") else { return nil }
        return digits
    }

    struct BrizziRecord: Equatable {
        var entry: EMoneyEntry
        /// What the card held after it, when the record keeps that.
        var balanceAfter: Double?
    }

    /// The log's 32-byte records. Byte 22 is the kind (EC, ED or 02 is a
    /// top-up), 23–25 the amount and 26–29 the balance after it, both low
    /// byte first. Bytes 16–21 are the date and the time, but cards differ in
    /// which comes first and whether the digits are BCD or plain bytes, so
    /// all four readings are tried and the one that dates most entries,
    /// most recently, is kept.
    static func brizziRecords(_ raw: [UInt8], now: Date) -> [BrizziRecord] {
        guard raw.count >= 32, raw.count % 32 == 0 else { return [] }
        let recs = stride(from: 0, to: raw.count, by: 32).map { Array(raw[$0..<($0 + 32)]) }
        let latest = now.addingTimeInterval(86_400)

        typealias Reading = ([UInt8]) -> Date?
        let readings: [Reading] = [
            { r in bcdDate(day: r[16], month: r[17], year: r[18], hour: r[19], minute: r[20], second: r[21]) },
            { r in plainDate(day: r[16], month: r[17], year: r[18], hour: r[19], minute: r[20], second: r[21]) },
            { r in plainDate(day: r[19], month: r[20], year: r[21], hour: r[16], minute: r[17], second: r[18]) },
            { r in bcdDate(day: r[19], month: r[20], year: r[21], hour: r[16], minute: r[17], second: r[18]) },
        ]
        var best: [Date?] = []
        var bestScore = (count: 0, newest: Date.distantPast)
        for reading in readings {
            let dates = recs.map { r -> Date? in
                guard let d = reading(r), d >= earliest, d <= latest else { return nil }
                return d
            }
            let valid = dates.compactMap { $0 }
            let score = (count: valid.count, newest: valid.max() ?? .distantPast)
            if score.count > bestScore.count
                || (score.count == bestScore.count && score.count > 0 && score.newest > bestScore.newest) {
                best = dates
                bestScore = score
            }
        }
        guard bestScore.count > 0 else { return [] }

        var out: [BrizziRecord] = []
        for (r, date) in zip(recs, best) {
            guard let date else { continue }
            let amount = Double(int(r[23...25].reversed()))
            guard amount >= 1 else { continue }
            let kind: EMoneyEntry.Kind = [0xEC, 0xED, 0x02].contains(r[22]) ? .topUp : .payment
            let after = plausibleBalance(Double(int(r[26...29].reversed())))
                ?? plausibleBalance(Double(int(r[26...28].reversed())))
            out.append(BrizziRecord(entry: EMoneyEntry(id: 0, date: date, amount: amount, kind: kind),
                                    balanceAfter: after))
        }
        return out.sorted { $0.entry.date > $1.entry.date }
    }

    /// What the newest entry left on the card. Not believed when every entry
    /// says zero (a card that keeps no balance in its log), nor when the
    /// entries contradict each other: each one should be the one before it,
    /// less a payment or plus a top-up.
    static func brizziBalance(_ records: [BrizziRecord]) -> Double? {
        let withBalance = records.filter { $0.balanceAfter != nil }
        guard let newest = withBalance.first?.balanceAfter,
              withBalance.contains(where: { ($0.balanceAfter ?? 0) >= 1 }) else { return nil }
        if withBalance.count >= 2 {
            let agree = zip(withBalance, withBalance.dropFirst()).contains { newer, older in
                abs((older.balanceAfter ?? 0) + newer.entry.signed - (newer.balanceAfter ?? 0)) < 1
            }
            guard agree else { return nil }
        }
        return newest
    }

    // MARK: JakCard

    static func jakcard(_ ch: APDUChannel, _ log: inout [String], _ now: Date) async -> EMoneyRead? {
        guard await selectAny(EMoneyIssuer.jakcard.aids, ch, &log) else { return nil }
        var read = EMoneyRead(issuer: .jakcard)
        if let r = await send(APDU(cla: 0x90, ins: 0x4C, p1: 0, p2: 0, le: 0x04), ch, &log),
           r.ok, r.data.count >= 4 {
            read.balance = plausibleBalance(Double(int(r.data[0...3])))
        }
        return read
    }

    // MARK: Checks

    static func plausibleBalance(_ v: Double) -> Double? {
        v >= 0 && v <= maxBalance ? v : nil
    }

    /// Only entries a card could really hold, newest first, at most ten.
    /// The same entry read twice (two log files overlap) is kept once.
    static func believable(_ entries: [EMoneyEntry], now: Date) -> [EMoneyEntry] {
        let latest = now.addingTimeInterval(86_400)
        var seen = Set<String>()
        let kept = entries
            .filter { $0.amount >= 1 && $0.amount <= maxBalance && $0.date >= earliest && $0.date <= latest }
            .sorted { $0.date > $1.date }
            .filter { seen.insert("\($0.date.timeIntervalSince1970)|\($0.amount)|\($0.kind)").inserted }
            .prefix(historyLimit)
        return kept.enumerated().map { i, e in var e = e; e.id = i; return e }
    }

    // MARK: Bytes

    static func selectAny(_ aids: [[UInt8]], _ ch: APDUChannel, _ log: inout [String]) async -> Bool {
        for aid in aids {
            if let r = await send(.select(aid), ch, &log), r.ok { return true }
        }
        return false
    }

    /// Sends one command and writes both sides into the log. A command the
    /// card could not take (it moved away, the session ended) is nil.
    static func send(_ apdu: APDU, _ ch: APDUChannel, _ log: inout [String]) async -> APDUResponse? {
        log.append("> " + hex(apdu.bytes))
        do {
            let r = try await ch.send(apdu)
            log.append("< " + hex(r.bytes))
            return r
        } catch {
            log.append("< (no answer)")
            return nil
        }
    }

    /// Upper-case hex, no spaces.
    static func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        bytes.map { String(format: "%02X", $0) }.joined()
    }

    /// Big-endian unsigned value of up to four bytes.
    static func int<S: Sequence>(_ bytes: S) -> Int where S.Element == UInt8 {
        bytes.reduce(0) { $0 << 8 | Int($1) }
    }

    /// Two decimal digits a byte, or nil if any half is not a digit.
    static func bcd<S: Sequence>(_ bytes: S) -> String? where S.Element == UInt8 {
        var out = ""
        for b in bytes {
            let hi = b >> 4, lo = b & 0x0F
            guard hi <= 9, lo <= 9 else { return nil }
            out += "\(hi)\(lo)"
        }
        return out
    }

    static func bcdDate(day: UInt8, month: UInt8, year: UInt8,
                        hour: UInt8, minute: UInt8, second: UInt8) -> Date? {
        guard let d = bcd([day]).flatMap(Int.init), let m = bcd([month]).flatMap(Int.init),
              let y = bcd([year]).flatMap(Int.init), let h = bcd([hour]).flatMap(Int.init),
              let mi = bcd([minute]).flatMap(Int.init), let s = bcd([second]).flatMap(Int.init) else { return nil }
        return date(d, m, 2000 + y, h, mi, s)
    }

    static func plainDate(day: UInt8, month: UInt8, year: UInt8,
                          hour: UInt8, minute: UInt8, second: UInt8) -> Date? {
        date(Int(day), Int(month), 2000 + Int(year), Int(hour), Int(minute), Int(second))
    }

    /// A Jakarta wall-clock time, or nil if it is not a real one.
    static func date(_ d: Int, _ m: Int, _ y: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date? {
        guard (1...12).contains(m), (1...31).contains(d), (0...23).contains(h),
              (0...59).contains(mi), (0...59).contains(s) else { return nil }
        let c = DateComponents(year: y, month: m, day: d, hour: h, minute: mi, second: s)
        guard let date = wib.date(from: c), wib.component(.day, from: date) == d else { return nil }
        return date
    }

    /// The printable part of a terminal's name; nil when too little of it is.
    static func ascii<S: Sequence>(_ bytes: S) -> String? where S.Element == UInt8 {
        let text = String(bytes.filter { (0x20...0x7E).contains($0) }.map { Character(UnicodeScalar($0)) })
            .trimmingCharacters(in: .whitespaces)
        return text.filter(\.isLetter).count >= 3 ? text : nil
    }
}


// MARK: The card in the wallet

enum EMoneyWallet {

    /// The number as the card sheet shows it: the first six and last four,
    /// the way DiPo keeps every card number.
    static func masked(_ number: String) -> String {
        let kept = CardNumber.stored(number)
        return stride(from: 0, to: kept.count, by: 4).map { i -> String in
            let a = kept.index(kept.startIndex, offsetBy: i)
            let b = kept.index(a, offsetBy: 4, limitedBy: kept.endIndex) ?? kept.endIndex
            return String(kept[a..<b])
        }.joined(separator: " ")
    }

    /// The wallet cards this read could be. One whose number matches is
    /// the card; without a number, every saved card of that kind might be.
    @MainActor
    static func candidates(for read: EMoneyRead, in cards: [BankCard]) -> [BankCard] {
        let same = cards.filter { EMoneyIssuer.of($0) == read.issuer }
        if let number = read.number {
            let kept = CardNumber.stored(number)
            if let hit = same.first(where: { $0.cardNumber == kept }) { return [hit] }
            // A card saved with its number is a different card; one saved
            // without one may still be this one.
            return same.filter { $0.cardNumber.filter(\.isNumber).count < 10 }
        }
        return same
    }

    /// Payments on the card that DiPo has no record of: none of the card's
    /// own transactions has the same amount within a day of it. Top-ups are
    /// left out: one is money moved from another account, and logging it
    /// here alone would count it as income.
    @MainActor
    static func unlogged(_ history: [EMoneyEntry], in transactions: [TxRecord]) -> [EMoneyEntry] {
        history.filter { e in
            e.kind == .payment && !transactions.contains { t in
                abs(abs(t.amount) - e.amount) < 0.5 && t.amount < 0
                    && abs(t.date.timeIntervalSince(e.date)) < 36 * 3600
            }
        }
    }

    /// Which unlogged payments to tick at the start: the newest ones that
    /// add up exactly to what the balances say was spent. If none do, none
    /// are ticked and the person picks.
    static func preselected(_ unlogged: [EMoneyEntry], difference: Double) -> Set<Int> {
        guard difference < -0.5 else { return [] }
        var sum = 0.0
        var ids = Set<Int>()
        for e in unlogged {
            sum += e.amount
            ids.insert(e.id)
            if abs(sum + difference) < 0.5 { return ids }
            if sum > -difference { break }
        }
        return []
    }

    /// A transaction for a payment read off the card, in the card's category
    /// of choice. Named after the terminal when the card keeps its name,
    /// otherwise after the card; never words of the app, which would freeze
    /// one language into the record.
    @MainActor
    static func transaction(for entry: EMoneyEntry, issuer: EMoneyIssuer,
                            category: TxCategory, currency: String) -> TxRecord {
        let name = entry.place ?? issuer.name
        return TxRecord(name: name, date: entry.date, amount: -entry.amount,
                        type: "tx.type.purchase", icon: String(name.prefix(2).uppercased()),
                        iconBgHex: category.iconBg, category: category, currency: currency)
    }

    /// One transaction for spending the card's history cannot account for.
    @MainActor
    static func difference(_ amount: Double, issuer: EMoneyIssuer, category: TxCategory,
                           currency: String, now: Date = .now) -> TxRecord {
        TxRecord(name: issuer.name, date: now, amount: -abs(amount),
                 type: "tx.type.purchase", icon: String(issuer.name.prefix(2).uppercased()),
                 iconBgHex: category.iconBg, category: category, currency: currency)
    }

    /// A new wallet card for a card read for the first time. Its opening
    /// balance is the card's balance, so nothing is logged as income.
    @MainActor
    static func newCard(from read: EMoneyRead, sortOrder: Int) -> BankCard {
        let g = read.issuer.gradient
        let card = BankCard(holderName: read.issuer.name,
                            cardNumber: read.number.map(CardNumber.stored) ?? read.issuer.name,
                            balance: read.balance ?? 0, expireDate: "Digital",
                            gradientStart: g.start, gradientEnd: g.end, sortOrder: sortOrder,
                            currency: "IDR", isDigitalWallet: true, walletProvider: read.issuer.name)
        card.issuerID = read.issuer.bankID
        return card
    }

    /// The card report: what the card answered, for when a card is not
    /// read right. The number's middle digits are taken out of it.
    static func report(_ read: EMoneyRead?, log: [String], tag: String) -> String {
        var lines = ["DiPo e-money report", "tag: \(tag)"]
        if let read {
            lines.append("card: \(read.issuer.rawValue)")
            lines.append("balance: \(read.balance.map { String(Int($0)) } ?? "unknown")")
            lines.append("history: \(read.history.count)")
            if read.locked { lines.append("locked: yes") }
        } else {
            lines.append("card: not recognised")
        }
        // The report is offered when a card isn't recognised, so DiPo can't
        // know which bytes are its number. A number in BCD reads as a run of
        // digits, so every long run in what the card answered loses its
        // middle. DiPo's own commands ("> ") hold nothing of the person's.
        let body = log.map { $0.hasPrefix("< ") ? hidingLongNumbers($0) : $0 }
        return (lines + body).joined(separator: "\n")
    }

    /// Hides the middle of every run of 12 or more digits, keeping the first
    /// 6 and last 4 as a stored card number does.
    static func hidingLongNumbers(_ text: String) -> String {
        var out = ""
        var run = ""
        func flush() {
            if run.count >= 12 {
                out += String(run.prefix(6))
                out += String(repeating: "•", count: run.count - 10)
                out += String(run.suffix(4))
            } else {
                out += run
            }
            run = ""
        }
        for ch in text {
            if ch.isASCII && ch.isNumber {
                run.append(ch)
            } else {
                flush()
                out.append(ch)
            }
        }
        flush()
        return out
    }
}
