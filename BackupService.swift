// BackupService.swift
// User-facing data export/import for device migration & disaster recovery.
//
// Why this exists: the app stores all financial data locally in SwiftData
// (cards, transactions, debts, goals, salary schedules). When a user changes
// device or accidentally wipes their phone, that data is gone — there's no
// server-side mirror because the privacy model is "your data stays on your
// device". This service lets the user dump everything to a JSON file they
// can save anywhere (iCloud Drive, email to themselves, AirDrop) and restore
// from later.
//
// Design:
//   - Pure Codable DTOs that mirror each @Model class. We can't make
//     @Model itself Codable (PersistentModel constraints clash with
//     synthesized Codable), so we hand-translate each row.
//   - JSON has a `version` field. Future schema changes bump the version and
//     migrate on read. Any payload from a higher version than we know about
//     is rejected with a friendly error rather than silently corrupting data.
//   - Import is REPLACE not MERGE. Merging would need conflict resolution per
//     row (same UUID, different fields) and the UX cost outweighs the benefit
//     for a personal-use app. The UI warns the user explicitly.
//   - SmartBudget toggle + ratios are stored in UserDefaults, not SwiftData,
//     so we capture them under a separate key and restore on import.

import Foundation
import SwiftData

// MARK: - Versioned Envelope

/// Top-level container written to / read from JSON.
struct BackupPayload: Codable {
    /// Bumped when the schema changes. Importer rejects unknown future
    /// versions to avoid silently dropping fields.
    static let currentVersion = 1
    /// Magic identifier so we validate by content, not filename. Any JSON
    /// missing this exact value is rejected as "not a DiPo backup".
    static let currentFormat = "DiPoBackup"

    /// Optional so legacy backups (exported before this field existed)
    /// still decode. New exports always set it to `currentFormat`; the
    /// importer rejects any payload whose format isn't exactly that value.
    var format: String? = BackupPayload.currentFormat
    let version: Int
    let exportedAt: Date
    let appVersion: String
    /// Owner of this backup. Set at export time from the current session.
    /// Importer rejects backups whose `userID` doesn't match the logged-in
    /// user — prevents user A's data leaking into user B's device.
    /// Optional for backward compat with backups exported before this field
    /// existed (those are treated as legacy and allowed through).
    var userID: String? = nil

    let cards:        [BackupCard]
    let transactions: [BackupTransaction]
    let salaries:     [BackupSalary]
    let debts:        [BackupDebt]
    let goals:        [BackupGoal]
    let cardBudgets:  [BackupCardBudget]
    let smartBudget:  BackupSmartBudgetSettings
    /// Optional so backups exported before recurring expenses existed still
    /// decode (nil → treated as empty on import).
    var recurrings:   [BackupRecurring]? = nil
    /// Optional for the same reason — added when cycle intents shipped.
    var cycleIntents: [BackupCycleIntent]? = nil
    /// Days the user confirmed as spend-free. Optional like the two above, and
    /// worth carrying: without them a restore turns every confirmed quiet day
    /// back into a day nobody accounted for.
    var dayCheckIns:  [BackupDayCheckIn]? = nil
    /// Three that were in the schema but never in the file. A backup that is
    /// missing a feature is worse than one that fails, because it looks like it
    /// worked: the portfolio, the money lent out and the card instalments were
    /// all simply absent on a new phone.
    var investments:  [BackupHolding]? = nil
    var receivables:  [BackupReceivable]? = nil
    var installments: [BackupInstallment]? = nil
    /// The review queue. Optional like the rest, and worth carrying: these are
    /// transactions the user has not decided on yet, and a restore that drops
    /// them silently throws away decisions still to be made.
    var pending:      [BackupPending]? = nil
    /// House, land, vehicles, electronics (schema V2). Optional so older
    /// backups still decode, and an older build reading a newer file simply
    /// ignores the key.
    var assets:       [BackupAsset]? = nil
    /// Wants held before buying, and what was decided about them (schema
    /// V4). Optional like the rest: older backups decode with none.
    var heldWants:    [BackupHeldWant]? = nil
}

// MARK: - DTOs (mirror SwiftData @Model classes 1:1)

struct BackupCard: Codable {
    let id: UUID
    let holderName: String
    let cardNumber: String
    let balance: Double
    let expireDate: String
    let gradientStart: String
    let gradientEnd: String
    let sortOrder: Int
    let currency: String
    let isDigitalWallet: Bool
    let walletProvider: String
    let phoneNumber: String
    let isHidden: Bool
    // Credit-card fields — optional so backups made before the feature decode.
    var issuerID: String? = nil
    var isCreditCard: Bool? = nil
    var creditLimit: Double? = nil
    var openingOwed: Double? = nil
    var creditSince: Date? = nil
}

struct BackupTransaction: Codable {
    let id: UUID
    /// Foreign key to `BackupCard.id`. Required for re-attaching the tx to its
    /// card on import — without it we'd lose the parent relationship that
    /// SwiftData's `@Relationship(deleteRule: .cascade)` normally maintains.
    let cardID: UUID
    let name: String
    let date: Date
    let amount: Double
    let type: String
    let icon: String
    let iconBgHex: String
    let categoryRaw: String
    let currency: String
    let notes: String
    let linkedDebtID: String
    let linkedGoalID: String
    let subtype: String
    /// FX provenance for rows the recurring engine converted at charge time.
    /// Zero/empty for every row written before multi-currency recurring, and
    /// for same-currency rows — which is why they decode with defaults below.
    let fxOriginalAmount: Double
    let fxOriginalCurrency: String
    let fxRate: Double
    /// User's correction to the engine's irregular-expense call. nil = auto.
    let oneOffOverride: Bool?
    /// The Receivable a loan or a repayment belongs to. Missing before
    /// 2026-10, when backups dropped it: a restored repayment then no longer
    /// counted against its loan, and the money lent read as never repaid.
    let linkedReceivableID: String

    private enum CodingKeys: String, CodingKey {
        case id, cardID, name, date, amount, type, icon, iconBgHex,
             categoryRaw, currency, notes, linkedDebtID, linkedGoalID, subtype,
             fxOriginalAmount, fxOriginalCurrency, fxRate, oneOffOverride, linkedReceivableID
    }

