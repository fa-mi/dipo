import SwiftUI

// MARK: - Home, as ChatGPT drew it
//
// ADR-008 (fa-mi/dipo-mcp): Home follows ChatGPT's pictures in
// desain/chatgpt/. Top to bottom:
//   1. the logo, the wordmark and the bell;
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
    /// The light catch on the AI card's orb.
    var shine: Color { isRoyal ? AppTheme.royalGoldLight : AppTheme.flowWillow }
}

private struct BrandTintKey: EnvironmentKey { static let defaultValue = BrandTint() }

extension EnvironmentValues {
    /// Set once by MainTabView from the plan.
    var brandTint: BrandTint {
        get { self[BrandTintKey.self] }
        set { self[BrandTintKey.self] = newValue }
    }
}

// MARK: The logo

/// ChatGPT's DiPo mark: a D whose stem is cut off as a half-moon on its
/// left. Traced from the splash ChatGPT drew (ADR-010), its largest and
/// cleanest drawing, on a board 100 wide and 90 tall: the bowl's strokes are
/// about 26 thick, and the half-moon sits on the D's foot.
struct DiPoMarkShape: Shape {
    enum Part { case whole, bowl, leaf }
    var part: Part = .whole

    static let aspect: CGFloat = 100 / 90

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width / 100, rect.height / 90)
        let ox = rect.midX - 50 * s, oy = rect.midY - 45 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var path = Path()
        if part != .leaf {
            // The D: its top, the bowl, its foot, and the counter.
            path.move(to: p(7, 0))
            path.addLine(to: p(55, 0))
            path.addCurve(to: p(100, 45), control1: p(80, 0), control2: p(100, 18))
            path.addCurve(to: p(55, 90), control1: p(100, 72), control2: p(80, 90))
            path.addLine(to: p(31.8, 90))
            path.addCurve(to: p(50, 65.5), control1: p(31.8, 76.5), control2: p(39.9, 65.5))
            path.addLine(to: p(52, 65.5))
            path.addCurve(to: p(73.7, 46), control1: p(64, 65.5), control2: p(73.7, 57))
            path.addCurve(to: p(52, 26.5), control1: p(73.7, 35), control2: p(64, 26.5))
            path.addLine(to: p(35, 26.5))
            path.addCurve(to: p(7, 0), control1: p(19.5, 26.5), control2: p(7, 14.6))
            path.closeSubpath()
        }
        if part != .bowl {
            // The half-moon.
            path.move(to: p(0, 36))
            path.addCurve(to: p(28.3, 63), control1: p(15.6, 36), control2: p(28.3, 48.1))
            path.addCurve(to: p(0, 90), control1: p(28.3, 77.9), control2: p(15.6, 90))
            path.closeSubpath()
        }
        return path
    }
}

/// The mark in the plan's colour and "DiPo" beside it, as Home's title.
struct DiPoWordmark: View {
    @Environment(\.brandTint) private var brand
    @ScaledMetric(relativeTo: .title2) private var height: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            DiPoMarkShape()
                .fill(brand.mark)
                .frame(width: height * DiPoMarkShape.aspect, height: height)
            Text(verbatim: "DiPo")
                .font(.system(.title2, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "DiPo"))
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: The ground and the cards

/// Home's page: white with a breath of the plan's colour by day, the dark
/// ground by night, and a glow at the top, as in ChatGPT's pictures.
struct HomeGround: View {
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .top) {
            dark ? AppTheme.bg : AppTheme.cardDark
            brand.mark.opacity(dark ? 0.03 : 0.07)
            RadialGradient(colors: [brand.mark.opacity(dark ? 0.20 : 0.16), brand.mark.opacity(0)],
                           center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: 440)
                .frame(height: 520)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A card on Home as drawn: the card surface, a hairline, and by day a soft
/// shadow. A selected account chip takes the plan's colour as its line.
struct HomeSurface: ViewModifier {
    var radius: CGFloat = AppRadius.xl
    var selected = false
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        return content
            .background {
                ZStack {
                    shape.fill(AppTheme.cardDark)
                        .shadow(color: .black.opacity(dark ? 0 : 0.06), radius: 14, y: 4)
                    shape.fill(brand.mark.opacity(dark ? 0 : 0.03))
                }
            }
            .overlay {
                shape.strokeBorder(selected ? brand.mark : AppTheme.textPrimary.opacity(dark ? 0.08 : 0.05),
                                   lineWidth: selected ? 1.5 : 0.5)
            }
    }
}

extension View {
    /// A Home card's surface (HomeSurface).
    func homeSurface(radius: CGFloat = AppRadius.xl, selected: Bool = false) -> some View {
        modifier(HomeSurface(radius: radius, selected: selected))
    }
}

// MARK: The plan's pill

/// "Free" or "👑 Royal" beside the name: information, so it may be tinted.
struct HomeTierPill: View {
    @Environment(\.brandTint) private var brand

