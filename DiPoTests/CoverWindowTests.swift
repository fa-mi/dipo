import XCTest
import UIKit
@testable import DiPo

/// The lock, the app-switcher cover and the maintenance page stand in a window
/// of their own, above the app's, so an open sheet is covered too
/// (DiPo/CoverWindow.swift). As overlays they sat under any open sheet: the
/// sheet showed in the app switcher, and stayed usable on top of the lock
/// after coming back, and on top of the maintenance page.
@MainActor
final class CoverWindowTests: XCTestCase {

    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Maintenance wins over everything, then the lock; the cover stands
    /// whenever the scene isn't active. Splash and setup hold no finances and
    /// are never covered.
    func testWhatCoversTheApp() {
        XCTAssertEqual(Cover.over(authState: .biometric, sceneActive: true, maintenance: false), .lock)
        XCTAssertEqual(Cover.over(authState: .biometric, sceneActive: false, maintenance: false), .lock)
        XCTAssertEqual(Cover.over(authState: .authenticated, sceneActive: false, maintenance: false), .privacy)
        XCTAssertEqual(Cover.over(authState: .authenticated, sceneActive: true, maintenance: false), .clear)
        for state in [AuthState.splash, .setup] {
            for active in [true, false] {
                XCTAssertEqual(Cover.over(authState: state, sceneActive: active, maintenance: false), .clear)
            }
        }
        for state in [AuthState.splash, .setup, .biometric, .authenticated] {
            for active in [true, false] {
                XCTAssertEqual(Cover.over(authState: state, sceneActive: active, maintenance: true),
                               .maintenance, "\(state), active \(active)")
            }
        }
    }

    /// The lock and the maintenance page take every touch; the cover only hides.
    func testWhatStopsTheApp() {
        XCTAssertTrue(Cover.lock.stopsTheApp)
        XCTAssertTrue(Cover.maintenance.stopsTheApp)
        XCTAssertFalse(Cover.privacy.stopsTheApp)
        XCTAssertFalse(Cover.clear.stopsTheApp)
    }

