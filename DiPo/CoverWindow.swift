import SwiftUI
import UIKit

// MARK: - What stands over the app
//
// The lock (Face ID, or the phone's passcode) and the app-switcher cover stand
// in a window of their own, above the app's. That way they cover everything
// the app shows: open sheets and full-screen covers, alerts, toasts.
//
// Both used to be overlays on MainTabView. SwiftUI presents a sheet above the
// view that presents it, so an open sheet stayed on top of them:
// - in the picture iOS keeps for the app switcher;
// - on top of the lock after coming back to the app, where the sheet could
//   still be read and used without Face ID.
// On a phone a household shares, that is the threat the lock is for.
//
// A window was tried before, from AppDelegate's applicationWillResignActive
// (DiPo/PrivacyScreen.swift, removed). A scene-based app never receives that
// call, so it never showed. RootView now drives the window from the scene
// phase and the lock state.

/// What covers the app.
enum Cover: Equatable {
    /// Nothing: the app is in use.
    case clear
    /// The app isn't active: the app switcher may be taking its picture.
    case privacy
    /// Locked until Face ID or the passcode.
    case lock

    /// The lock wins. The cover stands whenever the scene isn't active.
    /// Splash and setup hold no finances, and were never covered.
    static func over(authState: AuthState, sceneActive: Bool) -> Cover {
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
}

@Observable
final class CoverModel {
    var cover: Cover = .clear
    var lockFadesIn = true
    var authVM: AuthViewModel?
}

/// The window's content: the lock or the cover, drawn as they always were.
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
            case .clear:
                EmptyView()
            }
        }
        // As the app's own window is drawn (FinanceAppMain).
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Owns the window and shows the lock or the cover in it.
@MainActor
final class CoverWindow {
    static let shared = CoverWindow()

    /// Above the app's windows and its alerts. System prompts (Face ID, the
    /// passcode, permission alerts) are drawn by iOS above every app window.
    static let level = UIWindow.Level.alert + 1

    /// The lock leaves with the spring it always had (RootView).
    static let lockAnimation = Animation.spring(response: 0.5, dampingFraction: 0.82)
    /// The window goes by this long after the unlock, animation or not.
    static let hideDeadline: TimeInterval = 1.0

    let model = CoverModel()
    private(set) var window: UIWindow?
    private let fixedScene: UIWindowScene?

    /// `scene` is for tests; the app finds its own.
    init(scene: UIWindowScene? = nil) {
        fixedScene = scene
    }

    /// Call when the lock state or the scene phase changes.
    func update(authVM: AuthViewModel, sceneActive: Bool) {
        model.authVM = authVM
        let next = Cover.over(authState: authVM.authState, sceneActive: sceneActive)
        let previous = model.cover
        guard next != previous else { return }

        if next == .lock { model.lockFadesIn = Cover.lockFadesIn(after: previous) }
        // The window is made the first time something covers the app.
        guard next == .clear || window != nil || makeWindow() != nil else { return }

        // The lock's own arrival and departure are animated; the cover comes
        // and goes at once, so the app switcher never catches it half drawn.
        if previous == .lock || (next == .lock && model.lockFadesIn) {
            withAnimation(Self.lockAnimation, completionCriteria: .logicallyComplete) {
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
        let locked = cover == .lock
        // The cover only hides; touches pass through to the app below.
        window.isUserInteractionEnabled = locked
        window.rootViewController?.view.accessibilityViewIsModal = locked
        if locked {
            // Typing in a sheet behind the lock stops: the keyboard is drawn
            // above every app window.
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
