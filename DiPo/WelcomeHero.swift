import SwiftUI

// MARK: - The first screens: the splash, and the welcome before sign-in
//
// Both are drawn as .mock/desain-referensi.html (A) draws the welcome: the
// Statistics hero's colours laid as that mock lays them (a cobalt corner, a
// mint glow across the middle behind the words, Deep Hanada low on the right),
// the things money goes on floating round the edges, and DiPo's face in a
// glass ring. The things are emoji, which iOS draws in full colour, so there
// is no artwork to ship.
//
// Build 187 drew DiPo as the whole picture shrunk into the ring and blended
// with `.screen`, which washed him out; its ground was the Statistics field,
// whose glows sit in the corners of a wide card and left the middle of a
// tall screen dark. Both now follow the mock.
//
// The ground is dark in both themes, as the hero is, so both screens set the
// dark colour scheme for their own tokens.

/// The category things round the welcome, each bobbing gently on its own
/// beat. Still with Reduce Motion. Placed over the whole screen, status bar
/// included, as the mock places them on its 390 by 844 phone.
struct FloatingThings: View {
    struct Thing {
        let emoji: String
        /// Centre, as a fraction of the screen.
        let x: CGFloat, y: CGFloat
        /// As the mock draws it on a 390-point-wide screen; see placed(_:in:).
        let size: CGFloat
        let tilt: Double
        /// Further back: a touch soft and faded, as in the mock.
        var far = false
        /// Left out on a short screen (an SE), where the words need its place.
        var tallOnly = false
    }

    /// A screen shorter than this (points, status bar included) is short.
    static let short: CGFloat = 700

    /// Two loose rows: one above DiPo, one above the buttons. The mock's
    /// positions, converted to centres.
    static let welcome: [Thing] = [
        Thing(emoji: "🍔", x: 0.059, y: 0.120, size: 62, tilt: -14),
        Thing(emoji: "🪙", x: 0.436, y: 0.116, size: 40, tilt: 10, far: true),
        Thing(emoji: "✈️", x: 0.938, y: 0.135, size: 60, tilt: 18),
        Thing(emoji: "🍜", x: 0.869, y: 0.255, size: 66, tilt: -8, tallOnly: true),
        Thing(emoji: "🧾", x: 0.108, y: 0.277, size: 56, tilt: -22, tallOnly: true),
        Thing(emoji: "🎁", x: 0.346, y: 0.252, size: 34, tilt: 14, far: true, tallOnly: true),
        Thing(emoji: "💳", x: 0.962, y: 0.748, size: 54, tilt: 12),
        Thing(emoji: "🛵", x: 0.056, y: 0.758, size: 56, tilt: 14),
        Thing(emoji: "🐷", x: 0.428, y: 0.767, size: 34, tilt: -6, far: true),
        Thing(emoji: "☕", x: 0.728, y: 0.751, size: 40, tilt: -18),
    ]

    /// The welcome's top row, over the whole screen.
    static var welcomeTop: [Thing] { Array(welcome.prefix(6)) }

    /// The welcome's bottom row, in a band just above its buttons: the
    /// screen there holds sign-in buttons the mock's two don't, so the row
    /// goes with the buttons rather than with the screen. Centres as
    /// fractions of the band.
    static let bandHeight: CGFloat = 72
    static let welcomeBand: [Thing] = [
        Thing(emoji: "🛵", x: 0.056, y: 0.52, size: 50, tilt: 14),
        Thing(emoji: "🐷", x: 0.428, y: 0.60, size: 31, tilt: -6, far: true),
        Thing(emoji: "☕", x: 0.728, y: 0.48, size: 36, tilt: -18),
        Thing(emoji: "💳", x: 0.962, y: 0.42, size: 49, tilt: 12),
    ]

    /// The mock's sizes, drawn smaller. At full size on a phone the things
    /// crowded DiPo and ran off the edges, so the screen read as zoomed in
    /// (build 189).
    static let calm: CGFloat = 0.8
    /// The least room between a thing and the screen's side, in points.
    static let margin: CGFloat = 10

    /// Where a thing is drawn in a space of this size, and how big. The
    /// sizes follow the width up to the mock's 390 points and no further,
    /// and every thing is pulled in until it is whole on the screen.
    static func placed(_ t: Thing, in size: CGSize) -> (center: CGPoint, side: CGFloat) {
        let side = t.size * min(size.width / 390, 1) * calm
        // A tilted glyph is wider than it is set; 0.6 of its size covers it.
        let inset = side * 0.6 + margin
        let x = min(max(t.x * size.width, inset), size.width - inset)
        return (CGPoint(x: x, y: t.y * size.height), side)
    }

