import SwiftUI

// MARK: - Home, as ChatGPT drew it
//
// ADR-008 and ADR-014 (fa-mi/dipo-mcp): Home follows ChatGPT's Royal gold
// picture in desain/chatgpt/. Top to bottom:
//   1. the logo, the wordmark and the bell, over the arc;
//   2. the greeting and one line under it;
//   3. the total as the hero, with its line and range;
//   4. the accounts as small chips;
//   5. DiPo's card;
//   6. this period, the ladder and the latest transactions, below where
//      the picture stops.
// The picture's "Your spending" ring left Home (ADR-019), and its row of
// quick actions too (ADR-024, ADR-027).
// Places and sizes are measured from the picture at 393 pt. The type is
// larger than drawn (ADR-015): what is read at 15 pt (subheadline) or
// more, small labels at 13 (footnote), in Dynamic Type styles.
//
// Royal wears gold from one place, `BrandTint`, so no view checks the plan.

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
    /// The tick or the icon of a chosen row, on a card (ADR-058). Free keeps
    /// the green it had. Royal takes the gold that reads as text, since
    /// `royalGold` on a light card is 2.40:1.
    var chosenInk: Color { isRoyal ? AppTheme.royalGoldText : AppTheme.accent }
    /// The light catch at the top of Home's arcs.
    var shine: Color { isRoyal ? AppTheme.royalGoldLight : AppTheme.flowWillow }
    /// The metal of the splash's mark (ADR-010), light at the top and deep at
    /// the foot: gold for Royal, mint into DiPo's green for Free. The tab
    /// bar's + wears it (ADR-019), so it shines like the logo.
    var metal: [Color] {
        isRoyal ? [AppTheme.royalMetalLight, AppTheme.royalMetalDeep] : [AppTheme.flowMint, AppTheme.accent]
    }

    /// The fill of a filled action button: Simpan, Selesai, Kembali ke
    /// Beranda. Free keeps its green. Royal wears the splash logo's gold
    /// metal, light at the top and deep at the foot, as the tab bar's + does,
    /// so its gold lights up the way Free's green does (Fahmi's choice B,
    /// 2026-12-12, ADR-035). Dark ink reads 6.89:1 at the deep end and
    /// 14.14:1 at the light one. Lines, charts and marks keep `mark`.
    /// The chosen Pengeluaran/Pemasukan in Catat Transaksi wears it too,
    /// without the glow, so Royal's gold there matches the + (Fahmi,
    /// 2026-12-14).
    var actionFill: AnyShapeStyle {
        isRoyal
            ? AnyShapeStyle(LinearGradient(colors: metal, startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(mark)
    }

    /// The glow round a Royal action: the metal's light stop on the dark
    /// ground, its deep stop on the light one, where a pale glow would vanish.
    /// Free has none.
    func actionGlow(dark: Bool) -> Color {
        guard isRoyal else { return .clear }
        return (dark ? AppTheme.royalMetalLight : AppTheme.royalMetalDeep).opacity(0.45)
    }

    /// The calendar's colour in Pilih Tanggal: today, the chosen day, the
    /// month and its arrows, and the time under them. Free keeps its green.
    /// Royal takes gold (Fahmi, 2026-12-12, ADR-037), one per ground, since
    /// iOS uses it as text on the sheet and as a disc under a white number:
    /// the metal's deep stop on dark (5.58:1 on the card, white on it
    /// 2.69:1, Free's green 2.56:1) and the deep gold text on light (4.96:1
    /// both ways; the brighter golds read 2.4:1 on white).
    func calendar(dark: Bool) -> Color {
        guard isRoyal else { return AppTheme.accent }
        return dark ? AppTheme.royalMetalDeep : AppTheme.royalGoldText
    }
}

/// Behind a filled action button's label: the plan's `actionFill` and, for
/// Royal, its glow. Dimmed and unlit until the action can run.
struct BrandActionBackground<S: Shape>: ViewModifier {
    let tint: BrandTint
    let shape: S
    var enabled = true
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        return content.background {
            shape
                .fill(tint.actionFill.opacity(enabled ? 1 : 0.35))
                .shadow(color: enabled ? tint.actionGlow(dark: dark) : .clear,
                        radius: dark ? 12 : 9, y: dark ? 0 : 6)
        }
    }
}

extension View {
    /// See `BrandActionBackground`.
    func brandAction<S: Shape>(_ tint: BrandTint, in shape: S, enabled: Bool = true) -> some View {
        modifier(BrandActionBackground(tint: tint, shape: shape, enabled: enabled))
    }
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
/// ground by night, and the large arc at the top right from the Royal gold
/// picture (HomeArc, ADR-014).
struct HomeGround: View {
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .top) {
            dark ? AppTheme.bg : AppTheme.cardDark
            brand.mark.opacity(dark ? 0.03 : 0.07)
            HomeArc()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A card on Home as drawn: the card surface, a hairline, and by day a soft
/// shadow.
struct HomeSurface: ViewModifier {
    var radius: CGFloat = AppRadius.xl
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
                shape.strokeBorder(AppTheme.textPrimary.opacity(dark ? 0.08 : 0.05), lineWidth: 0.5)
            }
    }
}

