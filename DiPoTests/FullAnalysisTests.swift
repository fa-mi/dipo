import XCTest
import SwiftData
@testable import DiPo

/// Full analysis in the parts ChatGPT drew (ADR-025): which parts are drawn
/// for Free and for Royal, where each figure comes from, the two pages it
/// still opens, and the monthly summary row on the first page (ADR-027).
/// The figures are made up.
@MainActor
final class FullAnalysisTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The source with comments taken out.
    private func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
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

    private let file = "DiPo/StatisticsView+Analysis.swift"

    // MARK: Which parts

    private var everything: AnalysisContent {
        AnalysisContent(hasRows: true, hasTrend: true, hasCategories: true,
                        hasIncomeCategories: true, royalAnalysis: true,
                        hasSpending: true, hasCommitments: true, hasPatterns: true,
                        hasGoal: true, hasInsight: true)
    }

    /// Royal with a full period reads all ten, in order: the nine drawn,
    /// with money in by category after money out (ADR-030).
    func testRoyalReadsTheTenPartsInOrder() {
        XCTAssertEqual(StatisticsView.analysisSections(everything), AnalysisSection.allCases)
        XCTAssertEqual(AnalysisSection.allCases.map(\.rawValue), Array(1...10))
        XCTAssertEqual(AnalysisSection.whereItCameFrom.rawValue, AnalysisSection.whereItWent.rawValue + 1)
    }

    /// Free never gets parts 6 to 9, whatever the period holds, and the parts
    /// it does get are numbered 1 to 6 with no gap. Money in by category is
    /// Free's too, as the old categories card was.
    func testFreeNeverGetsTheRoyalParts() {
        var free = everything
        free.royalAnalysis = false
        let parts = StatisticsView.analysisSections(free)
        XCTAssertEqual(parts, [.overview, .snapshot, .cashFlow, .whereItWent, .whereItCameFrom,
                               .recommendations])
        XCTAssertFalse(parts.contains { $0.isRoyalAnalysis })
        XCTAssertFalse(AnalysisSection.whereItCameFrom.isRoyalAnalysis)
        XCTAssertEqual(Array(parts.indices.map { $0 + 1 }), [1, 2, 3, 4, 5, 6])
    }

    /// A period with no money in has no part 5.
    func testNoIncomeNoIncomePart() {
        var noIncome = everything
        noIncome.hasIncomeCategories = false
        XCTAssertFalse(StatisticsView.analysisSections(noIncome).contains(.whereItCameFrom))
    }

    /// A part with nothing to say is left out, not drawn empty: an empty
    /// period keeps only the overview, which says it is empty.
    func testAnEmptyPeriodKeepsOnlyTheOverview() {
        XCTAssertEqual(StatisticsView.analysisSections(AnalysisContent()), [.overview])
        var royalNoGoal = everything
        royalNoGoal.hasGoal = false
        royalNoGoal.hasPatterns = false
        XCTAssertFalse(StatisticsView.analysisSections(royalNoGoal).contains(.goal))
        XCTAssertFalse(StatisticsView.analysisSections(royalNoGoal).contains(.patterns))
    }

    /// The last part: Free reads the one insight Home shows, Royal all of
    /// them (ADR-030).
    func testFreeReadsOneInsightRoyalAll() {
        XCTAssertEqual(StatisticsView.analysisInsights([3, 2, 1], royal: false), [3])
        XCTAssertEqual(StatisticsView.analysisInsights([3, 2, 1], royal: true), [3, 2, 1])
        XCTAssertEqual(StatisticsView.analysisInsights([Int](), royal: false), [])
    }

    // MARK: The figures

    /// A row of zero bars is not a trend.
    func testATrendNeedsMoneyInOrOut() {
        let start = Date(timeIntervalSince1970: 0)
        let end = start.addingTimeInterval(86_400 * 30)
        let empty = CycleTrendPoint(label: "A", start: start, end: end, income: 0, expense: 0, txCount: 0)
        let spent = CycleTrendPoint(label: "B", start: start, end: end, income: 0, expense: 75_000, txCount: 3)
        XCTAssertFalse(StatisticsView.trendHasData([empty, empty]))
        XCTAssertTrue(StatisticsView.trendHasData([empty, spent]))
        XCTAssertFalse(StatisticsView.trendHasData([]))
    }

    /// The transactions tile counts as a trend bar does: no moves between
    /// own accounts, no debt paid, no money put away.
    func testTheTransactionCountFollowsTheTrendsRule() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema,
                                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        func tx(_ amount: Double, _ cat: TxCategory, _ subtype: TxSubtype = .normal) -> TxRecord {
            let t = TxRecord(name: "X", date: .now, amount: amount,
                             type: amount < 0 ? "tx.type.purchase" : "tx.type.income", icon: "X",
                             iconBgHex: cat.iconBg, category: cat, currency: "IDR", subtype: subtype)
            container.mainContext.insert(t)
            return t
        }
        let rows = [tx(-25_000, .food), tx(-40_000, .transport), tx(900_000, .salary),
                    tx(-300_000, .debtPayment), tx(-200_000, .investment),
                    tx(-150_000, .other, .transfer)]
        XCTAssertEqual(StatisticsView.countedRows(rows), 3)
        // One rule, shared with the trend's bars.
        let figures = try code("DiPo/StatisticsView+Figures.swift")
        XCTAssertTrue(figures.contains("txCount: Self.countedRows(rows)"))
        XCTAssertTrue(try code(file).contains("Self.countedRows(filteredTx)"))
    }

    /// Money in by category counts what the overview's income counts: real
    /// income only, not transfers or refunds. The rows add up to it.
    func testIncomeByCategoryAddsUpToTheIncome() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema,
                                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        func tx(_ amount: Double, _ cat: TxCategory, _ subtype: TxSubtype = .normal) -> TxRecord {
            let t = TxRecord(name: "X", date: .now, amount: amount,
                             type: amount < 0 ? "tx.type.purchase" : "tx.type.income", icon: "X",
                             iconBgHex: cat.iconBg, category: cat, currency: "IDR", subtype: subtype)
            container.mainContext.insert(t)
            return t
        }
        let rows = [tx(800_000, .salary), tx(200_000, .salary), tx(300_000, .freelance),
                    tx(45_000, .food, .refund), tx(150_000, .other, .transfer), tx(-60_000, .food)]
        let page = StatisticsView.breakdown(StatisticsView.incomeByCategory(rows, convert: { $0.amount }))
        XCTAssertEqual(page.rows.map(\.category), [TxCategory.salary, .freelance])
        XCTAssertEqual(page.rows.map(\.amount), [1_000_000, 300_000])
        XCTAssertEqual(page.total, StatisticsView.income(rows, convert: { $0.amount }))
        XCTAssertEqual(page.rows.map(\.bar), [1, 0.3])
    }

    // MARK: The split bar (ADR-032)

    /// Part 4 lists four categories; its bar shows them against all of
    /// spending, with the rest as one faint part at the end. Part 5 lists
    /// every category, so its bar has no rest. Either way the parts add up
    /// to the whole.
    func testTheSplitBarShowsTheWhole() {
        let page = StatisticsView.breakdown([(.food, 400), (.shopping, 300), (.bills, 150),
                                             (.transport, 100), (.health, 50)])
        let four = StatisticsView.splitSegments(page.rows, listed: 4)
        XCTAssertEqual(four.map(\.category), [.food, .shopping, .bills, .transport, nil])
        for (share, expected) in zip(four.map(\.share), [0.4, 0.3, 0.15, 0.1, 0.05]) {
            XCTAssertEqual(share, expected, accuracy: 1e-9)
        }
        XCTAssertEqual(four.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-9)

        let every = StatisticsView.splitSegments(page.rows, listed: page.rows.count)
        XCTAssertEqual(every.map(\.category), page.rows.map(\.category))
        XCTAssertEqual(every.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-9)
        XCTAssertTrue(StatisticsView.splitSegments([], listed: 4).isEmpty)
    }

    /// The parts and the gaps fill the bar exactly; a sliver still shows.
    func testTheSplitBarFillsItsWidth() {
        let widths = StatisticsView.splitWidths([0.6, 0.395, 0.005], width: 303, gap: 3, floor: 3)
        XCTAssertEqual(widths.count, 3)
        XCTAssertEqual(widths[2], 3)
        XCTAssertEqual(widths.reduce(0, +) + 3 * 2, 303, accuracy: 1e-6)
        XCTAssertGreaterThan(widths[0], widths[1])
        XCTAssertEqual(StatisticsView.splitWidths([1], width: 200, gap: 3, floor: 3), [200])
        XCTAssertTrue(StatisticsView.splitWidths([], width: 200, gap: 3, floor: 3).isEmpty)
    }

    // MARK: Where each part's figures come from

    func testEachPartReadsTheScreensOwnFigures() throws {
        let page = try code(file)
        let overview = try XCTUnwrap(body(of: "func analysisOverview(", in: page))
        for source in ["periodLiving", "livingFunds", "filteredIncome",
                       "Self.overviewRatio(living: living, funds: funds)", "PeriodCashBook.usedPct(ratio: ratio)",
                       "analysisCashBook(book)"] {
            XCTAssertTrue(overview.contains(source), "overview: \(source)")
        }
        XCTAssertTrue(try XCTUnwrap(body(of: "func analysisCashBook(", in: page)).contains("cashBookLines(book)"))
        let snapshot = try XCTUnwrap(body(of: "var analysisSnapshot", in: page))
        for source in ["todaySpend", "typicalDailySpend", "livingFunds - periodLiving"] {
            XCTAssertTrue(snapshot.contains(source), "snapshot: \(source)")
        }
        XCTAssertTrue(try XCTUnwrap(body(of: "var analysisCashFlow", in: page)).contains("netWorthTrend"))
        XCTAssertTrue(try XCTUnwrap(body(of: "var analysisWhereItWent", in: page))
            .contains("Self.breakdown(livingCategories)"))
        XCTAssertTrue(try XCTUnwrap(body(of: "var analysisWhereItCameFrom", in: page))
            .contains("Self.breakdown(analysisIncomeCategories)"))
        XCTAssertTrue(try XCTUnwrap(body(of: "var analysisIncomeCategories", in: page))
            .contains("Self.incomeByCategory(filteredTx, convert: convertedAmount)"))
        let spending = try XCTUnwrap(body(of: "var analysisSpending", in: page))
        for source in ["weeklyAverage", "dailyAllowance", "irregularSpend", "isPartialWeeklyPeriod"] {
            XCTAssertTrue(spending.contains(source), "spending: \(source)")
        }
        let commitments = try XCTUnwrap(body(of: "var analysisCommitments", in: page))
        XCTAssertTrue(commitments.contains("commitmentReview"))
        XCTAssertTrue(commitments.contains("RecurringDateEngine.nextDueDate(dayOfMonth:"))
        XCTAssertTrue(commitments.contains("compact: true"))
        XCTAssertTrue(try XCTUnwrap(body(of: "var analysisPatterns", in: page)).contains("patternRows"))
        let goal = try XCTUnwrap(body(of: "var analysisGoalImpact", in: page))
        XCTAssertTrue(goal.contains("review.monthsSaved"))
        // The same goal the commitments are priced against.
        XCTAssertTrue(page.contains("savingsGoals.first { !$0.isCompleted }"))
        XCTAssertTrue(try code("CommitmentPriority.swift").contains("let goal = goals.first { !$0.isCompleted }"))
        XCTAssertTrue(try XCTUnwrap(body(of: "func analysisRecommendations(", in: page))
            .contains("insightFeed.all"))
    }

    /// The gates are the ones the replaced cards had: Royal's analysis behind
    /// `smartBudget`, Royal's insight list behind `aiAdvisor`, as on Home.
    func testTheGatesAreUnchanged() throws {
        let page = try code(file)
        let content = try XCTUnwrap(body(of: "var analysisContent", in: page))
        XCTAssertTrue(content.contains("premiumMgr.canAccess(.smartBudget)"))
        let part = try XCTUnwrap(body(of: "func analysisPart(", in: page))
        XCTAssertTrue(part.contains("premiumMgr.canAccess(.aiAdvisor)"))
        XCTAssertTrue(try code("HomeView.swift").contains("premiumMgr.canAccess(.aiAdvisor)"))
        // No locked or blurred card anywhere on the page.
        for gone in [".blur(", "lockedPlan", "PaywallView", "showPaywall"] {
            XCTAssertFalse(page.contains(gone), gone)
        }
    }

    // MARK: As drawn

    /// Bars in ink, except parts 4 and 5, whose bars wear the category's
    /// own colour, the one its icon wears, never one by rank (ADR-032); one
    /// hue per meaning (green in, red out); no gradient wash; no total in
    /// parts 4 and 5 (ADR-031); the page column clamped to the screen.
    func testThePageIsDrawnAsDrawn() throws {
        let page = try code(file)
        XCTAssertFalse(page.contains("iconBg"), "a category's colour comes from TxCategory.color")
        XCTAssertFalse(page.contains("LinearGradient"))
        let row = try XCTUnwrap(body(of: "func analysisRow(", in: page))
        XCTAssertTrue(row.contains("tint: Color = AppTheme.textSecondary"))
        XCTAssertTrue(row.contains("Capsule().fill(tint)"))
        let card = try XCTUnwrap(body(of: "func analysisCategoryCard(", in: page))
        XCTAssertTrue(card.contains("icon: row.category.icon, tint: row.category.color"))
        let split = try XCTUnwrap(body(of: "func analysisSplitBar(", in: page))
        XCTAssertTrue(split.contains("item.0.category?.color"))
        for part in ["var analysisWhereItWent", "var analysisWhereItCameFrom"] {
            let text = try XCTUnwrap(body(of: part, in: page))
            XCTAssertTrue(text.contains("analysisCategoryCard("), part)
            XCTAssertFalse(text.contains(".total"), "\(part) shows no total")
        }
        let flow = try XCTUnwrap(body(of: "var analysisCashFlow", in: page))
        XCTAssertTrue(flow.contains("analysisBar(p.income, of: top, AppTheme.accent)"))
        XCTAssertTrue(flow.contains("analysisBar(p.expense, of: top, AppTheme.red"))
        let full = try XCTUnwrap(body(of: "var fullAnalysis", in: page))
        XCTAssertTrue(full.contains("Self.analysisSections(analysisContent)"))
        XCTAssertTrue(full.contains(".containerRelativeFrame(.horizontal)"))
        XCTAssertTrue(full.contains("loc(\"stats.detail_title\")"))
    }

    // MARK: Nothing lost

    /// Weekly and Trends were reached only from Full analysis: they still
    /// are. Full analysis isn't the monthly summary. ("See all categories"
    /// and its page are gone, ADR-028; CategoryBreakdownTests checks that.)
    func testThePagesItOpensRemain() throws {
        let page = try code(file)
        XCTAssertTrue(page.contains("appVM.statsPath.append(.trends)"))
        XCTAssertTrue(page.contains("appVM.statsPath.append(.weekly)"))
        XCTAssertFalse(page.contains(".append(.categories)"))
        XCTAssertFalse(page.contains("requestOpenMonthlyRecap"))
        let view = try code("StatisticsView.swift")
        XCTAssertTrue(view.contains("case .analysis: fullAnalysis"))
    }

    // MARK: Monthly summary

    /// One row on the first page, under the categories, that opens the recap
    /// the reminder opens: the month just ended, its own sheet.
    func testTheMonthlySummaryRowOpensTheRecap() throws {
        let overview = try code("DiPo/StatisticsView+Overview.swift")
        let row = try XCTUnwrap(body(of: "var monthlySummaryRow", in: overview))
        XCTAssertTrue(row.contains("NotificationCenter.default.post(name: .requestOpenMonthlyRecap"))
        XCTAssertTrue(row.contains("MonthlyRecap.lastFinishedMonth(before: .now)"))
        XCTAssertTrue(try code("MainTabView.swift").contains("publisher(for: .requestOpenMonthlyRecap)"))
        let main = try code("DiPo/StatisticsView+MainPage.swift")
        let page = try XCTUnwrap(body(of: "var mainPage", in: main))
        let categories = try XCTUnwrap(page.range(of: "overviewCategories"))
        let monthly = try XCTUnwrap(page.range(of: "monthlySummaryRow"))
        XCTAssertLessThan(categories.lowerBound, monthly.lowerBound)
    }

    // MARK: Words

    func testTheWordsInBothLanguages() {
        var keys = AnalysisSection.allCases.map(\.titleKey)
        keys += ["analysis.snapshot_tag", "analysis.by_period", "analysis.by_month",
                 "analysis.top_categories", "analysis.royal", "analysis.royal_insights",
                 "analysis.your_insight", "analysis.living", "analysis.living_sub",
                 "analysis.cash_book", "analysis.transactions", "analysis.outflow",
                 "analysis.trend_note", "analysis.trend_note_running", "analysis.trend_a11y",
                 "analysis.weekly_sub", "analysis.categories_note", "analysis.pace",
                 "analysis.due", "analysis.see_breakdown", "analysis.goal_of", "analysis.goal_note",
                 "analysis.by_category", "analysis.income_note", "analysis.income_a11y",
                 "analysis.split_a11y", "analysis.split_rest", "analysis.split_rest_note",
                 "stats.monthly_summary", "stats.monthly_summary_sub"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                    XCTAssertFalse(loc(key).isEmpty, "\(key) in \(language)")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("stats.monthly_summary"), "Ringkasan bulanan")
            XCTAssertEqual(String(format: loc("stats.monthly_summary_sub"), "November 2026"),
                           "Lihat rekap November 2026")
            XCTAssertEqual(String(format: loc("analysis.goal_of"), "Rp 1", "Rp 2"), "Rp 1 dari Rp 2")
            XCTAssertEqual(loc("analysis.where_it_came_from"), "Dari mana uangmu datang")
            XCTAssertEqual(String(format: loc("analysis.income_a11y"), "Gaji", "Rp 1", 70),
                           "Gaji, Rp 1, 70% dari pemasukan")
        }
    }
}