    /// Custom decoder so older backups (exported before `subtype` existed)
    /// don't fail with keyNotFound. Synthesized Codable doesn't honor
    /// Swift property defaults — it calls `decode` not `decodeIfPresent` —
    /// so the fallback must be explicit here.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id           = try c.decode(UUID.self,   forKey: .id)
        cardID       = try c.decode(UUID.self,   forKey: .cardID)
        name         = try c.decode(String.self, forKey: .name)
        date         = try c.decode(Date.self,   forKey: .date)
        amount       = try c.decode(Double.self, forKey: .amount)
        type         = try c.decode(String.self, forKey: .type)
        icon         = try c.decode(String.self, forKey: .icon)
        iconBgHex    = try c.decode(String.self, forKey: .iconBgHex)
        categoryRaw  = try c.decode(String.self, forKey: .categoryRaw)
        currency     = try c.decode(String.self, forKey: .currency)
        notes        = try c.decode(String.self, forKey: .notes)
        linkedDebtID = try c.decode(String.self, forKey: .linkedDebtID)
        linkedGoalID = try c.decodeIfPresent(String.self, forKey: .linkedGoalID) ?? ""
        subtype      = try c.decodeIfPresent(String.self, forKey: .subtype) ?? "normal"
        fxOriginalAmount   = try c.decodeIfPresent(Double.self, forKey: .fxOriginalAmount) ?? 0
        fxOriginalCurrency = try c.decodeIfPresent(String.self, forKey: .fxOriginalCurrency) ?? ""
        fxRate             = try c.decodeIfPresent(Double.self, forKey: .fxRate) ?? 0
        oneOffOverride     = try c.decodeIfPresent(Bool.self,   forKey: .oneOffOverride)
        linkedReceivableID = try c.decodeIfPresent(String.self, forKey: .linkedReceivableID) ?? ""
    }

    init(id: UUID, cardID: UUID, name: String, date: Date, amount: Double,
         type: String, icon: String, iconBgHex: String, categoryRaw: String,
         currency: String, notes: String, linkedDebtID: String,
         linkedGoalID: String = "",
         subtype: String = "normal",
         fxOriginalAmount: Double = 0,
         fxOriginalCurrency: String = "",
         fxRate: Double = 0,
         oneOffOverride: Bool? = nil,
         linkedReceivableID: String = "") {
        self.id = id
        self.cardID = cardID
        self.name = name
        self.date = date
        self.amount = amount
        self.type = type
        self.icon = icon
        self.iconBgHex = iconBgHex
        self.categoryRaw = categoryRaw
        self.currency = currency
        self.notes = notes
        self.linkedDebtID = linkedDebtID
        self.linkedGoalID = linkedGoalID
        self.subtype = subtype
        self.fxOriginalAmount = fxOriginalAmount
        self.fxOriginalCurrency = fxOriginalCurrency
        self.fxRate = fxRate
        self.oneOffOverride = oneOffOverride
        self.linkedReceivableID = linkedReceivableID
    }
}

struct BackupSalary: Codable {
    let id: UUID
    let label: String
    let amount: Double
    let dayOfMonth: Int
    let currency: String
    let isActive: Bool
    let cardID: UUID?
    let createdAt: Date
    let lastCreditedMonth: Int
    let lastCreditedYear: Int
    let isPinned: Bool
}

struct BackupRecurring: Codable {
    let id: UUID
    let label: String
    let amount: Double
    let dayOfMonth: Int
    let currency: String
    let categoryRaw: String
    let isActive: Bool
    let cardID: UUID?
    let createdAt: Date
    let lastChargedMonth: Int
    let lastChargedYear: Int
    let autoRecord: Bool
    /// The holding the plan buys (schema V6). Absent in older backups, which
    /// read as an ordinary bill.
    var holdingID: UUID? = nil
}

struct BackupDebt: Codable {
    let id: UUID
    let name: String
    let type: String
    let totalAmount: Double
    let currentBalance: Double
    let minimumPayment: Double
    let annualInterestRate: Double
    let dueDayOfMonth: Int
    let currency: String
    let isActive: Bool
    let createdAt: Date
    let notes: String
    let hasBeenTracked: Bool
    /// Absent in backups made before debts could be closed by hand. Decoding it
    /// as optional keeps those restorable; nil means "was never closed".
    var manuallyClosed: Bool? = nil
}

struct BackupGoal: Codable {
    let id: UUID
    let name: String
    let emoji: String
    let targetAmount: Double
    let savedAmount: Double
    let currency: String
    let targetDate: Date?
    let priority: Int
    let isCompleted: Bool
    let createdAt: Date
    let notes: String
    let monthlyContribution: Double
    let isPinned: Bool
}

/// A deliberate choice the user declared for a pay cycle. Optional in the
/// envelope so older backups (and older app versions reading a new backup)
/// keep working.
struct BackupCycleIntent: Codable {
    let kindRaw: String
    let cycleKey: String
    let note: String
    let isRecurring: Bool
    let createdAt: Date
}

/// A holding carries its own lots: they are its history, and half a portfolio
/// restored is worse than none.
struct BackupHolding: Codable {
    let id: String
    let typeRaw: String
    let name: String
    let symbol: String
    let currency: String
    let createdAt: Date
    let lastPrice: Double
    let prevClose: Double
    let priceUpdatedAt: Date?
    let manualPrice: Bool
    let priceHistory: [Double]
    let sortOrder: Int
    let lots: [BackupLot]
    /// The savings goal the holding is kept for. Optional: backups from
    /// before goals could be kept in investments have none.
    var goalID: UUID? = nil
}

struct BackupLot: Codable {
    let id: String
    let date: Date
    let kindRaw: String
    let units: Double
    let pricePerUnit: Double
    let fee: Double
    let cashAmount: Double
    let note: String
    let linkedCardTxID: String
}

struct BackupReceivable: Codable {
    let id: String
    let personName: String
    let amount: Double
    let currency: String
    let lentAt: Date
    let dueDate: Date?
    let notes: String
    let isSettled: Bool
    let createdAt: Date
}

struct BackupInstallment: Codable {
    let id: String
    let cardID: String
    let merchant: String
    let totalAmount: Double
    let tenorMonths: Int
    let startDate: Date
    let flatRatePercent: Double
    let currency: String
    let isActive: Bool
    let createdAt: Date
}

struct BackupPending: Codable {
    let id: String
    let capturedAt: Date
    let sourceRaw: String
    let rawText: String
    let name: String
    let amount: Double
    let currency: String
    let date: Date
    let categoryRaw: String
    let cardID: String?
}

struct BackupAsset: Codable {
    let id: String
    let kindRaw: String
    let name: String
    let currency: String
    let purchasePrice: Double
    let purchaseDate: Date
    let manualValue: Double
    let manualValueDate: Date?
    let annualRate: Double
    let taxDueDate: Date?
    let notes: String
    let createdAt: Date
    let sortOrder: Int
    /// Since schema V3. Absent in older backups, which read as bought new.
    var boughtUsed: Bool? = nil
}

struct BackupHeldWant: Codable {
    let id: String
    let name: String
    let amount: Double
    let currency: String
    let addedAt: Date
    let waitDays: Int
    let readyAt: Date
    let decisionRaw: String?
    let decidedAt: Date?

    init(_ w: HeldWant) {
        id = w.id.uuidString
        name = w.name
        amount = w.amount
        currency = w.currency
        addedAt = w.addedAt
        waitDays = w.waitDays
        readyAt = w.readyAt
        decisionRaw = w.decisionRaw
        decidedAt = w.decidedAt
    }

    /// The row as it was, ready to insert. One place for both restore paths.
    /// A wait outside a day to a year can only come from an edited file, and
    /// is brought back inside it.
    func restored() -> HeldWant {
        let want = HeldWant(name: name, amount: amount, currency: currency,
                            waitDays: min(max(waitDays, 1), 365), now: addedAt)
        if let id = UUID(uuidString: id) { want.id = id }
        want.readyAt = readyAt
        // Kept as written, even a decision this build doesn't know.
        want.decisionRaw = decisionRaw
        want.decidedAt = decidedAt
        return want
    }
}

