import XCTest
@testable import DiPo

/// Smart Budget's forecast for a group the monthly expenses still to come
/// will push past its limit. It used to read "Will go Rp … over", which named
/// no limit and no reason. The words now say what is passed and why.
@MainActor
final class BudgetForecastWordsTests: XCTestCase {

    func testTheBadgeNamesTheLimit() {
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(String(format: loc("budget.will_go_over_short"), "Rp 50.371"),
                           "Akan lewat batas Rp 50.371")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(String(format: loc("budget.will_go_over_short"), "Rp 50.371"),
                           "Will pass its limit by Rp 50.371")
        }
    }

    /// The line under it says why: the monthly expenses not yet taken.
    func testTheLineSaysWhy() {
        for key in ["budget.bills_card_over", "budget.bills_will_over"] {
            LanguageManager.shared.withLanguage(.indonesian) {
                XCTAssertEqual(String(format: loc(key), "Rp 2.150.120", "Kebutuhan", "Rp 50.371"),
                               "Rp 2.150.120 pengeluaran bulanan belum terpotong. Setelah terpotong, Kebutuhan lewat Rp 50.371 dari batas.",
                               key)
            }
            LanguageManager.shared.withLanguage(.english) {
                XCTAssertEqual(String(format: loc(key), "Rp 2.150.120", "Needs", "Rp 50.371"),
                               "Rp 2.150.120 in monthly expenses is still to come. Once it's paid, Needs goes Rp 50.371 past its limit.",
                               key)
            }
        }
    }

    /// The amount past the limit is worked out from the figures on screen,
    /// so they add up: Rp 3.900.250 spent and Rp 2.150.120 to come against
    /// Rp 6.000.000 is Rp 50.370 over, not the Rp 50.371 the unrounded
    /// difference rounded to.
    func testTheOverAmountAddsUpOnScreen() {
        XCTAssertEqual(BudgetGroupMath.past(6_000_000, by: [3_900_250.4, 2_150_120.4]), 50_370)
        XCTAssertEqual(BudgetGroupMath.past(1_200_000, by: [1_345_600.4]), 145_600)
        // A currency shown with cents rounds each part to the cent.
        XCTAssertEqual(BudgetGroupMath.past(100, by: [12.346, 90.004], unit: 0.01), 2.35, accuracy: 0.000_1)
        XCTAssertEqual(CurrencyManager.minorUnit("IDR"), 1)
        XCTAssertEqual(CurrencyManager.minorUnit("usd"), 0.01)
    }
}
