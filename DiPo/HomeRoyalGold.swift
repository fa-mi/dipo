import SwiftUI

// MARK: - Home, from ChatGPT's Royal gold picture
//
// ADR-014 (fa-mi/dipo-mcp): Fahmi chose the Royal gold Home
// (desain/chatgpt/2026-12-05-beranda-royal-emas.png) and every part of it.
// This file holds what that picture adds to Home:
//   - the arc on the page's ground;
//   - the total's range (1M, 3M, 6M, 1Y).
// The picture's "Your spending" ring left Home (ADR-019); Statistics has
// the categories. Its row of quick actions left too (ADR-024, ADR-027):
// each one opened a place the tab bar or the page already reaches.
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
