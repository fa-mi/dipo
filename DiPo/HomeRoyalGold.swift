import SwiftUI

// MARK: - Home, from ChatGPT's Royal gold picture
//
// ADR-014 (fa-mi/dipo-mcp): Fahmi chose the Royal gold Home
// (desain/chatgpt/2026-12-05-beranda-royal-emas.png) and every part of it.
// This file holds what that picture adds to Home:
//   - the arc on the page's ground;
//   - the total's range (1M, 3M, 6M, 1Y);
//   - the row of quick actions, and the sheet behind "More";
//   - "Your spending", a ring and the top categories.
// Free wears the same layout in green, and light mode on light surfaces.
// Measured from the picture at 393 pt.

// MARK: The arc

/// The large arc at the top right of the page, as drawn: the lit edge of a
/// planet whose centre sits just off the screen's right edge, with its
/// horizon curving across it and the cap above the horizon catching the
/// light. Bright near the top and gone by the total.
struct HomeArc: View {
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    /// Measured from the picture: the planet's centre 29 pt past the right
    /// edge and 200 pt from the top of the screen, its radius 160 pt.
    static let centreOffset = CGPoint(x: 29, y: 200)
    static let radius: CGFloat = 160
    /// The horizon: a wide circle whose top crosses the planet about 120 pt
    /// down, 53 pt in from the right edge.
    static let horizonOffset = CGPoint(x: -53, y: 575)
    static let horizonRadius: CGFloat = 456

    var body: some View {
        GeometryReader { g in
            let r = Self.radius
            let centre = CGPoint(x: g.size.width + Self.centreOffset.x, y: Self.centreOffset.y)
            let horizon = CGPoint(x: g.size.width + Self.horizonOffset.x, y: Self.horizonOffset.y)
            let dark = scheme == .dark
            ZStack {
                // The cap above the horizon, lit from the top.
                Circle()
                    .fill(LinearGradient(colors: [brand.mark.opacity(dark ? 0.24 : 0.16), brand.mark.opacity(0.02)],
                                         startPoint: .top, endPoint: .center))
                    .frame(width: r * 2, height: r * 2)
                    .position(centre)
                    .mask { OutsideCircle(centre: horizon, radius: Self.horizonRadius).fill(style: FillStyle(eoFill: true)) }
                // The glow inside the rim.
                Circle()
                    .fill(RadialGradient(colors: [brand.mark.opacity(0), brand.mark.opacity(dark ? 0.16 : 0.10)],
                                         center: .center, startRadius: r * 0.55, endRadius: r))
                    .frame(width: r * 2, height: r * 2)
                    .position(centre)
                // The horizon, faint.
                Circle()
                    .stroke(brand.shine.opacity(dark ? 0.22 : 0.16), lineWidth: 1)
                    .frame(width: Self.horizonRadius * 2, height: Self.horizonRadius * 2)
                    .position(horizon)
                // The rim's soft light, then the rim.
                Circle()
                    .stroke(brand.mark.opacity(dark ? 0.55 : 0.35), lineWidth: 8)
                    .blur(radius: 8)
                    .frame(width: r * 2, height: r * 2)
                    .position(centre)
                Circle()
                    .stroke(LinearGradient(colors: [brand.shine, brand.mark],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.6)
                    .frame(width: r * 2, height: r * 2)
                    .position(centre)
            }
            // Brightest near the top of the screen, gone by 240 pt down.
            .mask {
                LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0),
                                       .init(color: .black, location: 0.15),
                                       .init(color: .black.opacity(0.6), location: 0.5),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 240)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Everything in the rect but a circle: filled even-odd, the part of a
/// shape outside that circle.
struct OutsideCircle: Shape {
    var centre: CGPoint
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        return p
    }
}

// MARK: The total's range

/// How far back the total's line reaches.
enum HomeRange: Int, CaseIterable, Identifiable {
    case oneMonth, threeMonths, sixMonths, oneYear

    var id: Int { rawValue }

    var days: Int {
        switch self {
        case .oneMonth:    return 30
        case .threeMonths: return 91
        case .sixMonths:   return 182
        case .oneYear:     return 365
        }
    }

    /// "1M" as drawn; "1B" in Indonesian.
    var label: String {
        switch self {
        case .oneMonth:    return loc("home.range_1m")
        case .threeMonths: return loc("home.range_3m")
        case .sixMonths:   return loc("home.range_6m")
        case .oneYear:     return loc("home.range_1y")
        }
    }

    /// The same, in words, for VoiceOver.
    var spoken: String {
        switch self {
        case .oneMonth:    return loc("home.range_1m_a11y")
        case .threeMonths: return loc("home.range_3m_a11y")
        case .sixMonths:   return loc("home.range_6m_a11y")
        case .oneYear:     return loc("home.range_1y_a11y")
        }
    }

    /// What the change beside the total is measured against.
    var comparedWith: String {
        switch self {
        case .oneMonth:    return loc("home.vs_last_month")
        case .threeMonths: return loc("home.vs_3_months")
        case .sixMonths:   return loc("home.vs_6_months")
        case .oneYear:     return loc("home.vs_last_year")
        }
    }
}

/// 1M, 3M, 6M, 1Y under the line: the chosen one filled in the plan's
/// colour (the "on" state), the others plain.
struct HomeRangePicker: View {
    @Binding var range: HomeRange
    @Environment(\.brandTint) private var brand

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HomeRange.allCases) { option in
                let on = option == range
                Button {
                    HapticManager.shared.select()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { range = option }
                } label: {
                    Text(option.label)
                        .font(.system(.footnote, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? brand.onMark : AppTheme.textSecondary)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 26)
                        .background { if on { Capsule().fill(brand.mark) } }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.spoken)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: Quick actions

/// The row of four under the total. Send and Top Up in the picture became
/// Add and Scan: DiPo records money, it never sends it (ADR-014).
struct HomeQuickActions: View {
    var onAdd: () -> Void
    var onScan: () -> Void
    var onAnalytics: () -> Void
    var onMore: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            tile("square.and.pencil", loc("home.quick_add"), onAdd)
            tile("doc.text.viewfinder", loc("home.quick_scan"), onScan)
            tile("chart.bar", loc("home.quick_analytics"), onAnalytics)
            tile("ellipsis", loc("home.quick_more"), onMore)
        }
    }

    private func tile(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.shared.tap()
            action()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(.title3, weight: .light))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(height: 24)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.system(.subheadline))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.vertical, 6)
            .homeSurface(radius: AppRadius.lg)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

