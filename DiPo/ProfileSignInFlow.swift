import SwiftUI

// MARK: - Signing in from Profile or Settings

/// Signing in with Apple or Google, with its spinner and its error. Profile
/// and Settings each open the sign-in sheet (Settings for Contact Support), so
/// the work sits here once and both screens hand the sheet the same state.
/// Moved out of ProfileView unchanged when Settings became its own page
/// (ADR-046).
@Observable
final class ProfileSignInFlow {
    var isSigningIn = false
    var loginError: String? = nil
    @ObservationIgnored private let apple = AppleSignInCoordinator()

    func signInWithApple() {
        let session = UserSession.shared
        isSigningIn = true; loginError = nil
        apple.onSuccess = { [weak self] credential, nonce in
            session.handleAppleCredential(credential, rawNonce: nonce)
            if let uid = session.userID { PremiumManager.shared.onLogin(userID: uid) }
            HapticManager.shared.success()
            self?.isSigningIn = false
        }
        apple.onError = { [weak self] error in
            self?.isSigningIn = false
            let err = error as NSError
            if err.code != 1000 { withAnimation { self?.loginError = loc("auth.apple_failed") } }
        }
        apple.signIn()
    }

    func signInWithGoogle() {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = windowScene.keyWindow?.rootViewController else { return }
        let session = UserSession.shared
        isSigningIn = true; loginError = nil
        session.signInWithGoogle(presenting: root) { [weak self] success, error in
            self?.isSigningIn = false
            if success {
                if let uid = session.userID { PremiumManager.shared.onLogin(userID: uid) }
                HapticManager.shared.success()
            } else if let e = error as NSError?, e.code != -5 {
                withAnimation { self?.loginError = loc("auth.google_failed") }
            }
        }
    }
}
