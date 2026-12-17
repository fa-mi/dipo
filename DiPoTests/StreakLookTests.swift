import XCTest
@testable import DiPo

/// The logging streak after build 198 (ADR-021): the flame on a pill in the
/// header, and in its sheet the figure big, what today still needs, the week
/// as a chain, and the way to the next mark. Also the tab bar, sunk into the
/// home indicator's strip. Rules tested directly; the wiring by reading the
/// sources.
@MainActor
final class StreakLookTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
            .joined(separator: "\n")
    }

    private func day(_ n: Int, _ state: StreakWeek.State) -> StreakWeek.Day {
        StreakWeek.Day(key: "2026-12-\(n)", label: "D\(n)", number: n, state: state, isToday: state == .open)
    }

    // MARK: The next mark

    func testTheNextMarkIsTheFirstPastTheStreak() {
        XCTAssertEqual(StreakWeek.nextMilestone(after: 0), 3)
        XCTAssertEqual(StreakWeek.nextMilestone(after: 2), 3)
        XCTAssertEqual(StreakWeek.nextMilestone(after: 3), 7)
        XCTAssertEqual(StreakWeek.nextMilestone(after: 6), 7)
        XCTAssertEqual(StreakWeek.nextMilestone(after: 7), 14)
        XCTAssertEqual(StreakWeek.nextMilestone(after: 29), 30)
        XCTAssertEqual(StreakWeek.nextMilestone(after: 99), 100)
        XCTAssertNil(StreakWeek.nextMilestone(after: 100))
        XCTAssertEqual(StreakWeek.milestones, StreakWeek.milestones.sorted())
    }

    func testTheWayToTheNextMarkIsSaidPlainly() {
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(StreakWeek.toGo(4, next: 7), "3 hari lagi menuju 7 hari")
            XCTAssertEqual(StreakWeek.toGo(6, next: 7), "1 hari lagi menuju 7 hari")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(StreakWeek.toGo(4, next: 7), "3 more days to 7 days")
            XCTAssertEqual(StreakWeek.toGo(6, next: 7), "1 more day to 7 days")
        }
    }

    // MARK: Today

    func testTheLineSaysWhatTodayStillNeeds() {
        XCTAssertEqual(StreakWeek.todayLineKey(streak: 4, today: .unknown), "streak.today_open")
        XCTAssertEqual(StreakWeek.todayLineKey(streak: 0, today: .unknown), "streak.start")
        XCTAssertEqual(StreakWeek.todayLineKey(streak: 5, today: .logged), "streak.today_done")
        XCTAssertEqual(StreakWeek.todayLineKey(streak: 1, today: .confirmedEmpty), "streak.today_done")
    }

    /// The flame stays grey until today is accounted for (Fahmi chose that
    /// after build 221), and the sheet it opens says why: its own flame is
    /// grey too, and the line names the grey.
    func testTheGreyFlameIsExplained() throws {
        XCTAssertFalse(StreakWeek.isLit(streak: 2, today: .unknown))
        XCTAssertTrue(StreakWeek.isLit(streak: 2, today: .logged))
        XCTAssertTrue(StreakWeek.isLit(streak: 2, today: .confirmedEmpty))
        XCTAssertTrue(StreakWeek.isLit(streak: 0, today: .unknown), "a sprout has nothing to light")

        let streak = try code("DiPo/HomeStreak.swift")
        XCTAssertTrue(streak.contains(".grayscale(lit ? 0 : 1)"))
        let header = try code("DiPo/HomeCards.swift")
        XCTAssertTrue(header.contains(".grayscale(todayDone ? 0 : 1)"))
        XCTAssertTrue(header.contains("loc(\"streak.a11y_not_yet\")"))

        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertTrue(loc("streak.today_open").hasPrefix("Apinya abu-abu karena hari ini belum dicatat."))
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertTrue(loc("streak.today_open").hasPrefix("The flame is grey because today isn't logged yet."))
        }
    }

    // MARK: The chain

    /// A link joins two days next to each other that are both accounted for;
    /// a missed day, today still open, or a day to come breaks it.
    func testTheChainLinksOnlyDaysAccountedForInARow() {
        let week = [day(1, .done), day(2, .missed), day(3, .done), day(4, .done),
                    day(5, .done), day(6, .open), day(7, .ahead)]
        XCTAssertEqual(StreakWeek.links(week), [false, false, true, true, false, false])
        XCTAssertEqual(StreakWeek.links([day(1, .done)]), [])
        XCTAssertEqual(StreakWeek.links([]), [])
    }

    /// The marks and links wear the plan's colour, as Home's other marks do.
    func testTheMarksWearThePlansColour() throws {
        let streak = try code("DiPo/HomeStreak.swift")
        XCTAssertTrue(streak.contains("Circle().fill(brand.mark)"))
        XCTAssertTrue(streak.contains(".foregroundStyle(brand.onMark)"))
        XCTAssertTrue(streak.contains("Circle().strokeBorder(brand.mark, lineWidth: 2)"))
        XCTAssertTrue(streak.contains("StreakWeek.links(days.week)"))
        XCTAssertTrue(streak.contains("StreakWeek.nextMilestone(after: days.streak)"))
        XCTAssertFalse(streak.contains("AppTheme.accent"), "green only through BrandTint, so Royal is gold")
    }

    /// The flame in the header sits on a pill of the card surface.
    func testTheFlameSitsOnAPill() throws {
        let header = try code("DiPo/HomeCards.swift")
        XCTAssertTrue(header.contains(".background(AppTheme.cardDark, in: Capsule())"))
        XCTAssertTrue(header.contains(".grayscale(todayDone ? 0 : 1)"))
    }

    // MARK: The tab bar

    /// Sunk 14 pt into the home indicator's strip on a phone that has one;
    /// never on a phone with a Home button, never more than the strip.
    func testTheTabBarSinksOnlyIntoTheHomeIndicatorStrip() {
        XCTAssertEqual(CustomTabBar.sink(bottomInset: 34), 14)
        XCTAssertEqual(CustomTabBar.sink(bottomInset: 0), 0)
        XCTAssertEqual(CustomTabBar.sink(bottomInset: 20), 0)
        XCTAssertEqual(CustomTabBar.sink(bottomInset: 21), 1)
        XCTAssertEqual(CustomTabBar.sink(bottomInset: 48), 14)
        for inset in stride(from: CGFloat(0), through: 60, by: 1) {
            XCTAssertLessThanOrEqual(CustomTabBar.sink(bottomInset: inset), max(inset - 20, 0))
        }
    }

    func testTheTabBarReadsTheStripFromItsGround() throws {
        let tabs = try code("MainTabView.swift")
        XCTAssertTrue(tabs.contains(".padding(.bottom, -Self.sink(bottomInset: bottomInset))"))
        XCTAssertTrue(tabs.contains(".onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom }"))
    }

    /// The open tab is its filled icon and label in the plan's colour, with
    /// no glow behind it (ADR-023).
    func testNothingIsDrawnBehindTheOpenTab() throws {
        let tabs = try code("MainTabView.swift")
        let start = try XCTUnwrap(tabs.range(of: "struct CustomTabBar"))
        let end = try XCTUnwrap(tabs.range(of: "struct TabRail"))
        let bar = String(tabs[start.lowerBound..<end.lowerBound])
        XCTAssertFalse(bar.contains("RadialGradient"))
        XCTAssertFalse(bar.contains("tabGlow"))
    }

    // MARK: Words

    func testTheWordsInBothLanguages() {
        let keys = ["streak.in_a_row", "streak.in_a_row_one", "streak.today_done", "streak.today_open",
                    "streak.start", "streak.next", "streak.next_one", "streak.title", "streak.a11y_not_yet"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    XCTAssertNotEqual(loc(key), key, "\(language) \(key) is missing")
                }
            }
        }
    }
}
