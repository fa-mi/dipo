import SwiftUI

// Part of StatisticsView: Full analysis (StatsRoute.analysis), built as
// ChatGPT drew it in fa-mi/dipo-mcp
// desain/chatgpt/2026-12-07-full-analysis-monthly-summary.html. ADR-025;
// Fahmi approved the drawing in
// handoff/2026-12-07-chatgpt-full-analysis-monthly-summary.md.
//
// One read, from the big picture down: numbered parts with a line between
// them, and only the overview on a stronger card. Every figure is one the
// screen already works out; this file lays them out and adds no arithmetic
// of its own beyond bar lengths. Where each part's figures come from:
//
//   1 Overview          periodLiving, filteredIncome, livingFunds
//                       (overviewRatio, as the first page); the cash book
//                       (cashBook, cashBookLines) opens under it
//   2 Snapshot          livingFunds − periodLiving, todaySpend,
//                       typicalDailySpend, countedRows(filteredTx)
//   3 Cash flow trends  netWorthTrend: income and spending & bills per
//                       period, as the Trends page draws them
//   4 Where it went     livingCategories, through breakdown
//   5 Where it came     incomeByCategory(filteredTx): the rows the
//     from              overview's income counts, by category (ADR-030)
//   6 Spending          weeklyAverage, dailyAllowance, irregularSpend
//   7 Commitments       commitmentReview, each plan's next due date
//   8 Patterns          patternRows
//   9 Goal impact       the goal commitmentReview is priced against
//  10 Recommendations   insightFeed, the same run Home shows
//
// Part 5 is not in ChatGPT's first drawing. The old categories card showed
// money in by category; the drawing left it out, and Fahmi wanted it back
// (ADR-030). It takes part 4's form, with no total, since part 1 already
// shows the income (ADR-031).
//
// Parts 4 and 5 are drawn as ChatGPT redrew them on 2026-12-09
// (desain/chatgpt/2026-12-09-full-analysis-category-premium.html, ADR-032):
// a split bar across the top, then each category with its icon, a bar
// against the largest and the figure. Fahmi chose the bar over the donut,
// no total in either part, and no navy Royal panel. The parts and the rows'
// bars wear the category's own colour, as the icon does everywhere else in
// the app; that colour follows the category, never its rank. That is the
// one place the analysis puts a category hue on a bar (ADR-032). Every
// spending hue clears 3:1 against the card in both themes; the income green
// is 2.56:1 on white, so there the rows' names and figures carry each part.
//
// Parts 6 to 9 are Royal's, behind `smartBudget`, as the cards they replace
// were; Free sees nothing there rather than a locked card (ADR-020). Part 10
// shows Free the one insight Home does and Royal all of them (ADR-009,
// ADR-030). The parts shown are numbered in order, so Free reads 1 to 6.

/// The parts of Full analysis, in reading order.
enum AnalysisSection: Int, CaseIterable, Identifiable {
    case overview = 1, snapshot, cashFlow, whereItWent, whereItCameFrom,
         spending, commitments, patterns, goal, recommendations

    var id: Int { rawValue }

    var titleKey: String {
        switch self {
        case .overview:        return "analysis.overview"
        case .snapshot:        return "analysis.snapshot"
        case .cashFlow:        return "analysis.cash_flow"
        case .whereItWent:     return "analysis.where_it_went"
        case .whereItCameFrom: return "analysis.where_it_came_from"
        case .spending:        return "analysis.spending"
        case .commitments:     return "analysis.commitments"
        case .patterns:        return "analysis.patterns"
        case .goal:            return "analysis.goal"
        case .recommendations: return "analysis.recommendations"
        }
    }

    /// Behind `smartBudget`, as the Smart Insights, commitments and pattern
    /// cards were before.
    var isRoyalAnalysis: Bool {
        switch self {
        case .spending, .commitments, .patterns, .goal: return true
        default: return false
        }
    }
}

/// What the period has to show. Which parts are drawn follows from it.
struct AnalysisContent: Equatable {
    var hasRows = false
    var hasTrend = false
    var hasCategories = false
    var hasIncomeCategories = false
    /// `premiumMgr.canAccess(.smartBudget)`.
    var royalAnalysis = false
    var hasSpending = false
    var hasCommitments = false
    var hasPatterns = false
    var hasGoal = false
    var hasInsight = false
}

