import SwiftUI

// Part of StatisticsView: the category breakdown, the rows Full analysis
// draws in "Where your money went" (ADR-025, part 4).
//
// It had a page of its own, opened by "See all categories" (ADR-026).
// Fahmi took that link out on 2026-12-08 (ADR-028), which left the page with
// no way in, so the page went too. The arithmetic stays: every figure comes
// from `livingCategories`, and this adds nothing beyond the sum and the bar
// lengths below.

/// One category's row in the breakdown.
struct CategoryBreakdownRow: Equatable {
    let category: TxCategory
    let amount: Double
    /// Against the largest category: 1 for the first row, as drawn.
    let bar: Double
    /// Against the total, for VoiceOver.
    let share: Double
}

extension StatisticsView {

    /// The total and rows, from `livingCategories` as it stands:
    /// largest first, the total their sum. A category with nothing in it
    /// isn't in the list, so it isn't drawn as zero.
    static func breakdown(_ rows: [(category: TxCategory, amount: Double)])
        -> (total: Double, rows: [CategoryBreakdownRow]) {
        let kept = rows.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }
        let total = kept.reduce(0) { $0 + $1.amount }
        let largest = kept.first?.amount ?? 0
        return (total, kept.map { row in
            CategoryBreakdownRow(category: row.category, amount: row.amount,
                                 bar: largest > 0 ? row.amount / largest : 0,
                                 share: total > 0 ? row.amount / total : 0)
        })
    }
}
