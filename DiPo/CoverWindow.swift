import SwiftUI
import UIKit

// MARK: - What stands over the app
//
// The lock (Face ID, or the phone's passcode), the app-switcher cover and the
// admin's maintenance page stand in a window of their own, above the app's.
// That way they cover everything the app shows: open sheets and full-screen
// covers, alerts, toasts.
//
// The lock and the cover used to be overlays on MainTabView, and the
// maintenance page one on RootView. SwiftUI presents a sheet above the
// view that presents it, so an open sheet stayed on top of them:
// - in the picture iOS keeps for the app switcher;
// - on top of the lock after coming back to the app, where the sheet could
//   still be read and used without Face ID.
// On a phone a household shares, that is the threat the lock is for.
//
// A window was tried before, from AppDelegate's applicationWillResignActive
// (DiPo/PrivacyScreen.swift, removed). A scene-based app never receives that
// call, so it never showed. RootView now drives the window from the scene
// phase, the lock state and the maintenance switch.

/// The admin's words for the maintenance page (`app_config/maintenance`).
/// Empty ones show the app's own (MaintenanceView in RootView.swift).
struct MaintenanceNotice: Equatable {
    var title = ""
    var message = ""
}

/// What covers the app.
enum Cover: Equatable {
    /// Nothing: the app is in use.
    case clear
    /// The app isn't active: the app switcher may be taking its picture.
    case privacy
    /// Locked until Face ID or the passcode.
    case lock
    /// The admin has closed the app for maintenance.
    case maintenance

    /// Maintenance wins over everything, the splash and the lock included:
    /// the app is closed until the admin opens it again. Then the lock. The
    /// cover stands whenever the scene isn't active. Splash and setup hold
    /// no finances, and were never covered.
    static func over(authState: AuthState, sceneActive: Bool, maintenance: Bool) -> Cover {
        if maintenance { return .maintenance }
        switch authState {
        case .biometric:      return .lock
        case .authenticated:  return sceneActive ? .clear : .privacy
        case .splash, .setup: return .clear
        }
    }

    /// How the lock arrives. Over the cover, at once, so nothing behind it
    /// shows in between. Over the splash at launch, fading in, as before.
    static func lockFadesIn(after previous: Cover) -> Bool {
        previous == .clear
    }

    /// The lock and the maintenance page stop the app, so they take every
    /// touch. The cover only hides; touches pass through to the app below.
    var stopsTheApp: Bool { self == .lock || self == .maintenance }

    /// How a change is animated; nil is at once.
    /// - The lock leaves with its spring, and fades in over the splash.
    /// - The maintenance page fades in and out over the app, as it always did.
    /// - Anything else is at once, so nothing behind shows in between and the
    ///   app switcher never catches a page half drawn.
    static func animation(from previous: Cover, to next: Cover) -> Animation? {
        switch (previous, next) {
        case (.lock, .clear), (.lock, .privacy):
            return CoverWindow.lockAnimation
        case (_, .lock):
            return lockFadesIn(after: previous) ? CoverWindow.lockAnimation : nil
        case (.clear, .maintenance), (.maintenance, .clear):
            return CoverWindow.maintenanceFade
        default:
            return nil
        }
    }
}

@Observable
final class CoverModel {
    var cover: Cover = .clear
    var lockFadesIn = true
    var authVM: AuthViewModel?
    var maintenance = MaintenanceNotice()
}

/// The window's content: the lock, the cover or the maintenance page, drawn
/// as they always were.
struct CoverStack: View {
    let model: CoverModel

