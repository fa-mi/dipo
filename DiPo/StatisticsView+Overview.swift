import SwiftUI

// Part of StatisticsView: the first page's check-in (ADR-020, ChatGPT's
// Statistics v2). Every figure here is one the screen already defines in
// StatisticsView+Figures.swift: living costs (`periodLiving`), income
// (`filteredIncome`), what living costs are held against (`livingFunds`) and
// the categories behind them (`livingCategories`). This file only lays them
// out; it adds no arithmetic of its own beyond the two rules below.

extension StatisticsView {

    /// Categories shown on the first page. The rest, and the ring, are in
    /// Full analysis.
    static let overviewCategoryCount = 3

    // MARK: Rules (StatisticsOverviewTests)

    /// Living costs over what they are held against, for the bar. Nil when
    /// nothing came in: no income is not 0 % used, and nothing is divided by
    /// zero.
    static func overviewRatio(living: Double, funds: Double) -> Double? {
        guard funds >= 0.5 else { return nil }
        return max(living, 0) / funds
    }

    /// The sentence when there is no pace to quote (a finished period): did
    /// living costs stay within income. Nil without income.
    static func overviewStatusKey(living: Double, funds: Double) -> (ok: Bool, key: String)? {
        guard funds >= 0.5 else { return nil }
        return living <= funds ? (true, "stats.overview_status_under")
                               : (false, "stats.overview_status_over")
    }

    /// The period has rows to read. Without any, the page says so rather than
    /// showing Rp 0 as though it were a result.
    var overviewHasData: Bool { !filteredTx.isEmpty }

    // MARK: How much went out

    @ViewBuilder
    var overviewSummary: some View {
        if overviewHasData {
            overviewFigures
        } else {
            overviewEmpty
        }
    }

