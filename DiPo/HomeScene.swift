import SwiftUI

// MARK: - The picture at the top of Home
//
// A small landscape behind the header: a night sky in the dark theme, a
// morning one in the light, both over green hills, with DiPo standing on
// them and saying his line in a bubble. Approved in
// .mock/desain-referensi.html (B and C).
//
// The night is the Statistics hero's own colours (AppTheme.flow*): lapis
// into hanada into pine, the cobalt corner and the mint glow. The morning
// adds the only new colours, a sky blue, a pale horizon and the sun; they
// belong to the picture and colour nothing else. The nearest hill is the
// page colour, so the picture ends in the page without an edge.
//
// It carries no figure. Words go on DiPo's bubble, which is a card.

struct HomeSceneBackdrop: View {
    /// How far the picture reaches above the content: under the status bar,
    /// and into a pull past the top of the page.
    static let overhang: CGFloat = 420
    /// The status bar, near enough, for placing things in the sky.
    private static let statusBar: CGFloat = 54

    // The morning's own colours.
    private static let daySky = Color(hex: "#9FD8F5")
    private static let dayHaze = Color(hex: "#DDF2FB")
    private static let dayHorizon = Color(hex: "#EEF8F2")
    private static let sun = Color(hex: "#F2B51E")

    /// Stars: x as a fraction of the width, y in points below the top of the
    /// screen, radius, brightness.
    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat, a: Double)] = [
        (0.10, 26, 1.4, 0.8), (0.24, 70, 1.0, 0.6), (0.38, 112, 1.2, 0.7),
        (0.60, 92, 1.0, 0.6), (0.70, 18, 1.5, 0.85), (0.93, 60, 1.0, 0.55),
        (0.51, 140, 0.9, 0.5), (0.16, 150, 0.9, 0.5),
    ]

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            if scheme == .dark {
                Self.night(&context, size)
            } else {
                Self.day(&context, size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func night(_ c: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, b = size.height
        let top = overhang - statusBar
        let all = Path(CGRect(origin: .zero, size: size))
        c.fill(all, with: .color(AppTheme.flowLapis))
        c.fill(Path(CGRect(x: 0, y: top, width: w, height: max(0, b - top))),
               with: .linearGradient(Gradient(stops: [
                    .init(color: AppTheme.flowLapis, location: 0),
                    .init(color: AppTheme.flowHanada, location: 0.55),
                    .init(color: AppTheme.flowPine, location: 1),
               ]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: b)))
        c.fill(all, with: .radialGradient(Gradient(colors: [AppTheme.flowCobalt.opacity(0.9),
                                                            AppTheme.flowCobalt.opacity(0)]),
                                          center: CGPoint(x: 0, y: top), startRadius: 0, endRadius: w * 0.9))
        c.fill(all, with: .radialGradient(Gradient(colors: [AppTheme.flowMint.opacity(0.5),
                                                            AppTheme.flowMint.opacity(0)]),
                                          center: CGPoint(x: w * 0.5, y: b - 50), startRadius: 0, endRadius: w * 0.6))
        for s in stars {
            c.fill(Path(ellipseIn: CGRect(x: s.x * w - s.r, y: top + s.y - s.r, width: s.r * 2, height: s.r * 2)),
                   with: .color(.white.opacity(s.a)))
        }
        // A crescent: the moon with a bite taken out of it.
        let moon = CGPoint(x: w * 0.86, y: overhang + 87)
        c.drawLayer { layer in
            layer.fill(Path(ellipseIn: CGRect(x: moon.x - 18, y: moon.y - 18, width: 36, height: 36)),
                       with: .color(AppTheme.flowFrost))
            layer.blendMode = .destinationOut
            layer.fill(Path(ellipseIn: CGRect(x: moon.x - 9, y: moon.y - 24, width: 34, height: 34)),
                       with: .color(.black))
        }
        hills(&c, w: w, b: b, back: AppTheme.flowMoss, mid: AppTheme.flowPine.opacity(0.55))
        tree(&c, w: w, b: b, trunk: AppTheme.flowGround, crown: AppTheme.flowMoss, leaf: AppTheme.flowMoss)
        ground(&c, w: w, b: b)
    }

    private static func day(_ c: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, b = size.height
        let top = overhang - statusBar
        let all = Path(CGRect(origin: .zero, size: size))
        c.fill(all, with: .color(daySky))
        c.fill(Path(CGRect(x: 0, y: top, width: w, height: max(0, b - top))),
               with: .linearGradient(Gradient(stops: [
                    .init(color: daySky, location: 0),
                    .init(color: dayHaze, location: 0.7),
                    .init(color: dayHorizon, location: 1),
               ]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: b)))
        let sunAt = CGPoint(x: w * 0.86, y: overhang + 91)
        c.fill(Path(ellipseIn: CGRect(x: sunAt.x - 28, y: sunAt.y - 28, width: 56, height: 56)),
               with: .color(sun.opacity(0.2)))
        c.fill(Path(ellipseIn: CGRect(x: sunAt.x - 20, y: sunAt.y - 20, width: 40, height: 40)),
               with: .color(sun))
        cloud(&c, at: CGPoint(x: w * 0.14, y: overhang + 92), scale: 1)
        cloud(&c, at: CGPoint(x: w * 0.58, y: overhang - 12), scale: 0.75)
        hills(&c, w: w, b: b, back: AppTheme.flowWillow, mid: AppTheme.flowPine.opacity(0.75))
        tree(&c, w: w, b: b, trunk: AppTheme.flowMoss, crown: AppTheme.accent, leaf: AppTheme.flowPine)
        ground(&c, w: w, b: b)
    }

    private static func cloud(_ c: inout GraphicsContext, at p: CGPoint, scale k: CGFloat) {
        let puffs: [(dx: CGFloat, dy: CGFloat, rx: CGFloat, ry: CGFloat)] = [
            (0, 0, 38, 13), (26, -10, 26, 16), (-20, -4, 18, 11),
        ]
        for f in puffs {
            c.fill(Path(ellipseIn: CGRect(x: p.x + (f.dx - f.rx) * k, y: p.y + (f.dy - f.ry) * k,
                                          width: f.rx * 2 * k, height: f.ry * 2 * k)),
                   with: .color(.white.opacity(0.95)))
        }
    }

    /// Two hills, drawn for a 390-point-wide screen and stretched to the
    /// width; heights are points above the bottom of the picture.
    private static func hills(_ c: inout GraphicsContext, w: CGFloat, b: CGFloat, back: Color, mid: Color) {
        let s = w / 390
        func p(_ x: CGFloat, _ up: CGFloat) -> CGPoint { CGPoint(x: x * s, y: b - up) }
        var far = Path()
        far.move(to: p(0, 52))
        far.addCurve(to: p(200, 62), control1: p(70, 97), control2: p(140, 87))
        far.addCurve(to: p(390, 72), control1: p(260, 37), control2: p(330, 87))
        far.addLine(to: p(390, 0))
        far.addLine(to: p(0, 0))
        far.closeSubpath()
        c.fill(far, with: .color(back))
        var near = Path()
        near.move(to: p(0, 24))
        near.addCurve(to: p(250, 28), control1: p(90, 56), control2: p(170, 40))
        near.addCurve(to: p(390, 34), control1: p(330, 16), control2: p(360, 40))
        near.addLine(to: p(390, 0))
        near.addLine(to: p(0, 0))
        near.closeSubpath()
        c.fill(near, with: .color(mid))
    }

    /// A small tree low on the left, under DiPo's bubble.
    private static func tree(_ c: inout GraphicsContext, w: CGFloat, b: CGFloat, trunk: Color, crown: Color, leaf: Color) {
        let x = 26 * w / 390
        c.fill(Path(CGRect(x: x - 2, y: b - 44, width: 4, height: 16)), with: .color(trunk))
        c.fill(Path(ellipseIn: CGRect(x: x - 11, y: b - 61, width: 22, height: 22)), with: .color(crown))
        c.fill(Path(ellipseIn: CGRect(x: x - 14, y: b - 53, width: 14, height: 14)), with: .color(leaf))
    }

    /// The nearest rise, in the page's own colour, so the picture ends in it.
    private static func ground(_ c: inout GraphicsContext, w: CGFloat, b: CGFloat) {
        let s = w / 390
        func p(_ x: CGFloat, _ up: CGFloat) -> CGPoint { CGPoint(x: x * s, y: b - up) }
        var path = Path()
        path.move(to: p(0, 6))
        path.addCurve(to: p(390, 20), control1: p(110, 24), control2: p(230, 12))
        path.addLine(to: p(390, -1))
        path.addLine(to: p(0, -1))
        path.closeSubpath()
        c.fill(path, with: .color(AppTheme.bg))
    }
}

// MARK: - DiPo on his hill

/// DiPo standing on the hills with his line in a bubble beside him: the same
/// reminders as his row (DiPoHomeRow), one at a time with a pager, and when
/// he has nothing to remind, where the money stands. Tapping the words does
/// what they say; tapping him makes him hop and opens Ask DiPo.
///
/// He is the 3D model from Ask DiPo (DiPoDragon.swift), which stands on no
/// ground of its own and holds a phone with no logo on it. He stops drawing
/// when the page scrolls him away or Ask DiPo covers him.
struct DiPoSceneRow: View {
    let nudges: [DiPoNudge]
    /// Today in a few words ("Today is logged").
    var status: String? = nil
    /// Where the money stands (HomeMoneyLine); nil when balances are hidden.
    var money: String? = nil
    var awake = true
    var figure: CGFloat = 132
    var onAskDiPo: () -> Void
    var onNudge: (DiPoNudge.Action) -> Void

    @State private var page = 0
    private var current: DiPoNudge? { nudges.isEmpty ? nil : nudges[min(page, nudges.count - 1)] }

    private var title: String { current?.rowTitle ?? money ?? status ?? loc("dipo.ask") }
    private var detail: String? {
        if let current { return current.rowDetail }
        if money != nil { return status ?? loc("dipo.row_invite") }
        return loc("dipo.row_invite")
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            words
                .padding(.bottom, figure * 0.42)
            DiPoDragonView(mood: current?.mood ?? .idle, line: current?.id ?? "",
                           playing: awake, onTap: onAskDiPo)
                .frame(width: figure, height: figure)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(loc("dipo.a11y_ask"))
        }
        .onChange(of: nudges.map(\.id)) { _, _ in page = 0 }
        .animation(.spring(response: 0.35), value: current?.id)
    }

    private var words: some View {
        Button {
            HapticManager.shared.tap()
            if let current { onNudge(current.action) } else { onAskDiPo() }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.system(.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, nudges.count > 1 ? 22 : 0)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .modifier(SceneBubble())
            .contentShape(Rectangle())
            .id(current?.id ?? "money")
            .transition(.opacity)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityHint(current == nil ? loc("dipo.a11y_ask") : loc("dipo.a11y_open"))
        // The other reminders, one tap each, outside the bubble's own button.
        .overlay(alignment: .bottomTrailing) {
            if nudges.count > 1 {
                Button {
                    HapticManager.shared.tap()
                    withAnimation(.spring(response: 0.3)) { page = (page + 1) % nudges.count }
                } label: {
                    Text(verbatim: "\(min(page, nudges.count - 1) + 1)/\(nudges.count) \u{203A}")
                        .font(.system(.caption2, weight: .bold).monospacedDigit())
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(AppTheme.cardMid, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 14)
                .padding(.bottom, 12)
                .accessibilityLabel(loc("dipo.next"))
            }
        }
        // The bubble is paper and ink in both themes, as in the mock: a
        // dark card on the night sky read as a hole in it. The light theme's
        // own tokens give the paper, the ink and the pager.
        .environment(\.colorScheme, .light)
    }
}

/// DiPo's speech bubble on the picture, drawn as the mock draws it: paper
/// with an ink outline and a hard ink shadow under it, like a comic, and the
/// corner nearest DiPo tucked in. Reads on the night sky and the morning one.
struct SceneBubble: ViewModifier {
    func body(content: Content) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16,
                                           bottomTrailingRadius: 4, topTrailingRadius: 16,
                                           style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(AppTheme.textPrimary).offset(y: 3)
                    shape.fill(AppTheme.cardDark)
                }
            }
            .overlay { shape.stroke(AppTheme.textPrimary, lineWidth: 1.5) }
            .padding(.bottom, 3)
    }
}

/// Whether a view is on screen as the page scrolls (iOS 18 and later), so
/// DiPo can stop drawing once he is scrolled away. Earlier systems always
/// say yes.
struct OnScreenReader: ViewModifier {
    var onChange: (Bool) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollVisibilityChange(threshold: 0.05) { visible in onChange(visible) }
        } else {
            content
        }
    }
}
