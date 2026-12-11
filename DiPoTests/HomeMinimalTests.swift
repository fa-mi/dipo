import XCTest
@testable import DiPo

/// Home follows the minimal rules: no border round a card, no faint wash of
/// colour behind a card or a figure, no glow or sheen on the bank card, and
/// labels in sentence case. Reads the views' sources, like MinimalListTests,
/// and names anything that slips back. A fill that marks a choice (the
/// category filter that is on) is information, not a wash, and is allowed.
///
/// ADR-008 (fa-mi/dipo-mcp) lets the total keep a glow of the brand's colour
/// behind it. The Royal gold picture (ADR-014) adds its arcs, on the page and
/// in DiPo's card's corner; each is a view of its own (HomeArc, DiPoCardArc),
/// not a wash on a card. ChatGPT's cards also carry a hairline and, by day, a
/// soft shadow; those come from one place, HomeSurface, and no Home view
/// draws its own border or blur.
@MainActor
final class HomeMinimalTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The views Home is drawn from, and the file each lives in.
    private let views: [(name: String, file: String)] = [
        ("HomeHeader", "DiPo/HomeCards.swift"),
        ("BankCardView", "DiPo/HomeCards.swift"),
        ("HomeTotalRow", "DiPo/HomeBalance.swift"),
        ("MonthFlowCard", "HomeSummary.swift"),
        ("RecurringReminderBanner", "DiPo/HomeBanners.swift"),
        ("SetupSalaryBanner", "DiPo/HomeBanners.swift"),
        ("PinnedGoalBanner", "DiPo/HomeBanners.swift"),
        ("NegativeBalanceBanner", "DiPo/HomeBanners.swift"),
        ("TxRow", "DiPo/HomeTransactions.swift"),
        ("DiPoInsightCard", "DiPo/DiPoInsightCard.swift"),
        ("HomeBalanceHero", "DiPo/HomeDesign.swift"),
        ("HomeAccountChips", "DiPo/HomeDesign.swift"),
        ("HomePeriodCard", "DiPo/HomeDesign.swift"),
        ("HomeLadderCard", "DiPo/HomeDesign.swift"),
    ]

    /// The card ADR-008 lets keep a tint of the brand's colour.
    private let tinted: Set<String> = ["HomeBalanceHero"]

    /// A struct's source, from its declaration to its closing brace, with
    /// comments stripped.
    private func source(of name: String, in file: String) throws -> [String] {
        let lines = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
        guard let start = lines.firstIndex(where: { $0.hasPrefix("struct \(name):") }) else {
            XCTFail("struct \(name) not found in \(file)")
            return []
        }
        var depth = 0
        var opened = false
        for i in start..<lines.count {
            for ch in lines[i] {
                if ch == "{" { depth += 1; opened = true }
                if ch == "}" { depth -= 1 }
            }
            if opened && depth == 0 { return Array(lines[start...i]) }
        }
        return Array(lines[start...])
    }

    func testNoBordersWashesOrGlow() throws {
        var found: [String] = []
        for view in views {
            for line in try source(of: view.name, in: view.file) {
                let border = (line.contains(".overlay(") && line.contains(".stroke("))
                    || line.contains("strokeBorder(")
                let wash = !tinted.contains(view.name)
                    && line.contains(".background(") && line.contains(".opacity(")
                let glow = line.contains(".blur(")
                if border || wash || glow {
                    found.append("\(view.name): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertTrue(found.isEmpty, "Home draws no borders, washes or glows:\n\(found.joined(separator: "\n"))")
    }

    /// Every card of ChatGPT's Home wears the one drawn surface.
    func testTheCardsShareOneSurface() throws {
        for name in ["HomeBalanceHero", "HomePeriodCard", "HomeLadderCard", "HomeAccountChips"] {
            let body = try source(of: name, in: "DiPo/HomeDesign.swift").joined(separator: "\n")
            XCTAssertTrue(body.contains(".homeSurface("), name)
        }
        XCTAssertTrue(try source(of: "DiPoInsightCard", in: "DiPo/DiPoInsightCard.swift")
            .joined(separator: "\n").contains(".homeSurface()"))
    }

    /// Home has no row of shortcuts. Add and Analytics went first, as the
    /// tab bar's + and Stats tab (ADR-024); Scan and More followed (ADR-027):
    /// the scan opens by Back Tap / share / Siri (MainTabView), the wallet from
    /// the account chips and from Profile, search from the list, debts from
    /// Plan, and e-money from the wallet.
    func testHomeHasNoShortcutRow() throws {
        let home = try String(contentsOf: root.appendingPathComponent("HomeView.swift"), encoding: .utf8)
        let gold = try String(contentsOf: root.appendingPathComponent("DiPo/HomeRoyalGold.swift"), encoding: .utf8)
        for gone in ["quickActions", "HomeQuickActions", "HomeMoreSheet", "ReceiptScanFlow("] {
            XCTAssertFalse(home.contains(gone), "HomeView: \(gone)")
        }
        for gone in ["struct HomeQuickActions", "struct HomeMoreSheet"] {
            XCTAssertFalse(gold.contains(gone), gone)
        }
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in ["home.quick_scan", "home.quick_more", "home.more_search"] {
                    XCTAssertEqual(loc(key), key, "\(key) left the \(language) table")
                }
            }
        }
        // Each of More's rows still has a way in.
        XCTAssertTrue(home.contains("onOpen: { vm.openWallet() }"), "the wallet, from the chips")
        XCTAssertTrue(home.contains("onOpenSearch:"), "search, from the list")
        let plan = try String(contentsOf: root.appendingPathComponent("PlanView.swift"), encoding: .utf8)
        XCTAssertTrue(plan.contains("row(.obligations"), "debts, from Plan")
        // Scan moved off the + form (ChatGPT's final transaction design); it
        // still opens by Back Tap, the share extension and Siri — all routed
        // through MainTabView's scan cover.
        let tab = try String(contentsOf: root.appendingPathComponent("MainTabView.swift"), encoding: .utf8)
        XCTAssertTrue(tab.contains("ReceiptScanFlow("), "the scan, by Back Tap / share / Siri")
        let wallet = try String(contentsOf: root.appendingPathComponent("DiPo/WalletDeck.swift"), encoding: .utf8)
        XCTAssertTrue(wallet.contains("showEMoney = true"), "e-money, from its card in the wallet")
        // The monthly summary opens from its reminder; ChatGPT draws where
        // else it goes (ADR-027).
    }

    /// The total's label was spaced-out capitals; it reads in sentence case
    /// like every other label.
    func testTheTotalIsLabelledInSentenceCase() throws {
        let row = try source(of: "HomeTotalRow", in: "DiPo/HomeBalance.swift").joined(separator: "\n")
        XCTAssertFalse(row.contains(".uppercased("))
        XCTAssertFalse(row.contains(".tracking("))
    }

    /// Purchase and income go without saying beside a signed amount; a debt
    /// payment, or a type the person named, still gets its line.
    func testOnlyATypeThatAddsSomethingIsShown() {
        for ordinary in ["tx.type.purchase", "Purchase", "tx.type.income", "Income"] {
            XCTAssertFalse(TxRow.showsType(ordinary), ordinary)
        }
        XCTAssertTrue(TxRow.showsType("tx.type.debt_payment"))
        XCTAssertTrue(TxRow.showsType("Debt Payment"))
        XCTAssertTrue(TxRow.showsType("Arisan"))
    }
}
