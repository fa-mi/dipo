import SwiftUI

// MARK: - Home, as ChatGPT drew it
//
// ADR-008 (fa-mi/dipo-mcp): Home follows ChatGPT's pictures in
// desain/chatgpt/. Top to bottom:
//   1. the wordmark and the bell;
//   2. the greeting with the plan's pill;
//   3. the total as the hero, with its trend;
//   4. the accounts as small chips;
//   5. DiPo's card;
//   6. this period;
//   7. the ladder;
//   8. the latest transactions.
// Sizes are measured from the picture at 393 pt and set in Dynamic Type
// styles, and Fahmi judges the result on TestFlight.
//
// Royal wears gold from one place, `BrandTint`, so no view checks the plan.
// It uses the gold tokens the app already has until ChatGPT's Royal palette
// is final.

/// The brand's colour for the plan: DiPo's green for Free, gold for Royal
/// (ADR-004, ADR-008). Money in stays green and money out red on both.
struct BrandTint: Equatable {
    var isRoyal = false

    /// Fills, lines and marks: the add button, the chart, a step reached.
    var mark: Color { isRoyal ? AppTheme.royalGold : AppTheme.accent }
    /// Text and small icons in the brand's colour, readable on a card in
    /// both modes (ADR-006).
    var ink: Color { isRoyal ? AppTheme.royalGoldText : AppTheme.accentText }
    /// A label or icon on `mark`.
    var onMark: Color { isRoyal ? AppTheme.onRoyalFill : AppTheme.onVividFill }
}

private struct BrandTintKey: EnvironmentKey { static let defaultValue = BrandTint() }

extension EnvironmentValues {
    /// Set once by MainTabView from the plan.
    var brandTint: BrandTint {
        get { self[BrandTintKey.self] }
        set { self[BrandTintKey.self] = newValue }
    }
}

// MARK: The plan's pill

/// "Free" or "👑 Royal" beside the name: information, so it may be tinted.
struct HomeTierPill: View {
    @Environment(\.brandTint) private var brand

    var body: some View {
        HStack(spacing: 4) {
            if brand.isRoyal {
                Image(systemName: "crown.fill")
                    .font(.system(.caption2, weight: .bold))
                    .accessibilityHidden(true)
            }
            Text(brand.isRoyal ? loc("premium.plan.royal") : loc("premium.plan.free"))
                .font(.system(.caption, weight: .semibold))
        }
        .foregroundStyle(brand.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: 28)
        .background(Capsule().fill(brand.mark.opacity(0.16)))
    }
}

// MARK: The total's trend

/// The cash total at the end of each of the last days, oldest first, and how
/// it moved against a month ago. Worked back from today's total through the
/// transactions, so it needs no history kept anywhere.
struct BalanceTrend: Equatable {
    let points: [Double]
    /// The change against the total `days` ago, as a fraction. Nil when that
    /// total is unknown (the account is newer) or not above zero.
    let change: Double?

    /// - Parameters:
    ///   - total: today's cash total.
    ///   - flows: every transaction on the cash accounts, signed, in the
    ///     total's currency.
    static func make(total: Double, flows: [(date: Date, amount: Double)], days: Int = 30,
                     now: Date = .now, calendar: Calendar = .current) -> BalanceTrend? {
        guard !flows.isEmpty, days > 1 else { return nil }
        let today = calendar.startOfDay(for: now)
        // The end of day d back is the start of day d - 1 back.
        var points: [Double] = []
        for back in stride(from: days, through: 0, by: -1) {
            guard let end = calendar.date(byAdding: .day, value: 1 - back, to: today) else { continue }
            let after = flows.reduce(0.0) { $1.date >= end ? $0 + $1.amount : $0 }
            points.append(back == 0 ? total : total - after)
        }
        let start = calendar.date(byAdding: .day, value: -days, to: today) ?? today
        let known = flows.contains { $0.date < start }
        let then = points.first ?? 0
        let change: Double? = known && then > 0 ? (total - then) / then : nil
        return BalanceTrend(points: points, change: change)
    }
}

