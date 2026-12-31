import SwiftUI
import UIKit

// MARK: - The Home Screen icon follows the plan
//
// DiPo Free for Free, DiPo Royal for Royal, switched as Royal starts and as
// it ends (ADR-062, fa-mi/dipo-mcp; Fahmi, 2026-12-31: "ikon berganti
// otomatis saat Royal mulai dan saat Royal berakhir"). iOS shows its own
// notice each time an app changes its icon, and lets it do so only while it
// is active; Fahmi chose the switch knowing both.
//
// The icon moves only on a plan that is known: an answer from RevenueCat
// (`PremiumManager.syncPlanFromCustomerInfo`) or a sign-out. The plan read
// from the cache at launch, or kept when RevenueCat can't be reached, never
// moves it, so an offline launch can't flip the icon back and forth. A plan
// that arrives while the app is in the background waits for the next time
// it is active (RootView).
//
// Until the Royal set is in the asset catalog (ChatGPT is redrawing DiPo,
// ADR-061) there is nothing to switch to, and this changes nothing. The app
// target includes every app icon set it has
// (ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS), so adding
// `AppIconRoyal.appiconset` is all it takes: no project or Info.plist edit.
@MainActor
enum AppIconSwitcher {
    /// The Royal icon set. `AppIcon`, the primary icon, is Free.
    nonisolated static let royalIconName = "AppIconRoyal"

    /// The plan the icon should show, held until the app is active.
    private static var pending: PremiumPlan?
    private static var switching = false

    /// The alternate icon a plan wants: nil is the primary icon, Free's.
    /// Royal falls back to it while its set isn't built into the app.
    static func iconName(for plan: PremiumPlan, royalIconShips: Bool) -> String? {
        plan == .royal && royalIconShips ? royalIconName : nil
    }

    /// Whether the Royal set is built into the app. The asset catalog
    /// lists every alternate icon it compiled in the app's Info.plist.
    static var royalIconShips: Bool {
        ["CFBundleIcons", "CFBundleIcons~ipad"].contains { key in
            let icons = Bundle.main.object(forInfoDictionaryKey: key) as? [String: Any]
            let alternates = icons?["CFBundleAlternateIcons"] as? [String: Any]
            return alternates?[royalIconName] != nil
        }
    }

    /// Whether the Home Screen shows the Royal icon now. The pictures of the
    /// icon inside the app (the app-switcher cover, the Shortcuts guide)
    /// follow this, so they always match the icon above them.
    static var showsRoyalIcon: Bool {
        UIApplication.shared.alternateIconName == royalIconName
    }

    /// Call with a plan that is known. Applied now if the app is active,
    /// otherwise the next time it is.
    static func follow(_ plan: PremiumPlan) {
        pending = plan
        applyPending()
    }

    /// Puts a waiting plan's icon on the Home Screen. Called as the app
    /// becomes active. A test run never changes the icon: the system's
    /// notice would sit over the screens being checked.
    static func applyPending() {
        guard let plan = pending, !switching, !RunContext.isUnderTest,
              UIApplication.shared.applicationState == .active,
              UIApplication.shared.supportsAlternateIcons else { return }
        let wanted = iconName(for: plan, royalIconShips: royalIconShips)
        guard UIApplication.shared.alternateIconName != wanted else {
            pending = nil
            return
        }
        switching = true
        Task { @MainActor in
            defer { switching = false }
            do {
                try await UIApplication.shared.setAlternateIconName(wanted)
                if pending == plan { pending = nil }
            } catch {
                // Kept: tried again the next time the app is active.
                print("App icon not changed: \(error.localizedDescription)")
            }
        }
    }
}

/// A picture with a Royal version, named "<name>Royal" in the asset catalog.
/// Until that version is added, both plans show the one there is.
enum PlanArt {
    static func name(_ base: String, royal: Bool,
                     exists: (String) -> Bool = { UIImage(named: $0) != nil }) -> String {
        royal && exists(base + "Royal") ? base + "Royal" : base
    }
}
