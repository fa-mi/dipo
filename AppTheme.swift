import SwiftUI

// MARK: - Theme
//
// ┌─────────────────────────────────────────────────────────────────────────┐
// │ THE PALETTE IS FROZEN. Do not change a value here — ask Fahmi first.     │
// └─────────────────────────────────────────────────────────────────────────┘
//
// Not because these numbers are sacred, but because they were decided, and the
// reasoning is written beside each one. A redesign, a revamp, a reference to
// match, a contrast complaint — none of those is permission to edit a value in
// this file. Say which token you would change, from what to what, and why, and
// wait for an answer.
//
// Adding a NEW token for something that has no colour yet: fine. Using an
// existing token somewhere new, or at an opacity: fine. Changing one that is
// already here: ask.
//
// `DiPoTests/PaletteLockTests.swift` pins every value in both themes, so an
// accidental edit fails there. Category hues in `TxCategory.iconBg` are frozen
// on the same terms.

struct AppTheme {

    // MARK: Surfaces — unchanged from the original palette.

    static let bg            = Color(UIColor.adaptive(dark: "#1A1F1E", light: "#F2F4F3"))
    static let cardDark      = Color(UIColor.adaptive(dark: "#222827", light: "#FFFFFF"))
    static let cardMid       = Color(UIColor.adaptive(dark: "#2A3330", light: "#E4EAE8"))
    static let textPrimary   = Color(UIColor.adaptive(dark: "#FFFFFF",  light: "#0D1514"))
    static let textSecondary = Color(UIColor.adaptive(dark: "#8A9693",  light: "#4D6B62"))

    // MARK: Semantic colours
    //
    // Built around DiPo's original emerald, #1DB87A — the green of its first
    // buttons, chosen back over every alternative tried since: #008049 read as
    // dull, and systemGreen (135°, yellow-leaning) read as cheap lime on white.
    // The problem with light mode was the HUE, not the lightness.
    //
    // Everything else is set to sit beside it: one lightness band in light mode
    // (≈3.9:1 on white) so no colour looks heavier or muddier than the green,
    // and each dark value keeps its hue with the lightness the dark ground needs.
    // Ratios measured after rounding to hex, on the white card (light) and the
    // #222827 card (dark).
    //
    // Trade-off, chosen knowingly: the green is 2.56:1 on white, and white
    // labels on it are 2.56:1 too — the look of the original design. The
    // other colours stay at ≈3.9:1.

    /// THE green — brand, money in, success, primary actions. Same value in
    /// both themes: 2.56:1 on white · 5.85:1 on the dark card.
    static let accent  = Color(hex: "#1DB87A")
    static let green   = accent

    /// THE red — money out, errors, destructive actions, over-budget. A cool,
    /// slightly crimson red (358°) to pair with the emerald's 156°; the
    /// orange-leaning red it replaces fought it.
    /// Light #E5484D (3.91:1) · dark #FF6166 (5.11:1).
    static let red     = Color(UIColor.adaptive(dark: "#FF6166", light: "#E5484D"))

    /// Kept as names so call sites read by role; they ARE the tokens above.
    /// A fill and its text colour are the same value now — what changed is the
    /// label on top (`onVividFill`), which inverts with the theme.
    static let accentFill = accent
    static let redFill    = red
    static let flowIn     = accent
    static let flowOut    = red

    static let orange  = Color(UIColor.adaptive(dark: "#FB923C", light: "#CF5F04"))  // 6.62 / 3.97
    static let blue    = Color(UIColor.adaptive(dark: "#38BDF8", light: "#0789C3"))  // 7.00 / 3.91
    static let purple  = Color(UIColor.adaptive(dark: "#A78BFA", light: "#8B66F8"))  // 5.51 / 3.92
    static let teal    = Color(UIColor.adaptive(dark: "#06B6D4", light: "#058DA4"))  // 6.17 / 3.92
    /// Category and chart hues. None of them is red or green: those two mean
    /// money out and money in, and a coral "Food" circle beside every expense
    /// is how the list came to read as a wall of warnings.
    static let amber   = Color(UIColor.adaptive(dark: "#FBBF24", light: "#A67803"))  // 8.98 / 3.96
    static let indigo  = Color(UIColor.adaptive(dark: "#818CF8", light: "#6673F6"))  // 5.03 / 3.93
    static let fuchsia = Color(UIColor.adaptive(dark: "#E879F9", light: "#D819F5"))  // 6.09 / 3.91
    static let slate   = Color(UIColor.adaptive(dark: "#94A3B8", light: "#6E829F"))  // 5.85 / 3.92

    /// Decorative glow — the voice orb and the halo under a live mic. The one
    /// green allowed to stay bright in light mode, because it is light, not
    /// ink: it carries no information on its own (the orb speaks by moving),
    /// and a deep green glow reads as a smudge. Never text, icon or fill.
    static let voiceGlow = Color(uiColor: .systemGreen)

