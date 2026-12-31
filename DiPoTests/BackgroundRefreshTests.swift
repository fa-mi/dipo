import XCTest
@testable import DiPo

/// The background check of the reminders (budget overspend and the like,
/// BackgroundRefresh.swift) is queued each time the app leaves the
/// foreground. It used to be queued from AppDelegate's
/// applicationDidEnterBackground, which a scene-based app never receives, so
/// the check never ran and those reminders waited for the app to be opened.
@MainActor
final class BackgroundRefreshTests: XCTestCase {

    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Queued as the scene goes to the background.
    func testQueuedWhenTheAppLeaves() throws {
        let src = try source("RootView.swift")
        let phase = try XCTUnwrap(src.range(of: ".onChange(of: scenePhase) { _, newPhase in"))
        let handler = src[phase.upperBound...]
        let background = try XCTUnwrap(handler.range(of: "if newPhase == .background {"))
        let branch = handler[background.upperBound...]
        let end = try XCTUnwrap(branch.range(of: "\n            }")).lowerBound
        XCTAssertTrue(branch[..<end].contains("BackgroundRefresh.schedule()"))
    }

    /// The identifier iOS is told about is the one the app registers.
    func testTheIdentifierIsPermitted() throws {
        let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        XCTAssertEqual(permitted?.contains(BackgroundRefresh.taskIdentifier), true)
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        XCTAssertEqual(modes?.contains("fetch"), true)
    }

    /// Nothing waits for AppDelegate's background calls, which a scene-based
    /// app never receives.
    func testNothingWaitsForAppDelegatesBackgroundCalls() throws {
        let fm = FileManager.default
        var scanned = 0
        for dir in [root, root.appendingPathComponent("DiPo")] {
            for name in try fm.contentsOfDirectory(atPath: dir.path) where name.hasSuffix(".swift") {
                let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
                scanned += 1
                for call in ["func applicationDidEnterBackground(", "func applicationWillEnterForeground("] {
                    XCTAssertFalse(text.contains(call), "\(name): \(call) never runs in a scene-based app")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 20, "sources not found next to the tests")
    }
}