/// The trend as a line with a soft fill under it and a dot on today.
struct TrendChart: View {
    let points: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { g in
            let line = Self.path(points, in: g.size)
            ZStack {
                Self.area(points, in: g.size)
                    .fill(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                line.stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let last = Self.positions(points, in: g.size).last {
                    Circle().fill(tint).frame(width: 7, height: 7).position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }

    static func positions(_ points: [Double], in size: CGSize) -> [CGPoint] {
        guard points.count > 1, let lo = points.min(), let hi = points.max() else { return [] }
        let span = hi - lo
        let step = size.width / CGFloat(points.count - 1)
        return points.enumerated().map { i, v in
            let y = span > 0 ? (1 - (v - lo) / span) : 0.5
            // Room for the dot at the top and the bottom.
            return CGPoint(x: CGFloat(i) * step, y: 4 + CGFloat(y) * (size.height - 8))
        }
    }

    static func path(_ points: [Double], in size: CGSize) -> Path {
        var p = Path()
        let at = positions(points, in: size)
        guard let first = at.first else { return p }
        p.move(to: first)
        for point in at.dropFirst() { p.addLine(to: point) }
        return p
    }

    static func area(_ points: [Double], in size: CGSize) -> Path {
        var p = path(points, in: size)
        guard let last = positions(points, in: size).last else { return p }
        p.addLine(to: CGPoint(x: last.x, y: size.height))
        p.addLine(to: CGPoint(x: 0, y: size.height))
        p.closeSubpath()
        return p
    }
}

// MARK: The total

/// The hero: the cash total, how it moved against a month ago, and its trend
/// low on the right over a faint glow of the brand's colour. ADR-008 allows
/// this one card its glow; Fahmi judges it on TestFlight.
struct HomeBalanceHero: View {
    let total: Double
    let currency: String
    let trend: BalanceTrend?
    @Binding var hidden: Bool
    var onOpen: () -> Void

    @Environment(\.brandTint) private var brand

    private var amount: String {
        hidden ? "••••••"
            : (total < 0 ? "-" : "") + CurrencyManager.shared.formatted(Swift.abs(total), currency: currency)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let trend, !hidden {
                TrendChart(points: trend.points, tint: brand.mark)
                    .frame(height: 70)
                    .padding(.leading, 110)
                    .padding(.trailing, 16)
                    .padding(.bottom, 18)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(loc("home.total_balance"))
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                    Button {
                        HapticManager.shared.tap()
                        withAnimation(.easeInOut(duration: 0.2)) { hidden.toggle() }
                    } label: {
                        Image(systemName: hidden ? "eye.slash" : "eye")
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.textSecondary)
                            .frame(width: 44, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(loc(hidden ? "home.show_all" : "home.hide_all"))
                    Spacer(minLength: 8)
                    Button {
                        HapticManager.shared.tap()
                        onOpen()
                    } label: {
                        Image(systemName: "arrow.right")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.cardMid, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .accessibilityLabel(loc("home.open_wallet"))
                }
                Text(amount)
                    .font(.system(.largeTitle, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if let change = trend?.change, !hidden {
                    changeLine(change)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
        .background {
            ZStack {
                AppTheme.cardDark
                RadialGradient(colors: [brand.mark.opacity(0.22), brand.mark.opacity(0)],
                               center: .bottomTrailing, startRadius: 0, endRadius: 260)
            }
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
        }
    }

    /// "▲ +12% vs last month": green up, red down, as money in and out are.
    private func changeLine(_ change: Double) -> some View {
        let up = change >= 0
        let pct = Int((abs(change) * 100).rounded())
        return HStack(spacing: 4) {
            Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(.caption2))
                .accessibilityHidden(true)
            Text(verbatim: "\(up ? "+" : "−")\(pct)%")
                .font(.system(.subheadline, weight: .semibold).monospacedDigit())
            Text(loc("home.vs_last_month"))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .foregroundStyle(up ? AppTheme.accentText : AppTheme.red)
        .accessibilityElement(children: .combine)
    }
}

// MARK: The accounts

/// Every account as a small chip under the total, and a + to add one. A tap
/// picks the account Home's period and transactions show, as the swipeable
/// card faces did.
struct HomeAccountChips: View {
    @Bindable var vm: AppViewModel
    var hideAll: Bool
    var onAdd: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(vm.cards.enumerated()), id: \.element.id) { index, card in
                    chip(card, selected: index == vm.selectedCardIndex) { vm.selectCard(index) }
                }
                Button {
                    HapticManager.shared.tap()
                    onAdd()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(.body, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(loc("main.gate_add_card"))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22)
        }
    }

    private func chip(_ card: BankCard, selected: Bool, onTap: @escaping () -> Void) -> some View {
        let value = card.isCreditCard ? card.owedBalance() : card.computedBalance()
        let shown = (card.isHidden || hideAll) ? "••••" : CurrencyManager.shared.formatted(value, currency: card.resolvedCurrency)
        return Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: card.gradientStart), Color(hex: card.gradientEnd)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    Text(card.distinctName(among: vm.cards))
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                }
                Text(shown)
                    .font(.system(.footnote, weight: .semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minWidth: 104, alignment: .leading)
            // The account Home shows is the one on the lighter surface.
            .background(selected ? AppTheme.cardMid : AppTheme.cardDark,
                        in: RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: This period

/// "This period · Day 10 of 28 · Since payday", the share of the period's
/// money used, its line, and income, spending and what is left or over.
struct HomePeriodCard: View {
    let income: Double
    let expense: Double
    var putAway: Double = 0
    var extra: Double = 0
    let currency: String
    let periodLabel: String
    var cycleDay: (day: Int, of: Int)? = nil
    var isHidden = false
    var note: String? = nil
    var noteTone: MonthFlowCard.NoteTone = .info
    var onDetails: (() -> Void)? = nil

    @Environment(\.brandTint) private var brand

    private var left: Double { MonthFlowCard.left(income: income, expense: expense, putAway: putAway, extra: extra) }
    private var used: Int? { MonthFlowCard.percents(income: income, expense: expense, putAway: putAway, extra: extra)?.used }
    private var over: Bool { left < 0 }

    private var subtitle: String {
        guard let d = cycleDay else { return periodLabel }
        return String(format: loc("stats.day_of"), d.day, d.of) + " · " + periodLabel
    }

    private func money(_ v: Double) -> String {
        isHidden ? "••••" : CurrencyManager.shared.formatted(v, currency: currency)
    }

    var body: some View {
        Button {
            guard let onDetails else { return }
            HapticManager.shared.tap()
            onDetails()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "calendar")
                        .font(.system(.body, weight: .medium))
                        .foregroundStyle(brand.ink)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("home.this_period"))
                            .font(.system(.headline))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(subtitle)
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 8)
                    if let used, !isHidden {
                        Text(verbatim: "\(used)%")
                            .font(.system(.title2, weight: .bold).monospacedDigit())
                            .foregroundStyle(over ? AppTheme.orange : AppTheme.textPrimary)
                    }
                }

                GeometryReader { g in
                    let share = min(Double(used ?? 0) / 100, 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(AppTheme.accentTrack)
                        Capsule().fill(over ? AppTheme.orange : brand.mark)
                            .frame(width: g.size.width * share)
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)

                HStack(alignment: .top, spacing: 0) {
                    figure(icon: "arrow.down", tint: AppTheme.accentText, label: loc("home.income"),
                           value: money(income + extra), valueTint: AppTheme.textPrimary)
                    divider
                    figure(icon: "arrow.up.right", tint: AppTheme.red, label: loc("home.spending"),
                           value: money(expense), valueTint: AppTheme.textPrimary)
                    divider
                    figure(icon: "scalemass", tint: over ? AppTheme.orange : AppTheme.textSecondary,
                           label: over ? loc("home.over_short") : loc("home.left_of_income"),
                           value: money(abs(left)), valueTint: over ? AppTheme.orange : AppTheme.textPrimary)
                }

                if let note, !isHidden {
                    Text(note)
                        .font(.system(.footnote))
                        .foregroundStyle(noteTone == .danger ? AppTheme.red : AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityHint(onDetails == nil ? "" : loc("home.flow_details"))
    }

    private var divider: some View {
        Rectangle().fill(AppTheme.cardMid).frame(width: 1, height: 34).padding(.horizontal, 10)
    }

    private func figure(icon: String, tint: Color, label: String, value: String, valueTint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(.caption2, weight: .semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(.subheadline, weight: .semibold).monospacedDigit())
                .foregroundStyle(valueTint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: The ladder

/// "Financial ladder · Step 1 of 5 · Spend within income", and the five
/// steps as numbered dots on a line. Opens the ladder.
struct HomeLadderCard: View {
    let ladder: LadderResult
    var onOpen: () -> Void

    @Environment(\.brandTint) private var brand

    private var stepNumber: Int { ladder.current?.rawValue ?? LadderStep.allCases.count }

    var body: some View {
        Button {
            HapticManager.shared.tap()
            onOpen()
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(.body, weight: .medium))
                        .foregroundStyle(brand.ink)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("ladder.title"))
                            .font(.system(.headline))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(subtitle)
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                }
                HStack(spacing: 0) {
                    ForEach(LadderStep.allCases) { step in
                        if step.rawValue > 1 {
                            Rectangle()
                                .fill(ladder.rung(step).done || step.rawValue <= stepNumber ? brand.mark : AppTheme.cardMid)
                                .frame(height: 2)
                        }
                        dot(step)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.leading, 12)
                        .accessibilityHidden(true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(loc("runway.open_ladder"))
    }

    private var subtitle: String {
        let step = String(format: loc("home.ladder_step"), stepNumber, LadderStep.allCases.count)
        guard let current = ladder.current else { return step }
        return step + " · " + current.title
    }

    private func dot(_ step: LadderStep) -> some View {
        let reached = ladder.rung(step).done || step.rawValue == stepNumber
        return Text(verbatim: "\(step.rawValue)")
            .font(.system(.footnote, weight: .bold).monospacedDigit())
            .foregroundStyle(reached ? brand.onMark : AppTheme.textSecondary)
            .frame(width: 28, height: 28)
            .background(reached ? brand.mark : AppTheme.cardMid, in: Circle())
    }
}