extension View {
    /// A Home card's surface (HomeSurface).
    func homeSurface(radius: CGFloat = AppRadius.xl) -> some View {
        modifier(HomeSurface(radius: radius))
    }
}

// MARK: The total's trend

/// The cash total at the end of each of the last days, oldest first, and how
/// it moved over them. Worked back from today's total through the
/// transactions, so it needs no history kept anywhere.
struct BalanceTrend: Equatable {
    let points: [Double]
    /// The change against the total `days` ago, as a fraction. Nil when that
    /// total is unknown (the account is newer) or not above zero.
    let change: Double?
    /// How much the total rose or fell over the days, for the label at the
    /// line's end. Nil when the total that many days ago is unknown.
    var delta: Double? = nil

    /// - Parameters:
    ///   - total: today's cash total.
    ///   - flows: every transaction on the cash accounts, signed, in the
    ///     total's currency.
    ///   - days: how far back the line reaches (HomeRange).
    static func make(total: Double, flows: [(date: Date, amount: Double)], days: Int = 30,
                     now: Date = .now, calendar: Calendar = .current) -> BalanceTrend? {
        guard !flows.isEmpty, days > 1 else { return nil }
        let today = calendar.startOfDay(for: now)
        // Oldest first, with what moved from each one on: one pass over the
        // flows, however many days the line has. A year of days walked the
        // whole history once per day.
        let sorted = flows.sorted { $0.date < $1.date }
        var after = [Double](repeating: 0, count: sorted.count + 1)
        for i in stride(from: sorted.count - 1, through: 0, by: -1) {
            after[i] = after[i + 1] + sorted[i].amount
        }
        // The end of day d back is the start of day d - 1 back.
        var points: [Double] = []
        points.reserveCapacity(days + 1)
        var next = 0
        for back in stride(from: days, through: 0, by: -1) {
            guard let end = calendar.date(byAdding: .day, value: 1 - back, to: today) else { continue }
            while next < sorted.count && sorted[next].date < end { next += 1 }
            points.append(back == 0 ? total : total - after[next])
        }
        let start = calendar.date(byAdding: .day, value: -days, to: today) ?? today
        let known = (sorted.first?.date).map { $0 < start } ?? false
        let then = points.first ?? 0
        let change: Double? = known && then > 0 ? (total - then) / then : nil
        return BalanceTrend(points: points, change: change, delta: known ? total - then : nil)
    }
}

/// The trend as a smooth line with a soft fill under it and a ring on
/// today. On Home it also has faint upright lines behind it and a bubble
/// over today saying how the total moved, as the Royal gold picture draws
/// them (ADR-014).
struct TrendChart: View {
    let points: [Double]
    let tint: Color
    /// Upright lines behind the line, spaced evenly up to today.
    var gridLines = 0
    /// Said in the bubble over today's ring.
    var endLabel: String? = nil

