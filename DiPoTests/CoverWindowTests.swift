import XCTest
import UIKit
@testable import DiPo

/// The lock and the app-switcher cover stand in a window of their own, above
/// the app's, so an open sheet is covered too (DiPo/CoverWindow.swift). As
/// overlays on MainTabView they sat under any open sheet: the sheet showed in
/// the app switcher, and stayed usable on top of the lock after coming back.
@MainActor
final class CoverWindowTests: XCTestCase {

    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The lock wins; the cover stands whenever the scene isn't active.
    /// Splash and setup hold no finances and are never covered.
    func testWhatCoversTheApp() {
        XCTAssertEqual(Cover.over(authState: .biometric, sceneActive: true), .lock)
        XCTAssertEqual(Cover.over(authState: .biometric, sceneActive: false), .lock)
        XCTAssertEqual(Cover.over(authState: .authenticated, sceneActive: false), .privacy)
        XCTAssertEqual(Cover.over(authState: .authenticated, sceneActive: true), .clear)
        for state in [AuthState.splash, .setup] {
            for active in [true, false] {
                XCTAssertEqual(Cover.over(authState: state, sceneActive: active), .clear)
            }
        }
    }

    /// Coming back, the lock replaces the cover at once: nothing behind it
    /// shows in between. At launch it fades in over the splash, as before.
    func testTheLockArrivesAtOnceOverTheCover() {
        XCTAssertFalse(Cover.lockFadesIn(after: .privacy))
        XCTAssertTrue(Cover.lockFadesIn(after: .clear))
    }

    /// With a sheet open, the cover and the lock stand above it. The cover
    /// lets touches through; the lock takes them, so the sheet behind it
    /// can't be used.
    func testTheWindowStandsAboveAnOpenSheet() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let app = UIWindow(windowScene: scene)
        let screen = UIViewController()
        app.rootViewController = screen
        app.makeKeyAndVisible()
        let sheet = UIViewController()
        screen.present(sheet, animated: false)
        let covers = CoverWindow(scene: scene)
        defer {
            covers.window?.isHidden = true
            sheet.dismiss(animated: false)
            app.isHidden = true
        }
        XCTAssertNotNil(screen.presentedViewController, "no sheet open")

        let auth = AuthViewModel()
        auth.authState = .authenticated
        covers.update(authVM: auth, sceneActive: false)
        let window = try XCTUnwrap(covers.window)
        XCTAssertEqual(covers.model.cover, .privacy)
        XCTAssertFalse(window.isHidden)
        XCTAssertGreaterThan(window.windowLevel.rawValue, app.windowLevel.rawValue)
        XCTAssertEqual(window.frame.size, scene.coordinateSpace.bounds.size, "the whole screen")
        XCTAssertFalse(window.isUserInteractionEnabled, "the cover only hides")

        covers.update(authVM: auth, sceneActive: true)
        XCTAssertTrue(window.isHidden, "back in the app, nothing stands over it")

        auth.authState = .biometric
        covers.update(authVM: auth, sceneActive: true)
        XCTAssertEqual(covers.model.cover, .lock)
        XCTAssertFalse(window.isHidden)
        XCTAssertTrue(window.isUserInteractionEnabled)
        XCTAssertTrue(window.isKeyWindow)

        // Unlocked: the lock leaves with its animation, then the window
        // goes, at the latest by the deadline.
        auth.authState = .authenticated
        covers.update(authVM: auth, sceneActive: true)
        XCTAssertEqual(covers.model.cover, .clear)
        let deadline = Date().addingTimeInterval(CoverWindow.hideDeadline + 2)
        while !window.isHidden && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(window.isHidden)
        XCTAssertFalse(window.isKeyWindow)
    }

    /// RootView feeds the window both changes, and sets the lock before the
    /// cover is decided, so coming back shows the lock, not the app.
    func testRootViewDrivesTheWindow() throws {
        let src = try source("RootView.swift")
        XCTAssertFalse(src.contains("BiometricGateView("), "the lock is an overlay again, under open sheets")
        XCTAssertFalse(src.contains("PrivacyCover()"), "the cover is an overlay again, under open sheets")
        XCTAssertEqual(src.components(separatedBy: "CoverWindow.shared.update(").count - 1, 2)
        XCTAssertTrue(src.contains(".onChange(of: authVM.authState)"))

        let phase = try XCTUnwrap(src.range(of: ".onChange(of: scenePhase) { _, newPhase in"))
        let handler = String(src[phase.upperBound...].prefix(400))
        let lock = try XCTUnwrap(handler.range(of: "authVM.handleScenePhase(newPhase)"))
        let cover = try XCTUnwrap(handler.range(
            of: "CoverWindow.shared.update(authVM: authVM, sceneActive: newPhase == .active)"))
        XCTAssertLessThan(lock.lowerBound, cover.lowerBound)
    }

    /// The window drawn by the views the app always used.
    func testTheWindowDrawsTheAppsOwnLockAndCover() throws {
        let src = try source("DiPo/CoverWindow.swift")
        XCTAssertTrue(src.contains("PrivacyCover()"))
        XCTAssertTrue(src.contains("BiometricGateView(authVM: authVM)"))
        XCTAssertTrue(src.contains("removal: AnyTransition.scale(scale: 1.05).combined(with: .opacity)"),
                      "the unlock keeps its animation")
    }

    /// The first try at a window hung off AppDelegate's activation calls,
    /// which a scene-based app never receives, so it never showed.
    func testNothingWaitsForCallsThatNeverCome() throws {
        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("DiPo/PrivacyScreen.swift").path))
        var scanned = 0
        for dir in [root, root.appendingPathComponent("DiPo")] {
            for name in try fm.contentsOfDirectory(atPath: dir.path) where name.hasSuffix(".swift") {
                let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
                scanned += 1
                for call in ["func applicationWillResignActive(", "func applicationDidBecomeActive("] {
                    XCTAssertFalse(text.contains(call), "\(name): \(call) never runs in a scene-based app")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 20, "sources not found next to the tests")
    }
}
