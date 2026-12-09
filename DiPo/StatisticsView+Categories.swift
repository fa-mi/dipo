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
    /// Against the total, for VoiceOver and the split bar.
    let share: Double
}

/// One part of the split bar across the top of Full analysis parts 4 and 5
/// (ADR-032): a listed category's share of the whole, or, with no category,
/// what the categories the part doesn't list add up to.
struct SplitSegment: Equatable {
    let category: TxCategory?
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

    /// The split bar's parts, left to right in the rows' order: each of the
    /// first `listed` rows at its share of the total, then one part for the
    /// rest when there is a rest. The parts add up to the whole, so a bar of
    /// four categories out of seven doesn't pass the four off as everything.
    static func splitSegments(_ rows: [CategoryBreakdownRow], listed: Int) -> [SplitSegment] {
        var parts = rows.prefix(listed).map { SplitSegment(category: $0.category, share: $0.share) }
        let rest = rows.dropFirst(listed).reduce(0) { $0 + $1.share }
        if rest > 0 { parts.append(SplitSegment(category: nil, share: rest)) }
        return parts
    }

    /// Each part's width in a bar `width` wide with `gap` between parts. A
    /// part too thin to see gets `floor` and the others share what's left
    /// by their shares, so the parts and gaps fill the bar exactly.
    static func splitWidths(_ shares: [Double], width: CGFloat, gap: CGFloat,
                            floor: CGFloat) -> [CGFloat] {
        guard !shares.isEmpty else { return [] }
        let room = max(width - gap * CGFloat(shares.count - 1), 0)
        let total = shares.reduce(0, +)
        guard total > 0 else { return shares.map { _ in 0 } }
        let thin = shares.map { room * CGFloat($0 / total) < floor }
        let thinCount = CGFloat(thin.filter { $0 }.count)
        let wideShare = zip(shares, thin).filter { !$0.1 }.reduce(0) { $0 + $1.0 }
        let wideRoom = max(room - floor * thinCount, 0)
        return zip(shares, thin).map { share, isThin in
            isThin ? floor : (wideShare > 0 ? wideRoom * CGFloat(share / wideShare) : 0)
        }
    }
}
