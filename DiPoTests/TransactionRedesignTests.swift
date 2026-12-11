import XCTest
@testable import DiPo

/// ChatGPT's final "Catat Transaksi" design (handoff 2026-12-10, endorsed by
/// Fahmi in chat 2026-12-11): the + sheet is the transaction form alone — no
/// add-on shortcuts — category is a searchable picker, a success modal reports
/// the saved record, Save has a loading guard, and Wallet moved to Profile.
/// Reads the sources, the way WriteConfirmTests / HomeMinimalTests do, so the
/// wiring can't quietly come undone.
@MainActor
final class TransactionRedesignTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
            .joined(separator: "\n")
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
    }

    /// The add-on shortcut grid is gone from the screen and from the codebase,
    /// and the + sheet no longer wires its router.
    func testShortcutsRemoved() throws {
        XCTAssertFalse(exists("DiPo/PlusShortcuts.swift"), "shortcut source should be deleted")
        XCTAssertFalse(exists("DiPoTests/PlusShortcutsTests.swift"), "its tests should be deleted")

        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertFalse(form.contains("PlusShortcutGrid"), "no shortcut grid on the form")
        XCTAssertFalse(form.contains("shortcutsSection"), "no shortcut section on the form")

        let tab = try code("MainTabView.swift")
        XCTAssertFalse(tab.contains("PlusShortcutRoutes"), "no shortcut router")
    }

    /// Category is a row that opens the searchable picker.
    func testCategoryIsASearchablePicker() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("showCategorySheet = true"), "the row raises the picker")
        XCTAssertTrue(form.contains("CategoryPickerSheet(categories: availableCategories, selection: $selectedCategory)"))

        let support = try code("DiPo/AddTransactionSupport.swift")
        XCTAssertTrue(support.contains("struct CategoryPickerSheet"))
        XCTAssertTrue(support.contains("loc(\"tx.category_search\")"), "the picker has a search field")
        XCTAssertTrue(support.contains("filter { $0.displayLabel.lowercased().contains(q) }"),
                      "typing narrows the list")
    }

    /// The success modal is built from the saved record and shown only after
    /// the write returns; Save carries a loading guard against a double commit.
    func testSuccessModalAfterSave() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("guard !isSaving else { return }"), "double-submit guard")
        XCTAssertTrue(form.contains("isSaving = true"))
        XCTAssertTrue(form.contains("savedSummary = saved"), "the modal is driven by the saved record")
        XCTAssertTrue(form.contains("TransactionSuccessModal("))
        // The modal comes after the real save, not before it: the summary is
        // set in commitTransaction, which runs only once a write is committed.
        XCTAssertTrue(form.contains("try? context.save()"))
        XCTAssertTrue(form.contains("resetForAnother()"), "\"Tambah Lagi\" clears the form")

        let support = try code("DiPo/AddTransactionSupport.swift")
        XCTAssertTrue(support.contains("struct TransactionSuccessModal"))
        XCTAssertTrue(support.contains("struct SavedTxSummary"))
    }

    /// The generic confirm-before-write (build 208/209) still gates the save —
    /// the redesign adds the success modal, it does not drop the confirm.
    func testPreSaveConfirmStillWired() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("showSaveConfirm = true"))
        XCTAssertTrue(form.contains("confirmLabel: loc(\"common.save\")) { commitTransaction() }"))
    }

    /// Wallet opens from Profile now, through the existing Wallet route.
    func testWalletMovedToProfile() throws {
        let profile = try code("ProfileView.swift")
        XCTAssertTrue(profile.contains("NotificationCenter.default.post(name: .requestOpenWallet, object: nil)"))
        XCTAssertTrue(profile.contains("loc(\"plus.wallet\")"))

        let tab = try code("MainTabView.swift")
        XCTAssertTrue(tab.contains("requestOpenWallet"), "the tab routes it")
        XCTAssertTrue(tab.contains("vm.openWallet()"))

        let names = try code("DiPo/AppNotificationNames.swift")
        XCTAssertTrue(names.contains("requestOpenWallet"))
    }

    /// Every new string is in both language tables.
    func testNewWordsInBothLanguages() {
        let keys = ["tx.saved_title", "tx.saved_msg", "tx.saved_back_home",
                    "tx.saved_add_another", "tx.category_search", "tx.category_none",
                    "profile.wallet_sub"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                    XCTAssertFalse(loc(key).isEmpty, "\(key) in \(language)")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("tx.saved_back_home"), "Kembali ke Beranda")
            XCTAssertEqual(loc("tx.saved_add_another"), "Tambah Lagi")
        }
    }
}
