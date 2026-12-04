import SwiftUI

// MARK: - The first screens: the splash, and the welcome before sign-in
//
// Both open on the Statistics hero's ground and glow (FlowField), so the
// first thing a new user sees is the same picture the app's headline and
// the website's hero use. The things money goes on float around the welcome:
// a meal, a coin, a trip, noodles, a bill, a gift, a scooter, a piggy bank,
// a coffee and a card. They are emoji, which iOS draws in full colour, so
// there is no artwork to ship. Approved in .mock/desain-referensi.html (A).
//
// The ground is dark in both themes, as the hero is, so both screens set the
// dark colour scheme for their own tokens.

/// The category things around the welcome, each bobbing gently on its own
/// beat. Still with Reduce Motion.
struct FloatingThings: View {
    struct Thing {
        let emoji: String
        /// Centre, as a fraction of the space given.
        let x: CGFloat, y: CGFloat
        let size: CGFloat
        let tilt: Double
    }

    /// Two loose rows: one above DiPo, one under the words.
    static let welcome: [Thing] = [
        Thing(emoji: "🍔", x: 0.10, y: 0.07, size: 46, tilt: -10),
        Thing(emoji: "🪙", x: 0.44, y: 0.10, size: 34, tilt: 8),
        Thing(emoji: "✈️", x: 0.88, y: 0.08, size: 44, tilt: -14),
        Thing(emoji: "🧾", x: 0.14, y: 0.25, size: 40, tilt: -18),
        Thing(emoji: "🎁", x: 0.36, y: 0.21, size: 30, tilt: 10),
        Thing(emoji: "🍜", x: 0.86, y: 0.25, size: 46, tilt: 6),
        Thing(emoji: "🛵", x: 0.08, y: 0.93, size: 42, tilt: 8),
        Thing(emoji: "🐷", x: 0.40, y: 0.96, size: 30, tilt: -6),
        Thing(emoji: "☕", x: 0.68, y: 0.92, size: 34, tilt: 4),
        Thing(emoji: "💳", x: 0.93, y: 0.95, size: 40, tilt: -16),
    ]

    let things: [Thing]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        GeometryReader { g in
            ForEach(things.indices, id: \.self) { i in
                let t = things[i]
                Text(t.emoji)
                    .font(.system(size: t.size))
                    .rotationEffect(.degrees(t.tilt))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
                    .offset(y: lifted ? -7 : 3)
                    .animation(reduceMotion ? nil
                               : .easeInOut(duration: 2.4 + Double(i % 4) * 0.35)
                                   .repeatForever(autoreverses: true)
                                   .delay(Double(i % 5) * 0.18),
                               value: lifted)
                    .position(x: t.x * g.size.width, y: t.y * g.size.height)
            }
        }
        .onAppear { if !reduceMotion { lifted = true } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The hero's ground and glow, edge to edge.
struct WelcomeGround: View {
    var body: some View {
        ZStack {
            AppTheme.flowGround
            FlowField()
        }
        .ignoresSafeArea()
    }
}

/// DiPo in a ring, as on the welcome.
struct WelcomeMascot: View {
    var size: CGFloat = 128

    var body: some View {
        Image("DiPoMascot")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            // The picture's own black ground disappears against the hero's.
            .blendMode(.screen)
            .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// "Meet DiPo, / your money, neatly kept / until payday." The middle line
/// in DiPo's green: the one thing on the screen that colour is for.
struct WelcomeHeadline: View {
    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                Text(loc("welcome.title_1"))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(loc("welcome.title_2"))
                    .foregroundStyle(AppTheme.accent)
                Text(loc("welcome.title_3"))
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .font(.system(.title, design: .rounded, weight: .bold))
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Text(loc("welcome.sub"))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
    }
}
