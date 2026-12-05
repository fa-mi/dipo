import SwiftUI

// MARK: - The splash, as ChatGPT drew it
//
// ADR-010 (fa-mi/dipo-mcp, desain/chatgpt/): a dark green ground with two
// lit curves, one across the top-left corner and one across the bottom-right;
// the mark, "DiPo", "Digital Pocket ID" and the plan's pill in the middle.
// Free is green, with a white half-moon on the mark. Royal is gold metal,
// with the pill between two fine gold lines and above the tagline.
//
// The curves were traced from the drawings (850 by 1850) as fractions of the
// screen, so they sit the same on an SE and a Pro Max. Measured at 393 pt.

/// One of the splash's two curves. `closed` adds the far side, the "sheet"
/// the curve is the lit edge of: the top-left corner, or everything below.
struct SplashCurve: Shape {
    enum Edge { case top, bottom }
    var edge: Edge
    var closed = false

    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var path = Path()
        switch edge {
        case .top:
            // From the left edge, a quarter of the way down, up to the top edge.
            path.move(to: p(0, 0.233))
            path.addCurve(to: p(0.635, 0), control1: p(0.075, 0.16), control2: p(0.55, 0.10))
            if closed {
                path.addLine(to: p(0, 0))
                path.closeSubpath()
            }
        case .bottom:
            // From the bottom-left, rising to the right edge at 70%.
            path.move(to: p(0, 0.94))
            path.addCurve(to: p(1, 0.695), control1: p(0.362, 0.88), control2: p(0.575, 0.70))
            if closed {
                path.addLine(to: p(1, 1))
                path.addLine(to: p(0, 1))
                path.closeSubpath()
            }
        }
        return path
    }

    /// Where along the curve, left to right as a share of the screen's width,
    /// the line is brightest, and where it ends.
    var peak: CGFloat { edge == .top ? 0.36 : 0.72 }
    var end: CGFloat { edge == .top ? 0.635 : 1 }
}

/// A curve lit as drawn: a glow over the sheet beyond it, a softer one on
/// both sides, and the line itself, brightest in its middle stretch and
/// fading to nothing at both ends.
struct SplashRim: View {
    let edge: SplashCurve.Edge
    /// The line.
    let light: Color
    /// The glow, and the sheet beyond the line.
    let glow: Color
    var glowStrength: Double = 0.75
    /// Royal's line carries a wider halo of its own colour.
    var halo = false

    var body: some View {
        let line = SplashCurve(edge: edge)
        let sheet = SplashCurve(edge: edge, closed: true)
        let at = line.peak / line.end
        let fade = LinearGradient(
            stops: [
                .init(color: light.opacity(0), location: 0),
                .init(color: light.opacity(0.3), location: max(at - 0.3, 0.01)),
                .init(color: light, location: at),
                .init(color: light.opacity(0.4), location: min(at + 0.22, 0.97)),
                .init(color: light.opacity(0), location: 1),
            ],
            startPoint: .leading,
            endPoint: UnitPoint(x: line.end, y: 0.5))
        ZStack {
            sheet.fill(glow.opacity(glowStrength * 0.12))
            line.stroke(glow.opacity(glowStrength), lineWidth: 80)
                .blur(radius: 22)
                .mask { sheet }
            line.stroke(glow.opacity(glowStrength * 0.5), lineWidth: 30)
                .blur(radius: 22)
            if halo {
                line.stroke(fade, lineWidth: 26)
                    .blur(radius: 22)
                    .opacity(0.55)
            }
            line.stroke(fade, lineWidth: 6)
                .blur(radius: 4)
                .opacity(0.9)
            line.stroke(fade, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }
}

/// The splash's ground: near-black green with soft glows, and the two curves.
struct SplashGround: View {
    let isRoyal: Bool

    /// A soft glow: its centre and size as shares of the screen, its colour
    /// and its strength.
    private struct Glow: Identifiable {
        let id: Int
        let x, y, width, height: CGFloat
        let color: Color
        let opacity: Double
    }

    private var glows: [Glow] {
        isRoyal ? [
            Glow(id: 0, x: 0.45, y: 0.30, width: 0.70, height: 0.30, color: AppTheme.flowMoss, opacity: 0.55),
            Glow(id: 1, x: 0.90, y: 0.55, width: 0.40, height: 0.30, color: AppTheme.flowMoss, opacity: 0.40),
            Glow(id: 2, x: 0.85, y: 0.66, width: 0.40, height: 0.10, color: AppTheme.royalMetalDeep, opacity: 0.18),
        ] : [
            Glow(id: 0, x: 0.55, y: 0.08, width: 0.70, height: 0.20, color: AppTheme.accent, opacity: 0.55),
            Glow(id: 1, x: 0.95, y: 0.50, width: 0.50, height: 0.40, color: AppTheme.accent, opacity: 0.35),
            Glow(id: 2, x: 0.20, y: 0.45, width: 0.60, height: 0.30, color: AppTheme.flowMoss, opacity: 0.50),
            Glow(id: 3, x: 0.60, y: 0.78, width: 0.80, height: 0.16, color: AppTheme.accent, opacity: 0.45),
        ]
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                AppTheme.flowGround
                ForEach(glows) { glow in
                    Ellipse()
                        .fill(glow.color.opacity(glow.opacity))
                        .frame(width: glow.width * g.size.width, height: glow.height * g.size.height)
                        .position(x: glow.x * g.size.width, y: glow.y * g.size.height)
                        .blur(radius: 50)
                }
                SplashRim(edge: .top,
                          light: isRoyal ? AppTheme.royalMetalLight : AppTheme.flowFrost,
                          glow: isRoyal ? AppTheme.flowMoss : AppTheme.accent,
                          glowStrength: isRoyal ? 0.7 : 0.75,
                          halo: isRoyal)
                SplashRim(edge: .bottom,
                          light: isRoyal ? AppTheme.royalMetalLight : AppTheme.flowFrost,
                          glow: isRoyal ? AppTheme.flowMoss : AppTheme.accent,
                          glowStrength: isRoyal ? 0.7 : 0.75,
                          halo: isRoyal)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        // One picture, drawn once: the blurs are flattened together.
        .drawingGroup()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The mark on the splash: gold metal for Royal; for Free a green D, light at
/// the top, and a white half-moon.
struct SplashMark: View {
    let isRoyal: Bool
    var height: CGFloat

    var body: some View {
        ZStack {
            if isRoyal {
                DiPoMarkShape()
                    .fill(LinearGradient(colors: [AppTheme.royalMetalLight, AppTheme.royalMetalDeep],
                                         startPoint: .top, endPoint: .bottom))
            } else {
                DiPoMarkShape(part: .bowl)
                    .fill(LinearGradient(colors: [AppTheme.flowMint, AppTheme.accent],
                                         startPoint: .top, endPoint: .bottom))
                DiPoMarkShape(part: .leaf)
                    .fill(LinearGradient(colors: [.white, AppTheme.flowFrost],
                                         startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: height * DiPoMarkShape.aspect, height: height)
        .shadow(color: isRoyal ? AppTheme.royalMetalLight.opacity(0.25) : AppTheme.accent.opacity(0.35),
                radius: 12)
        .accessibilityHidden(true)
    }
}
