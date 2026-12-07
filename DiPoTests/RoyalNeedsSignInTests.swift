import XCTest
@testable import DiPo

/// Royal shows only on a signed-in account. Signed out, RevenueCat's
/// anonymous customer can still carry the Apple ID's subscription; the app
/// used to show that as Royal (gold tab, "DiPo Royal" in Profile) while
/// every Royal feature stayed locked.
@MainActor
final class RoyalNeedsSignInTests: XCTestCase {

    func testSignedOutIsFreeWhateverTheAppleIDHolds() {
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: ["royal"], signedIn: false), .free)
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: ["premium"], signedIn: false), .free)
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: [], signedIn: false), .free)
    }

    func testSignedInFollowsTheEntitlement() {
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: ["royal"], signedIn: true), .royal)
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: ["premium"], signedIn: true), .royal,
                       "the legacy Premium entitlement still counts as Royal")
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: [], signedIn: true), .free)
        XCTAssertEqual(PremiumManager.resolvedPlan(activeEntitlements: ["something_else"], signedIn: true), .free)
    }

    /// Every RevenueCat answer (launch, purchase, restore, sign-in) goes
    /// through `syncPlanFromCustomerInfo`, so the rule has to live there.
    func testTheSyncUsesTheRule() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("PremiumManager.swift"), encoding: .utf8)
        let sync = try XCTUnwrap(src.range(of: "func syncPlanFromCustomerInfo"))
        let body = String(src[sync.upperBound...].prefix(900))
        XCTAssertTrue(body.contains("Self.resolvedPlan(activeEntitlements:"), "the sync resolves through the rule")
        XCTAssertTrue(body.contains("signedIn: UserSession.shared.isLoggedIn"), "with the real sign-in state")
        XCTAssertFalse(body.contains("? .royal"), "no second, looser rule beside it")
    }

    /// A restore while signed out finds the subscription but can't open it,
    /// so it asks for sign-in instead of saying "restored".
    func testRestoreSignedOutAsksToSignIn() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("PremiumManager.swift"), encoding: .utf8)
        let restore = try XCTUnwrap(src.range(of: "func restorePurchases"))
        let body = String(src[restore.upperBound...].prefix(1600))
        XCTAssertTrue(body.contains("self.restoreMessage = UserSession.shared.isLoggedIn"))
        XCTAssertTrue(body.contains(": loc(\"premium.restored.sign_in\")"))
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(loc("premium.restored.sign_in"), "Royal found. Sign in to use it.")
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("premium.restored.sign_in"), "Royal ditemukan. Masuk untuk memakainya.")
        }
    }
}
