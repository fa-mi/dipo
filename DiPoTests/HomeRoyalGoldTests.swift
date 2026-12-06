import XCTest
import SwiftUI
@testable import DiPo

/// The Royal gold Home (ADR-014, fa-mi/dipo-mcp): the four tabs, the + in the
/// middle, and Wallet opened from the accounts.
@MainActor
final class HomeRoyalGoldTests: XCTestCase {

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