    var body: some View {
        ZStack {
            switch model.cover {
            case .privacy:
                PrivacyCover()
                    .transition(.identity)
            case .lock:
                if let authVM = model.authVM {
                    BiometricGateView(authVM: authVM)
                        .transition(AnyTransition.asymmetric(
                            insertion: model.lockFadesIn ? AnyTransition.opacity : AnyTransition.identity,
                            removal: AnyTransition.scale(scale: 1.05).combined(with: .opacity)))
                }
            case .maintenance:
                MaintenanceView(title: model.maintenance.title, message: model.maintenance.message)
                    .transition(.opacity)
            case .clear:
                EmptyView()
            }
        }
        // As the app's own window is drawn (FinanceAppMain).
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Owns the window and shows the lock, the cover or the maintenance page in it.
@MainActor
final class CoverWindow {
    static let shared = CoverWindow()

    /// Above the app's windows and its alerts. System prompts (Face ID, the
    /// passcode, permission alerts) are drawn by iOS above every app window.
    static let level = UIWindow.Level.alert + 1

    /// The lock leaves with the spring it always had (RootView).
    static let lockAnimation = Animation.spring(response: 0.5, dampingFraction: 0.82)
    /// The maintenance page's fade (FirebaseSupportService's listener).
    static let maintenanceFade = Animation.easeInOut(duration: 0.3)
    /// The window goes by this long after the unlock, animation or not.
    static let hideDeadline: TimeInterval = 1.0

    let model = CoverModel()
    private(set) var window: UIWindow?
    private let fixedScene: UIWindowScene?

    /// `scene` is for tests; the app finds its own.
    init(scene: UIWindowScene? = nil) {
        fixedScene = scene
    }

    /// Call when the lock state, the scene phase or the maintenance switch
    /// changes. `maintenance` is nil while the app is open.
    func update(authVM: AuthViewModel, sceneActive: Bool, maintenance: MaintenanceNotice?) {
        model.authVM = authVM
        // New words from the admin show at once, the page already up or not.
        // Gone, the last ones stay for the page's fade out.
        if let maintenance, maintenance != model.maintenance { model.maintenance = maintenance }
        let next = Cover.over(authState: authVM.authState, sceneActive: sceneActive,
                              maintenance: maintenance != nil)
        let previous = model.cover
        guard next != previous else { return }

        if next == .lock { model.lockFadesIn = Cover.lockFadesIn(after: previous) }
        // The window is made the first time something covers the app.
        guard next == .clear || window != nil || makeWindow() != nil else { return }

        if let animation = Cover.animation(from: previous, to: next) {
            withAnimation(animation, completionCriteria: .logicallyComplete) {
                model.cover = next
            } completion: { [weak self] in
                // Unless something covered the app again meanwhile.
                if self?.model.cover == .clear { self?.hideWindow() }
            }
            if next == .clear {
                // In case the animation never reports back: an empty window
                // left up would take every touch, and the app would seem frozen.
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDeadline) { [weak self] in
                    if self?.model.cover == .clear { self?.hideWindow() }
                }
            }
        } else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { model.cover = next }
            if next == .clear { hideWindow() }
        }
        if next != .clear, let window { show(window, for: next) }
    }

    private func show(_ window: UIWindow, for cover: Cover) {
        // The app's own appearance setting, as its window has it.
        switch appColorScheme() {
        case .dark?:  window.overrideUserInterfaceStyle = .dark
        case .light?: window.overrideUserInterfaceStyle = .light
        default:      window.overrideUserInterfaceStyle = .unspecified
        }
        let locked = cover.stopsTheApp
        window.isUserInteractionEnabled = locked
        window.rootViewController?.view.accessibilityViewIsModal = locked
        if locked {
            // Typing in a sheet behind stops: the keyboard is drawn above
            // every app window.
            _ = UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                to: nil, from: nil, for: nil)
        }
        window.isHidden = false
        if locked { window.makeKey() }
        // Drawn now, before iOS takes the app switcher's picture.
        window.layoutIfNeeded()
    }

    private func hideWindow() {
        guard let window, !window.isHidden else { return }
        let wasKey = window.isKeyWindow
        window.isHidden = true
        if wasKey {
            window.windowScene?.windows
                .first { $0 !== window && !$0.isHidden && $0.windowLevel == .normal }?
                .makeKey()
        }
    }

    @discardableResult
    private func makeWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = fixedScene
            ?? scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first else { return nil }
        let host = UIHostingController(rootView: CoverStack(model: model))
        host.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.windowLevel = Self.level
        window.rootViewController = host
        window.isHidden = true
        self.window = window
        return window
    }
}