/// What "More" opens: the features that left the tab bar and the page.
struct HomeMoreSheet: View {
    enum Item: String, CaseIterable, Identifiable {
        case wallet, search, recap, obligations, emoney
        var id: String { rawValue }

        var icon: String {
            switch self {
            case .wallet:      return "wallet.bifold"
            case .search:      return "magnifyingglass"
            case .recap:       return "calendar"
            case .obligations: return "creditcard"
            case .emoney:      return "wave.3.right"
            }
        }

        var title: String {
            switch self {
            case .wallet:      return loc("tab.cards")
            case .search:      return loc("home.more_search")
            case .recap:       return loc("recap.title")
            case .obligations: return loc("oblig.nav")
            case .emoney:      return loc("emoney.entry_title")
            }
        }
    }

    /// The e-money row shows only on a phone that can read a card.
    var showsEMoney: Bool
    var onPick: (Item) -> Void

    private var items: [Item] { Item.allCases.filter { $0 != .emoney || showsEMoney } }

    var body: some View {
        ScrollView {
            rows
                .containerRelativeFrame(.horizontal)
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(loc("home.quick_more"))
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            ForEach(items) { item in
                Button {
                    HapticManager.shared.tap()
                    onPick(item)
                } label: {
                    HStack(spacing: 14) {
                        // A plain icon, as on every sheet: no tile behind it.
                        Image(systemName: item.icon)
                            .font(.system(.body))
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(width: 28)
                            .accessibilityHidden(true)
                        Text(item.title)
                            .font(.system(.body))
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 16)
    }
}

// MARK: Your spending

/// Spending by category over a period, for the ring on Home: the three
/// largest categories and the rest together, with whole percents that add
/// up to 100. Statistics' rules: transfers are skipped and a refund takes
/// back its category's spending.
enum HomeSpending {
    struct Slice: Equatable, Identifiable {
        /// Nil for "Others": every category after the top three, and Other.
        let category: TxCategory?
        let amount: Double
        let percent: Int
        var id: String { category?.rawValue ?? "others" }

        var name: String { category?.displayLabel ?? loc("home.spending_others") }
        var color: Color { Color(hex: (category ?? .other).iconBg) }
    }

    /// One row per transaction: its category, its signed amount in the
    /// period's currency, and its kind.
    static func totals(_ rows: [(category: TxCategory, amount: Double, subtype: TxSubtype)]) -> [TxCategory: Double] {
        var totals: [TxCategory: Double] = [:]
        for row in rows where row.subtype != .transfer {
            if row.subtype == .refund { totals[row.category, default: 0] -= Swift.abs(row.amount) }
            else if row.amount < 0 { totals[row.category, default: 0] += Swift.abs(row.amount) }
        }
        return totals.filter { $0.value > 0 }
    }

    static func slices(_ totals: [TxCategory: Double], top: Int = 3) -> [Slice] {
        let named = totals.filter { $0.key != .other }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }
        let shown = Array(named.prefix(top))
        let rest = totals.values.reduce(0, +) - shown.reduce(0) { $0 + $1.value }
        var parts: [(TxCategory?, Double)] = shown.map { ($0.key, $0.value) }
        if rest >= 0.5 { parts.append((nil, rest)) }
        let pcts = percents(parts.map { $0.1 })
        return zip(parts, pcts).map { Slice(category: $0.0.0, amount: $0.0.1, percent: $0.1) }
    }

    /// Whole percents that add up to 100: each share rounded down, and the
    /// points left over go to the largest remainders.
    static func percents(_ amounts: [Double]) -> [Int] {
        let total = amounts.reduce(0, +)
        guard total > 0 else { return amounts.map { _ in 0 } }
        let exact = amounts.map { $0 / total * 100 }
        var whole = exact.map { Int($0.rounded(.down)) }
        let left = 100 - whole.reduce(0, +)
        let order = exact.indices.sorted { (exact[$0] - Double(whole[$0])) > (exact[$1] - Double(whole[$1])) }
        for i in order.prefix(left) { whole[i] += 1 }
        return whole
    }
}

/// "Your spending" as drawn: the title and "See all", a ring of the
/// categories, and each one's share beside it. On the page, not a card.
/// The ring takes the categories' own colours, as on every other screen
/// (ADR-014).
struct HomeSpendingCard: View {
    let slices: [HomeSpending.Slice]
    var onSeeAll: () -> Void

    @ScaledMetric(relativeTo: .body) private var ring: CGFloat = 92

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("home.spending_title"))
                    .font(.system(.headline))
                    .foregroundStyle(AppTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button {
                    HapticManager.shared.tap()
                    onSeeAll()
                } label: {
                    HStack(spacing: 4) {
                        Text(loc("home.see_all"))
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                    }
                    .font(.system(.subheadline))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(alignment: .center, spacing: 28) {
                SpendingRing(slices: slices, lineWidth: ring * 0.19)
                    .frame(width: ring, height: ring)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(slices) { slice in
                        HStack(spacing: 10) {
                            Circle().fill(slice.color).frame(width: 9, height: 9)
                                .accessibilityHidden(true)
                            Text(slice.name)
                                .font(.system(.subheadline))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 8)
                            Text(verbatim: "\(slice.percent)%")
                                .font(.system(.subheadline, weight: .semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(String(format: loc("home.spending_a11y"), slice.name, slice.percent))
                    }
                }
            }
        }
    }
}

/// The ring: each slice an arc in its colour, starting at the top and
/// going clockwise.
private struct SpendingRing: View {
    let slices: [HomeSpending.Slice]
    let lineWidth: CGFloat

    var body: some View {
        let total = slices.reduce(0) { $0 + $1.amount }
        ZStack {
            Circle().stroke(AppTheme.cardMid, lineWidth: lineWidth)
            if total > 0 {
                ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                    let start = slices.prefix(index).reduce(0) { $0 + $1.amount } / total
                    Circle()
                        .trim(from: start, to: start + slice.amount / total)
                        .stroke(slice.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}