extension StatisticsView {

    // MARK: Rules (FullAnalysisTests)

    /// The parts drawn, in order. A part with nothing to say is left out
    /// rather than drawn empty, and Free never gets parts 6 to 9.
    static func analysisSections(_ c: AnalysisContent) -> [AnalysisSection] {
        AnalysisSection.allCases.filter { part in
            switch part {
            case .overview:        return true
            case .snapshot:        return c.hasRows
            case .cashFlow:        return c.hasTrend
            case .whereItWent:     return c.hasCategories
            case .whereItCameFrom: return c.hasIncomeCategories
            case .spending:        return c.royalAnalysis && c.hasSpending
            case .commitments:     return c.royalAnalysis && c.hasCommitments
            case .patterns:        return c.royalAnalysis && c.hasPatterns
            case .goal:            return c.royalAnalysis && c.hasGoal
            case .recommendations: return c.hasInsight
            }
        }
    }

    /// The last part: Royal reads every insight; Free the first, as on Home
    /// (ADR-030).
    static func analysisInsights<T>(_ all: [T], royal: Bool) -> [T] {
        royal ? all : Array(all.prefix(1))
    }

    /// The trend has something to draw: at least one period with money in or
    /// out. A row of zero bars is not a trend.
    static func trendHasData(_ points: [CycleTrendPoint]) -> Bool {
        points.contains { $0.income >= 0.5 || $0.expense >= 0.5 }
    }

    /// Part 4: the largest four, as drawn. "See all categories" and its
    /// page are gone (ADR-028), and Fahmi kept part 4 at four (ADR-030).
    static let analysisCategoryCount = 4

    /// Money in by category: the rows `Self.income` counts (real income only;
    /// transfers and refunds are not income), grouped. The rows add up to the
    /// overview's income figure.
    static func incomeByCategory(_ txs: [TxRecord], convert: (TxRecord) -> Double)
        -> [(category: TxCategory, amount: Double)] {
        var totals: [TxCategory: Double] = [:]
        for tx in txs where tx.amount > 0 && tx.txSubtype == .normal {
            totals[tx.category, default: 0] += convert(tx)
        }
        return totals.map { (category: $0.key, amount: $0.value) }
    }

    // MARK: What the period has

    /// The period's money in, by category (part 5).
    var analysisIncomeCategories: [(category: TxCategory, amount: Double)] {
        Self.incomeByCategory(filteredTx, convert: convertedAmount)
    }

    /// The goal part 9 shows: the one the commitments are priced against.
    var analysisGoal: SavingsGoal? { savingsGoals.first { !$0.isCompleted } }

    /// Royal's parts are only worked out for Royal.
    var analysisContent: AnalysisContent {
        let royal = premiumMgr.canAccess(.smartBudget)
        return AnalysisContent(hasRows: overviewHasData,
                               hasTrend: Self.trendHasData(netWorthTrend),
                               hasCategories: !Self.breakdown(livingCategories).rows.isEmpty,
                               hasIncomeCategories: !Self.breakdown(analysisIncomeCategories).rows.isEmpty,
                               royalAnalysis: royal,
                               hasSpending: royal && filteredExpenses > 0,
                               hasCommitments: royal && !commitmentReview.lines.isEmpty,
                               hasPatterns: royal && !patternRows.isEmpty,
                               hasGoal: royal && analysisGoal != nil,
                               hasInsight: !insightFeed.all.isEmpty)
    }

    // MARK: The page

