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

    /// Dark ink on a fixed green fill within four lines of it: a green button,
    /// chip or disc that does not follow the plan.
    private func fixedGreen(_ path: String) throws -> [String] {
        let all = try lines(path)
        let greenFill = ["AppTheme.accentFill", "AppTheme.accent,", "AppTheme.accent)", "AppTheme.accent :"]
        return all.indices.compactMap { i in
            guard all[i].contains("AppTheme.onVividFill") else { return nil }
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

    /// Tujuan Tabungan, Gaji, Kartu & Utang, Piutang and Investasi: no fixed
    /// green button, chip or "on" control. What is left is money, payday,
    /// "done" or a picture, and stays green on both plans.
    func testNoFixedGreenOnTheseScreens() throws {
        let allowed: [String: Int] = [
            // The empty state's target and a past date's calendar disc: pictures.
            "WishlistView.swift": 2,
            // Payday (today's tile, the day it comes), the banknote of an
            // active salary, the preview's tick and the auto-record wand.
            "SalaryView.swift": 8,
            // Step 1 of the payoff order and the debt-free seal.
            "DiPo/DebtCards.swift": 2,
            // Step 1 of the plan.
            "DiPo/DebtAnalysis.swift": 1,
        ]
        let screens = [
            "WishlistView.swift", "SalaryView.swift",
            "DiPo/DebtCards.swift", "DiPo/DebtSheets.swift", "DiPo/DebtAnalysis.swift",
            "CreditCard.swift", "CardManagementView.swift", "CardPicker.swift", "CardInstallment.swift",
            "Receivables.swift", "DiPo/ReceivableConvertSheet.swift",
            "DiPo/InvestmentForms.swift", "DiPo/InvestmentDetail.swift", "DiPo/InvestmentView.swift",
            "DiPo/AssetsView.swift",
        ]
        for path in screens {
            let found = try fixedGreen(path)
            XCTAssertEqual(found.count, allowed[path] ?? 0,
                           "a filled button or a chosen state takes the plan's colour (ADR-058):\n"
                           + found.joined(separator: "\n"))
            XCTAssertFalse(try lines(path).joined().contains(".tint(AppTheme.accent)"),
                           "\(path): a toggle or date picker takes .brandControlTint() or .brandCalendarTint()")
        }
    }

    /// Each screen's main actions use the helper.
    func testTheMainActionsUseTheHelper() throws {
        let expected: [String: Int] = [
            "WishlistView.swift": 8, "SalaryView.swift": 3,
            "DiPo/DebtCards.swift": 5, "DiPo/DebtAnalysis.swift": 2,
            "CreditCard.swift": 3, "CardManagementView.swift": 2,
            "Receivables.swift": 4, "DiPo/ReceivableConvertSheet.swift": 1,
            "DiPo/AssetsView.swift": 2, "DiPo/InvestmentView.swift": 1, "DiPo/InvestmentDetail.swift": 1,
        ]
        for (path, count) in expected {
            let uses = try lines(path).filter { $0.contains(".brandFilled(in:") }.count
            XCTAssertEqual(uses, count, path)
        }
    }
}