    var body: some View {
        GeometryReader { g in
            let at = Self.positions(points, in: g.size)
            ZStack {
                if gridLines > 1, let last = at.last {
                    Self.grid(gridLines, to: last.x, height: g.size.height)
                        .stroke(AppTheme.textPrimary.opacity(0.06), lineWidth: 1)
                }
                Self.area(points, in: g.size)
                    .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                Self.path(points, in: g.size)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let last = at.last {
                    Circle().fill(tint.opacity(0.35))
                        .frame(width: 18, height: 18)
                        .blur(radius: 4)
                        .position(last)
                    Circle().fill(AppTheme.cardDark)
                        .frame(width: 9, height: 9)
                        .overlay { Circle().strokeBorder(tint, lineWidth: 2) }
                        .position(last)
                    if let endLabel {
                        // The bubble's corner sits just past the ring and above it.
                        Color.clear.frame(width: 0, height: 0)
                            .overlay(alignment: .bottomTrailing) {
                                TrendBubble(text: endLabel)
                                    .fixedSize()
                                    .offset(x: 12, y: -10)
                            }
                            .position(last)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// `count` upright lines, the last through today and the rest spaced
    /// back from it, the first half a space in from the start.
    static func grid(_ count: Int, to x: CGFloat, height: CGFloat) -> Path {
        var p = Path()
        guard count > 1, x > 0 else { return p }
        let step = x / (CGFloat(count) - 0.5)
        for i in 0..<count {
            let gx = x - CGFloat(i) * step
            p.move(to: CGPoint(x: gx, y: 0))
            p.addLine(to: CGPoint(x: gx, y: height))
        }
        return p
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

/// The small label over today's ring: a dark pill with a tail.
private struct TrendBubble: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(.footnote, weight: .semibold).monospacedDigit())
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(AppTheme.cardMid, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                TrendBubbleTail()
                    .fill(AppTheme.cardMid)
                    .frame(width: 10, height: 5)
                    .offset(x: -8, y: 5)
            }
    }
}

private struct TrendBubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: The total

/// The hero, as the Royal gold picture draws it (ADR-014): the eye, "Total
/// Balance ›" into Wallet, the cash total and how it moved, its line across
/// the card with faint upright lines and today's change in a bubble, and
/// 1M, 3M, 6M, 1Y under it. The line runs under the words, never across them.
struct HomeBalanceHero: View {
    let total: Double
    let currency: String
    let trend: BalanceTrend?
    @Binding var hidden: Bool
    @Binding var range: HomeRange
    var onOpen: () -> Void

    @Environment(\.brandTint) private var brand
    @Environment(\.dynamicTypeSize) private var typeSize

    private var amount: String {
        hidden ? "••••••"
            : (total < 0 ? "-" : "") + CurrencyManager.shared.formatted(Swift.abs(total), currency: currency)
    }

    /// "+Rp 250.000" over today's ring.
    private var endLabel: String? {
        guard let delta = trend?.delta else { return nil }
        return (delta < 0 ? "−" : "+") + CurrencyManager.shared.formatted(Swift.abs(delta), currency: currency)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    HapticManager.shared.tap()
                    withAnimation(.easeInOut(duration: 0.2)) { hidden.toggle() }
                } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                        .font(.system(.body))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc(hidden ? "home.show_all" : "home.hide_all"))
                Button {
                    HapticManager.shared.tap()
                    onOpen()
                } label: {
                    HStack(spacing: 10) {
                        Text(loc("home.total_balance"))
                            .font(.system(.subheadline))
                        Image(systemName: "chevron.right")
                            .font(.system(.subheadline, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityHint(loc("home.open_wallet"))
                Spacer(minLength: 8)
            }
            .padding(.leading, 8)

            Text(amount)
                .font(.system(.largeTitle, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .padding(.horizontal, 20)
            if let change = trend?.change, !hidden {
                changeLine(change)
                    .padding(.horizontal, 20)
                    .padding(.top, 2)
            }
            if let trend, !hidden {
                TrendChart(points: trend.points, tint: brand.mark, gridLines: 7, endLabel: endLabel)
                    .frame(height: 60)
                    // From the card's edge to just short of the other, as
                    // drawn; with larger text the bubble gets a row of its own.
                    .padding(.trailing, 30)
                    .padding(.top, typeSize >= .xLarge ? 30 : 8)
                    .allowsHitTesting(false)
                HomeRangePicker(range: $range)
                    .padding(.horizontal, 12)
                    .padding(.top, -8)
            } else {
                Spacer(minLength: 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            // The faint light round today's end of the line.
            RadialGradient(colors: [brand.mark.opacity(0.12), brand.mark.opacity(0)],
                           center: UnitPoint(x: 0.9, y: 0.5), startRadius: 0, endRadius: 220)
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
            Text(range.comparedWith)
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
/// no picture (no bank in its name either, "Other") shows its first letter on
/// its own colours.
struct BankTile: View {
    let card: BankCard
    let name: String
    var size: CGFloat = 20

    /// The picture's key: the issuer's id for a bank, the wallet for an
    /// e-wallet. blu and Neo are listed as both and share one picture.
    /// With no bank chosen (or only a plain colour, `neutral-N`), the bank
    /// written into the account's name, as on accounts from before the bank
    /// picker: "Budi Santoso BRI" wears BRI's logo, as Wallet already calls
    /// it BRI (`distinctName`) and notifications already find it.
    static func logoKey(isWallet: Bool, wallet: String, issuer: String, holder: String = "") -> String? {
        let chosen: String?
        if isWallet {
            switch WalletProvider(rawValue: wallet) {
            case .blu: chosen = "blu"
            case .neobank: chosen = "neo"
            case .other, nil: chosen = nil
            case let provider?: chosen = provider.rawValue.lowercased()
            }
        } else {
            chosen = issuer.isEmpty || issuer.hasPrefix("neutral-") ? nil : issuer
        }
        return chosen ?? NotificationTx.issuer(inName: holder)
    }

    private var logo: UIImage? {
        Self.logoKey(isWallet: card.isDigitalWallet, wallet: card.walletProvider,
                     issuer: card.issuerID, holder: card.holderName)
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
/// row's end. A tap opens Wallet, where each account is managed (ADR-014):
/// Wallet left the tab bar for the chips and the total's arrow. Home's
/// period and transactions follow the main card.
struct HomeAccountChips: View {
    @Bindable var vm: AppViewModel
    var hideAll: Bool
    var onAdd: () -> Void
    var onOpen: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var chipWidth: CGFloat = 108

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.cards, id: \.id) { card in
                        chip(card)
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

    private func chip(_ card: BankCard) -> some View {
        let value = card.isCreditCard ? card.owedBalance() : card.computedBalance()
        let shown = (card.isHidden || hideAll) ? "••••" : CurrencyManager.shared.formatted(value, currency: card.resolvedCurrency)
        let name = card.distinctName(among: vm.cards)
        return Button {
            HapticManager.shared.tap()
            onOpen()
        } label: {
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
            .homeSurface(radius: AppRadius.md)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityHint(loc("home.open_wallet"))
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