    var body: some View {
        HStack(spacing: 6) {
            if brand.isRoyal {
                Image(systemName: "crown.fill")
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(brand.mark)
                    .accessibilityHidden(true)
            }
            Text(brand.isRoyal ? loc("premium.plan.royal") : loc("premium.plan.free"))
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(brand.ink)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 34)
        .background(Capsule().fill(brand.mark.opacity(0.22)))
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

/// The trend as a smooth line with a soft fill under it and a ring on today.
struct TrendChart: View {
    let points: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { g in
            let at = Self.positions(points, in: g.size)
            ZStack {
                Self.area(points, in: g.size)
                    .fill(LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                Self.path(points, in: g.size)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                if let last = at.last {
                    Circle().fill(AppTheme.cardDark)
                        .frame(width: 9, height: 9)
                        .overlay { Circle().strokeBorder(tint, lineWidth: 2) }
                        .position(last)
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
            // Room for the ring at the top and the bottom.
            return CGPoint(x: CGFloat(i) * step, y: 4 + CGFloat(y) * (size.height - 8))
        }
    }

    /// Through every point, smoothed as Catmull-Rom; a handle never reaches
    /// past its two points' heights, so the curve shows no peak the money
    /// never had.
    static func path(_ points: [Double], in size: CGSize) -> Path {
        var p = Path()
        let at = positions(points, in: size)
        guard let first = at.first else { return p }
        p.move(to: first)
        for i in 0..<(at.count - 1) {
            let p0 = at[max(i - 1, 0)], p1 = at[i], p2 = at[i + 1], p3 = at[min(i + 2, at.count - 1)]
            let lo = min(p1.y, p2.y), hi = max(p1.y, p2.y)
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: min(max(p1.y + (p2.y - p0.y) / 6, lo), hi))
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: min(max(p2.y - (p3.y - p1.y) / 6, lo), hi))
            p.addCurve(to: p2, control1: c1, control2: c2)
        }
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
/// along the bottom over a faint glow of the brand's colour. ADR-008 allows
/// this one card its glow; Fahmi judges it on TestFlight. The line runs
/// under the words, never across them.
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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(loc("home.total_balance"))
                    .font(.system(.body))
                    .foregroundStyle(AppTheme.textPrimary)
                Button {
                    HapticManager.shared.tap()
                    withAnimation(.easeInOut(duration: 0.2)) { hidden.toggle() }
                } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 44, height: 36)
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
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.cardMid, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(loc("home.open_wallet"))
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.top, 6)

            Text(amount)
                .font(.system(.largeTitle, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .padding(.horizontal, 18)
            if let change = trend?.change, !hidden {
                changeLine(change)
                    .padding(.horizontal, 18)
                    .padding(.top, 2)
            }
            if let trend, !hidden {
                TrendChart(points: trend.points, tint: brand.mark)
                    .frame(height: 58)
                    .padding(.leading, 18)
                    .padding(.trailing, 22)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
            } else {
                Spacer(minLength: 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            RadialGradient(colors: [brand.mark.opacity(0.18), brand.mark.opacity(0)],
                           center: .bottomTrailing, startRadius: 0, endRadius: 280)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
        }
        .homeSurface()
    }

    /// "▲ +12% vs last month": green up, red down, as money in and out are.
    private func changeLine(_ change: Double) -> some View {
        let up = change >= 0
        let pct = Int((abs(change) * 100).rounded())
        return HStack(spacing: 4) {
            Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(.caption))
                .accessibilityHidden(true)
            Text(verbatim: "\(up ? "+" : "−")\(pct)%")
                .font(.system(.subheadline, weight: .semibold).monospacedDigit())
            Text(loc("home.vs_last_month"))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textPrimary)
        }
        .foregroundStyle(up ? AppTheme.accentText : AppTheme.red)
        .accessibilityElement(children: .combine)
    }
}

// MARK: The accounts

/// An account's small logo: the bank's logo, or the e-wallet's or digital
/// bank's app icon, from the asset catalogue as `bank-<key>`. An account with
/// no picture (no issuer picked, "Other") shows its first letter on its own
/// colours.
struct BankTile: View {
    let card: BankCard
    let name: String
    var size: CGFloat = 20

    /// The picture's key: the issuer's id for a bank, the wallet for an
    /// e-wallet. blu and Neo are listed as both and share one picture.
    static func logoKey(isWallet: Bool, wallet: String, issuer: String) -> String? {
        guard isWallet else { return issuer.isEmpty ? nil : issuer }
        switch WalletProvider(rawValue: wallet) {
        case .blu: return "blu"
        case .neobank: return "neo"
        case .other, nil: return nil
        case let provider?: return provider.rawValue.lowercased()
        }
    }