struct BackupDayCheckIn: Codable {
    let dayKey: String
    let answeredAt: Date
}

struct BackupCardBudget: Codable {
    let cardID: String
    let dailyRatio: Double
    let lifestyleRatio: Double
    let investDebtRatio: Double
    let updatedAt: Date
}

struct BackupSmartBudgetSettings: Codable {
    let isEnabled: Bool
    let dailyRatio: Double
    let lifestyleRatio: Double
    let investDebtRatio: Double
    let budgetCardID: String?
    /// Optional: added with bill cards and extra funds. Older backups decode
    /// with none of either, which is what they had.
    var billCardIDs: [String]? = nil
    var extraFundTxIDs: [String]? = nil
}

// MARK: - Backup Service

enum BackupError: LocalizedError {
    case readFailed(String)
    case decodeFailed(String)
    case unknownVersion(Int)
    case writeFailed(String)
    case noData
    /// Login is required before export/import. Backups are tied to a
    /// specific user so we can prevent cross-account restore.
    case notLoggedIn
    /// JSON parsed cleanly but isn't a DiPo backup (missing `format`
    /// magic, or magic value doesn't match `currentFormat`).
    case notDiPoBackup
    /// Backup's `userID` doesn't match the currently logged-in user.
    case userMismatch

    /// What the person reads. The technical detail each case carries stays on
    /// the error for debugging — "The data couldn't be read because it isn't
    /// in the correct format." helps no one choosing a file.
    var errorDescription: String? {
        switch self {
        case .readFailed:             return loc("backup.error.read")
        case .decodeFailed:           return loc("backup.error.decode")
        case .unknownVersion:         return loc("backup.error.newer_version")
        case .writeFailed:            return loc("backup.error.write")
        case .noData:                 return loc("backup.error.no_data")
        case .notLoggedIn:            return loc("backup.error.notLoggedIn")
        case .notDiPoBackup:          return loc("backup.error.notDiPoBackup")
        case .userMismatch:           return loc("backup.error.userMismatch")
        }
    }
}

// MARK: - Backup Preview Result

/// Lightweight summary of a backup file's contents — used by the
/// pre-import preview sheet so the user sees what they're about to
/// restore BEFORE the destructive wipe runs. Parsed via `previewBackup`
/// which reads the JSON but never touches SwiftData.
struct BackupPreview: Identifiable {
    /// Used by `.sheet(item:)` — the file URL itself is unique per pick so
    /// it doubles as a stable identifier.
    var id: URL { url }
    let url: URL
    let payload: BackupPayload
    var cardCount: Int       { payload.cards.count }
    var transactionCount: Int { payload.transactions.count }
    var debtCount: Int       { payload.debts.count }
    var goalCount: Int       { payload.goals.count }
    var salaryCount: Int     { payload.salaries.count }
    /// Pre-formatted "1 Mei 2026, 14:22" — locale-aware via LanguageManager.
    var exportedAtFormatted: String {
        let f = DateFormatter()
        f.locale = LanguageManager.shared.currentLocale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: payload.exportedAt)
    }
    var appVersion: String   { payload.appVersion }
}

@MainActor
enum BackupService {

    // MARK: - Validation helpers

    /// Reusable checks for both `previewBackup` and `importBackup` so the
    /// rules stay in one place. Run AFTER decode succeeds.
    ///
    /// Order matters:
    ///   1. Login — backup is tied to a user, no point checking the rest if
    ///      no one is logged in.
    ///   2. Format magic — confirms this JSON is actually a DiPo backup
    ///      (rejects arbitrary `.json` like `test.json` that happens to
    ///      decode into the struct shape by accident — unlikely but cheap
    ///      to enforce).
    ///   3. Version — newer payloads we don't understand are rejected.
    ///   4. UserID — backup's owner must match the current session, so
    ///      user A's data can't be restored into user B's account.
    ///
    /// `userID` and `format` are nil-tolerated for legacy backups exported
    /// before those fields existed.
    private static func validate(_ payload: BackupPayload) throws {
        guard let currentUserID = UserSession.shared.userID else {
            throw BackupError.notLoggedIn
        }

        if let format = payload.format, format != BackupPayload.currentFormat {
            throw BackupError.notDiPoBackup
        }
        // No format field at all = legacy backup. We let it through rather
        // than locking users out of pre-magic-field backups they made.

        guard payload.version <= BackupPayload.currentVersion else {
            throw BackupError.unknownVersion(payload.version)
        }

        if let backupUserID = payload.userID, backupUserID != currentUserID {
            throw BackupError.userMismatch
        }
        // Same logic as format: legacy backups (no userID field) are
        // allowed through — they predate the per-user tagging.
    }

    // MARK: - Preview (read-only, no DB writes)

    /// Read + decode the backup file without touching SwiftData. Used by the
    /// UI to show a summary sheet before the user confirms the destructive
    /// import. Returns a `BackupPreview` that the preview view can render
    /// counts + export date from; the same payload gets handed to
    /// `importBackup` later if user confirms (avoids re-parsing).
    static func previewBackup(from url: URL) throws -> BackupPreview {
        // Match importBackup's security-scoped URL handling — without
        // start/stop, the read silently returns empty on real devices.
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BackupError.readFailed(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let payload: BackupPayload
        do {
            payload = try decoder.decode(BackupPayload.self, from: data)
        } catch {
            // JSON that doesn't even decode into our struct shape (like
            // `test.json` with totally different keys) lands here. Re-map
            // it to `notDiPoBackup` so the user sees a clear "not a DiPo
            // backup" message instead of cryptic Codable diagnostics.
            throw BackupError.notDiPoBackup
        }

        try validate(payload)
        return BackupPreview(url: url, payload: payload)
    }


    // MARK: - Export

    /// Read every model from `context`, build a `BackupPayload`, write it to
    /// JSON in the temp directory, and return the file URL ready for a share
    /// sheet. Caller is responsible for presenting the URL via
    /// UIActivityViewController.
    static func exportBackup(context: ModelContext) throws -> URL {
        let data = try encodedBackup(context: context)

        // Filename pattern: DiPo_Backup_<userID-or-anon>_<timestamp>.json
        // Including a coarse timestamp helps users keep multiple backups.
        let stamp = Int(Date().timeIntervalSince1970)
        let userTag = (UserSession.shared.userID ?? "anon").prefix(8)
        let filename = "DiPo_Backup_\(userTag)_\(stamp).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw BackupError.writeFailed(error.localizedDescription)
        }
        return url
    }