    // DiPo talking (DiPoTalk.swift, DiPoDragon.swift). The same in both themes:
    // a comic bubble is white paper and black ink whatever the theme, and
    // gold is gold.
    static let bubbleFill = Color(hex: "#FFFFFF")   // the speech bubble
    static let bubbleInk  = Color(hex: "#1A120C")   // its outline, drop shadow and text
    static let dipoCrown  = Color(hex: "#F2B51E")   // the Royal crown and his coins
    static let dipoSweat  = Color(hex: "#7CC8FF")   // the worried sweat drop

    // DiPo's Royal bubble (DiPoTalk.swift): a gold hairline around frosted
    // glass, and gold serif type for his opening word. The line is metallic in
    // both themes; the type needs a deeper gold on white to stay readable.
    static let royalGold      = Color(hex: "#C9A24D")   // hairline, darker stop
    static let royalGoldLight = Color(hex: "#F1DDA0")   // hairline, highlight
    static let royalGoldText  = Color(UIColor.adaptive(dark: "#E2C277", light: "#8E6A1F"))
    // The Royal splash's metal, from ChatGPT's drawing (ADR-010, fa-mi/dipo-mcp):
    // light at the top of a shape and deep at its foot, on the mark, the lit
    // line and the pill. Drawn on the dark ground only; the pill's word in the
    // light gold reads 10.9:1 there.
    static let royalMetalLight = Color(hex: "#FDE06A")
    static let royalMetalDeep  = Color(hex: "#D09224")

    // The Statistics headline's soft colour field (FlowField.swift), after the
    // "Flow" studies at feralui.dev/gradients: the Emerald preset by day, the
    // Aurora preset by night, Peach Pink and Ancient Purple when the balance is
    // heading below zero. Large blurred spots behind one card only — never
    // text, never a bar, never anything that carries a figure.
    static let flowWillow = Color(hex: "#8FE3B0")   // Young Willow
    static let flowPine   = Color(hex: "#22C79A")   // Pine Leaf
    static let flowMoss   = Color(hex: "#0B5F51")   // Black Moss
    static let flowHanada = Color(hex: "#2E6E80")   // Deep Hanada
    static let flowLapis  = Color(hex: "#16224D")   // Midnight Lapis
    static let flowPeach  = Color(hex: "#F09199")   // Peach Pink
    static let flowPlum   = Color(hex: "#895B8A")   // Ancient Purple

    // Added to match the dashboard's hero at dipo.info, which lays the same
    // field over a near-black ground with a mint glow and a cobalt corner.
    // The headline is that ground in both themes, as a card face is, so the
    // phone and the web open on the same picture.
    static let flowGround = Color(hex: "#05100D")   // the hero's ground
    static let flowMint   = Color(hex: "#4BE8A0")   // the glow across the middle
    static let flowCobalt = Color(hex: "#1E50A2")   // the top-left corner
    static let flowEmber  = Color(hex: "#7F1D1D")   // the low corner when the balance runs out
    static let flowFrost  = Color(hex: "#C8F3DC")   // the balance figure fades to this
    static let flowBlush  = Color(hex: "#FFD5D9")   // the balance figure, top, when it runs out
    static let flowPillInk = Color(hex: "#B9F6D6")  // "Safe until payday" on the field

    // The Rekening Bersama card face: the brand emerald running into a deep
    // teal, so a shared account reads as DiPo's own and never as one of the
    // bank cards beside it. Fixed in both themes, like every card face.
    static let jointCardDeep = Color(hex: "#058DA4")

    /// The track behind a green progress bar: a quiet surface in both modes.
    static let accentTrack = Color(UIColor.adaptive(dark: "#2A3330", light: "#E4EAE8"))

    /// Text and icons ON any solid semantic fill — green, red, orange, blue,
    /// purple, teal, or a category colour. White in light mode, as the original
    /// buttons were (2.56:1 on green, ≈3.9:1 on the rest); near-black in dark,
    /// where the fills are bright (7.22:1 on green, 6.31:1 on red).
    static let onVividFill = Color(UIColor.adaptive(dark: "#0D1514", light: "#FFFFFF"))
    static let onSolid     = onVividFill

    // Added by ADR-006 (fa-mi/dipo-mcp), approved by Fahmi on 2026-12-05.
    // New tokens: no existing value changed.

    /// Green TEXT and links. The emerald in dark mode (5.85:1 on the card); a
    /// deeper green in light, 5.17:1 on white and 4.68:1 on the page, where
    /// the emerald itself is 2.56:1. Icons, progress and charts stay `accent`.
    static let accentText  = Color(UIColor.adaptive(dark: "#1DB87A", light: "#087D52"))
    /// Text and icons on a `royalGold` fill, in both modes: 7.72:1. White on
    /// that gold is 2.40:1, so `onVividFill` never goes on gold.
    static let onRoyalFill = Color(hex: "#0D1514")
}