    private var logo: UIImage? {
        Self.logoKey(isWallet: card.isDigitalWallet, wallet: card.walletProvider, issuer: card.issuerID)
            .flatMap { UIImage(named: "bank-" + $0) }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Group {
            if let logo {
                Image(uiImage: logo)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(shape)
            } else {
                ZStack {
                    shape.fill(LinearGradient(colors: [Color(hex: card.gradientStart), Color(hex: card.gradientEnd)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(verbatim: String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.55, weight: .heavy))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Every account as a small chip under the total, and a + to add one at the
/// row's end. A tap picks the account Home's period and transactions show,
/// as the swipeable card faces did; that one wears the plan's colour as its
/// line.
struct HomeAccountChips: View {
    @Bindable var vm: AppViewModel
    var hideAll: Bool
    var onAdd: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var chipWidth: CGFloat = 108

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(vm.cards.enumerated()), id: \.element.id) { index, card in
                        chip(card, selected: index == vm.selectedCardIndex) { vm.selectCard(index) }
                    }
                }
                // Room for the cards' shadow inside the scroll view's clip.
                .padding(.vertical, 10)
                .padding(.leading, 16)
                .padding(.trailing, 4)
            }
            .fixedSize(horizontal: false, vertical: true)
            Button {
                HapticManager.shared.tap()
                onAdd()
            } label: {
                Image(systemName: "plus")
                    .font(.system(.title3, weight: .regular))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 44)
                    .frame(maxHeight: .infinity)
                    .homeSurface(radius: AppRadius.md)
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.vertical, 10)
            .padding(.trailing, 16)
            .accessibilityLabel(loc("main.gate_add_card"))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chip(_ card: BankCard, selected: Bool, onTap: @escaping () -> Void) -> some View {
        let value = card.isCreditCard ? card.owedBalance() : card.computedBalance()
        let shown = (card.isHidden || hideAll) ? "••••" : CurrencyManager.shared.formatted(value, currency: card.resolvedCurrency)
        let name = card.distinctName(among: vm.cards)
        return Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    BankTile(card: card, name: name)
                    Text(name)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                }
                Text(shown)
                    .font(.system(.subheadline, weight: .semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(width: chipWidth, alignment: .leading)
            .homeSurface(radius: AppRadius.md, selected: selected)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: DiPo's card

/// The orb on DiPo's card: a sphere in the plan's colour with a ring round
/// it, as ChatGPT drew it, until the 3D picture comes.
struct DiPoOrb: View {
    @Environment(\.brandTint) private var brand
    var size: CGFloat = 96

    var body: some View {
        let back = Ellipse().trim(from: 0.5, to: 1)
        let front = Ellipse().trim(from: 0, to: 0.5)
        ZStack {
            back.stroke(brand.mark.opacity(0.55), lineWidth: 2)
                .frame(width: size, height: size * 0.3)
                .rotationEffect(.degrees(-22))
            Circle()
                .fill(RadialGradient(colors: [brand.shine, brand.mark],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: size * 0.36))
                .overlay {
                    Circle().fill(RadialGradient(colors: [.black.opacity(0), .black.opacity(0.35)],
                                                 center: UnitPoint(x: 0.35, y: 0.3),
                                                 startRadius: size * 0.12, endRadius: size * 0.42))
                }
                .frame(width: size * 0.62, height: size * 0.62)
                .shadow(color: brand.mark.opacity(0.45), radius: 12, y: 6)
            front.stroke(brand.mark.opacity(0.85), lineWidth: 2)
                .frame(width: size, height: size * 0.3)
                .rotationEffect(.degrees(-22))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
    /// The bar and the share: orange once the period's money is spent, the
    /// plan's colour before.
    private var barTint: Color { over ? AppTheme.orange : brand.mark }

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
                        .font(.system(.title3))
                        .foregroundStyle(brand.ink)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("home.this_period"))
                            .font(.system(.headline))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(subtitle)
                            .font(.system(.subheadline))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 8)
                    if let used, !isHidden {
                        (Text(verbatim: "\(used)").font(.system(.title, weight: .bold).monospacedDigit())
                         + Text(verbatim: "%").font(.system(.title3, weight: .bold)))
                            .foregroundStyle(over ? AppTheme.orange : AppTheme.textPrimary)
                    }
                }

                GeometryReader { g in
                    let share = min(Double(used ?? 0) / 100, 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(barTint.opacity(0.15))
                        Capsule()
                            .fill(LinearGradient(colors: [barTint.opacity(0.7), barTint],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * share)
                    }
                }
                .frame(height: 8)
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
            .homeSurface()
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
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.system(.footnote))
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
                    Image(systemName: "chart.bar")
                        .font(.system(.title3))
                        .foregroundStyle(brand.ink)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("ladder.title"))
                            .font(.system(.headline))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(subtitle)
                            .font(.system(.subheadline))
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
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.leading, 14)
                        .accessibilityHidden(true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .homeSurface()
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
            .foregroundStyle(reached ? brand.onMark : AppTheme.textPrimary)
            .frame(width: 30, height: 30)
            .background(reached ? brand.mark : AppTheme.cardMid, in: Circle())
    }
}