    /// The backup as JSON bytes, exactly what `exportBackup` writes. Split
    /// out so AutoBackup can put the same file somewhere else.
    static func encodedBackup(context: ModelContext) throws -> Data {
        // Require login — backups are tagged with the owner's userID so
        // they can't be cross-restored on another account. No userID =
        // can't tag = refuse export.
        guard let currentUserID = UserSession.shared.userID else {
            throw BackupError.notLoggedIn
        }

        // Pull every row from each schema. SwiftData throws on misconfigured
        // contexts; surface the underlying message so the user sees a useful
        // toast rather than a generic "failed".
        let cards:    [BankCard]         = (try? context.fetch(FetchDescriptor<BankCard>())) ?? []
        let txs:      [TxRecord]         = (try? context.fetch(FetchDescriptor<TxRecord>())) ?? []
        let salaries: [SalarySchedule]   = (try? context.fetch(FetchDescriptor<SalarySchedule>())) ?? []
        let debts:    [DebtRecord]       = (try? context.fetch(FetchDescriptor<DebtRecord>())) ?? []
        let goals:    [SavingsGoal]      = (try? context.fetch(FetchDescriptor<SavingsGoal>())) ?? []
        let configs:  [CardBudgetConfig] = (try? context.fetch(FetchDescriptor<CardBudgetConfig>())) ?? []
        let intents:  [CycleIntent] = (try? context.fetch(FetchDescriptor<CycleIntent>())) ?? []
        let recurrings: [RecurringExpense] = (try? context.fetch(FetchDescriptor<RecurringExpense>())) ?? []
        let checkIns: [DayCheckIn] = (try? context.fetch(FetchDescriptor<DayCheckIn>())) ?? []
        let holdings: [InvestmentHolding] = (try? context.fetch(FetchDescriptor<InvestmentHolding>())) ?? []
        let receivables: [Receivable] = (try? context.fetch(FetchDescriptor<Receivable>())) ?? []
        let installments: [CardInstallment] = (try? context.fetch(FetchDescriptor<CardInstallment>())) ?? []
        let pending: [PendingTransaction] = (try? context.fetch(FetchDescriptor<PendingTransaction>())) ?? []
        let assets: [PhysicalAsset] = (try? context.fetch(FetchDescriptor<PhysicalAsset>())) ?? []
        let heldWants: [HeldWant] = (try? context.fetch(FetchDescriptor<HeldWant>())) ?? []

        // Build a card-id → list-of-tx index so we know which card each tx
        // belongs to without traversing relationships at write time.
        var txCardMap: [UUID: UUID] = [:]
        for card in cards {
            for tx in card.transactions {
                txCardMap[tx.id] = card.id
            }
        }

        guard !cards.isEmpty || !txs.isEmpty || !salaries.isEmpty
              || !debts.isEmpty || !goals.isEmpty else {
            throw BackupError.noData
        }

        let payload = BackupPayload(
            format:      BackupPayload.currentFormat,
            version:     BackupPayload.currentVersion,
            exportedAt:  .now,
            appVersion:  Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            userID:      currentUserID,
            cards:       cards.map { c in
                BackupCard(
                    id: c.id, holderName: c.holderName,
                    // Trimmed again on the way out: a backup is the copy that
                    // leaves the phone, so it is the last place to be sure.
                    cardNumber: CardNumber.stored(c.cardNumber),
                    balance: c.balance, expireDate: c.expireDate,
                    gradientStart: c.gradientStart, gradientEnd: c.gradientEnd,
                    sortOrder: c.sortOrder, currency: c.currency,
                    isDigitalWallet: c.isDigitalWallet,
                    walletProvider: c.walletProvider,
                    phoneNumber: c.phoneNumber, isHidden: c.isHidden,
                    issuerID: c.issuerID, isCreditCard: c.isCreditCard,
                    creditLimit: c.creditLimit, openingOwed: c.openingOwed,
                    creditSince: c.creditSince
                )
            },
            transactions: txs.compactMap { t in
                // Skip orphan tx (card relationship missing) — exporting them
                // would cause import to fail because there's no parent card
                // to reattach to.
                guard let cardID = txCardMap[t.id] else { return nil }
                return BackupTransaction(
                    id: t.id, cardID: cardID, name: t.name, date: t.date,
                    amount: t.amount, type: t.type, icon: t.icon,
                    iconBgHex: t.iconBgHex, categoryRaw: t.categoryRaw,
                    currency: t.currency, notes: t.notes,
                    linkedDebtID: t.linkedDebtID,
                    linkedGoalID: t.linkedGoalID,
                    subtype: t.subtype,
                    fxOriginalAmount: t.fxOriginalAmount,
                    fxOriginalCurrency: t.fxOriginalCurrency,
                    fxRate: t.fxRate,
                    oneOffOverride: t.oneOffOverride,
                    linkedReceivableID: t.linkedReceivableID
                )
            },
            salaries: salaries.map { s in
                BackupSalary(
                    id: s.id, label: s.label, amount: s.amount,
                    dayOfMonth: s.dayOfMonth, currency: s.currency,
                    isActive: s.isActive, cardID: s.cardID,
                    createdAt: s.createdAt,
                    lastCreditedMonth: s.lastCreditedMonth,
                    lastCreditedYear: s.lastCreditedYear,
                    isPinned: s.isPinned
                )
            },
            debts: debts.map { d in
                BackupDebt(
                    id: d.id, name: d.name, type: d.type,
                    totalAmount: d.totalAmount,
                    currentBalance: d.currentBalance,
                    minimumPayment: d.minimumPayment,
                    annualInterestRate: d.annualInterestRate,
                    dueDayOfMonth: d.dueDayOfMonth,
                    currency: d.currency, isActive: d.isActive,
                    createdAt: d.createdAt, notes: d.notes,
                    hasBeenTracked: d.hasBeenTracked,
                    manuallyClosed: d.manuallyClosed
                )
            },
            goals: goals.map { g in
                BackupGoal(
                    id: g.id, name: g.name, emoji: g.emoji,
                    targetAmount: g.targetAmount, savedAmount: g.savedAmount,
                    currency: g.currency, targetDate: g.targetDate,
                    priority: g.priority, isCompleted: g.isCompleted,
                    createdAt: g.createdAt, notes: g.notes,
                    monthlyContribution: g.monthlyContribution,
                    isPinned: g.isPinned
                )
            },
            cardBudgets: configs.map { c in
                BackupCardBudget(
                    cardID: c.cardID, dailyRatio: c.dailyRatio,
                    lifestyleRatio: c.lifestyleRatio,
                    investDebtRatio: c.investDebtRatio,
                    updatedAt: c.updatedAt
                )
            },
            smartBudget: BackupSmartBudgetSettings(
                isEnabled:       SmartBudgetManager.shared.isEnabled,
                dailyRatio:      SmartBudgetManager.shared.dailyRatio,
                lifestyleRatio:  SmartBudgetManager.shared.lifestyleRatio,
                investDebtRatio: SmartBudgetManager.shared.investDebtRatio,
                budgetCardID:    SmartBudgetManager.shared.budgetCardID,
                billCardIDs:     SmartBudgetManager.shared.billCardIDs,
                extraFundTxIDs:  SmartBudgetManager.shared.extraFundTxIDs
            ),
            recurrings: recurrings.map { r in
                BackupRecurring(
                    id: r.id, label: r.label, amount: r.amount,
                    dayOfMonth: r.dayOfMonth, currency: r.currency,
                    categoryRaw: r.categoryRaw, isActive: r.isActive,
                    cardID: r.cardID, createdAt: r.createdAt,
                    lastChargedMonth: r.lastChargedMonth,
                    lastChargedYear: r.lastChargedYear,
                    autoRecord: r.autoRecord,
                    holdingID: r.holdingID
                )
            },
            cycleIntents: intents.map { i in
                BackupCycleIntent(kindRaw: i.kindRaw, cycleKey: i.cycleKey,
                                  note: i.note, isRecurring: i.isRecurring,
                                  createdAt: i.createdAt)
            },
            dayCheckIns: checkIns.map {
                BackupDayCheckIn(dayKey: $0.dayKey, answeredAt: $0.answeredAt)
            },
            investments: holdings.map { h in
                BackupHolding(
                    id: h.id.uuidString, typeRaw: h.typeRaw, name: h.name, symbol: h.symbol,
                    currency: h.currency, createdAt: h.createdAt, lastPrice: h.lastPrice,
                    prevClose: h.prevClose, priceUpdatedAt: h.priceUpdatedAt,
                    manualPrice: h.manualPrice, priceHistory: h.priceHistory,
                    sortOrder: h.sortOrder,
                    lots: h.lots.map { l in
                        BackupLot(id: l.id.uuidString, date: l.date, kindRaw: l.kindRaw,
                                  units: l.units, pricePerUnit: l.pricePerUnit, fee: l.fee,
                                  cashAmount: l.cashAmount, note: l.note,
                                  linkedCardTxID: l.linkedCardTxID)
                    },
                    goalID: h.goal?.id)
            },
            receivables: receivables.map { r in
                BackupReceivable(id: r.id.uuidString, personName: r.personName, amount: r.amount,
                                 currency: r.currency, lentAt: r.lentAt, dueDate: r.dueDate,
                                 notes: r.notes, isSettled: r.isSettled, createdAt: r.createdAt)
            },
            installments: installments.map { i in
                BackupInstallment(id: i.id.uuidString, cardID: i.cardID.uuidString,
                                  merchant: i.merchant, totalAmount: i.totalAmount,
                                  tenorMonths: i.tenorMonths, startDate: i.startDate,
                                  flatRatePercent: i.flatRatePercent, currency: i.currency,
                                  isActive: i.isActive, createdAt: i.createdAt)
            },
            pending: pending.map { p in
                BackupPending(id: p.id.uuidString, capturedAt: p.capturedAt, sourceRaw: p.sourceRaw,
                              rawText: p.rawText, name: p.name, amount: p.amount,
                              currency: p.currency, date: p.date, categoryRaw: p.categoryRaw,
                              cardID: p.cardID?.uuidString)
            },
            assets: assets.map { a in
                BackupAsset(id: a.id.uuidString, kindRaw: a.kindRaw, name: a.name, currency: a.currency,
                            purchasePrice: a.purchasePrice, purchaseDate: a.purchaseDate,
                            manualValue: a.manualValue, manualValueDate: a.manualValueDate,
                            annualRate: a.annualRate, taxDueDate: a.taxDueDate, notes: a.notes,
                            createdAt: a.createdAt, sortOrder: a.sortOrder, boughtUsed: a.boughtUsed)
            },
            heldWants: heldWants.map(BackupHeldWant.init)
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        do {
            return try encoder.encode(payload)
        } catch {
            throw BackupError.writeFailed(error.localizedDescription)
        }
    }

    // MARK: - Import

    /// Replace all local data with the contents of `url` (a JSON file produced
    /// by `exportBackup`). DESTRUCTIVE — any existing data is wiped first.
    /// Caller MUST confirm with the user before invoking.
    static func importBackup(from url: URL, context: ModelContext) throws {
        // iOS hands us a security-scoped URL when picked through
        // UIDocumentPicker. Without start/stopAccessingSecurityScopedResource,
        // the read silently returns empty data on real devices.
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BackupError.readFailed(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let payload: BackupPayload
        do {
            payload = try decoder.decode(BackupPayload.self, from: data)
        } catch {
            // Same rationale as previewBackup: surface as "not a DiPo
            // backup" rather than leaking JSONDecoder internals.
            throw BackupError.notDiPoBackup
        }

        try validate(payload)

        // ---- AUTO-SAFETY SNAPSHOT ----
        // Backup is the user's safety net — failing it shouldn't make their
        // data WORSE. Before we wipe and overwrite, dump current state to a
        // hidden recovery JSON. If the import below throws partway through,
        // the catch at the bottom restores from this snapshot so the user
        // ends up exactly where they started instead of empty.
        let snapshotURL: URL? = try? Self.exportBackup(context: context)

        do {
            // ---- WIPE EXISTING DATA ----
            // Use the same delete-by-model API ProfileView.resetAllData uses.
            // A partial overlay would be worse UX than a clean restore (user
            // could end up with mismatched tx ↔ card foreign keys).
            try? context.delete(model: BankCard.self)
            try? context.delete(model: TxRecord.self)
            try? context.delete(model: SalarySchedule.self)
            try? context.delete(model: DebtRecord.self)
            try? context.delete(model: SavingsGoal.self)
            try? context.delete(model: CardBudgetConfig.self)
            try? context.delete(model: CycleIntent.self)
            try? context.delete(model: DayCheckIn.self)
            try? context.delete(model: InvestmentHolding.self)
            try? context.delete(model: InvestmentLot.self)
            try? context.delete(model: Receivable.self)
            try? context.delete(model: CardInstallment.self)
            try? context.delete(model: PendingTransaction.self)
            try? context.delete(model: RecurringExpense.self)
            try? context.delete(model: PhysicalAsset.self)
            try? context.delete(model: HeldWant.self)
            try context.save()

        // The restored data is a different set of cycles and debts than
        // whatever was here before, so the "already warned" flags describe
        // nothing that still exists. Left in place they suppress real alerts.
        NotificationManager.clearDeliveryDedupState()

        // ---- INSERT FROM PAYLOAD ----
        // Insert cards first so the transaction loop can attach to them by
        // primary key. We rebuild the relationship via `card.transactions
        // .append(tx)` rather than setting tx → card directly because the
        // SwiftData inverse is non-optional.
        var cardByID: [UUID: BankCard] = [:]
        for c in payload.cards {
            let card = BankCard(
                holderName: c.holderName, cardNumber: CardNumber.stored(c.cardNumber),
                balance: c.balance, expireDate: c.expireDate,
                gradientStart: c.gradientStart, gradientEnd: c.gradientEnd,
                sortOrder: c.sortOrder, currency: c.currency,
                isDigitalWallet: c.isDigitalWallet,
                walletProvider: c.walletProvider,
                phoneNumber: c.phoneNumber, isHidden: c.isHidden
            )
            // Preserve original UUID so relationships in the payload stay
            // valid. The auto-generated init() assigns a new UUID; we
            // overwrite it post-init.
            card.id = c.id
            card.issuerID = c.issuerID ?? ""
            card.isCreditCard = c.isCreditCard ?? false
            card.creditLimit = c.creditLimit ?? 0
            card.openingOwed = c.openingOwed ?? 0
            card.creditSince = c.creditSince
            context.insert(card)
            cardByID[c.id] = card
        }

        for t in payload.transactions {
            // Drop orphan transactions whose parent card was missing from the
            // backup (shouldn't happen with our exporter, but defensive).
            guard let parent = cardByID[t.cardID] else { continue }
            let tx = TxRecord(
                name: t.name, date: t.date, amount: t.amount,
                type: t.type, icon: t.icon, iconBgHex: t.iconBgHex,
                category: TxCategory(rawValue: t.categoryRaw) ?? .other,
                currency: t.currency, notes: t.notes,
                linkedDebtID: t.linkedDebtID,
                linkedGoalID: t.linkedGoalID,
                subtype: TxSubtype(rawValue: t.subtype) ?? .normal,
                fxOriginalAmount: t.fxOriginalAmount,
                fxOriginalCurrency: t.fxOriginalCurrency,
                fxRate: t.fxRate
            )
            tx.oneOffOverride = t.oneOffOverride
            tx.linkedReceivableID = t.linkedReceivableID
            tx.id = t.id
            // CRITICAL: explicit insert. BankCard.transactions has a cascade
            // relationship but no `inverse:` declared on TxRecord, so SwiftData
            // does NOT auto-insert child rows when you append to the parent's
            // array. Result: txs were quietly dropped at save time and the
            // restore looked successful but Statistics/Home showed empty data.
            // Insert FIRST, then append to the relationship array.
            context.insert(tx)
            parent.transactions.append(tx)
        }

        for s in payload.salaries {
            let salary = SalarySchedule(
                label: s.label, amount: s.amount,
                dayOfMonth: s.dayOfMonth, currency: s.currency,
                cardID: s.cardID
            )
            salary.id = s.id
            salary.isActive = s.isActive
            salary.createdAt = s.createdAt
            salary.lastCreditedMonth = s.lastCreditedMonth
            salary.lastCreditedYear = s.lastCreditedYear
            salary.isPinned = s.isPinned
            context.insert(salary)
        }

        for r in (payload.recurrings ?? []) {
            let rec = RecurringExpense(
                label: r.label, amount: r.amount, dayOfMonth: r.dayOfMonth,
                category: TxCategory(rawValue: r.categoryRaw) ?? .commitment,
                currency: r.currency, cardID: r.cardID
            )
            rec.id = r.id
            rec.isActive = r.isActive
            rec.createdAt = r.createdAt
            rec.lastChargedMonth = r.lastChargedMonth
            rec.lastChargedYear = r.lastChargedYear
            rec.autoRecord = r.autoRecord
            rec.holdingID = r.holdingID
            context.insert(rec)
        }

        for d in payload.debts {
            let debt = DebtRecord(
                name: d.name, type: d.type,
                totalAmount: d.totalAmount,
                currentBalance: d.currentBalance,
                minimumPayment: d.minimumPayment,
                annualInterestRate: d.annualInterestRate,
                dueDayOfMonth: d.dueDayOfMonth,
                currency: d.currency, notes: d.notes
            )
            debt.id = d.id
            debt.isActive = d.isActive
            debt.createdAt = d.createdAt
            debt.hasBeenTracked = d.hasBeenTracked
            debt.manuallyClosed = d.manuallyClosed ?? false
            context.insert(debt)
        }

        // Kept by id, so the investments restored below find the goal they were for.
        var restoredGoals: [UUID: SavingsGoal] = [:]
        for g in payload.goals {
            let goal = SavingsGoal(
                name: g.name, emoji: g.emoji,
                targetAmount: g.targetAmount,
                savedAmount: g.savedAmount,
                currency: g.currency,
                targetDate: g.targetDate,
                priority: g.priority,
                monthlyContribution: g.monthlyContribution,
                notes: g.notes
            )
            goal.id = g.id
            goal.isCompleted = g.isCompleted
            goal.createdAt = g.createdAt
            goal.isPinned = g.isPinned
            context.insert(goal)
            restoredGoals[goal.id] = goal
        }

        for ci in payload.cycleIntents ?? [] {
            guard let kind = CycleIntentKind(rawValue: ci.kindRaw) else { continue }
            let intent = CycleIntent(kind: kind, cycleKey: ci.cycleKey,
                                     note: ci.note, isRecurring: ci.isRecurring)
            intent.createdAt = ci.createdAt
            context.insert(intent)
        }

        for c in payload.dayCheckIns ?? [] {
            context.insert(DayCheckIn(dayKey: c.dayKey, answeredAt: c.answeredAt))
        }

        for h in payload.investments ?? [] {
            guard let type = InvestmentType(rawValue: h.typeRaw) else { continue }
            let holding = InvestmentHolding(type: type, name: h.name, symbol: h.symbol,
                                            currency: h.currency, lastPrice: h.lastPrice,
                                            prevClose: h.prevClose, manualPrice: h.manualPrice,
                                            sortOrder: h.sortOrder)
            // The id is restored so anything pointing at this holding still does.
            if let id = UUID(uuidString: h.id) { holding.id = id }
            holding.createdAt = h.createdAt
            holding.priceUpdatedAt = h.priceUpdatedAt
            holding.priceHistory = h.priceHistory
            context.insert(holding)
            if let goalID = h.goalID { holding.goal = restoredGoals[goalID] }
            for l in h.lots {
                guard let kind = InvestmentLotKind(rawValue: l.kindRaw) else { continue }
                let lot = InvestmentLot(kind: kind, date: l.date, units: l.units,
                                        pricePerUnit: l.pricePerUnit, fee: l.fee,
                                        cashAmount: l.cashAmount, note: l.note,
                                        linkedCardTxID: l.linkedCardTxID)
                if let id = UUID(uuidString: l.id) { lot.id = id }
                context.insert(lot)
                holding.lots.append(lot)
            }
        }

        for r in payload.receivables ?? [] {
            let rec = Receivable(personName: r.personName, amount: r.amount, currency: r.currency,
                                 lentAt: r.lentAt, dueDate: r.dueDate, notes: r.notes)
            if let id = UUID(uuidString: r.id) { rec.id = id }
            rec.isSettled = r.isSettled
            rec.createdAt = r.createdAt
            context.insert(rec)
        }

        for p in payload.pending ?? [] {
            let item = PendingTransaction(
                name: p.name, amount: p.amount, currency: p.currency, date: p.date,
                category: TxCategory(rawValue: p.categoryRaw) ?? .other,
                cardID: p.cardID.flatMap(UUID.init(uuidString:)),
                source: PendingSource(rawValue: p.sourceRaw) ?? .manual,
                rawText: p.rawText)
            if let id = UUID(uuidString: p.id) { item.id = id }
            item.capturedAt = p.capturedAt
            context.insert(item)
        }

        for a in payload.assets ?? [] {
            let asset = PhysicalAsset(kind: AssetKind(rawValue: a.kindRaw) ?? .other, name: a.name,
                                      currency: a.currency, purchasePrice: a.purchasePrice,
                                      purchaseDate: a.purchaseDate, annualRate: a.annualRate,
                                      taxDueDate: a.taxDueDate, notes: a.notes, sortOrder: a.sortOrder)
            if let id = UUID(uuidString: a.id) { asset.id = id }
            // Kept as written, even a kind this build doesn't know.
            asset.kindRaw = a.kindRaw
            asset.manualValue = a.manualValue
            asset.manualValueDate = a.manualValueDate
            asset.createdAt = a.createdAt
            asset.boughtUsed = a.boughtUsed ?? false
            context.insert(asset)
        }

        for w in payload.heldWants ?? [] {
            context.insert(w.restored())
        }

        for i in payload.installments ?? [] {
            guard let cardID = UUID(uuidString: i.cardID) else { continue }
            let inst = CardInstallment(cardID: cardID, merchant: i.merchant,
                                       totalAmount: i.totalAmount, tenorMonths: i.tenorMonths,
                                       startDate: i.startDate, flatRatePercent: i.flatRatePercent,
                                       currency: i.currency)
            if let id = UUID(uuidString: i.id) { inst.id = id }
            inst.isActive = i.isActive
            inst.createdAt = i.createdAt
            context.insert(inst)
        }

        for cb in payload.cardBudgets {
            let cfg = CardBudgetConfig(
                cardID: cb.cardID,
                dailyRatio: cb.dailyRatio,
                lifestyleRatio: cb.lifestyleRatio,
                investDebtRatio: cb.investDebtRatio
            )
            cfg.updatedAt = cb.updatedAt
            context.insert(cfg)
        }

            try context.save()

            // ---- RESTORE SMART BUDGET (UserDefaults-backed) ----
            SmartBudgetManager.shared.dailyRatio      = payload.smartBudget.dailyRatio
            SmartBudgetManager.shared.lifestyleRatio  = payload.smartBudget.lifestyleRatio
            SmartBudgetManager.shared.investDebtRatio = payload.smartBudget.investDebtRatio
            SmartBudgetManager.shared.budgetCardID    = payload.smartBudget.budgetCardID
            SmartBudgetManager.shared.billCardIDs     = payload.smartBudget.billCardIDs ?? []
            SmartBudgetManager.shared.extraFundTxIDs  = payload.smartBudget.extraFundTxIDs ?? []
            SmartBudgetManager.shared.isEnabled       = payload.smartBudget.isEnabled

            // The restored main-card id may point at a card this backup does
            // not contain. Reconciling here rather than waiting for the next
            // launch means the app never reports on an anchor that isn't
            // there — it either re-adopts the obvious card or asks.
            let restoredCards: [BankCard] = (try? context.fetch(FetchDescriptor<BankCard>())) ?? []
            MainCard.reconcile(cards: restoredCards)

            // Pushes for wants that are gone go, and the restored ones' come.
            HeldWantReminders.scheduleAll(wants: (try? context.fetch(FetchDescriptor<HeldWant>())) ?? [])

            // Success — discard the snapshot so we don't leave stale temp
            // files on disk. Failure path keeps the snapshot so a future
            // run could conceivably auto-recover from it.
            if let url = snapshotURL {
                try? FileManager.default.removeItem(at: url)
            }
        } catch {
            // Restore from snapshot. We can't reuse `importBackup` here
            // because that would recurse infinitely; instead replay the
            // wipe + insert directly with the snapshot payload so the user
            // ends up at their pre-import state.
            if let url = snapshotURL,
               let snapData = try? Data(contentsOf: url),
               let snap = try? decoder.decode(BackupPayload.self, from: snapData) {
                try? context.delete(model: BankCard.self)
                try? context.delete(model: TxRecord.self)
                try? context.delete(model: SalarySchedule.self)
                try? context.delete(model: DebtRecord.self)
                try? context.delete(model: SavingsGoal.self)
                try? context.delete(model: CardBudgetConfig.self)
            try? context.delete(model: CycleIntent.self)
                try? context.delete(model: DayCheckIn.self)
                try? context.delete(model: InvestmentHolding.self)
                try? context.delete(model: InvestmentLot.self)
                try? context.delete(model: Receivable.self)
                try? context.delete(model: CardInstallment.self)
                try? context.delete(model: PendingTransaction.self)
                try? context.delete(model: RecurringExpense.self)
                try? context.delete(model: PhysicalAsset.self)
                try? context.delete(model: HeldWant.self)
                try? context.save()
                NotificationManager.clearDeliveryDedupState()
                Self.applyPayload(snap, context: context)
                try? context.save()
            }
            throw BackupError.writeFailed(error.localizedDescription)
        }
    }

    // MARK: - Apply Payload (shared by import + rollback)

    /// Inserts the contents of a payload into the given context. Assumes
    /// the context has already been wiped of data. Extracted from the
    /// happy-path of `importBackup` so the rollback path can reuse it
    /// without copy-pasting 80 lines of insert logic.
    private static func applyPayload(_ payload: BackupPayload, context: ModelContext) {
        var cardByID: [UUID: BankCard] = [:]
        for c in payload.cards {
            let card = BankCard(
                holderName: c.holderName, cardNumber: CardNumber.stored(c.cardNumber),
                balance: c.balance, expireDate: c.expireDate,
                gradientStart: c.gradientStart, gradientEnd: c.gradientEnd,
                sortOrder: c.sortOrder, currency: c.currency,
                isDigitalWallet: c.isDigitalWallet,
                walletProvider: c.walletProvider,
                phoneNumber: c.phoneNumber, isHidden: c.isHidden
            )
            card.id = c.id
            card.issuerID = c.issuerID ?? ""
            card.isCreditCard = c.isCreditCard ?? false
            card.creditLimit = c.creditLimit ?? 0
            card.openingOwed = c.openingOwed ?? 0
            card.creditSince = c.creditSince
            context.insert(card)
            cardByID[c.id] = card
        }
        for t in payload.transactions {
            guard let parent = cardByID[t.cardID] else { continue }
            let tx = TxRecord(
                name: t.name, date: t.date, amount: t.amount,
                type: t.type, icon: t.icon, iconBgHex: t.iconBgHex,
                category: TxCategory(rawValue: t.categoryRaw) ?? .other,
                currency: t.currency, notes: t.notes,
                linkedDebtID: t.linkedDebtID,
                linkedGoalID: t.linkedGoalID,
                subtype: TxSubtype(rawValue: t.subtype) ?? .normal,
                fxOriginalAmount: t.fxOriginalAmount,
                fxOriginalCurrency: t.fxOriginalCurrency,
                fxRate: t.fxRate
            )
            tx.oneOffOverride = t.oneOffOverride
            tx.linkedReceivableID = t.linkedReceivableID
            tx.id = t.id
            // Same critical pattern as the inline import path: explicit
            // insert + append. Without insert(), append-only relationships
            // get silently dropped at save time.
            context.insert(tx)
            parent.transactions.append(tx)
        }
        for s in payload.salaries {
            let salary = SalarySchedule(
                label: s.label, amount: s.amount,
                dayOfMonth: s.dayOfMonth, currency: s.currency,
                cardID: s.cardID
            )
            salary.id = s.id
            salary.isActive = s.isActive
            salary.createdAt = s.createdAt
            salary.lastCreditedMonth = s.lastCreditedMonth
            salary.lastCreditedYear = s.lastCreditedYear
            salary.isPinned = s.isPinned
            context.insert(salary)
        }
        for r in (payload.recurrings ?? []) {
            let rec = RecurringExpense(
                label: r.label, amount: r.amount, dayOfMonth: r.dayOfMonth,
                category: TxCategory(rawValue: r.categoryRaw) ?? .commitment,
                currency: r.currency, cardID: r.cardID
            )
            rec.id = r.id
            rec.isActive = r.isActive
            rec.createdAt = r.createdAt
            rec.lastChargedMonth = r.lastChargedMonth
            rec.lastChargedYear = r.lastChargedYear
            rec.autoRecord = r.autoRecord
            rec.holdingID = r.holdingID
            context.insert(rec)
        }
        for d in payload.debts {
            let debt = DebtRecord(
                name: d.name, type: d.type,
                totalAmount: d.totalAmount,
                currentBalance: d.currentBalance,
                minimumPayment: d.minimumPayment,
                annualInterestRate: d.annualInterestRate,
                dueDayOfMonth: d.dueDayOfMonth,
                currency: d.currency, notes: d.notes
            )
            debt.id = d.id
            debt.isActive = d.isActive
            debt.createdAt = d.createdAt
            debt.hasBeenTracked = d.hasBeenTracked
            debt.manuallyClosed = d.manuallyClosed ?? false
            context.insert(debt)
        }
        // Kept by id, so the investments restored below find the goal they were for.
        var restoredGoals: [UUID: SavingsGoal] = [:]
        for g in payload.goals {
            let goal = SavingsGoal(
                name: g.name, emoji: g.emoji,
                targetAmount: g.targetAmount,
                savedAmount: g.savedAmount,
                currency: g.currency,
                targetDate: g.targetDate,
                priority: g.priority,
                monthlyContribution: g.monthlyContribution,
                notes: g.notes
            )
            goal.id = g.id
            goal.isCompleted = g.isCompleted
            goal.createdAt = g.createdAt
            goal.isPinned = g.isPinned
            context.insert(goal)
            restoredGoals[goal.id] = goal
        }
        for ci in payload.cycleIntents ?? [] {
            guard let kind = CycleIntentKind(rawValue: ci.kindRaw) else { continue }
            let intent = CycleIntent(kind: kind, cycleKey: ci.cycleKey,
                                     note: ci.note, isRecurring: ci.isRecurring)
            intent.createdAt = ci.createdAt
            context.insert(intent)
        }

        for c in payload.dayCheckIns ?? [] {
            context.insert(DayCheckIn(dayKey: c.dayKey, answeredAt: c.answeredAt))
        }

        for h in payload.investments ?? [] {
            guard let type = InvestmentType(rawValue: h.typeRaw) else { continue }
            let holding = InvestmentHolding(type: type, name: h.name, symbol: h.symbol,
                                            currency: h.currency, lastPrice: h.lastPrice,
                                            prevClose: h.prevClose, manualPrice: h.manualPrice,
                                            sortOrder: h.sortOrder)
            // The id is restored so anything pointing at this holding still does.
            if let id = UUID(uuidString: h.id) { holding.id = id }
            holding.createdAt = h.createdAt
            holding.priceUpdatedAt = h.priceUpdatedAt
            holding.priceHistory = h.priceHistory
            context.insert(holding)
            if let goalID = h.goalID { holding.goal = restoredGoals[goalID] }
            for l in h.lots {
                guard let kind = InvestmentLotKind(rawValue: l.kindRaw) else { continue }
                let lot = InvestmentLot(kind: kind, date: l.date, units: l.units,
                                        pricePerUnit: l.pricePerUnit, fee: l.fee,
                                        cashAmount: l.cashAmount, note: l.note,
                                        linkedCardTxID: l.linkedCardTxID)
                if let id = UUID(uuidString: l.id) { lot.id = id }
                context.insert(lot)
                holding.lots.append(lot)
            }
        }

        for r in payload.receivables ?? [] {
            let rec = Receivable(personName: r.personName, amount: r.amount, currency: r.currency,
                                 lentAt: r.lentAt, dueDate: r.dueDate, notes: r.notes)
            if let id = UUID(uuidString: r.id) { rec.id = id }
            rec.isSettled = r.isSettled
            rec.createdAt = r.createdAt
            context.insert(rec)
        }

        for p in payload.pending ?? [] {
            let item = PendingTransaction(
                name: p.name, amount: p.amount, currency: p.currency, date: p.date,
                category: TxCategory(rawValue: p.categoryRaw) ?? .other,
                cardID: p.cardID.flatMap(UUID.init(uuidString:)),
                source: PendingSource(rawValue: p.sourceRaw) ?? .manual,
                rawText: p.rawText)
            if let id = UUID(uuidString: p.id) { item.id = id }
            item.capturedAt = p.capturedAt
            context.insert(item)
        }

        for a in payload.assets ?? [] {
            let asset = PhysicalAsset(kind: AssetKind(rawValue: a.kindRaw) ?? .other, name: a.name,
                                      currency: a.currency, purchasePrice: a.purchasePrice,
                                      purchaseDate: a.purchaseDate, annualRate: a.annualRate,
                                      taxDueDate: a.taxDueDate, notes: a.notes, sortOrder: a.sortOrder)
            if let id = UUID(uuidString: a.id) { asset.id = id }
            // Kept as written, even a kind this build doesn't know.
            asset.kindRaw = a.kindRaw
            asset.manualValue = a.manualValue
            asset.manualValueDate = a.manualValueDate
            asset.createdAt = a.createdAt
            asset.boughtUsed = a.boughtUsed ?? false
            context.insert(asset)
        }

        for w in payload.heldWants ?? [] {
            context.insert(w.restored())
        }

        for i in payload.installments ?? [] {
            guard let cardID = UUID(uuidString: i.cardID) else { continue }
            let inst = CardInstallment(cardID: cardID, merchant: i.merchant,
                                       totalAmount: i.totalAmount, tenorMonths: i.tenorMonths,
                                       startDate: i.startDate, flatRatePercent: i.flatRatePercent,
                                       currency: i.currency)
            if let id = UUID(uuidString: i.id) { inst.id = id }
            inst.isActive = i.isActive
            inst.createdAt = i.createdAt
            context.insert(inst)
        }

        for cb in payload.cardBudgets {
            let cfg = CardBudgetConfig(
                cardID: cb.cardID,
                dailyRatio: cb.dailyRatio,
                lifestyleRatio: cb.lifestyleRatio,
                investDebtRatio: cb.investDebtRatio
            )
            cfg.updatedAt = cb.updatedAt
            context.insert(cfg)
        }
    }
}