    let things: [Thing]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        GeometryReader { g in
            // The band above the buttons is never the whole screen's height.
            let shown = g.size.height < Self.short && g.size.height > Self.bandHeight
                ? things.indices.filter { !things[$0].tallOnly } : Array(things.indices)
            ForEach(shown, id: \.self) { i in
                let t = things[i]
                let at = Self.placed(t, in: g.size)
                Text(t.emoji)
                    .font(.system(size: at.side))
                    .rotationEffect(.degrees(t.tilt))
                    .blur(radius: t.far ? 1.2 : 0)
                    .opacity(t.far ? 0.92 : 1)
                    .shadow(color: .black.opacity(t.far ? 0.35 : 0.45), radius: t.far ? 5 : 9, y: t.far ? 8 : 14)
                    .offset(y: lifted ? -7 : 3)
                    .animation(reduceMotion ? nil
                               : .easeInOut(duration: 2.4 + Double(i % 4) * 0.35)
                                   .repeatForever(autoreverses: true)
                                   .delay(Double(i % 5) * 0.18),
                               value: lifted)
                    .position(at.center)
            }
        }
        .onAppear { if !reduceMotion { lifted = true } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The welcome's ground, edge to edge: the hero's ground darkened to teal at
/// the top, the cobalt corner, the mint glow behind the words and Deep
/// Hanada low on the right. The mock's CSS, glow for glow, with the hero's
/// tokens (radii and centres as fractions of the screen; the fade as a
/// fraction of the radius).
struct WelcomeGround: View {
    private struct Glow {
        let rx: CGFloat, ry: CGFloat, cx: CGFloat, cy: CGFloat
        let color: Color, alpha: Double, fade: CGFloat
    }

    /// Bottom first: the last one paints on top.
    private static let glows: [Glow] = [
        Glow(rx: 0.80, ry: 0.50, cx: 1.0, cy: 1.0, color: AppTheme.flowHanada, alpha: 0.70, fade: 0.70),
        Glow(rx: 0.90, ry: 0.45, cx: 0.5, cy: 0.52, color: AppTheme.flowMint, alpha: 0.55, fade: 0.70),
        Glow(rx: 1.20, ry: 0.70, cx: 0.0, cy: 0.0, color: AppTheme.flowCobalt, alpha: 0.85, fade: 0.55),
    ]

    var body: some View {
        GeometryReader { g in
            ZStack {
                AppTheme.flowGround
                LinearGradient(colors: [AppTheme.flowHanada.opacity(0.22), .clear],
                               startPoint: .top, endPoint: .bottom)
                ForEach(Self.glows.indices, id: \.self) { i in
                    let glow = Self.glows[i]
                    EllipticalGradient(
                        gradient: Gradient(stops: [
                            .init(color: glow.color.opacity(glow.alpha), location: 0),
                            .init(color: glow.color.opacity(0), location: glow.fade),
                        ]),
                        center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                        .frame(width: 2 * glow.rx * g.size.width, height: 2 * glow.ry * g.size.height)
                        .position(x: glow.cx * g.size.width, y: glow.cy * g.size.height)
                }
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// DiPo's face, cut from the mascot picture where the welcome mock cuts it
/// (the picture drawn 200 wide, the face's corner at 62, 103), so he fills a
/// circle: the whole picture is two-thirds empty margin and shrinks to a
/// smudge in one. For the welcome's ring and Home's header.
struct DiPoFace: View {
    var size: CGFloat

    var body: some View {
        let k = size / 84
        Image("DiPoMascot")
            .resizable()
            .interpolation(.high)
            .frame(width: 200 * k, height: 300 * k)
            .offset(x: -62 * k, y: -103 * k)
            .frame(width: size, height: size, alignment: .topLeading)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// DiPo's face in a glass ring, as on the welcome.
struct WelcomeMascot: View {
    /// The ring's width; the face is 8 less.
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            Circle()
                .fill(AppTheme.textPrimary.opacity(0.12))
            DiPoFace(size: size - 8)
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(AppTheme.textPrimary.opacity(0.28), lineWidth: 1))
        // The glass's lit top edge.
        .overlay(
            Circle()
                .inset(by: 1)
                .trim(from: 0.58, to: 0.92)
                .stroke(AppTheme.textPrimary.opacity(0.35), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }
}

/// "Meet DiPo, / your money, neatly kept / until payday." The middle line in
/// the hero's pale mint, as the mock has it: DiPo's own green is too dark to
/// read on the glow behind it.
struct WelcomeHeadline: View {
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(loc("welcome.title_1"))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(loc("welcome.title_2"))
                    .foregroundStyle(AppTheme.flowPillInk)
                Text(loc("welcome.title_3"))
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .font(.system(.title, weight: .bold))
            .tracking(-0.5)
            .lineSpacing(2)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Text(loc("welcome.sub"))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textPrimary.opacity(0.72))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
    }
}
