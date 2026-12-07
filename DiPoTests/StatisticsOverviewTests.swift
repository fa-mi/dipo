import XCTest
@testable import DiPo

/// Statistics v2 (ADR-020): the first page is a calm check-in. One figure
/// (living costs, not a balance), one bar against income, three categories;
/// Royal adds one Smart Insight and Ask DiPo; Free sees no AI and nothing
/// blurred. The rules are tested directly; the wiring by reading the
/// sources, like StatisticsMinimalTests.
@MainActor
final class StatisticsOverviewTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The source with comments taken out, so a sentence about a removed
    /// thing doesn't count as the thing.
    private func code(_ path: String) throws -> String {
        try source(path).components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
            .joined(separator: "\n")
    }

    /// The body of `var name` or `func name(` in `text`, braces balanced.
    private func body(of name: String, in text: String) -> String? {
        guard let start = text.range(of: name) else { return nil }
        var depth = 0, opened = false, out = ""
        for ch in text[start.lowerBound...] {
            out.append(ch)
            if ch == "{" { depth += 1; opened = true }
            if ch == "}" { depth -= 1 }
            if opened && depth == 0 { break }
        }
        return out
    }

    // MARK: The bar and the sentence

    /// No income: no bar and no percentage. Nothing is divided by zero.
    func testNoIncomeMeansNoBar() {
        XCTAssertNil(StatisticsView.overviewRatio(living: 50_000, funds: 0))
        XCTAssertNil(StatisticsView.overviewRatio(living: 0, funds: 0))
        XCTAssertNil(StatisticsView.overviewRatio(living: 50_000, funds: 0.2))
        XCTAssertNil(StatisticsView.overviewRatio(living: 50_000, funds: -1_000))
    }

    func testTheBarIsLivingOverFunds() throws {
        XCTAssertEqual(try XCTUnwrap(StatisticsView.overviewRatio(living: 300_000, funds: 1_000_000)), 0.3,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(StatisticsView.overviewRatio(living: 0, funds: 1_000_000)), 0)
        // Past income: more than 1, drawn full and in orange.
        XCTAssertEqual(try XCTUnwrap(StatisticsView.overviewRatio(living: 1_500_000, funds: 1_000_000)), 1.5,
                       accuracy: 1e-9)
    }

    /// The sentence for a finished period follows the figures, and says
    /// nothing without income.
    func testTheSentenceFollowsTheFigures() {
        XCTAssertEqual(StatisticsView.overviewStatusKey(living: 400_000, funds: 1_000_000)?.ok, true)
        XCTAssertEqual(StatisticsView.overviewStatusKey(living: 1_000_000, funds: 1_000_000)?.ok, true)
        XCTAssertEqual(StatisticsView.overviewStatusKey(living: 1_200_000, funds: 1_000_000)?.ok, false)
        XCTAssertEqual(StatisticsView.overviewStatusKey(living: 1_200_000, funds: 1_000_000)?.key,
                       "stats.overview_status_over")
        XCTAssertNil(StatisticsView.overviewStatusKey(living: 1_200_000, funds: 0))
    }

    // MARK: The figure

    /// The headline is living costs, the same figure the cash book calls
    /// "spending & bills", and never the cash book's closing balance.
    func testTheHeadlineIsLivingCostsNotTheBalance() throws {
        let page = try code("DiPo/StatisticsView+Overview.swift")
        let figures = try XCTUnwrap(body(of: "var overviewFigures", in: page))
        XCTAssertTrue(figures.contains("let living = periodLiving"))
        XCTAssertTrue(figures.contains("Text(money(living))"))
        XCTAssertFalse(figures.contains(".end"), "The cash book's end balance is not spending.")
        XCTAssertFalse(figures.contains("filteredExpenses"), "Expenses include debt paid; the headline is living costs.")
        // The spending figure is said once: the pair is income and the remainder.
        let pair = try XCTUnwrap(body(of: "func overviewPair(", in: page))
        XCTAssertTrue(pair.contains("money(filteredIncome)"))
        XCTAssertFalse(pair.contains("money(living)"))
        // Living costs are the existing rule, not a new sum.
        XCTAssertTrue(try source("DiPo/StatisticsView+Figures.swift")
            .contains("var periodLiving: Double { Self.living(filteredTx, convert: convertedAmount) }"))
    }

    /// Three categories at most, from the same rows the PDF lists.
    func testAtMostThreeCategoriesAndNoRing() throws {
        XCTAssertEqual(StatisticsView.overviewCategoryCount, 3)
        let page = try code("DiPo/StatisticsView+Overview.swift")
        let cats = try XCTUnwrap(body(of: "var overviewCategories", in: page))
        XCTAssertTrue(cats.contains("livingCategories"))
        XCTAssertTrue(cats.contains("rows.prefix(Self.overviewCategoryCount)"))
        XCTAssertFalse(page.contains("SpendDonut"), "No ring on the first page.")
    }

    /// The first page is the overview, in this order; the cards it used to
    /// carry are not on it.
    func testTheFirstPageIsTheOverview() throws {
        let main = try code("DiPo/StatisticsView+MainPage.swift")
        let page = try XCTUnwrap(body(of: "var mainPage", in: main))
        let order = ["header", "overviewSummary", "overviewStatus", "royalInsight", "overviewCategories",
                     "monthlySummaryRow", "detailLink"]
        var last = page.startIndex
        for name in order {
            guard let r = page.range(of: name, range: last..<page.endIndex) else {
                return XCTFail("\(name) missing or out of order")
            }
            last = r.upperBound
        }
        for gone in ["spendHero", "metricStrip", "dualCards", "categoriesCard", "notesCard"] {
            XCTAssertFalse(page.contains(gone), "\(gone) belongs to Full analysis now")
        }
    }

    // MARK: Free and Royal

    /// Free sees no Smart Insight and no Ask DiPo on the first page, and no
    /// blurred card or paywall nudge anywhere in Statistics. In Full analysis
    /// Free reads the one insight Home shows it (part 9, ADR-009), as the
    /// design approved on 2026-12-07 has it; FullAnalysisTests holds that.
    func testFreeSeesNoAIOrBlurOnStatistics() throws {
        let page = try code("DiPo/StatisticsView+Overview.swift")
        let royal = try XCTUnwrap(body(of: "var royalInsight", in: page))
        XCTAssertTrue(royal.contains("if premiumMgr.canAccess(.aiAdvisor)"))
        XCTAssertFalse(royal.contains("else"), "Nothing is drawn for Free.")
        for path in ["DiPo/StatisticsView+Overview.swift", "DiPo/StatisticsView+MainPage.swift",
                     "DiPo/StatisticsView+Details.swift", "DiPo/StatisticsView+Figures.swift",
                     "DiPo/StatisticsView+Analysis.swift"] {
            let text = try code(path)
            XCTAssertFalse(text.contains(".blur("), "\(path) blurs something")
            XCTAssertFalse(text.contains("requestOpenPaywall"), "\(path) nudges to the paywall")
            XCTAssertFalse(text.contains("lockedNotes"), path)
            XCTAssertFalse(text.contains("lockedInsightsOverlay"), path)
        }
        // Ask DiPo and the insight are reached only through royalInsight.
        XCTAssertEqual(page.components(separatedBy: "showAskDiPo = true").count - 1, 1)
        XCTAssertEqual(page.components(separatedBy: "insightCard(").count - 1, 2) // declared once, used once
        // Full analysis's spending analysis is Royal's, and Free sees nothing there.
        let analysis = try code("DiPo/StatisticsView+Analysis.swift")
        XCTAssertTrue(analysis.contains("hasSpending: royal && filteredExpenses > 0"))
        XCTAssertTrue(analysis.contains("let royal = premiumMgr.canAccess(.smartBudget)"))
    }

    /// Royal sees one insight, the top one, and Ask DiPo opens with the same
    /// list Home gives it.
    func testRoyalSeesOneInsightAndAskDiPoGetsTheSameList() throws {
        let page = try code("DiPo/StatisticsView+Overview.swift")
        XCTAssertTrue(page.contains("insightCard(insightFeed.all.first)"))
        let view = try code("StatisticsView.swift")
        XCTAssertTrue(view.contains("AIChatView(initialMessage: nil, insights: insightFeed.all"))
        let home = try code("HomeView.swift")
        XCTAssertTrue(home.contains("SmartInsightFeed.shared.publish(insights: cachedInsights, anomalies: cachedAnomalies)"))
        XCTAssertTrue(home.contains("SmartInsightFeed.shared.publish(insights: [], anomalies: [])"))
        XCTAssertTrue(home.contains("insights: cachedInsights + cachedAnomalies"))
    }

    func testTheFeedKeepsWhatHomeFound() {
        let feed = SmartInsightFeed.shared
        let a = SmartInsight(icon: "a", color: AppTheme.orange, title: "A", body: "a")
        let b = SmartInsight(icon: "b", color: AppTheme.blue, title: "B", body: "b")
        feed.publish(insights: [a], anomalies: [b])
        XCTAssertEqual(feed.all.map(\.title), ["A", "B"])
        feed.publish(insights: [], anomalies: [])
        XCTAssertTrue(feed.all.isEmpty)
    }

    /// The web link opens the same sync screen as Profile, on the same
    /// entitlement the dashboard's Worker checks.
    func testTheWebLinkIsRoyalAndUsesTheSyncScreen() throws {
        let page = try code("DiPo/StatisticsView+Overview.swift")
        let royal = try XCTUnwrap(body(of: "var royalInsight", in: page))
        XCTAssertTrue(royal.contains("if premiumMgr.canAccess(.smartBudget)"))
        XCTAssertTrue(royal.contains("webDashboardLink"))
        XCTAssertTrue(try code("StatisticsView.swift").contains("WebSyncView()"))
        XCTAssertTrue(try code("ProfileView.swift").contains("feature: .smartBudget, title: loc(\"profile.websync\")"))
    }

    // MARK: Nothing lost

    /// Full analysis, Weekly, Trends, a cycle and the export are all still
    /// reached. Full analysis is now the nine parts ChatGPT drew (ADR-025,
    /// FullAnalysisTests); what the first page gave up is in them: the cash
    /// book, the day figures, the trend, the categories and the way to
    /// Weekly and Trends.
    func testEveryRouteAndTheExportRemain() throws {
        let view = try code("StatisticsView.swift")
        for route in ["case .analysis: fullAnalysis", "case .weekly:   weeklyDetail",
                      "case .trends:   trendsDetail", "case .cycle(let s, let e, let label):"] {
            XCTAssertTrue(view.contains(route), route)
        }
        XCTAssertTrue(view.contains("pdfReport: monthlyReport"))
        let main = try code("DiPo/StatisticsView+MainPage.swift")
        XCTAssertTrue(try XCTUnwrap(body(of: "var header", in: main)).contains("showExportSheet = true"))
        XCTAssertTrue(main.contains("appVM.statsPath.append(.analysis)"))
        let analysis = try code("DiPo/StatisticsView+Analysis.swift")
        for piece in ["cashBookLines(book)", "todaySpend", "typicalDailySpend", "netWorthTrend",
                      "Self.breakdown(livingCategories)", "appVM.statsPath.append(.trends)",
                      "appVM.statsPath.append(.weekly)"] {
            XCTAssertTrue(analysis.contains(piece), "\(piece) left Full analysis")
        }
    }

    /// The pay cycle is offered only with a salary schedule; otherwise the
    /// month is shown. Unchanged by the redesign.
    func testThePeriodStillFollowsTheSalarySchedule() throws {
        XCTAssertFalse(StatPeriod.offered(payDay: nil).contains(.payCycle))
        XCTAssertTrue(StatPeriod.offered(payDay: 25).contains(.payCycle))
        XCTAssertTrue(try code("StatisticsView.swift").contains("if payCycleDay != nil { selectedPeriod = .payCycle }"))
    }

    // MARK: Words

    func testTheWordsInBothLanguages() {
        let keys = ["stats.overview_spent", "stats.overview_of_income", "stats.overview_used",
                    "stats.overview_left_pct", "stats.overview_bar_a11y", "stats.overview_income",
                    "stats.overview_left", "stats.overview_over", "stats.overview_status_under",
                    "stats.overview_status_over", "stats.overview_empty", "stats.overview_all_categories",
                    "stats.overview_category_a11y", "stats.overview_insight_title",
                    "stats.overview_insight_empty", "stats.overview_web", "stats.detail_link_sub"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    let text = loc(key)
                    XCTAssertFalse(text.isEmpty, "\(language) \(key)")
                    XCTAssertNotEqual(text, key, "\(language) \(key) is missing")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(String(format: loc("stats.overview_used"), 56), "56% terpakai")
            XCTAssertEqual(String(format: loc("stats.overview_category_a11y"), "Makanan", "Rp 1", 30),
                           "Makanan, Rp 1, 30% dari pengeluaran")
        }
    }
}
