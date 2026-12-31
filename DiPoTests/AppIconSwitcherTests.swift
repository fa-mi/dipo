import XCTest
import UIKit
@testable import DiPo

/// The Home Screen icon follows the plan, DiPo Free or DiPo Royal, switched
/// automatically as Royal starts and ends (ADR-062, fa-mi/dipo-mcp). Until
/// the Royal set is drawn and added, nothing changes.
@MainActor
final class AppIconSwitcherTests: XCTestCase {

    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The text of a function, from its name to the next function.
    private func body(of name: String, in src: String) throws -> String {
        let start = try XCTUnwrap(src.range(of: name), "\(name) not found")
        let rest = src[start.upperBound...]
        let ends = ["\n    func ", "\n    private func ", "\n    nonisolated static func "]
            .compactMap { rest.range(of: $0)?.lowerBound }
        return String(rest[..<(ends.min() ?? rest.endIndex)])
    }

    /// Royal asks for the Royal icon, and only once that icon is in the app.
    /// Free, and Royal before its icon exists, keep the primary icon.
    func testRoyalAsksForTheRoyalIconOnceItShips() {
        XCTAssertEqual(AppIconSwitcher.iconName(for: .royal, royalIconShips: true), "AppIconRoyal")
        XCTAssertNil(AppIconSwitcher.iconName(for: .royal, royalIconShips: false))
        XCTAssertNil(AppIconSwitcher.iconName(for: .free, royalIconShips: true))
        XCTAssertNil(AppIconSwitcher.iconName(for: .free, royalIconShips: false))
    }

    /// The app sees the Royal set exactly when it is in the asset catalog:
    /// adding `AppIconRoyal.appiconset` is all the switch needs.
    func testTheRoyalSetShipsWhenItIsInTheCatalog() {
        let set = root.appendingPathComponent("DiPo/Assets.xcassets/AppIconRoyal.appiconset")
        let inCatalog = FileManager.default.fileExists(atPath: set.path)
        XCTAssertEqual(AppIconSwitcher.royalIconShips, inCatalog,
                       inCatalog ? "the Royal set is in the catalog but not in the built app"
                                 : "the app lists a Royal icon the catalog doesn't have")
    }

    /// The icon moves only on a plan that is known: RevenueCat's answer, or
    /// a sign-out. The cached plan at launch, or the one kept when RevenueCat
    /// can't be reached, never moves it.
    func testTheIconMovesOnlyOnAKnownPlan() throws {
        let src = try source("PremiumManager.swift")
        XCTAssertTrue(try body(of: "func syncPlanFromCustomerInfo", in: src).contains("AppIconSwitcher.follow(newPlan)"))
        XCTAssertTrue(try body(of: "func onLogout", in: src).contains("AppIconSwitcher.follow(.free)"))
        XCTAssertFalse(try body(of: "func onLogin", in: src).contains("AppIconSwitcher"))
        XCTAssertFalse(try body(of: "private func load()", in: src).contains("AppIconSwitcher"))
        XCTAssertEqual(src.components(separatedBy: "AppIconSwitcher.follow(").count - 1, 2)
    }

    /// iOS changes an icon only while the app is active, so a plan that came
    /// while it was away is applied when it comes back.
    func testAWaitingIconIsAppliedOnReturn() throws {
        let src = try source("RootView.swift")
        let active = try XCTUnwrap(src.range(of: "if newPhase == .active {"))
        let branch = String(src[active.upperBound...].prefix(1400))
        XCTAssertTrue(branch.contains("AppIconSwitcher.applyPending()"))
    }

    /// A test run never changes the icon: the system's notice would sit over
    /// the screens being checked.
    func testATestRunNeverChangesTheIcon() throws {
        let src = try source("DiPo/AppIconSwitcher.swift")
        XCTAssertTrue(src.contains("!RunContext.isUnderTest"))
        AppIconSwitcher.follow(.royal)
        AppIconSwitcher.follow(.free)
        XCTAssertNil(UIApplication.shared.alternateIconName)
    }

    /// A picture with a Royal version uses it for Royal; until the version
    /// exists, both plans show the one there is.
    func testPlanArtFallsBackUntilTheRoyalVersionExists() {
        XCTAssertEqual(PlanArt.name("DiPoCoverIcon", royal: true, exists: { _ in false }), "DiPoCoverIcon")
        XCTAssertEqual(PlanArt.name("DiPoCoverIcon", royal: true, exists: { $0 == "DiPoCoverIconRoyal" }),
                       "DiPoCoverIconRoyal")
        XCTAssertEqual(PlanArt.name("DiPoCoverIcon", royal: false, exists: { _ in true }), "DiPoCoverIcon")
        // The real catalog: the Free pictures ship, and a Royal one, once
        // added, is as sharp as the cover draws it.
        for base in ["DiPoCoverIcon", "DiPoIcon"] {
            XCTAssertNotNil(UIImage(named: base), "\(base) is not in the app's assets")
        }
        if let royal = UIImage(named: "DiPoCoverIconRoyal") {
            XCTAssertGreaterThanOrEqual(royal.size.width, PrivacyCover.iconSize)
        }
    }

    /// The pictures of the icon inside the app match the icon on the Home
    /// Screen; the monthly report's DiPo follows the plan.
    func testCopiesOfTheIconFollowIt() throws {
        XCTAssertTrue(try source("DiPo/PrivacyCover.swift")
            .contains("PlanArt.name(\"DiPoCoverIcon\", royal: AppIconSwitcher.showsRoyalIcon)"))
        XCTAssertTrue(try source("DiPo/GuidePictures.swift")
            .contains("PlanArt.name(\"DiPoIcon\", royal: AppIconSwitcher.showsRoyalIcon)"))
        XCTAssertTrue(try source("DiPo/MonthlyReport.swift")
            .contains("PlanArt.name(\"DiPoCoverIcon\", royal: PremiumManager.shared.plan == .royal)"))
        for path in ["DiPo/PrivacyCover.swift", "DiPo/GuidePictures.swift", "DiPo/MonthlyReport.swift"] {
            let src = try source(path)
            XCTAssertFalse(src.contains("Image(\"DiPoCoverIcon\")") || src.contains("Image(\"DiPoIcon\")"),
                           "\(path) still draws the Free picture for both plans")
        }
    }
}
