import XCTest
@testable import DiPo

/// The tab bar's + shows every shortcut: Scan and all of what Home's More
/// used to open (Fahmi, 8 Dec: "kalau scan doang kurang menunya tampilkan
/// semuanya").
@MainActor
final class PlusShortcutsTests: XCTestCase {

    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    private func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testAllSixWhenThePhoneCanUseThem() {
        XCTAssertEqual(PlusShortcut.shown(hasCards: true, canReadEMoney: true),
                       [.scan, .emoney, .wallet, .debts, .recap, .search])
    }

    /// A scan needs a card to save to; e-money needs NFC. The rest always show.
    func testOnlyWhatCanBeUsed() {
        XCTAssertEqual(PlusShortcut.shown(hasCards: true, canReadEMoney: false),
                       [.scan, .wallet, .debts, .recap, .search])
        XCTAssertEqual(PlusShortcut.shown(hasCards: false, canReadEMoney: true),
                       [.emoney, .wallet, .debts, .recap, .search])
        XCTAssertEqual(PlusShortcut.shown(hasCards: false, canReadEMoney: false),
                       [.wallet, .debts, .recap, .search])
    }

    /// Scan fills the form; the others close it and open their place.
    func testOnlyScanStaysOnTheForm() {
        XCTAssertEqual(PlusShortcut.allCases.filter { !$0.leavesTheForm }, [.scan])
    }

    func testTheNames() {
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(PlusShortcut.allCases.map(\.title),
                           ["Scan receipt", "Read e-money", "Wallet", "Debts & Credits",
                            "Monthly summary", "Find a transaction"])
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(PlusShortcut.allCases.map(\.title),
                           ["Scan struk", "Baca e-money", "Dompet", "Utang & Piutang",
                            "Ringkasan bulanan", "Cari transaksi"])
        }
    }

    /// The form shows the grid where the lone scan button was, and a
    /// shortcut that leaves closes the sheet before it is routed.
    func testTheFormShowsTheGrid() throws {
        let form = try text("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("                        shortcutsSection\n                        typeSection"))
        XCTAssertFalse(form.contains("scanEntrySection"))
        XCTAssertTrue(form.contains("PlusShortcut.shown(hasCards: !vm.cards.isEmpty,"))
        XCTAssertTrue(form.contains("canReadEMoney: EMoneyScanner.isAvailable"))
        XCTAssertTrue(form.contains("ReceiptScanFlow("), "Scan still opens on the form")
        let open = try XCTUnwrap(form.range(of: "private func openShortcut"))
        let body = String(form[open.upperBound...].prefix(700))
        XCTAssertTrue(body.contains("dismiss()"))
        XCTAssertTrue(body.contains("NotificationCenter.default.post(name: .requestOpenPlusShortcut, object: item.rawValue)"))
    }

    /// Each shortcut lands where Home's More sent it.
    func testEachOneLands() throws {
        XCTAssertTrue(try text("MainTabView.swift").contains(".modifier(PlusShortcutRoutes(vm: vm))"))
        let routes = try text("DiPo/PlusShortcuts.swift")
        for landing in ["vm.openWallet()", "vm.open(PlanRoute.obligations)",
                        "NotificationCenter.default.post(name: .requestOpenMonthlyRecap, object: nil)",
                        "SearchView(vm: vm)", "EMoneySheet(target: emoneyCard)"] {
            XCTAssertTrue(routes.contains(landing), landing)
        }
    }

    /// Ink, not green: the sheet's one green action is Save. Tiles are big
    /// enough to tap.
    func testTheGridIsInk() throws {
        let routes = try text("DiPo/PlusShortcuts.swift")
        XCTAssertFalse(routes.contains("AppTheme.accent"))
        XCTAssertTrue(routes.contains(".foregroundStyle(AppTheme.textPrimary)"))
        XCTAssertTrue(routes.contains(".frame(minHeight: 76)"))
    }
}
