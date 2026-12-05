import SwiftUI

// MARK: - DiPo's logo
//
// The DP monogram, approved in ADR-005 (fa-mi/dipo-mcp, brand/logo/). One
// shape in every colour: `scripts/make_logo.py` there writes the same path as
// SVG, and the app icon is drawn from it.
//
// Grid 100, weight 9. The D and the P share one stem, and the P's bowl locks
// inside the D's counter. Four closed outlines, filled even-odd, so the two
// counters are holes:
//
//     D outside   M21 13.5 H45.5 A36.5 … 45.5 86.5 H21 (corners 3) Z
//     D inside    M27 22.5 H45.5 A27.5 … 45.5 77.5 H27 Z
//     P outside   M27 28.5 H44.5 A17 …   44.5 62.5 H27 Z
//     P inside    M27 37.5 H44.5 A8 …    44.5 53.5 H27 Z
//
// Each bowl is drawn as two tangent arcs, which say where the curve goes
// without a clockwise flag to get backwards.

struct DiPoMonogram: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let ox = rect.midX - 50 * s
        let oy = rect.midY - 50 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }

        var path = Path()

        /// A bowl's outline: from (left, top) right to the bowl, round a half
        /// circle of radius r to the bottom, and back to (left, bottom).
        func bowl(left: CGFloat, joint: CGFloat, top: CGFloat, radius r: CGFloat) {
            let bottom = top + 2 * r
            path.move(to: p(left, top))
            path.addLine(to: p(joint, top))
            path.addArc(tangent1End: p(joint + r, top), tangent2End: p(joint + r, top + r), radius: r * s)
            path.addArc(tangent1End: p(joint + r, bottom), tangent2End: p(joint, bottom), radius: r * s)
            path.addLine(to: p(left, bottom))
            path.closeSubpath()
        }

        // The D's outside, with its two left corners rounded by 3.
        let corner: CGFloat = 3
        path.move(to: p(18 + corner, 13.5))
        path.addLine(to: p(45.5, 13.5))
        path.addArc(tangent1End: p(82, 13.5), tangent2End: p(82, 50), radius: 36.5 * s)
        path.addArc(tangent1End: p(82, 86.5), tangent2End: p(45.5, 86.5), radius: 36.5 * s)
        path.addLine(to: p(18 + corner, 86.5))
        path.addArc(tangent1End: p(18, 86.5), tangent2End: p(18, 13.5), radius: corner * s)
        path.addArc(tangent1End: p(18, 13.5), tangent2End: p(45.5, 13.5), radius: corner * s)
        path.closeSubpath()

        bowl(left: 27, joint: 45.5, top: 22.5, radius: 27.5)   // D inside
        bowl(left: 27, joint: 44.5, top: 28.5, radius: 17)     // P outside
        bowl(left: 27, joint: 44.5, top: 37.5, radius: 8)      // P inside
        return path
    }
}

extension DiPoMonogram {
    /// The monogram filled as it must be: even-odd, so the counters are holes.
    func logo(_ color: Color) -> some View {
        fill(color, style: FillStyle(eoFill: true))
    }
}

/// The app icon, drawn: the emerald monogram on the hero's ground, 72% of
/// the side, in the icon's rounded square. The splash, the welcome and the
/// sign-in sheet show it, so the app opens on what the home screen showed.
struct DiPoAppMark: View {
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            AppTheme.flowGround
            DiPoMonogram()
                .logo(AppTheme.accent)
                .padding(size * 0.14)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
        // A hairline, so the dark square keeps its edge on a dark ground.
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }
}

/// A profile without a photo: the first letter of the name on a quiet disc,
/// or a person when there is no name yet. DiPo's face used to stand in here;
/// ADR-002 takes the mascot out, and a logo is not a face.
struct ProfileInitial: View {
    var name: String
    var size: CGFloat

    private var letter: String? {
        name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() }
    }

    var body: some View {
        ZStack {
            Circle().fill(AppTheme.cardMid)
            if let letter {
                Text(verbatim: letter)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
