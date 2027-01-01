import XCTest
@testable import DiPo

/// For Royal, what to press and what is chosen is gold on every screen, not
/// only on the screens built after ADR-035 (Fahmi, ADR-058). Free looks as it
/// did. Reads the sources, like SheetsMinimalTests, and names a fixed green
/// button that slips back.
final class RoyalGoldEverywhereTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// A file's lines with comments stripped.
    private func lines(_ path: String) throws -> [String] {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
    }

    /// Dark ink (`onVividFill`, or `bg` used as ink) on a fixed green fill
    /// within four lines of it: a green button, chip or disc that does not
    /// follow the plan.
    private func fixedGreen(_ path: String) throws -> [String] {
        let all = try lines(path)
        let greenFill = ["AppTheme.accentFill", "AppTheme.accent,", "AppTheme.accent)", "AppTheme.accent :"]
        return all.indices.compactMap { i in
            guard all[i].contains("AppTheme.onVividFill") || all[i].contains("foregroundStyle(AppTheme.bg)") else {
                return nil
            }
            let window = all[max(0, i - 4)...min(all.count - 1, i + 4)]
            let near = window.contains { w in
                (w.contains(".background(") || w.contains(".fill(")) && greenFill.contains { w.contains($0) }
            }
            return near ? "\(path):\(i + 1) \(all[i].trimmingCharacters(in: .whitespaces))" : nil
        }
    }

    // MARK: The pieces

    /// Free keeps its green and its dark ink; Royal takes the gold, its ink,
    /// and the gold that reads as text for a tick on a card.
    func testThePlanPicksTheColour() {
        let free = BrandTint(isRoyal: false), royal = BrandTint(isRoyal: true)
        XCTAssertEqual(free.mark, AppTheme.accentFill, "Free's fill is the green it had")
        XCTAssertEqual(free.onMark, AppTheme.onVividFill)
        XCTAssertEqual(free.chosenInk, AppTheme.accent)
        XCTAssertEqual(royal.mark, AppTheme.royalGold)
        XCTAssertEqual(royal.onMark, AppTheme.onRoyalFill)
        XCTAssertEqual(royal.chosenInk, AppTheme.royalGoldText, "royalGold on a light card is 2.40:1")
    }

    /// The helpers read the plan themselves, so a sheet or a pushed screen
    /// follows it without the environment, and a filled button is the same
    /// metal and glow as Catat Transaksi's.
    func testTheHelpersFollowThePlan() throws {
        let source = try lines("DiPo/BrandControls.swift").joined(separator: "\n")
        XCTAssertTrue(source.contains("BrandTint(isRoyal: PremiumManager.shared.plan == .royal)"))
        XCTAssertTrue(source.contains(".brandAction(tint, in: shape)"), "Royal's metal and glow (ADR-035)")
        XCTAssertTrue(source.contains(".foregroundStyle(tint.onMark)"))
        XCTAssertTrue(source.contains(".background(disabledFill, in: shape)"), "neutral until it can run")
        XCTAssertTrue(source.contains("tint(BrandTint.current.mark)"))
        XCTAssertTrue(source.contains("tint(BrandTint.current.calendar(dark: scheme == .dark))"))
    }

    /// The shared switch and sliding segments take the plan's colour unless
    /// a caller names one.
    func testTheSharedControlsFollowThePlan() throws {
        let controls = try lines("DiPo/DiPoControls.swift").joined(separator: "\n")
        XCTAssertTrue(controls.contains("var tint: Color? = nil"))
        XCTAssertTrue(controls.contains("let tint = self.tint ?? BrandTint.current.mark"))
        XCTAssertTrue(controls.contains(".fill(BrandTint.current.actionFill)"))
        XCTAssertFalse(controls.contains(".fill(AppTheme.accentFill)"))
        for path in ["DiPo/SettingsView.swift", "DiPo/JointAccountDetail.swift"] {
            XCTAssertFalse(try lines(path).joined().contains("on ? AppTheme.onVividFill"),
                           "\(path): a label on the chosen segment reads on the plan's fill")
        }
    }

    // MARK: The screens

    /// Every payday grid is told the plan: its chosen day is a chosen state.
    func testEveryPaydayGridKnowsThePlan() throws {
        for path in ["SalaryView.swift", "RecurringExpense.swift"] {
            let calls = try lines(path).filter { $0.contains("PaydayGrid(day:") }
            XCTAssertFalse(calls.isEmpty, path)
            for call in calls {
                XCTAssertTrue(call.contains("tint:"), "\(path): \(call.trimmingCharacters(in: .whitespaces))")
            }
        }
    }

    /// The app's own Swift files: those at the root and under DiPo/. The
    /// watch and the widgets have no plan.
    private func appFiles() throws -> [String] {
        let fm = FileManager.default
        let top = try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".swift") }
        let inner = (fm.enumerator(atPath: root.appendingPathComponent("DiPo").path)?.allObjects as? [String] ?? [])
            .filter { $0.hasSuffix(".swift") }
            .map { "DiPo/" + $0 }
        return (top + inner).sorted()
    }

    /// Anywhere in the app, no fixed green button, chip or "on" control.
    /// What is left is listed with why: money, payday, progress, "done", a
    /// picture or an icon, which stay green on both plans.
    func testNoFixedGreenAnywhere() throws {
        let allowed: [String: Int] = [
            // The empty state's target and a past date's calendar disc
            // (pictures), and "Luar biasa" on the goal reached: done.
            "WishlistView.swift": 3,
            // Payday (today's tile, the day it comes), the banknote of an
            // active salary, the preview's tick and the auto-record wand.
            "SalaryView.swift": 8,
            // Step 1 of the payoff order, the debt-free seal and the button
            // on the debt-paid celebration: done.
            "DiPo/DebtCards.swift": 3,
            // Step 1 of the plan.
            "DiPo/DebtAnalysis.swift": 1,
            // The empty state's emblem and the auto-record wand.
            "RecurringExpense.swift": 2,
            // The recommendation card's sparkle icon.
            "SmartBudgetSettingsView.swift": 1,
            // The ticket's progress steps and the user's own reply bubble.
            "SupportView.swift": 2,
            // The user's own message bubble.
            "AIChatView.swift": 1,
            // Money in or out: red for an expense, green for income.
            "DiPo/PendingInboxSheet.swift": 1,
            // The scan's progress.
            "ReceiptScanFlow.swift": 1,
            // Back online: good news, not an action.
            "NetworkMonitor.swift": 1,
            // A rung or a mission done.
            "DiPo/FinancialLadderView.swift": 1,
            "DiPo/HomeMissions.swift": 1,
            // The guide's pictures of the app.
            "DiPo/GuidePictures.swift": 2,
            // Getting started on Home: a step done and the next step's arrow.
            "DiPo/HomeBanners.swift": 2,
        ]
        let files = try appFiles()
        XCTAssertTrue(files.contains("WishlistView.swift") && files.contains("DiPo/DiPoControls.swift"),
                      "the scan sees the app's files")
        for path in files {
            let found = try fixedGreen(path)
            XCTAssertEqual(found.count, allowed[path] ?? 0,
                           "a filled button or a chosen state takes the plan's colour (ADR-058):\n"
                           + found.joined(separator: "\n"))
        }
    }

    /// Toggles and date pickers take the plan's colour. A loading spinner may
    /// stay green, so files with one are left out.
    func testTogglesAndDatePickersFollowThePlan() throws {
        let paths = [
            "WishlistView.swift", "SalaryView.swift", "Receivables.swift",
            "AppShared.swift", "PlannerView.swift",
            "DiPo/AssetsView.swift", "DiPo/InvestmentForms.swift", "DiPo/InvestmentDetail.swift",
            "DiPo/CustomDateRangeSheet.swift", "DiPo/StatsExport.swift",
            "DiPo/TransactionDetailSheet.swift", "DiPo/InvestmentView.swift",
            "DiPo/DebtCards.swift", "DiPo/DebtSheets.swift", "DiPo/DebtAnalysis.swift",
            "CreditCard.swift", "CardManagementView.swift", "CardPicker.swift", "CardInstallment.swift",
            "DiPo/ReceivableConvertSheet.swift",
        ]
        for path in paths {
            XCTAssertFalse(try lines(path).joined().contains(".tint(AppTheme.accent)"),
                           "\(path): a toggle or date picker takes .brandControlTint() or .brandCalendarTint()")
        }
    }

    /// A toolbar's own action ("Selesai", edit, a new ticket, settings) is
    /// something to press, so its label takes the plan's ink.
    func testToolbarActionsFollowThePlan() throws {
        for path in try appFiles() {
            let all = try lines(path)
            for (i, line) in all.enumerated() where line.contains("ToolbarItem") {
                for j in i..<min(i + 12, all.count) where all[j].contains("foregroundStyle(AppTheme.accent)") {
                    XCTFail("\(path):\(j + 1): a toolbar action takes BrandTint.current.chosenInk")
                }
            }
        }
    }

    /// "Utama" marks the account chosen as main: a chosen state.
    func testTheMainAccountMarkFollowsThePlan() throws {
        for path in ["CardPicker.swift", "SmartBudgetSettingsView.swift", "DiPo/WalletDeck.swift"] {
            let all = try lines(path)
            let marks = all.indices.filter { all[$0].contains("loc(\"main.badge\")") }
            XCTAssertFalse(marks.isEmpty, path)
            for i in marks {
                let near = all[i..<min(i + 5, all.count)].joined()
                XCTAssertTrue(near.contains("BrandTint.current.chosenInk"), "\(path):\(i + 1)")
                XCTAssertFalse(near.contains("AppTheme.accent"), "\(path):\(i + 1)")
            }
        }
    }

    /// A button's label is something to press, so it takes the plan's ink,
    /// whether it is a word ("Selesai", "Lihat semua", "Bayar penuh") or a
    /// word on a light wash ("Tambah orang yang berutang", "Catat
    /// pembayaran"). Free's green stays, since the plan's ink is that green;
    /// Royal's is gold. Money, progress and "done" inside a button sit
    /// further down its label and are not read here.
    func testButtonLabelsFollowThePlan() throws {
        // A shared goal's emoji tile, at the head of the row you tap to open
        // it: a picture, not the thing to press.
        let allowed: [String: Int] = ["DiPo/JointGoals.swift": 1]
        let opener = try NSRegularExpression(pattern: #"\} label: \{|Button\s*\{|Button\(|NavigationLink\s*\{"#)
        for path in try appFiles() {
            let all = try lines(path)
            var found = Set<Int>()
            for (i, line) in all.enumerated()
            where opener.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                for j in i..<min(i + 8, all.count)
                where all[j].contains("foregroundStyle(AppTheme.accent)")
                    || all[j].contains("background(AppTheme.accent.opacity(") {
                    found.insert(j)
                }
            }
            XCTAssertEqual(found.count, allowed[path] ?? 0,
                           "a button's label takes BrandTint.current.chosenInk, its wash the mark (ADR-058):\n"
                           + found.sorted().map { "\(path):\($0 + 1) \(all[$0].trimmingCharacters(in: .whitespaces))" }
                               .joined(separator: "\n"))
        }
    }

    /// Search's "Semua" pill has no category colour, so when chosen it wears
    /// the plan's, like the period pills above it; a category keeps its own.
    func testSearchAllPillFollowsThePlan() throws {
        let source = try lines("DiPo/SearchView.swift").joined(separator: "\n")
        XCTAssertTrue(source.contains("var color: Color? = nil"))
        XCTAssertTrue(source.contains("color ?? BrandTint.current.mark"))
        XCTAssertTrue(source.contains("color == nil ? BrandTint.current.onMark : AppTheme.bg"))
    }

    /// The bar over an open wallet pocket has its own Done, outside a
    /// toolbar: it takes the plan's ink too.
    func testWalletDoneFollowsThePlan() throws {
        let source = try lines("DiPo/WalletDeck.swift").joined(separator: "\n")
        XCTAssertTrue(source.contains("Text(loc(\"common.done\"))"))
        XCTAssertFalse(source.contains("foregroundStyle(AppTheme.accent)"))
    }

    /// Each screen's main actions use the helper.
    func testTheMainActionsUseTheHelper() throws {
        let expected: [String: Int] = [
            "WishlistView.swift": 8, "SalaryView.swift": 3,
            "DiPo/DebtCards.swift": 5, "DiPo/DebtAnalysis.swift": 2,
            "CreditCard.swift": 3, "CardManagementView.swift": 3,
            "Receivables.swift": 4, "DiPo/ReceivableConvertSheet.swift": 1,
            "DiPo/AssetsView.swift": 2, "DiPo/InvestmentView.swift": 1, "DiPo/InvestmentDetail.swift": 1,
        ]
        for (path, count) in expected {
            let uses = try lines(path).filter { $0.contains(".brandFilled(in:") }.count
            XCTAssertEqual(uses, count, path)
        }
    }
}
