import XCTest
import SwiftUI
@testable import DiPo

/// ChatGPT's Home (ADR-008, fa-mi/dipo-mcp): the total's trend worked back
/// from the transactions, its chart, and the brand's colour for each plan.
/// Example figures only.
@MainActor
final class HomeDesignTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }

    /// Saturday 5 December 2026, mid-morning.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10))!
    }

    private func daysAgo(_ n: Int) -> Date {
        calendar.date(byAdding: .day, value: -n, to: now)!
    }

    // MARK: The trend

    /// Thirty days back to today, ending on today's total; each day is the
    /// total less what moved after it.
    func testTheTrendIsWorkedBackFromToday() throws {
        let trend = try XCTUnwrap(BalanceTrend.make(
            total: 1_000,
            flows: [(daysAgo(40), 500), (daysAgo(10), -200), (daysAgo(2), 300)],
            now: now, calendar: calendar))
        XCTAssertEqual(trend.points.count, 31)
        XCTAssertEqual(trend.points.last, 1_000)
        XCTAssertEqual(trend.points.first, 900, "before the -200 and the +300")
        XCTAssertEqual(trend.points[27], 700, "the end of the day before the +300")
        XCTAssertEqual(trend.points[28], 1_000)
        XCTAssertEqual(try XCTUnwrap(trend.change), 100.0 / 900.0, accuracy: 0.0001)
        XCTAssertEqual(trend.delta, 100, "the bubble at the line's end")
    }

    /// The flows may come in any order; a longer range reaches further back
    /// and ends on the same total.
    func testTheRangeReachesBackAndOrderDoesNotMatter() throws {
        let flows: [(date: Date, amount: Double)] = [(daysAgo(2), 300), (daysAgo(400), 50),
                                                     (daysAgo(40), 500), (daysAgo(10), -200)]
        let month = try XCTUnwrap(BalanceTrend.make(total: 1_000, flows: flows, now: now, calendar: calendar))
        XCTAssertEqual(month.points.first, 900)
        let year = try XCTUnwrap(BalanceTrend.make(total: 1_000, flows: flows, days: HomeRange.oneYear.days,
                                                   now: now, calendar: calendar))
        XCTAssertEqual(year.points.count, 366)
        XCTAssertEqual(year.points.last, 1_000)
        XCTAssertEqual(year.points.first, 400, "before the +500, the -200 and the +300")
        XCTAssertEqual(year.delta, 600)
        XCTAssertEqual(HomeRange.allCases.map(\.days), [30, 91, 182, 365])
    }

    /// An account newer than a month has no month-ago total to compare with,
    /// so the line is drawn and no percentage is said.
    func testANewerAccountSaysNoChange() throws {
        let trend = try XCTUnwrap(BalanceTrend.make(
            total: 1_000, flows: [(daysAgo(5), 400)], now: now, calendar: calendar))
        XCTAssertEqual(trend.points.first, 600)
        XCTAssertNil(trend.change)
        XCTAssertNil(trend.delta, "no total that long ago to measure from")
    }

    /// From nothing or less, a percentage means nothing.
    func testNoChangeFromNothingOrLess() throws {
        let trend = try XCTUnwrap(BalanceTrend.make(
            total: 100, flows: [(daysAgo(40), 50), (daysAgo(5), 200)], now: now, calendar: calendar))
        XCTAssertEqual(trend.points.first, -100)
        XCTAssertNil(trend.change)
    }

    func testNoTransactionsNoTrend() {
        XCTAssertNil(BalanceTrend.make(total: 1_000, flows: [], now: now, calendar: calendar))
    }

    // MARK: The chart

    /// Low values sit low, high ones high, with room for the dot; a flat
    /// line runs through the middle.
    func testTheChartSpansItsBox() {
        let size = CGSize(width: 100, height: 58)
        let rising = TrendChart.positions([0, 10], in: size)
        XCTAssertEqual(rising.map(\.x), [0, 100])
        XCTAssertEqual(rising.map(\.y), [54, 4])
        XCTAssertEqual(TrendChart.positions([5, 5], in: size).map(\.y), [29, 29])
        XCTAssertTrue(TrendChart.positions([5], in: size).isEmpty, "one point is no line")
    }

    /// The curve keeps within the days' own heights: smoothing draws no peak
    /// or dip the money never had.
    func testTheSmoothLineInventsNoPeak() {
        let size = CGSize(width: 300, height: 58)
        let box = TrendChart.path([0, 10, 10, 0, 5, 5, 10], in: size).boundingRect
        XCTAssertGreaterThanOrEqual(box.minY, 4 - 0.01)
        XCTAssertLessThanOrEqual(box.maxY, 54 + 0.01)
        XCTAssertEqual(box.width, 300, accuracy: 0.01)
    }

    // MARK: The logo

    /// ChatGPT's mark fills its frame at its own proportions (100 by 90).
    func testTheMarkKeepsItsProportions() {
        let box = DiPoMarkShape().path(in: CGRect(x: 0, y: 0, width: 100, height: 90)).boundingRect
        XCTAssertEqual(box.minX, 0, accuracy: 0.5)
        XCTAssertEqual(box.minY, 0, accuracy: 0.5)
        XCTAssertEqual(box.width, 100, accuracy: 0.5)
        XCTAssertEqual(box.height, 90, accuracy: 0.5)
        let wide = DiPoMarkShape().path(in: CGRect(x: 0, y: 0, width: 300, height: 90)).boundingRect
        XCTAssertEqual(wide.width, 100, accuracy: 0.5, "never stretched")
        XCTAssertEqual(wide.midX, 150, accuracy: 0.5, "centred")
    }

    /// The half-moon sits on the left, from a little above the middle to the
    /// foot; the D spans the whole height. Free colours them apart.
    func testTheMarksPartsSitAsDrawn() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 90)
        let leaf = DiPoMarkShape(part: .leaf).path(in: rect).boundingRect
        XCTAssertEqual(leaf.minX, 0, accuracy: 0.5)
        XCTAssertEqual(leaf.maxX, 28.3, accuracy: 0.5)
        XCTAssertEqual(leaf.minY, 36, accuracy: 0.5)
        XCTAssertEqual(leaf.maxY, 90, accuracy: 0.5)
        let bowl = DiPoMarkShape(part: .bowl).path(in: rect).boundingRect
        XCTAssertEqual(bowl.minX, 7, accuracy: 0.5)
        XCTAssertEqual(bowl.height, 90, accuracy: 0.5)
        XCTAssertFalse(DiPoMarkShape(part: .bowl).path(in: rect).contains(CGPoint(x: 10, y: 60)),
                       "the half-moon's place is not the D's")
        XCTAssertTrue(DiPoMarkShape(part: .leaf).path(in: rect).contains(CGPoint(x: 10, y: 60)))
        XCTAssertFalse(DiPoMarkShape().path(in: rect).contains(CGPoint(x: 55, y: 46)), "the counter is open")
    }

    // MARK: The brand's colour

    /// Free wears DiPo's green and Royal the gold, from one place.
    func testThePlanPicksTheBrandsColour() {
        let free = BrandTint(isRoyal: false), royal = BrandTint(isRoyal: true)
        XCTAssertEqual(free.mark, AppTheme.accent)
        XCTAssertEqual(free.ink, AppTheme.accentText)
        XCTAssertEqual(free.onMark, AppTheme.onVividFill)
        XCTAssertEqual(royal.mark, AppTheme.royalGold)
        XCTAssertEqual(royal.ink, AppTheme.royalGoldText)
        XCTAssertEqual(royal.onMark, AppTheme.onRoyalFill)
        XCTAssertEqual(royal.shine, AppTheme.royalGoldLight)
        XCTAssertEqual(free.shine, AppTheme.flowWillow)
        // The +'s metal is the splash logo's (ADR-019), light at the top.
        XCTAssertEqual(royal.metal, [AppTheme.royalMetalLight, AppTheme.royalMetalDeep])
        XCTAssertEqual(free.metal, [AppTheme.flowMint, AppTheme.accent])
    }

    /// No view on Home asks for the plan itself: the tint is set once, in
    /// MainTabView, and read from the environment.
    func testTheTintIsSetOnce() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let tabs = try String(contentsOf: root.appendingPathComponent("MainTabView.swift"), encoding: .utf8)
        XCTAssertTrue(tabs.contains(".environment(\\.brandTint, BrandTint(isRoyal: premium.plan == .royal))"))
        let design = try String(contentsOf: root.appendingPathComponent("DiPo/HomeDesign.swift"), encoding: .utf8)
        XCTAssertFalse(design.contains("PremiumManager"))
    }
}
