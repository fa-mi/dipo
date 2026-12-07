import XCTest
@testable import DiPo

/// "See all categories" opens a page of its own (ADR-026), built as ChatGPT
/// drew it in panel 02: the period, the total, one card per category with a
/// neutral bar, and the way back. The figures are made up.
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

    // MARK: The route

    /// "See all categories" opens this page; the link at the foot of the
    /// first page still opens Full analysis.
    func testSeeAllCategoriesHasItsOwnPage() throws {
        let overview = try code("DiPo/StatisticsView+Overview.swift")
        let categories = try XCTUnwrap(body(of: "var overviewCategories", in: overview))
        XCTAssertTrue(categories.contains("appVM.statsPath.append(.categories)"))
        XCTAssertFalse(categories.contains(".append(.analysis)"))
        XCTAssertTrue(try code("StatisticsView.swift").contains("case .categories: categoriesPage"))
        XCTAssertTrue(try code("DiPo/StatisticsView+MainPage.swift").contains("appVM.statsPath.append(.analysis)"))
    }

    // MARK: As drawn

    /// The figures come from `livingCategories`, the bar is ink rather than
    /// the category's colour, the cards wear the drawn surface, and the link
    /// at the foot goes back one step, to Statistics and its period.
    func testThePageIsBuiltAsDrawn() throws {
        let file = try code("DiPo/StatisticsView+Categories.swift")
        let page = try XCTUnwrap(body(of: "var categoriesPage", in: file))
        XCTAssertTrue(page.contains("Self.breakdown(livingCategories)"))
        XCTAssertTrue(page.contains("Text(periodSubtitle)"))
        XCTAssertTrue(page.contains("appVM.statsPath.removeLast()"))
        let row = try XCTUnwrap(body(of: "func breakdownRow(", in: file))
        XCTAssertTrue(row.contains("Capsule().fill(AppTheme.textSecondary)"))
        XCTAssertFalse(row.contains("iconBg"), "the bar is ink, as drawn")
        XCTAssertTrue(row.contains(".homeSurface(radius: AppRadius.lg)"))
        XCTAssertTrue(try XCTUnwrap(body(of: "func breakdownTotal(", in: file))
            .contains(".homeSurface(radius: AppRadius.lg)"))
    }

    // MARK: Words

    func testTheWordsInBothLanguages() {
        let keys = ["stats.category_breakdown", "stats.breakdown_total",
                    "stats.breakdown_sub", "stats.breakdown_back"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(key) in \(language)") }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("stats.category_breakdown"), "Rincian kategori")
            XCTAssertEqual(loc("stats.breakdown_back"), "Kembali ke Statistik")
        }
    }
}
