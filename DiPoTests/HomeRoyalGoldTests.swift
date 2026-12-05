import XCTest
import SwiftUI
@testable import DiPo

/// The Royal gold Home (ADR-014, fa-mi/dipo-mcp): "Your spending", the four
/// tabs, and Wallet opened from the accounts. Example figures only.
@MainActor
final class HomeRoyalGoldTests: XCTestCase {

    // MARK: Your spending

    /// Statistics' rules: spending counts, a refund takes back its
    /// category's spending, and transfers and income are left out.
    func testSpendingFollowsStatisticsRules() {
        let totals = HomeSpending.totals([
            (category: .food, amount: -100, subtype: .normal),
            (category: .food, amount: 20, subtype: .refund),
            (category: .transport, amount: -50, subtype: .normal),
            (category: .shopping, amount: -300, subtype: .transfer),
            (category: .salary, amount: 1_000, subtype: .normal),
            (category: .health, amount: 10, subtype: .refund),
        ])
        XCTAssertEqual(totals, [.food: 80, .transport: 50],
                       "a refund with no spending against it leaves nothing")
    }

    /// The three largest categories by name, the rest together as "Others",
    /// whose share Other joins whatever its size.
    func testTheTopThreeAndTheRest() {
        let slices = HomeSpending.slices([.food: 400, .transport: 300, .shopping: 200,
                                          .bills: 60, .other: 40])
        XCTAssertEqual(slices.map(\.category), [.food, .transport, .shopping, nil])
        XCTAssertEqual(slices.map(\.amount), [400, 300, 200, 100])
        XCTAssertEqual(slices.map(\.percent), [40, 30, 20, 10])
        XCTAssertEqual(slices.last?.id, "others")

        let few = HomeSpending.slices([.food: 10, .bills: 30])
        XCTAssertEqual(few.map(\.category), [.bills, .food], "nothing left over, no Others")
        XCTAssertTrue(HomeSpending.slices([:]).isEmpty)
    }

    /// The shares are whole and always add up to 100: the points left after
    /// rounding down go to the largest remainders.
    func testTheSharesAddUpTo100() {
        XCTAssertEqual(HomeSpending.percents([1, 1, 1]), [34, 33, 33])
        XCTAssertEqual(HomeSpending.percents([2, 1]), [67, 33])
        XCTAssertEqual(HomeSpending.percents([5]), [100])
        XCTAssertEqual(HomeSpending.percents([0, 0]), [0, 0])
        let odd = HomeSpending.percents([123, 456, 789, 1011])
        XCTAssertEqual(odd.reduce(0, +), 100)
    }

    /// Each slice wears its category's colour, Others the colour of Other.
    func testSlicesWearTheirCategorysColour() {
        let slices = HomeSpending.slices([.food: 10, .bills: 5, .travel: 3, .health: 1])
        XCTAssertEqual(slices.first?.color, Color(hex: TxCategory.food.iconBg))
        XCTAssertEqual(slices.last?.color, Color(hex: TxCategory.other.iconBg))
    }

    // MARK: The tabs

    /// Four tabs; Wallet left the bar. English keeps Stats and Plan
    /// (ADR-015); Indonesian names them as the picture does (ADR-014).
    func testTheBarHasFourTabs() {
        XCTAssertEqual(AppTab.allCases, [.home, .stats, .plan, .profile])
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(AppTab.allCases.map(\.label), ["Home", "Stats", "Plan", "Profile"])
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(AppTab.allCases.map(\.label), ["Beranda", "Wawasan", "Tujuan", "Profil"])
        }
    }

    /// The + stays in the middle, after Stats, on the bar and on the rail
    /// (ADR-017). It is a button, not a tab.
    func testThePlusStaysInTheMiddle() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let tabs = try String(contentsOf: root.appendingPathComponent("MainTabView.swift"), encoding: .utf8)
        let middle = "if tab == .stats { TabAddButton(action: onAdd) }"
        XCTAssertEqual(tabs.components(separatedBy: middle).count - 1, 2, "the bar and the rail")
        XCTAssertEqual(AppTab.allCases.firstIndex(of: .stats), 1, "two tabs on each side of the +")
    }

    /// Wallet is pushed on Home, from the chips, the total or More, and a
    /// tap on Home's tab comes back to the page.
    func testWalletOpensOnHome() {
        let vm = AppViewModel()
        vm.activeTab = .stats
        vm.openWallet()
        XCTAssertEqual(vm.activeTab, .home)
        XCTAssertEqual(vm.homePath, [.wallet])
        XCTAssertTrue(vm.isInsideFeature, "the bar steps aside inside Wallet")
        vm.selectTab(.home)
        XCTAssertTrue(vm.homePath.isEmpty)
    }

    // MARK: Words

    /// The range reads as drawn in English and in Indonesian's own letters.
    func testTheRangeIsNamedInBothLanguages() {
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(HomeRange.allCases.map(\.label), ["1M", "3M", "6M", "1Y"])
            XCTAssertEqual(HomeRange.oneMonth.comparedWith, "vs last month")
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(HomeRange.allCases.map(\.label), ["1B", "3B", "6B", "1T"])
            XCTAssertEqual(HomeRange.oneYear.comparedWith, "dibanding tahun lalu")
            XCTAssertEqual(HomeMoreSheet.Item.wallet.title, "Dompet")
        }
    }
}
