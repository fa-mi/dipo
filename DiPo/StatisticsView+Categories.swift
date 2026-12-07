import SwiftUI

// Part of StatisticsView: the page "See all categories" opens (ADR-026,
// fa-mi/dipo-mcp). Built as ChatGPT drew it in
// desain/chatgpt/2026-12-06-home-navigation-share-report.html, panel 02
// "Category Breakdown":
//   - the period, in a small pill;
//   - a card with the total, and a line saying what it covers;
//   - one card per category, largest first: its name, its amount, and a
//     neutral bar measured against the largest;
//   - "Back to Statistics" under them.
// The period and the cards counted are the Statistics page's own, and every
// figure comes from `livingCategories`; this page adds no arithmetic beyond
// the sum and the bar lengths below.

/// One category's row on the breakdown page.
struct CategoryBreakdownRow: Equatable {
    let category: TxCategory
    let amount: Double
    /// Against the largest category: 1 for the first row, as drawn.
    let bar: Double
    /// Against the total, for VoiceOver.
    let share: Double
}

extension StatisticsView {

    /// The page's total and rows, from `livingCategories` as it stands:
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

    var categoryBreakdown: some View {
        let page = Self.breakdown(livingCategories)
        return ZStack {
            AppTheme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(periodSubtitle)
                        .font(.system(.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppTheme.cardMid, in: Capsule())

                    breakdownTotal(page.total)
                        .padding(.top, 4)
                        .padding(.bottom, 4)

                    ForEach(page.rows, id: \.category) { row in
                        breakdownRow(row)
                    }

                    Button {
                        HapticManager.shared.tap()
                        if !appVM.statsPath.isEmpty { appVM.statsPath.removeLast() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(loc("stats.breakdown_back"))
                            Image(systemName: "arrow.left")
                                .accessibilityHidden(true)
                        }
                        .font(.system(.callout, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 100)
                }
                .padding(.horizontal, 22).padding(.top, 8)
                .containerRelativeFrame(.horizontal)
            }
        }
        .navigationTitle(loc("stats.category_breakdown"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The total, as drawn: a small label, the figure, and what it covers.
    func breakdownTotal(_ total: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(loc("stats.breakdown_total"))
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)
            Text(money(total))
                .font(.system(.largeTitle, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.vertical, 12)
            Text(loc("stats.breakdown_sub"))
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .homeSurface(radius: AppRadius.lg)
        .accessibilityElement(children: .combine)
    }

    /// One category: its name and amount on a line, the bar under them. The
    /// bar is ink, not the category's colour, as drawn (60/30/10).
    func breakdownRow(_ row: CategoryBreakdownRow) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.category.displayLabel)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(money(row.amount))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.system(.callout, weight: .bold))
            .foregroundStyle(AppTheme.textPrimary)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.cardMid)
                    Capsule().fill(AppTheme.textSecondary)
                        .frame(width: max(g.size.width * CGFloat(min(row.bar, 1)), 7))
                }
            }
            .frame(height: 7)
        }
        .padding(14)
        .homeSurface(radius: AppRadius.lg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("stats.overview_category_a11y"),
                                   row.category.displayLabel, money(row.amount),
                                   Int((row.share * 100).rounded())))
    }
}