    /// The lock keeps its spring and the maintenance page its fade. Anything
    /// that would show the app or a half-drawn page in between is at once.
    func testWhatIsAnimated() {
        XCTAssertNotNil(Cover.animation(from: .lock, to: .clear), "the unlock")
        XCTAssertNotNil(Cover.animation(from: .lock, to: .privacy))
        XCTAssertNotNil(Cover.animation(from: .clear, to: .lock), "fading in over the splash")
        XCTAssertNotNil(Cover.animation(from: .clear, to: .maintenance))
        XCTAssertNotNil(Cover.animation(from: .maintenance, to: .clear))
        for (from, to) in [(Cover.privacy, Cover.lock), (.maintenance, .lock), (.lock, .maintenance),
                           (.privacy, .maintenance), (.maintenance, .privacy),
                           (.clear, .privacy), (.privacy, .clear)] {
            XCTAssertNil(Cover.animation(from: from, to: to), "\(from) to \(to)")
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
        covers.update(authVM: auth, sceneActive: false, maintenance: nil)
        let window = try XCTUnwrap(covers.window)
        XCTAssertEqual(covers.model.cover, .privacy)
        XCTAssertFalse(window.isHidden)
        XCTAssertGreaterThan(window.windowLevel.rawValue, app.windowLevel.rawValue)
        XCTAssertEqual(window.frame.size, scene.coordinateSpace.bounds.size, "the whole screen")
        XCTAssertFalse(window.isUserInteractionEnabled, "the cover only hides")

        covers.update(authVM: auth, sceneActive: true, maintenance: nil)
        XCTAssertTrue(window.isHidden, "back in the app, nothing stands over it")

        auth.authState = .biometric
        covers.update(authVM: auth, sceneActive: true, maintenance: nil)
        XCTAssertEqual(covers.model.cover, .lock)
        XCTAssertFalse(window.isHidden)
        XCTAssertTrue(window.isUserInteractionEnabled)
        XCTAssertTrue(window.isKeyWindow)

        // Unlocked: the lock leaves with its animation, then the window
        // goes, at the latest by the deadline.
        auth.authState = .authenticated
        covers.update(authVM: auth, sceneActive: true, maintenance: nil)
        XCTAssertEqual(covers.model.cover, .clear)
        let deadline = Date().addingTimeInterval(CoverWindow.hideDeadline + 2)
        while !window.isHidden && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(window.isHidden)
        XCTAssertFalse(window.isKeyWindow)

        // The admin closes the app: the page stands above the sheet and takes
        // its touches, with the admin's words, which can change while it's up.
        covers.update(authVM: auth, sceneActive: true, maintenance: MaintenanceNotice(title: "Sebentar"))
        XCTAssertEqual(covers.model.cover, .maintenance)
        XCTAssertFalse(window.isHidden)
        XCTAssertTrue(window.isUserInteractionEnabled)
        XCTAssertTrue(window.isKeyWindow)
        XCTAssertEqual(covers.model.maintenance.title, "Sebentar")
        covers.update(authVM: auth, sceneActive: true,
                      maintenance: MaintenanceNotice(title: "Sebentar", message: "Jam 10 kembali"))
        XCTAssertEqual(covers.model.maintenance.message, "Jam 10 kembali")

        // Locked meanwhile: the page stays until the admin opens the app,
        // then the lock takes over at once.
        auth.authState = .biometric
        covers.update(authVM: auth, sceneActive: true,
                      maintenance: MaintenanceNotice(title: "Sebentar", message: "Jam 10 kembali"))
        XCTAssertEqual(covers.model.cover, .maintenance)
        covers.update(authVM: auth, sceneActive: true, maintenance: nil)
        XCTAssertEqual(covers.model.cover, .lock)
        XCTAssertFalse(window.isHidden)

        // Unlocked again, the window goes.
        auth.authState = .authenticated
        covers.update(authVM: auth, sceneActive: true, maintenance: nil)
        let again = Date().addingTimeInterval(CoverWindow.hideDeadline + 2)
        while !window.isHidden && Date() < again {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(window.isHidden)
    }

    /// RootView feeds the window all three changes, and sets the lock before
    /// the cover is decided, so coming back shows the lock, not the app.
    func testRootViewDrivesTheWindow() throws {
        let src = try source("RootView.swift")
        XCTAssertFalse(src.contains("BiometricGateView("), "the lock is an overlay again, under open sheets")
        XCTAssertFalse(src.contains("PrivacyCover()"), "the cover is an overlay again, under open sheets")
        XCTAssertFalse(src.contains("MaintenanceView(title:"),
                       "the maintenance page is an overlay again, under open sheets")
        XCTAssertEqual(src.components(separatedBy: "CoverWindow.shared.update(").count - 1, 1)
        XCTAssertTrue(src.contains(
            "CoverWindow.shared.update(authVM: authVM, sceneActive: sceneActive, maintenance: maintenance)"))
        XCTAssertTrue(src.contains("support.isUnderMaintenance"))
        for change in [".onChange(of: authVM.authState)", ".onChange(of: maintenance)"] {
            let start = try XCTUnwrap(src.range(of: change), change)
            XCTAssertTrue(src[start.upperBound...].prefix(120).contains("updateCover("), change)
        }

        let phase = try XCTUnwrap(src.range(of: ".onChange(of: scenePhase) { _, newPhase in"))
        let handler = String(src[phase.upperBound...].prefix(400))
        let lock = try XCTUnwrap(handler.range(of: "authVM.handleScenePhase(newPhase)"))
        let cover = try XCTUnwrap(handler.range(of: "updateCover(sceneActive: newPhase == .active)"))
        XCTAssertLessThan(lock.lowerBound, cover.lowerBound)
    }

    /// The window drawn by the views the app always used.
    func testTheWindowDrawsTheAppsOwnLockAndCover() throws {
        let src = try source("DiPo/CoverWindow.swift")
        XCTAssertTrue(src.contains("PrivacyCover()"))
        XCTAssertTrue(src.contains("BiometricGateView(authVM: authVM)"))
        XCTAssertTrue(src.contains("MaintenanceView(title: model.maintenance.title, message: model.maintenance.message)"))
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
