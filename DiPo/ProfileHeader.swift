import SwiftUI

// MARK: - Profile's header, as ChatGPT drew it
//
// ADR-046 (fa-mi/dipo-mcp): Profile and Settings follow ChatGPT's picture
// that Fahmi sent on 2026-12-16, Free in green and Royal in gold. This file
// holds the top of Profile, the part the picture styles beyond plain rows:
//   - the light behind it, two hills whose rims catch the plan's colour;
//   - the photo, or the name's first letter on the plan's metal;
//   - the plan under the name, as a small capsule;
//   - the card that leads to the plans.
// The rows below it stay grouped lists (DiPo/ListRows.swift), which is why
// these pieces live here rather than in ProfileView: the minimal rules
// (MinimalListTests) are for rows.
// Every colour comes from `BrandTint`, so Free is green and Royal gold
// without any view checking the plan. Measured from the picture at 393 pt.

// MARK: The light behind the header

/// Two hills under a lit sky: one from the left, its rim passing under the
/// photo, and one rising on the right beside the plan. Above each rim the
/// plan's colour glows; below it is the page.
struct ProfileGlow: View {
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    /// Tall enough to reach past the plan capsule, where the glow is gone.
    static let height: CGFloat = 340
    /// The picture's positions are from the top of the screen; the page
    /// starts below the status bar, so Profile lifts the glow by this much.
    static let statusBar: CGFloat = 59
    /// The left hill: its centre 70 pt off the left edge and 580 pt down,
    /// radius 440, so its rim meets the edge 145 pt down and passes under
    /// the photo.
    static let leftCentre = CGPoint(x: -70, y: 580)
    static let leftRadius: CGFloat = 440
    /// The right hill: its centre 127 pt past the right edge and 600 pt down,
    /// radius 410, so its rim rises from beside the plan to the edge.
    static let rightCentre = CGPoint(x: 127, y: 600)
    static let rightRadius: CGFloat = 410

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let left = Self.leftCentre
            let right = CGPoint(x: w + Self.rightCentre.x, y: Self.rightCentre.y)
            ZStack {
                hill(centre: left, radius: Self.leftRadius,
                     light: UnitPoint(x: 0, y: 150 / Self.height), reach: 230)
                hill(centre: right, radius: Self.rightRadius,
                     light: UnitPoint(x: 1, y: 225 / Self.height), reach: 160)
            }
        }
        .frame(height: Self.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One hill: the glow above its rim, the rim's soft light, then the rim,
    /// all fading out away from where the light falls.
    private func hill(centre: CGPoint, radius: CGFloat, light: UnitPoint, reach: CGFloat) -> some View {
        let dark = scheme == .dark
        let fade = RadialGradient(colors: [.white, .white.opacity(0)], center: light,
                                  startRadius: 0, endRadius: reach)
        return ZStack {
            Rectangle()
                .fill(RadialGradient(colors: [brand.mark.opacity(dark ? 0.34 : 0.16), brand.mark.opacity(0)],
                                     center: light, startRadius: 0, endRadius: reach))
                .mask { OutsideCircle(centre: centre, radius: radius).fill(style: FillStyle(eoFill: true)) }
            Circle()
                .stroke(brand.mark.opacity(dark ? 0.40 : 0.22), lineWidth: 10)
                .blur(radius: 9)
                .frame(width: radius * 2, height: radius * 2)
                .position(centre)
                .mask { OutsideCircle(centre: centre, radius: radius).fill(style: FillStyle(eoFill: true)) }
            Circle()
                .stroke(brand.shine.opacity(dark ? 0.55 : 0.40), lineWidth: 1.2)
                .frame(width: radius * 2, height: radius * 2)
                .position(centre)
        }
        .mask(Rectangle().fill(fade))
    }
}

// MARK: The photo

/// The user's photo, or the first letter of their name on the plan's metal,
/// with the camera that changes it. DiPo's mascot is no longer the stand-in:
/// the page is about the user.
struct ProfileAvatar: View {
    let image: UIImage?
    let name: String
    let onCamera: () -> Void
    @Environment(\.brandTint) private var brand

    static let size: CGFloat = 92

    /// The name's first letter, or nothing for a name with no letter in it.
    static func initial(of name: String) -> String? {
        guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .first(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return String(first).uppercased()
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: Self.size, height: Self.size)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(LinearGradient(colors: brand.metal, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(brand.shine.opacity(0.55), lineWidth: 1))
                Group {
                    if let letter = Self.initial(of: name) {
                        Text(letter).font(.system(size: 44, weight: .bold))
                    } else {
                        Image(systemName: "person.fill").font(.system(size: 38, weight: .semibold))
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                // The name is said right below it.
                .accessibilityHidden(true)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .shadow(color: brand.mark.opacity(0.35), radius: 14)
        .overlay(alignment: .bottomTrailing) {
            Button(action: onCamera) {
                Image(systemName: "camera.fill")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(AppTheme.cardMid, in: Circle())
            }
            .accessibilityLabel(loc("a11y.change_photo"))
            .hitTarget(30)
            .buttonStyle(ScaleButtonStyle())
            .offset(x: 4, y: 4)
        }
    }
}

// MARK: The plan under the name

/// "Free" with a leaf, or "Royal" with the crown: the glyph in the plan's
/// colour, the word in ink, on a capsule of the same colour.
struct ProfilePlanPill: View {
    let plan: PremiumPlan
    @Environment(\.brandTint) private var brand

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: plan == .royal ? "crown.fill" : "leaf.fill")
                .foregroundStyle(brand.ink)
            Text(plan.label)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .font(.system(.subheadline, weight: .semibold))
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(brand.mark.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(brand.mark.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

// MARK: The way to the plans

/// Free: the way to Royal. Royal: what it has. Either opens the plans.
/// Signed out, Log In above is the screen's green action, so the way to
/// Royal waits in neutral (ADR-045) until there is an account to upgrade.
struct ProfilePlanCard: View {
    let plan: PremiumPlan
    var isQuiet = false
    let action: () -> Void
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let royal = plan == .royal
        Button {
            HapticManager.shared.tap()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: royal ? "crown.fill" : "leaf.fill")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(isQuiet ? AppTheme.textSecondary : brand.ink)
                    .frame(width: 48, height: 48)
                    .background(isQuiet ? AppTheme.cardMid : brand.mark.opacity(0.22), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(royal ? "DiPo Royal" : loc("profile.upgrade_title"))
                        .font(.system(.headline, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(loc(royal ? "profile.royal_sub" : "profile.upgrade_sub"))
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isQuiet ? AppTheme.cardDark : brand.mark.opacity(dark ? 0.16 : 0.10),
                        in: RoundedRectangle(cornerRadius: AppRadius.lg))
            .overlay {
                if !isQuiet {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .strokeBorder(brand.mark.opacity(0.5), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        }
        .buttonStyle(ScaleButtonStyle())
    }
}