// MARK: - Radius

/// Corner radii. The app had 20 different values; 14 and 16 were each used
/// ~145 times for the same kind of surface. Five steps, each for a size of
/// thing, so nesting reads right (an inner element is always one step smaller).
/// Radii of 6pt and below are left as literals: thin progress bars and tick
/// marks, where the radius is geometry, not style.
enum AppRadius {
    /// Small chips, tags, tiny tiles.
    static let xs: CGFloat = 8
    /// Icon tiles, pills inside cards, text-field accessories.
    static let sm: CGFloat = 12
    /// Text fields, list rows, inner cards.
    static let md: CGFloat = 16
    /// Cards, primary buttons, form sections.
    static let lg: CGFloat = 20
    /// Hero cards, card faces, large surfaces.
    static let xl: CGFloat = 24
}

// MARK: - Layout

/// Width-driven layout rules.
///
/// The app used to branch on `userInterfaceIdiom == .pad`, which is the wrong
/// question on a foldable: the iPhone Duo reports `.phone` on both panels, so
/// the iPad path never ran and a single phone column simply stretched.
///
///     iPhone 17          393 x 852 pt
///     iPhone 17 Pro Max  440 x 956 pt
///     Duo, folded        466 x 678 pt   ← wider than any classic iPhone,
///                                          and 278 pt shorter
///     Duo, unfolded      626 x 890 pt   ← 42% wider than the widest iPhone
///
/// Asking about width instead of identity also survives the fold happening
/// while the app is open, which an idiom check cannot observe at all.
enum AppLayout {
    /// The widest classic iPhone. Past this, a single column of full-width
    /// cards stops reading as a phone layout and starts looking like a
    /// stretched one — line lengths grow past comfortable reading, and card
    /// content floats in whitespace.
    static let phoneContentMaxWidth: CGFloat = 440

    /// The narrowest a phone column gets when two stand side by side: an
    /// iPhone mini's width, less a little.
    static let columnMinWidth: CGFloat = 340
    static let columnGap: CGFloat = 20
    static let pageMargin: CGFloat = 22

    /// Whether a page this wide holds two phone columns, with the gap and
    /// the page's margins. The Duo opened and turned (about 794 pt beside the
    /// tab rail) does; opened upright (about 530 pt) and every iPhone held
    /// upright don't, and keep the one column they have today.
    static func fitsTwoColumns(_ width: CGFloat) -> Bool {
        width >= 2 * columnMinWidth + columnGap + 2 * pageMargin
    }

    /// Below this, a page is short: the Duo folded (about 630 pt under the
    /// status bar), an iPhone SE (about 647 pt), any iPhone on its side. Home
    /// then puts the period card straight under the cards, so what is left
    /// is on screen without scrolling. Every other iPhone held upright has
    /// 760 pt or more and keeps Home's order.
    static let shortPageHeight: CGFloat = 700

    /// Nothing is short before the page has been measured.
    static func isShortPage(_ height: CGFloat) -> Bool {
        height > 0 && height < shortPageHeight
    }
}

private struct PageColumnsKey: EnvironmentKey { static let defaultValue = 1 }
private struct PageIsShortKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// How many phone columns the tab's page has room for: 2 on a wide panel,
    /// 1 everywhere else. Set by MainTabView from the space beside its tabs.
    var pageColumns: Int {
        get { self[PageColumnsKey.self] }
        set { self[PageColumnsKey.self] = newValue }
    }

    /// Whether the tab's page is short (AppLayout.isShortPage). Set by
    /// MainTabView from the height it gives its pages.
    var pageIsShort: Bool {
        get { self[PageIsShortKey.self] }
        set { self[PageIsShortKey.self] = newValue }
    }
}

extension View {
    /// Caps content at phone width and centres it, leaving the background to
    /// span the full panel. On every classic iPhone this is a no-op; on the
    /// Duo it is what stops the layout from stretching.
    func phoneWidthCapped() -> some View {
        frame(maxWidth: AppLayout.phoneContentMaxWidth)
            .frame(maxWidth: .infinity)
    }

    /// A whole screen held to phone width: for screens pushed from a tab,
    /// which are one column whatever the panel. The page colour is carried
    /// to the edges, so the column doesn't sit on the system's background.
    func phoneColumn() -> some View {
        phoneWidthCapped()
            .background(AppTheme.bg.ignoresSafeArea())
    }
}

// MARK: - UIColor Adaptive Helper

extension UIColor {
    static func adaptive(dark: String, light: String) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }

    convenience init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:  (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:  (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:  (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(red: CGFloat(r) / 255, green: CGFloat(g) / 255,
                  blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }
}

// MARK: - Color Hex Extension

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:  (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:  (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:  (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255,
                  blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}
