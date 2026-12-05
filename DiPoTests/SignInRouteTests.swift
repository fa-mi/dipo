import XCTest
@testable import DiPo

/// A feature that needs an account and nothing more, like savings goals,
/// sends someone signed out to sign in, not to the paywall.
@MainActor
final class SignInRouteTests: XCTestCase {

    /// Profile is a tab (ADR-014): sign-in lands there and asks it, once per
    /// request, for its sheet.
    func testSignInLandsOnProfileWithItsSheet() {
        let vm = AppViewModel()
        vm.activeTab = .plan
        vm.planPath = [.goals]
        vm.openSignIn()
        XCTAssertEqual(vm.activeTab, .profile)
        XCTAssertEqual(vm.signInRequest, 1)
        XCTAssertEqual(vm.planPath, [.goals], "the goals screen waits behind, for after signing in")
        vm.openSignIn()
        XCTAssertEqual(vm.signInRequest, 2, "each request is a new one")
    }

    /// Signed out, the goals row and screen ask to sign in. They never say
    /// Royal: one goal at a time is free with any account.
    func testTheWordsAskToSignInNotForRoyal() {
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in ["plan.sign_in_first", "savings.sign_in_body"] {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                    XCTAssertFalse(loc(key).contains("Royal"), "\(key) in \(language)")
                }
            }
        }
    }
}