    /// One figure, the bar under it, then income and what is left of it. The
    /// spending figure is said once: the pair beside it is income and the
    /// remainder, not income and spending again.
    var overviewFigures: some View {
        let living = periodLiving
        let funds = livingFunds
        let ratio = Self.overviewRatio(living: living, funds: funds)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(loc("stats.overview_spent"))
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                    // Living costs: spending and bills, card purchases in,
                    // debt paid and money put away out. Never the cash book's
                    // closing balance.
                    Text(money(living))
                        .font(.system(.largeTitle, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .contentTransition(.numericText())
                        .minimumScaleFactor(0.5).lineLimit(1)
                    if ratio != nil {
                        Text(loc("stats.overview_of_income"))
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                if let ratio {
                    overviewBar(ratio)
                } else {
                    Label(loc("stats.no_income_hint"), systemImage: "info.circle")
                        .font(.system(.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl))
            .accessibilityElement(children: .combine)

            if ratio != nil {
                overviewPair(living: living, funds: funds)
            }
        }
    }

    /// Spending against income: the plan's colour while within it, orange
    /// once past it. No tick for the calendar; the sentence below says
    /// where the pace is heading.
    func overviewBar(_ ratio: Double) -> some View {
        let used = PeriodCashBook.usedPct(ratio: ratio)
        let over = ratio >= 1
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.cardMid)
                    Capsule().fill(over ? AppTheme.orange : brand.mark)
                        .frame(width: max(g.size.width * CGFloat(min(ratio, 1)), 8))
                }
            }
            .frame(height: 8)
            HStack {
                Text(String(format: loc("stats.overview_used"), used))
                Spacer(minLength: 8)
                if !over {
                    Text(String(format: loc("stats.overview_left_pct"), 100 - used))
                }
            }
            .font(.system(.caption))
            .foregroundStyle(AppTheme.textSecondary)
            .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("stats.overview_bar_a11y"), used))
    }

    /// Income, and what is left of it after living costs: the cash book's
    /// `livingNet`, said as "over" once it turns negative.
    func overviewPair(living: Double, funds: Double) -> some View {
        let left = funds - living
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                overviewFigure(loc("stats.overview_income"), money(filteredIncome))
                overviewFigure(loc(left >= -0.5 ? "stats.overview_left" : "stats.overview_over"),
                               money(abs(left)))
            }
            // Money added to the budget counts with income in the bar and
            // the remainder, though it is not income.
            if periodExtraFunds >= 0.5 {
                Text(String(format: loc("stats.extra_included"), money(periodExtraFunds)))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
    }

    func overviewFigure(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(.caption))
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(2)
            Text(value)
                .font(.system(.headline, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
        .accessibilityElement(children: .combine)
    }

    /// Nothing recorded in the period: said plainly, with the way to add one.
    var overviewEmpty: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(loc("stats.overview_spent"))
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(loc("stats.overview_empty"))
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                HapticManager.shared.tap()
                NotificationCenter.default.post(name: .requestOpenAddTransaction, object: nil)
            } label: {
                Label(loc("home.add_first_tx"), systemImage: "plus.circle.fill")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(brand.onMark)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(brand.mark, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    // MARK: Am I fine

    /// While the period runs, where the pace is heading (the old headline's
    /// sentence); once it has ended, whether living costs stayed within
    /// income. Nothing when there is no income to hold them against.
    var overviewStatusLine: (ok: Bool, text: String)? {
        if let pace = paceLine(cashBook) { return pace }
        return Self.overviewStatusKey(living: periodLiving, funds: livingFunds).map { (ok: $0.ok, text: loc($0.key)) }
    }

    @ViewBuilder
    var overviewStatus: some View {
        if overviewHasData, let line = overviewStatusLine {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: line.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(.subheadline))
                    .foregroundStyle(line.ok ? AppTheme.accent : AppTheme.orange)
                    .accessibilityHidden(true)
                Text(line.text)
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Where the most went

    /// The three largest categories of living costs, as plain bars. "See all
    /// categories" opens the full list on a page of its own (ADR-026); the
    /// ring and money in by category are in Full analysis.
    @ViewBuilder
    var overviewCategories: some View {
        let rows = livingCategories
        if !rows.isEmpty {
            let total = rows.reduce(0) { $0 + $1.amount }
            VStack(alignment: .leading, spacing: 14) {
                Text(loc("stats.where_title"))
                    .font(.system(.body, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                ForEach(Array(rows.prefix(Self.overviewCategoryCount)), id: \.category) { row in
                    overviewCategoryRow(row.category, amount: row.amount,
                                        share: total > 0 ? row.amount / total : 0)
                }
                if rows.count > Self.overviewCategoryCount {
                    Button {
                        HapticManager.shared.tap()
                        appVM.statsPath.append(.categories)
                    } label: {
                        HStack(spacing: 4) {
                            Text(loc("stats.overview_all_categories"))
                            Image(systemName: "chevron.right").imageScale(.small)
                        }
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl))
        }
    }

    /// The category's colour names it on its icon; the bar is ink (60/30/10).
    func overviewCategoryRow(_ cat: TxCategory, amount: Double, share: Double) -> some View {
        let pct = Int((share * 100).rounded())
        return HStack(spacing: 12) {
            Image(systemName: cat.icon)
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color(hex: cat.iconBg), in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(cat.displayLabel)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(money(amount))
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(AppTheme.cardMid)
                        Capsule().fill(AppTheme.textPrimary.opacity(0.55))
                            .frame(width: max(g.size.width * CGFloat(min(share, 1)), 4))
                    }
                }
                .frame(height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("stats.overview_category_a11y"),
                                   cat.displayLabel, money(amount), pct))
    }

    // MARK: The month just ended

    /// One quiet row near the foot of the page that opens the monthly recap
    /// the reminder opens, for the last finished month (ADR-027, ChatGPT's
    /// screen 2). Its own destination: not Full analysis, not a tab.
    var monthlySummaryRow: some View {
        let month = DateFormatterCache.template("MMMMyyyy")
            .string(from: MonthlyRecap.lastFinishedMonth(before: .now))
        return analysisLink(loc("stats.monthly_summary"),
                            String(format: loc("stats.monthly_summary_sub"), month)) {
            NotificationCenter.default.post(name: .requestOpenMonthlyRecap, object: nil)
        }
    }

    // MARK: Royal: one insight, Ask DiPo, the web

    /// Royal only: the top Smart Insight from the same run Home makes, one
    /// way into Ask DiPo with the same list, and the web dashboard. For Free
    /// nothing is drawn here, not even a locked or blurred card (ADR-020).
    @ViewBuilder
    var royalInsight: some View {
        if premiumMgr.canAccess(.aiAdvisor) {
            VStack(spacing: 4) {
                insightCard(insightFeed.all.first)
                // The Worker serves the dashboard on the same entitlement
                // Profile's "Sync to Web Version" row checks.
                if premiumMgr.canAccess(.smartBudget) {
                    webDashboardLink
                }
            }
        }
    }

    func insightCard(_ top: SmartInsight?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(loc("stats.overview_insight_title"), systemImage: "sparkles")
                .font(.system(.caption, weight: .bold))
                .foregroundStyle(brand.ink)
            if let top {
                Text(top.title)
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(top.body)
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(loc("stats.overview_insight_empty"))
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                HapticManager.shared.tap()
                showAskDiPo = true
            } label: {
                HStack(spacing: 4) {
                    Text(loc("dipo.ask"))
                    Image(systemName: "arrow.right")
                }
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(brand.ink)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(loc("dipo.a11y_ask"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.xl)
            .stroke(brand.mark.opacity(0.35), lineWidth: 1))
    }

    /// Quiet, under the insight: the sync screen, which gives the DiPo ID and
    /// access code the dashboard asks for.
    var webDashboardLink: some View {
        Button {
            HapticManager.shared.tap()
            showWebSync = true
        } label: {
            HStack(spacing: 4) {
                Text(loc("stats.overview_web"))
                Image(systemName: "arrow.up.right").imageScale(.small)
            }
            .font(.system(.footnote, weight: .semibold))
            .foregroundStyle(AppTheme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
