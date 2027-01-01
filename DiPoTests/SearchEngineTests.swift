import XCTest
@testable import DiPo

/// Search runs once per question and hands back only the rows it shows.
@MainActor
final class SearchEngineTests: XCTestCase {

    private func tx(_ name: String, _ amount: Double, daysAgo: Double, _ cat: TxCategory = .food) -> TxRecord {
        TxRecord(name: name, date: Date().addingTimeInterval(-daysAgo * 86_400), amount: amount,
                 type: "tx.type.purchase", icon: "circle", iconBgHex: cat.iconBg, category: cat, currency: "IDR")
    }
    private let raw = { (t: TxRecord) in t.amount }

    func testNewestFirstGroupedByDayAndLimited() {
        let all = (0..<10).map { tx("Makan \($0)", -10_000, daysAgo: Double($0) / 2) }   // two a day
        let r = SearchEngine.run(all, query: "", range: nil, category: nil, sort: .newest, limit: 5, convert: raw)
        XCTAssertEqual(r.count, 10)
        XCTAssertEqual(r.hidden, 5)
        XCTAssertEqual(r.groups.flatMap(\.txs).map(\.name), ["Makan 0", "Makan 1", "Makan 2", "Makan 3", "Makan 4"])
        XCTAssertTrue(zip(r.groups, r.groups.dropFirst()).allSatisfy { $0.day > $1.day })
        XCTAssertEqual(r.total, -100_000, accuracy: 0.01)       // the total covers every match
    }

    func testQueryCategoryAndAmountOrder() {
        let all = [tx("Gaji", 4_000_000, daysAgo: 1, .salary), tx("Bensin", -50_000, daysAgo: 2, .transport),
                   tx("Makan", -20_000, daysAgo: 3), tx("Makan malam", -80_000, daysAgo: 4)]
        let q = SearchEngine.run(all, query: "makan", range: nil, category: nil, sort: .largest, limit: 10, convert: raw)
        XCTAssertEqual(q.groups.flatMap(\.txs).map(\.name), ["Makan malam", "Makan"])
        XCTAssertEqual(q.groups.count, 1, "by amount: one flat list")
        let c = SearchEngine.run(all, query: "", range: nil, category: .transport, sort: .newest, limit: 10, convert: raw)
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(Set(c.categories), [.salary, .transport, .food], "pills list the whole period")
    }

    /// Money out and in by Statistics' rules: a salary, a loan paid back and
    /// both legs of a move between accounts are not netted into spending.
    /// The old single sum showed "+Rp 7.128.500" for a period that spent
    /// Rp 7.971.500.
    func testSummarySplitsOutAndInAndLeavesTransfersOut() {
        func t(_ name: String, _ amount: Double, _ cat: TxCategory, _ sub: TxSubtype = .normal) -> TxRecord {
            TxRecord(name: name, date: Date().addingTimeInterval(-86_400), amount: amount, type: "tx.type.purchase",
                     icon: "circle", iconBgHex: cat.iconBg, category: cat, currency: "IDR", subtype: sub)
        }
        let all = [t("Gaji", 10_000_000, .salary), t("Repaid by Mom", 5_000_000, .incomeOther, .transfer),
                   t("Belanja", -7_971_500, .food), t("Ke OVO", -50_000, .other, .transfer),
                   t("Dari BRI", 50_000, .other, .transfer), t("Refund", 20_000, .food, .refund)]
        let r = SearchEngine.run(all, query: "", range: nil, category: nil, sort: .newest, limit: 50, convert: raw)
        XCTAssertEqual(r.spent, 7_951_500, accuracy: 0.01)
        XCTAssertEqual(r.received, 10_000_000, accuracy: 0.01)
        XCTAssertEqual(r.count, 6, "every row is still listed")
    }

    /// A row swiped away leaves the results at once, and a day left empty
    /// goes with it.
    func testRemoveTakesRowsAndEmptyDaysOff() {
        let all = [tx("Kopi", -23_500, daysAgo: 0), tx("Roti", -7_250, daysAgo: 0.01),
                   tx("Bensin", -41_000, daysAgo: 2)]
        var r = SearchEngine.run(all, query: "", range: nil, category: nil, sort: .newest, limit: 10, convert: raw)
        XCTAssertEqual(r.groups.count, 2)
        r.remove([all[0].id])
        XCTAssertEqual(r.groups.flatMap(\.txs).map(\.name), ["Roti", "Bensin"])
        XCTAssertEqual(r.count, 2)
        r.remove([all[2].id])
        XCTAssertEqual(r.groups.count, 1, "an empty day has no header left")
        XCTAssertEqual(r.count, 1)
    }

    /// Search offers the same swipe and the same confirm as Home's list.
    func testSearchRowsSwipeToDeleteWithTheConfirm() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DiPo/SearchView.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(src.contains("SwipeToDeleteRow("))
        XCTAssertTrue(src.contains("onDelete: { pendingDelete = tx }"), "a swipe asks first")
        XCTAssertTrue(src.contains("DeleteTransactionSheet("))
        XCTAssertTrue(src.contains("deleteTransactionWithGoalRollback(tx, context: context)"))
    }

    func testShowMoreStringInBothLanguages() {
        for lang in LanguageManager.Language.allCases {
            LanguageManager.shared.withLanguage(lang) {
                for key in ["search.show_more", "search.spent", "search.received", "search.sum_note"] {
                    XCTAssertNotEqual(loc(key), key)
                }
            }
        }
    }
}