    var fullAnalysis: some View {
        let parts = Self.analysisSections(analysisContent)
        return ZStack {
            AppTheme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    analysisHeader
                    ForEach(Array(parts.enumerated()), id: \.element) { index, part in
                        analysisPart(part, number: index + 1)
                    }
                    Spacer(minLength: 60)
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                // Clamp the column to the viewport, as ProfileView does: one
                // child wider than the screen (a long translated line, a big
                // Dynamic Type size) made the whole page slide sideways.
                .containerRelativeFrame(.horizontal)
            }
        }
        .navigationTitle(loc("stats.detail_title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.bg, for: .navigationBar)
    }

    /// The period in a pill, and the cards the figures cover.
    var analysisHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(periodSubtitle)
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.cardDark, in: Capsule())
                .overlay(Capsule().strokeBorder(AppTheme.cardMid, lineWidth: 1))
            if let cards = scopeCardsLine {
                Text(cards)
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(2)
                    .accessibilityLabel(scopeCardsSpoken ?? cards)
            }
        }
        .padding(.bottom, 16)
    }

    @ViewBuilder
    func analysisPart(_ part: AnalysisSection, number: Int) -> some View {
        switch part {
        case .overview:
            analysisOverview(number: number)
        case .snapshot:
            analysisSection(part, number: number, tag: loc("analysis.snapshot_tag")) { analysisSnapshot }
        case .cashFlow:
            analysisSection(part, number: number,
                            tag: loc(payCycleDay != nil ? "analysis.by_period" : "analysis.by_month")) {
                analysisCashFlow
            }
        case .whereItWent:
            analysisSection(part, number: number, tag: loc("analysis.top_categories")) { analysisWhereItWent }
        case .whereItCameFrom:
            analysisSection(part, number: number, tag: loc("analysis.by_category")) { analysisWhereItCameFrom }
        case .spending:
            analysisSection(part, number: number, tag: loc("analysis.royal"), royalTag: true) { analysisSpending }
        case .commitments:
            analysisSection(part, number: number, tag: loc("analysis.royal"), royalTag: true) { analysisCommitments }
        case .patterns:
            analysisSection(part, number: number, tag: loc("analysis.royal"), royalTag: true) { analysisPatterns }
        case .goal:
            analysisSection(part, number: number, tag: loc("analysis.royal"), royalTag: true) { analysisGoalImpact }
        case .recommendations:
            let royal = premiumMgr.canAccess(.aiAdvisor)
            analysisSection(part, number: number,
                            tag: loc(royal ? "analysis.royal_insights" : "analysis.your_insight"),
                            royalTag: royal) {
                analysisRecommendations(royal: royal)
            }
        }
    }

    // MARK: Pieces

    /// A part below the overview: a line across, the number and the name,
    /// a small word on the right, then what it holds.
    func analysisSection<Content: View>(_ part: AnalysisSection, number: Int, tag: String,
                                        royalTag: Bool = false,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(AppTheme.cardMid).frame(height: 1)
                .padding(.top, 24)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%02d", number))
                        .foregroundStyle(brand.isRoyal ? brand.ink : AppTheme.textPrimary)
                    Text(loc(part.titleKey))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .font(.system(.body, weight: .bold))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(tag)
                    .font(.system(.footnote, weight: royalTag ? .semibold : .regular))
                    .foregroundStyle(royalTag && brand.isRoyal ? brand.ink : AppTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.top, 16)
            .padding(.bottom, 12)
            content()
        }
    }

    func analysisFootnote(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote))
            .foregroundStyle(AppTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
    }

    /// One row of a list card: a name, a line under it, and a figure. With
    /// an icon, the category's symbol on a plain tile leads the row.
    func analysisRow(_ title: String, detail: String? = nil, value: String,
                     bar: Double? = nil, icon: String? = nil,
                     tint: Color = AppTheme.textSecondary) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(AppTheme.cardMid, in: RoundedRectangle(cornerRadius: AppRadius.sm,
                                                                       style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                if let detail {
                    Text(detail)
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
                if let bar {
                    // Ink unless a category's colour is passed (ADR-032).
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(AppTheme.cardMid)
                            Capsule().fill(tint)
                                .frame(width: max(g.size.width * CGFloat(min(bar, 1)), 5))
                        }
                    }
                    .frame(height: 5)
                    .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 12)
    }

    /// Rows in one card, a hairline between them, 14 points in from its
    /// edge, as drawn.
    func analysisRows<Item, Row: View>(_ items: [Item],
                                       @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Rectangle().fill(AppTheme.cardMid).frame(height: 1) }
                row(item)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeSurface(radius: AppRadius.lg)
    }

    /// Parts 4 and 5 (ADR-032): the split bar, then a row per listed
    /// category with its icon, a bar in its colour against the largest, and
    /// the figure. `all` is every row of the breakdown, so the bar shows the
    /// listed rows against the whole.
    func analysisCategoryCard(_ listed: [CategoryBreakdownRow], of all: [CategoryBreakdownRow],
                              spokenRow: String) -> some View {
        let parts = Self.splitSegments(all, listed: listed.count)
        return VStack(alignment: .leading, spacing: 0) {
            analysisSplitBar(parts)
                .padding(.top, 16)
                .padding(.bottom, 6)
            ForEach(Array(listed.enumerated()), id: \.offset) { index, row in
                if index > 0 { Rectangle().fill(AppTheme.cardMid).frame(height: 1) }
                analysisRow(row.category.displayLabel, value: money(row.amount), bar: row.bar,
                            icon: row.category.icon, tint: row.category.color)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(format: loc(spokenRow),
                                               row.category.displayLabel, money(row.amount),
                                               Int((row.share * 100).rounded())))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeSurface(radius: AppRadius.lg)
    }

    /// One whole in one thin bar, as drawn: a rounded part per category in
    /// its colour, three points apart, and the rest faint at the end.
    /// VoiceOver reads each part's name and share.
    func analysisSplitBar(_ parts: [SplitSegment]) -> some View {
        let spoken = parts.map { part in
            "\(part.category?.displayLabel ?? loc("analysis.split_rest")) \(Int((part.share * 100).rounded()))%"
        }.joined(separator: ", ")
        return GeometryReader { g in
            let widths = Self.splitWidths(parts.map(\.share), width: g.size.width, gap: 3, floor: 3)
            HStack(spacing: 3) {
                ForEach(Array(zip(parts, widths).enumerated()), id: \.offset) { _, item in
                    Capsule()
                        .fill(item.0.category?.color ?? AppTheme.textSecondary.opacity(0.3))
                        .frame(width: item.1)
                }
            }
        }
        .frame(height: 15)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("analysis.split_a11y"), spoken))
    }

    /// A note with its symbol: an insight, a pattern, the spending pace.
    func analysisInsight(icon: String, tint: Color, title: String, text: String,
                         edge: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: AppRadius.xs))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(text)
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        // A warning carries an edge in its colour, as drawn, cut to the
        // card's corners.
        .overlay(alignment: .leading) {
            if edge { Rectangle().fill(tint).frame(width: 3) }
        }
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous))
        .homeSurface(radius: AppRadius.lg)
        .accessibilityElement(children: .combine)
    }

    // MARK: 1 · Overview

    /// Living costs for the period, then income and the share of it used.
    /// The same figures as the first page's, said once here. Under it, the
    /// cash book that adds the period up to the balance.
    func analysisOverview(number: Int) -> some View {
        let living = periodLiving
        let funds = livingFunds
        let ratio = Self.overviewRatio(living: living, funds: funds)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                (Text(String(format: "%02d", number))
                    .foregroundStyle(brand.isRoyal ? brand.ink : AppTheme.textSecondary)
                 + Text(" · " + loc(AnalysisSection.overview.titleKey)))
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                if overviewHasData {
                    Text(loc("analysis.living"))
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.top, 14)
                    Text(money(living))
                        .font(.system(.largeTitle, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.top, 2)
                    Text(loc("analysis.living_sub"))
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let ratio {
                        Rectangle().fill(AppTheme.cardMid).frame(height: 1)
                            .padding(.top, 14)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(loc("stats.overview_income"))
                                    .foregroundStyle(AppTheme.textSecondary)
                                // Green: money coming in.
                                Text(money(filteredIncome))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(AppTheme.accent)
                                    .monospacedDigit()
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            Spacer(minLength: 8)
                            Text(String(format: loc("stats.overview_used"), PeriodCashBook.usedPct(ratio: ratio)))
                                .fontWeight(.semibold)
                                .foregroundStyle(ratio >= 1 ? AppTheme.orange : AppTheme.textPrimary)
                                .monospacedDigit()
                        }
                        .font(.system(.footnote))
                        .padding(.top, 12)
                        // Money added to the budget counts with income in the
                        // share, though it is not income.
                        if periodExtraFunds >= 0.5 {
                            Text(String(format: loc("stats.extra_included"), money(periodExtraFunds)))
                                .font(.system(.footnote))
                                .foregroundStyle(AppTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6)
                        }
                    } else {
                        // No income is not 0 % used.
                        Label(loc("stats.no_income_hint"), systemImage: "info.circle")
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 12)
                    }
                } else {
                    Text(loc("stats.overview_empty"))
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .homeSurface(radius: AppRadius.xl)
            // Royal's card carries a gold edge, as drawn.
            .overlay {
                if brand.isRoyal {
                    RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous)
                        .strokeBorder(brand.mark.opacity(0.4), lineWidth: 1)
                }
            }

            if let book = cashBook {
                analysisCashBook(book)
            }
        }
    }

    /// The balance, and the cash book that reaches it, folded until asked
    /// for. Payday's expected balance under it while the period runs.
    func analysisCashBook(_ book: PeriodCashBook) -> some View {
        let outlook = paydayOutlook(book)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                HapticManager.shared.tap()
                withAnimation(.easeOut(duration: 0.2)) { analysisBookOpen.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(periodRunsToToday ? ScopeBalance.nowLabel(cards: scopeCards.count) : loc("stats.recon_end"))
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(signedMoney(book.end))
                            .font(.system(.body, weight: .bold))
                            .foregroundStyle(book.end < -0.5 ? AppTheme.red : AppTheme.textPrimary)
                            .monospacedDigit()
                        if let outlook {
                            Text(String(format: loc("stats.at_payday"), signedMoney(outlook.end)))
                                .font(.system(.footnote))
                                .foregroundStyle(outlook.end < 0.5 ? AppTheme.red : AppTheme.textSecondary)
                        }
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Text(loc(analysisBookOpen ? "commit.hide" : "analysis.cash_book"))
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(analysisBookOpen ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if analysisBookOpen {
                Rectangle().fill(AppTheme.cardMid).frame(height: 1)
                cashBookLines(book)
                    .padding(16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeSurface(radius: AppRadius.lg)
    }

    // MARK: 2 · Snapshot

    /// Four figures the overview doesn't already say: what is left of
    /// income, today, a typical day, and how many rows the period counts.
    var analysisSnapshot: some View {
        let left = livingFunds - periodLiving
        let hasIncome = Self.overviewRatio(living: periodLiving, funds: livingFunds) != nil
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                         alignment: .leading, spacing: 10) {
            if hasIncome {
                analysisTile(loc(left >= -0.5 ? "stats.overview_left" : "stats.overview_over"),
                             money(abs(left)), tint: left >= -0.5 ? AppTheme.textPrimary : AppTheme.orange)
            }
            analysisTile(loc("common.today"), money(todaySpend))
            analysisTile(loc("stats.metric_typical_day"), money(typicalDailySpend))
            analysisTile(loc("analysis.transactions"), "\(Self.countedRows(filteredTx))")
        }
    }

    func analysisTile(_ label: String, _ value: String, tint: Color = AppTheme.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(2)
            Text(value)
                .font(.system(.body, weight: .bold))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        // As tall as its row: a label on two lines doesn't leave the tile
        // beside it shorter.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .homeSurface(radius: AppRadius.md)
        .accessibilityElement(children: .combine)
    }

    // MARK: 3 · Cash flow trends

    /// Income and spending & bills side by side for each period, as the
    /// Trends page counts them. The card opens that page; the week, day by
    /// day, is the row under it.
    var analysisCashFlow: some View {
        let points = netWorthTrend
        let top = points.map { max($0.income, $0.expense) }.max() ?? 0
        let running = points.last?.isRunning == true
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                HapticManager.shared.tap()
                appVM.statsPath.append(.trends)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        analysisLegend(AppTheme.accent, loc("stats.overview_income"))
                        analysisLegend(AppTheme.red, loc("analysis.outflow"))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(points) { p in
                            VStack(spacing: 6) {
                                HStack(alignment: .bottom, spacing: 4) {
                                    analysisBar(p.income, of: top, AppTheme.accent)
                                    analysisBar(p.expense, of: top, AppTheme.red.opacity(0.85))
                                }
                                .frame(height: 100, alignment: .bottom)
                                Text(p.label)
                                    .font(.system(.footnote))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Text(loc(running ? "analysis.trend_note_running" : "analysis.trend_note"))
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .homeSurface(radius: AppRadius.lg)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(points.map {
                String(format: loc("analysis.trend_a11y"), $0.label, money($0.income), money($0.expense))
            }.joined(separator: ". "))
            .accessibilityHint(loc("stats.trends"))
            .accessibilityAddTraits(.isButton)

            analysisLink(loc("stats.weekly"), loc("analysis.weekly_sub")) {
                appVM.statsPath.append(.weekly)
            }
        }
    }

    func analysisLegend(_ tint: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(label)
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    /// One bar, its height against the tallest in the chart. Nothing in it
    /// is drawn as nothing, not as a stub.
    func analysisBar(_ value: Double, of top: Double, _ tint: Color) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
            .fill(tint)
            .frame(width: 10, height: top > 0 && value >= 0.5 ? max(100 * CGFloat(value / top), 3) : 0)
    }

    /// A row that opens a page: its name, a line under it, a chevron.
    func analysisLink(_ title: String, _ detail: String, open: @escaping () -> Void) -> some View {
        Button {
            HapticManager.shared.tap()
            open()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(detail)
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .homeSurface(radius: AppRadius.lg)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
    }

    // MARK: 4 · Where your money went

    /// The largest categories under the split bar of all of them, from
    /// `livingCategories` (ADR-032).
    var analysisWhereItWent: some View {
        let all = Self.breakdown(livingCategories).rows
        let rows = Array(all.prefix(Self.analysisCategoryCount))
        let note = loc("analysis.categories_note")
        return VStack(alignment: .leading, spacing: 0) {
            analysisCategoryCard(rows, of: all, spokenRow: "stats.overview_category_a11y")
            analysisFootnote(all.count > rows.count ? note + " " + loc("analysis.split_rest_note") : note)
        }
    }

    // MARK: 5 · Where your money came from

    /// Money in by category, every one of them (income has few), in part
    /// 4's form (ADR-030, ADR-032).
    var analysisWhereItCameFrom: some View {
        let rows = Self.breakdown(analysisIncomeCategories).rows
        return VStack(alignment: .leading, spacing: 0) {
            analysisCategoryCard(rows, of: rows, spokenRow: "analysis.income_a11y")
            analysisFootnote(loc("analysis.income_note"))
        }
    }

    // MARK: 6 · Spending analysis (Royal)

    /// The weekly figure and its caveat, then the pace against what a day
    /// has, and the occasional spending kept out of it. As the Smart
    /// Insights card said them.
    var analysisSpending: some View {
        let weekly = weeklyAverage
        let partial = isPartialWeeklyPeriod
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(loc("stats.weekly_avg"))
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(money(weekly))
                    .font(.system(.title2, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                // An early period is an estimate, and says so.
                Text(partial
                     ? String(format: loc(priorPeriod != nil ? "stats.weekly_avg_prior_sub" : "stats.weekly_avg_partial_sub"),
                              periodDayNumber)
                     : loc("stats.weekly_avg_sub"))
                    .font(.system(.footnote))
                    .foregroundStyle(partial ? AppTheme.orange : AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .homeSurface(radius: AppRadius.md)
            .accessibilityElement(children: .combine)

            if let allowance = dailyAllowance, allowance > 0 {
                let daily = weekly / 7
                let within = daily <= allowance
                analysisInsight(icon: within ? "checkmark" : "exclamationmark",
                                tint: within ? AppTheme.accent : AppTheme.orange,
                                title: loc("analysis.pace"),
                                text: String(format: loc("stats.daily_vs_allowance"), money(daily), money(allowance)),
                                edge: !within)
            }

            let irregular = irregularSpend
            if irregular.count > 0 {
                analysisFootnote(String(format: loc(irregular.count == 1 ? "stats.oneoff_day" : "stats.oneoff_days"),
                                        irregular.count, money(irregular.total)))
            }
        }
    }

    // MARK: 7 · Fixed commitments (Royal)

    /// Each plan with its next due date, soonest first, and whether it could
    /// simply be stopped. The working (share of income, the daily margin)
    /// opens under the list.
    var analysisCommitments: some View {
        let review = commitmentReview
        let due: [UUID: Date] = Dictionary(recurringPlans.map {
            ($0.id, RecurringDateEngine.nextDueDate(dayOfMonth: $0.dayOfMonth))
        }, uniquingKeysWith: { first, _ in first })
        let lines = review.lines.sorted {
            (due[$0.id] ?? .distantFuture, -$0.monthly) < (due[$1.id] ?? .distantFuture, -$1.monthly)
        }
        return VStack(alignment: .leading, spacing: 10) {
            analysisRows(lines) { line in
                let kind = loc(line.isDiscretionary ? "commit.changeable" : "commit.fixed")
                analysisRow(line.label,
                            detail: due[line.id].map { String(format: loc("analysis.due"), dayMonth($0)) + " · " + kind } ?? kind,
                            value: money(line.monthly))
            }

            Button {
                HapticManager.shared.tap()
                withAnimation(.easeOut(duration: 0.2)) { analysisCommitmentsOpen.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(loc(analysisCommitmentsOpen ? "commit.hide" : "analysis.see_breakdown"))
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(analysisCommitmentsOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if analysisCommitmentsOpen {
                CommitmentPriorityCard(review: review,
                                       currency: displayCurrency,
                                       dailyAllowance: dailyAllowance,
                                       typicalDaily: typicalDailySpend,
                                       irregularThisCycle: irregularSpend.total,
                                       daysInCycle: periodProgress?.total ?? periodDays,
                                       compact: true)
                analysisFootnote(loc("commit.note"))
            }
        }
    }

    // MARK: 8 · Patterns & insights (Royal)

    var analysisPatterns: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(patternRows.enumerated()), id: \.offset) { _, row in
                analysisInsight(icon: row.icon, tint: row.tint, title: row.title, text: row.detail)
            }
        }
    }

    // MARK: 9 · Goal impact (Royal)

    /// The goal the commitments are priced against: how far along it is, and
    /// what the changeable part of them would do for it. No date promised.
    @ViewBuilder
    var analysisGoalImpact: some View {
        if let goal = analysisGoal {
            let review = commitmentReview
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(goal.emoji.isEmpty ? goal.name : goal.emoji + " " + goal.name)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(verbatim: "\(Int(goal.progressPercent.rounded()))%")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .monospacedDigit()
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(AppTheme.cardMid)
                        // Progress toward a goal: green, gold for Royal.
                        Capsule().fill(brand.mark)
                            .frame(width: goal.progress > 0 ? max(g.size.width * CGFloat(goal.progress), 7) : 0)
                    }
                }
                .frame(height: 7)
                .padding(.top, 12)
                .padding(.bottom, 8)
                Text(String(format: loc("analysis.goal_of"),
                            CurrencyManager.shared.formatted(goal.currentValue, currency: goal.currency),
                            CurrencyManager.shared.formatted(goal.targetAmount, currency: goal.currency)))
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                    .monospacedDigit()
                // The trade-off, priced, as the commitments card priced it:
                // only with something changeable and a monthly amount to set
                // it against.
                if let saved = review.monthsSaved, saved >= 0.5, review.discretionary > 0,
                   let name = review.goalName {
                    Rectangle().fill(AppTheme.cardMid).frame(height: 1)
                        .padding(.vertical, 12)
                    Text(String(format: loc("commit.goal_impact"),
                                money(review.discretionary), name, analysisMonths(saved)))
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    analysisFootnote(loc("analysis.goal_note"))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .homeSurface(radius: AppRadius.md)
            .accessibilityElement(children: .combine)
        }
    }

    func analysisMonths(_ v: Double) -> String {
        v >= 12 ? String(format: loc("commit.years"), v / 12) : String(format: loc("commit.months"), v)
    }

    // MARK: 10 · DiPo recommendations

    /// The insights Home worked out: all of them for Royal, the first for
    /// Free, with no locked card after it.
    func analysisRecommendations(royal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Self.analysisInsights(insightFeed.all, royal: royal)) { insight in
                analysisInsight(icon: insight.icon, tint: insight.color,
                                title: insight.title, text: insight.body,
                                edge: insight.color == AppTheme.orange || insight.color == AppTheme.red)
            }
        }
    }
}
