import SwiftUI

// MARK: The plan's colour on every screen (ADR-058)
//
// Royal's buttons were gold on some screens and green on others: only the
// screens built after ADR-035 read the plan. Fahmi chose one rule in chat
// (2026-12): for Royal, every filled action button and every chosen or
// "on" control wears gold, on every screen. Green that means money (money
// in, a gain, "above cost") and the green of "done" stay green on both
// plans. Free does not change: `accentFill` is `accent`.

extension BrandTint {
    /// The plan's colours for the account now. PremiumManager is
    /// @Observable, so a view that reads this in its body follows the plan
    /// when it changes. Works in a sheet or a pushed screen, outside
    /// MainTabView's `brandTint` environment.
    @MainActor static var current: BrandTint { BrandTint(isRoyal: PremiumManager.shared.plan == .royal) }
}

/// A filled action button in the plan's colour: DiPo's green for Free, the
/// gold metal and its glow for Royal (ADR-035), with the label in the ink
/// that reads on it. Until the action can run, or when it is the second
/// action beside the main one, it keeps the screen's own neutral look:
/// `disabledLabel` on `disabledFill`.
struct BrandFilledButton<S: Shape>: ViewModifier {
    let shape: S
    var enabled = true
    var disabledFill: Color = AppTheme.cardMid
    var disabledLabel: Color = AppTheme.textSecondary

    @ViewBuilder
    func body(content: Content) -> some View {
        let tint = BrandTint.current
        if enabled {
            content
                .foregroundStyle(tint.onMark)
                .brandAction(tint, in: shape)
        } else {
            content
                .foregroundStyle(disabledLabel)
                .background(disabledFill, in: shape)
        }
    }
}

/// A date picker in the plan's calendar colour, as in Pilih Tanggal
/// (ADR-037): green for Free, gold for Royal, readable on either ground.
struct BrandCalendarTint: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.tint(BrandTint.current.calendar(dark: scheme == .dark))
    }
}

extension View {
    /// See `BrandFilledButton`.
    func brandFilled<S: Shape>(in shape: S, enabled: Bool = true,
                               disabledFill: Color = AppTheme.cardMid,
                               disabledLabel: Color = AppTheme.textSecondary) -> some View {
        modifier(BrandFilledButton(shape: shape, enabled: enabled,
                                   disabledFill: disabledFill, disabledLabel: disabledLabel))
    }

    /// A toggle, a stepper or a picker whose "on" or chosen state wears the
    /// plan's colour.
    func brandControlTint() -> some View {
        tint(BrandTint.current.mark)
    }

    /// See `BrandCalendarTint`.
    func brandCalendarTint() -> some View {
        modifier(BrandCalendarTint())
    }
}
