import XCTest
@testable import DiPo

/// Confirm-before-write (Fahmi, 2026-12-10): a write to core financial data
/// asks first. Delete already had `confirmSheet`; this covers the save/record/
/// pay actions. The scope Fahmi chose is "core financial data": add & edit a
/// transaction, add/edit a debt or receivable, record a debt payment, and the
/// investment forms. Reads the sources (like FullAnalysisTests) so the wiring
/// can't quietly come undone. The one confirmation UI is `DangerConfirmSheet`.
@MainActor
final class WriteConfirmTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Source with comments stripped, so a `//` mention never passes a check.
    private func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
            .joined(separator: "\n")
    }

    /// The green "confirm a write" tone exists beside the destructive ones.
    func testConfirmToneExists() throws {
        let sheet = try code("DiPo/ConfirmSheet.swift")
        XCTAssertTrue(sheet.contains("case confirm"))
        XCTAssertTrue(sheet.contains("case .confirm: return AppTheme.accent"))
    }

    /// Each core-write screen routes its primary button through a confirm sheet
    /// of the `.confirm` tone, rather than writing straight away.
    func testEachCoreWriteIsBehindAConfirm() throws {
        // (file, how many `.confirmSheet(... tone: .confirm ...)` it should have)
        let expected: [(String, Int)] = [
            ("DiPo/AddTransactionSheet.swift", 1),    // add transaction
            ("DiPo/TransactionDetailSheet.swift", 1), // edit transaction
            ("DiPo/DebtSheets.swift", 2),             // debt add/edit + payment
            ("DiPo/InvestmentForms.swift", 4),        // holding, lot add/edit, price
            ("DiPo/ReceivableConvertSheet.swift", 1), // record a loan / repayment
            ("DiPo/DebtCards.swift", 1),              // mark paid (convert is .warning)
            ("CardManagementView.swift", 2),          // save account/card + transfer
            ("WishlistView.swift", 1),                // save a personal savings goal
            ("UnitySavings.swift", 1),                // save a shared savings goal
            ("DiPo/AssetsView.swift", 1),             // save a physical asset
        ]
        for (file, count) in expected {
            let src = try code(file)
            let hits = src.components(separatedBy: "tone: .confirm").count - 1
            XCTAssertEqual(hits, count, "\(file) should wire \(count) confirm sheet(s)")
        }
    }

    /// The buttons no longer call the write directly — they raise the confirm
    /// flag, and the write runs only from the sheet's onConfirm.
    func testButtonsRaiseTheConfirmFlag() throws {
        let edit = try code("DiPo/TransactionDetailSheet.swift")
        XCTAssertTrue(edit.contains("showEditConfirm = true"))
        XCTAssertTrue(edit.contains("confirmLabel: loc(\"common.save\")) { saveEdits() }"))

        let debt = try code("DiPo/DebtSheets.swift")
        XCTAssertTrue(debt.contains("showSaveConfirm = true"))
        XCTAssertTrue(debt.contains("showPayConfirm = true"))
        XCTAssertTrue(debt.contains(") { save() }"))
        XCTAssertTrue(debt.contains(") { makePayment() }"))

        let invest = try code("DiPo/InvestmentForms.swift")
        XCTAssertFalse(invest.contains("Button(loc(\"invest.save\")) { save() }"),
                       "invest Save goes through the confirm, not straight to save()")
        XCTAssertTrue(invest.contains("Button(loc(\"invest.save\")) { showSaveConfirm = true }"))

        let receivable = try code("DiPo/ReceivableConvertSheet.swift")
        XCTAssertTrue(receivable.contains("showApplyConfirm = true"))
        XCTAssertTrue(receivable.contains(") { apply() }"))

        // The two debt actions that close a debt confirm first; delete already did.
        let cards = try code("DiPo/DebtCards.swift")
        XCTAssertTrue(cards.contains("showMarkPaidConfirm = true"))
        XCTAssertTrue(cards.contains("showConvertConfirm = true"))
        XCTAssertTrue(cards.contains(") { markPaid() }"))
        XCTAssertTrue(cards.contains(") { convertToCreditCard() }"))
        XCTAssertTrue(cards.contains("tone: .warning"), "convert-to-card is the cautious tone")

        // Account/card + the card-to-card transfer. The card form validates
        // first and only a valid card reaches the confirm, which then commits.
        let cardMgmt = try code("CardManagementView.swift")
        XCTAssertTrue(cardMgmt.contains("showSaveConfirm = true"))
        XCTAssertTrue(cardMgmt.contains("showTransferConfirm = true"))
        XCTAssertTrue(cardMgmt.contains(") { commit() }"))
        XCTAssertTrue(cardMgmt.contains(") { performTransfer() }"))

        // Savings goals, personal and shared.
        let goal = try code("WishlistView.swift")
        XCTAssertTrue(goal.contains("showSaveConfirm = true"))
        XCTAssertTrue(goal.contains(") { save() }"))
        let shared = try code("UnitySavings.swift")
        XCTAssertTrue(shared.contains("showSaveConfirm = true"))
        XCTAssertTrue(shared.contains(") { save() }"))

        // Physical assets (motor/rumah).
        let asset = try code("DiPo/AssetsView.swift")
        XCTAssertFalse(asset.contains("Button(loc(\"invest.save\")) { save() }"),
                       "asset Save goes through the confirm, not straight to save()")
        XCTAssertTrue(asset.contains("Button(loc(\"invest.save\")) { HapticManager.shared.tap(); showSaveConfirm = true }"))
        XCTAssertTrue(asset.contains(") { save() }"))
    }

    /// Adding a transaction with no budget/credit warning still confirms, and
    /// the credit-over path that already confirmed doesn't ask twice.
    func testAddTransactionConfirmPath() throws {
        let add = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(add.contains("if creditOverConfirmed {"))
        XCTAssertTrue(add.contains("showSaveConfirm = true"))
        XCTAssertTrue(add.contains("confirmLabel: loc(\"common.save\")) { commitTransaction() }"))
    }

    /// Every confirm string is in both language tables.
    func testConfirmWordsInBothLanguages() {
        let keys = ["confirm.save_tx_title", "confirm.save_tx_msg",
                    "confirm.edit_tx_title", "confirm.edit_tx_msg",
                    "confirm.save_debt_title", "confirm.save_debt_msg",
                    "confirm.pay_debt_title", "confirm.pay_debt_msg", "confirm.pay_action",
                    "confirm.save_invest_title", "confirm.save_invest_msg",
                    "confirm.mark_paid_title", "confirm.mark_paid_msg",
                    "confirm.convert_card_title", "confirm.convert_card_msg",
                    "confirm.save_card_title", "confirm.save_card_msg",
                    "confirm.transfer_title", "confirm.transfer_msg",
                    "confirm.save_goal_title", "confirm.save_goal_msg",
                    "confirm.save_asset_title", "confirm.save_asset_msg"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                    XCTAssertFalse(loc(key).isEmpty, "\(key) in \(language)")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("confirm.pay_action"), "Bayar")
            XCTAssertEqual(loc("confirm.save_tx_title"), "Catat transaksi ini?")
        }
    }
}
