import XCTest
@testable import DiPo

/// The category breakdown: the rows Full analysis draws (ADR-025, part 4).
/// "See all categories" and the page it opened (ADR-026) are gone
/// (ADR-028). The figures are made up.
@MainActor
final class CategoryBreakdownTests: XCTestCase {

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

    // MARK: The figures

    /// Largest first, the total their sum, each bar against the largest.
    func testRowsAreLargestFirstAndMeasuredAgainstTheLargest() {
        let page = StatisticsView.breakdown([
            (category: .transport, amount: 160_000),
            (category: .food, amount: 640_000),
            (category: .shopping, amount: 320_000),
        ])
        XCTAssertEqual(page.total, 1_120_000)
        XCTAssertEqual(page.rows.map(\.category), [TxCategory.food, .shopping, .transport])
        XCTAssertEqual(page.rows.map(\.bar), [1, 0.5, 0.25])
        XCTAssertEqual(page.rows[0].share, 640_000.0 / 1_120_000, accuracy: 1e-9)
    }

    /// A category with nothing in it isn't drawn as zero, and an empty
    /// period divides nothing by zero.
    func testNothingIsNotZero() {
        let page = StatisticsView.breakdown([
            (category: .food, amount: 80_000),
            (category: .health, amount: 0),
        ])
        XCTAssertEqual(page.rows.map(\.category), [TxCategory.food])
        let empty = StatisticsView.breakdown([])
        XCTAssertEqual(empty.total, 0)
        XCTAssertTrue(empty.rows.isEmpty)
    }

    // MARK: No "See all categories"

    /// Fahmi took the link out (ADR-028). The page it opened had no other way
    /// in, so its route and words went with it. The link at the foot of the
    /// first page still opens Full analysis.
    func testThereIsNoSeeAllCategories() throws {
        let overview = try code("DiPo/StatisticsView+Overview.swift")
        let categories = try XCTUnwrap(body(of: "var overviewCategories", in: overview))
        XCTAssertFalse(categories.contains("statsPath.append"), "the card opens nothing")
        XCTAssertFalse(categories.contains("stats.overview_all_categories"))
        XCTAssertTrue(categories.contains("rows.prefix(Self.overviewCategoryCount)"), "three largest stay")
        XCTAssertFalse(try code("StatisticsView.swift").contains("categoriesPage"))
        XCTAssertFalse(try code("DiPo/StatisticsView+Categories.swift").contains("var categoriesPage"))
        let route = try XCTUnwrap(body(of: "enum StatsRoute", in: try code("AppViewModels.swift")))
        XCTAssertFalse(route.contains("case categories"))
        XCTAssertTrue(try code("DiPo/StatisticsView+MainPage.swift").contains("appVM.statsPath.append(.analysis)"))
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in ["stats.overview_all_categories", "stats.category_breakdown",
                            "stats.breakdown_total", "stats.breakdown_sub", "stats.breakdown_back"] {
                    XCTAssertEqual(loc(key), key, "\(key) left the \(language) table")
                }
            }
        }
    }
}
