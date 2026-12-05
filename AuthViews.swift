import SwiftUI
import UIKit
import AuthenticationServices
import GoogleSignIn

// MARK: - Splash

struct SplashView: View {
    /// The plan of the last session, cached on this phone (PremiumManager
    /// reads it when it starts); a new install opens on Free.
    private let isRoyal = PremiumManager.shared.plan == .royal
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // ChatGPT's splash (ADR-010, fa-mi/dipo-mcp desain/chatgpt/):
            // the lit curves on the dark green ground, DiPo in the middle.
            SplashGround(isRoyal: isRoyal)

            Group {
                if isRoyal { royal } else { free }
            }
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            withAnimation(.easeOut(duration: 0.6).delay(0.1)) { shown = true }
        }
    }

    /// "DiPo" as drawn: bold, a touch tight, white on both plans.
    private func wordmark(size: CGFloat) -> some View {
        Text(verbatim: "DiPo")
            .font(.system(size: size, weight: .bold))
            .tracking(-0.5)
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }

    /// Free: the mark, "DiPo", the tagline spaced out, then the green pill.
    private var free: some View {
        VStack(spacing: 0) {
            SplashMark(isRoyal: false, height: 80)
            wordmark(size: 58)
                .padding(.top, 5)
            Text(loc("auth.tagline"))
                .font(.system(size: 17, weight: .medium))
                .tracking(1.8)
                .foregroundStyle(.white.opacity(0.9))
            Text(loc("premium.plan.free"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppTheme.flowMint)
                .padding(.horizontal, 24)
                .frame(height: 32)
                .background(Capsule().fill(AppTheme.accent.opacity(0.14)))
                .overlay(Capsule().strokeBorder(AppTheme.accent, lineWidth: 1.5))
                .shadow(color: AppTheme.accent.opacity(0.35), radius: 10)
                .padding(.top, 20)
        }
        .offset(y: -8)
    }

    /// Royal: the gold mark, "DiPo", the crowned pill between two fine gold
    /// lines, then the tagline.
    private var royal: some View {
        VStack(spacing: 0) {
            SplashMark(isRoyal: true, height: 74)
            wordmark(size: 56)
                .padding(.top, 4)
            HStack(spacing: 9) {
                goldLine(fadingTo: .leading)
                HStack(spacing: 5) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(loc("premium.plan.royal"))
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(AppTheme.royalMetalLight)
                .padding(.horizontal, 13)
                .frame(height: 28)
                .background(Capsule().fill(AppTheme.royalMetalDeep.opacity(0.10)))
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(colors: [AppTheme.royalMetalLight, AppTheme.royalMetalDeep],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1.5))
                goldLine(fadingTo: .trailing)
            }
            Text(loc("auth.tagline"))
                .font(.system(size: 18, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(.white.opacity(0.78))
                .padding(.top, 8)
        }
        .offset(y: -24)
    }

    /// A fine gold line beside the Royal pill, fading out away from it.
    private func goldLine(fadingTo end: UnitPoint) -> some View {
        Rectangle()
            .fill(LinearGradient(colors: [AppTheme.royalMetalDeep, AppTheme.royalMetalDeep.opacity(0)],
                                 startPoint: end == .leading ? .trailing : .leading, endPoint: end))
            .frame(width: 39, height: 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Setup Flow

struct SetupView: View {
    @Bindable var authVM: AuthViewModel
    @State private var appeared = false

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()

            switch authVM.setupStep {
            case .socialLogin:
                SocialLoginView(authVM: authVM)
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            case .enterName:
                NameEntryView(authVM: authVM, appeared: appeared)
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: authVM.setupStep)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.1)) { appeared = true } }
    }
}

// MARK: - Social Login View

struct SocialLoginView: View {
    @Bindable var authVM: AuthViewModel
    @State private var appeared    = false
    @State private var isLoading   = false
    @State private var errorMsg: String? = nil
    @State private var session     = UserSession.shared
    @State private var appleCoordinator = AppleSignInCoordinator()

    var body: some View {
        ZStack {
            // The welcome as .mock/desain-referensi.html (A) draws it: the
            // hero's colours, the things money goes on above DiPo and above
            // the buttons, DiPo's face in a glass ring (DiPo/WelcomeHero.swift).
            WelcomeGround()
            // The top row, over the whole screen as the mock places it.
            FloatingThings(things: FloatingThings.welcomeTop)
                .ignoresSafeArea()
                .opacity(appeared ? 1 : 0)
                .animation(.easeOut(duration: 0.8), value: appeared)

            GeometryReader { g in
                // DiPo starts under the top row: 29% down the whole screen,
                // or 20% on a short one, which shows the first row only.
                let screen = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
                let top = max(12, screen * (screen < FloatingThings.short ? 0.2 : 0.29) - g.safeAreaInsets.top)
                VStack(spacing: 0) {
                    // On a short screen (an SE) DiPo makes room for the words.
                    ViewThatFits(in: .vertical) {
                        VStack(spacing: 22) {
                            WelcomeMascot()
                                .scaleEffect(appeared ? 1 : 0.6)
                                .opacity(appeared ? 1 : 0)
                                .animation(AppMotion.appear, value: appeared)
                            welcomeWords
                        }
                        welcomeWords
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, top)
                    .frame(maxHeight: .infinity, alignment: .top)

                    // The bottom row, in a band just above the buttons, where
                    // the mock has it whatever the screen's height.
                    FloatingThings(things: FloatingThings.welcomeBand)
                        .frame(height: FloatingThings.bandHeight)
                        .opacity(appeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.8), value: appeared)

                    // Buttons
                    VStack(spacing: 12) {
                        if let err = errorMsg {
                            Text(err)
                                .font(.system(.footnote))
                                .foregroundStyle(AppTheme.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                                .transition(.opacity)
                        }

                        // Sign in with Apple
                        Button {
                            guard !isLoading else { return }
                            isLoading = true
                            errorMsg  = nil
                            appleCoordinator.onSuccess = { credential, nonce in
                                isLoading = false
                                // handleAppleCredential now calls PremiumManager.onLogin internally
                                session.handleAppleCredential(credential, rawNonce: nonce)
                                authVM.completeSocialLogin()
                            }
                            appleCoordinator.onError = { error in
                                isLoading = false
                                let err = error as NSError
                                // Code 1000 = user cancelled — don't show error
                                if err.code != 1000 {
                                    withAnimation { errorMsg = loc("auth.apple_failed") }
                                }
                            }
                            appleCoordinator.signIn()
                        } label: {
                            HStack(spacing: 12) {
                                if isLoading {
                                    ProgressView().tint(Color(.systemBackground))
                                } else {
                                    Image(systemName: "apple.logo")
                                        .font(.system(.body, weight: .medium))
                                        .foregroundStyle(Color(.systemBackground))
                                }
                                Text(loc("auth.apple"))
                                    .font(.system(.callout, weight: .semibold))
                                    .foregroundStyle(Color(.systemBackground))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(Color(.label), in: Capsule())
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .disabled(isLoading)

                        // Sign in with Google
                        Button {
                            guard !isLoading else { return }
                            guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                                  let rootVC = windowScene.windows.first?.rootViewController else { return }
                            isLoading = true
                            errorMsg  = nil
                            session.signInWithGoogle(presenting: rootVC) { success, error in
                                isLoading = false
                                if success {
                                    if let uid = session.userID {
                                        PremiumManager.shared.onLogin(userID: uid)
                                    }
                                    authVM.completeSocialLogin()
                                } else if let error = error {
                                    let nsErr = error as NSError
                                    // Code -5 = user cancelled
                                    if nsErr.code != -5 {
                                        withAnimation { errorMsg = loc("auth.google_failed") }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                if isLoading {
                                    ProgressView().tint(AppTheme.textPrimary)
                                } else {
                                    ZStack {
                                        Circle().fill(.white).frame(width: 22, height: 22)
                                        Text("G")
                                            .font(.system(.subheadline, weight: .bold))
                                            .foregroundStyle(Color(hex: "#4285F4"))
                                    }
                                }
                                Text(loc("auth.google"))
                                    .font(.system(.callout, weight: .semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            // Glass on the picture, as the mock's second button.
                            .background(AppTheme.textPrimary.opacity(0.1), in: Capsule())
                            .overlay(Capsule().strokeBorder(AppTheme.textPrimary.opacity(0.22), lineWidth: 1))
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .disabled(isLoading)

                        // Continue without account
                        Button {
                            authVM.skipSocialLogin()
                        } label: {
                            Text(loc("auth.guest"))
                                .font(.system(.subheadline, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary.opacity(0.85))
                                .underline()
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(ScaleButtonStyle())

                        Text(loc("auth.data_stays"))
                            .font(.system(.caption2))
                            .foregroundStyle(AppTheme.textPrimary.opacity(0.5))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 20)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 24)
                    .animation(AppMotion.appear, value: appeared)

                    Spacer().frame(height: 12)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            withAnimation(.spring(response: 0.6).delay(0.1)) { appeared = true }
        }
    }

    private var welcomeWords: some View {
        WelcomeHeadline()
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 16)
            .animation(AppMotion.appear, value: appeared)
    }
}

// MARK: - Name Entry

struct NameEntryView: View {
    @Bindable var authVM: AuthViewModel
    let appeared: Bool
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {

            // Back button row
            HStack {
                Button {
                    HapticManager.shared.tap()
                    focused = false
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        authVM.setupStep = .socialLogin
                        authVM.errorMessage = nil
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .font(.system(.subheadline, weight: .semibold))
                        Text(loc("common.back"))
                            .font(.system(.subheadline))
                    }
                    .foregroundStyle(AppTheme.textSecondary)
                }
                .buttonStyle(ScaleButtonStyle())
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)

            Spacer()

            VStack(spacing: 32) {
                // Icon
                ZStack {
                    Circle()
                        .fill(AppTheme.cardDark)
                        .frame(width: 88, height: 88)
                        .overlay(Circle().stroke(AppTheme.accent.opacity(0.25), lineWidth: 1.5))
                    Image(systemName: "person.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(AppTheme.accent)
                }
                .scaleEffect(appeared ? 1 : 0.7)
                .opacity(appeared ? 1 : 0)

                VStack(spacing: 10) {
                    Text(loc("auth.name_prompt"))
                        .font(.system(.title, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(loc("auth.name_sub"))
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)

                // Name field
                VStack(spacing: 12) {
                    TextField(loc("auth.name_placeholder"), text: $authVM.userName)
                        .font(.system(.body, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 16)
                        .padding(.horizontal, 20)
                        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
                        .overlay(RoundedRectangle(cornerRadius: AppRadius.md)
                            .stroke(focused ? AppTheme.accent.opacity(0.6) : Color.clear, lineWidth: 1.5))
                        .focused($focused)
                        .onSubmit { authVM.submitName() }

                    if let err = authVM.errorMessage {
                        Text(err)
                            .font(.system(.footnote))
                            .foregroundStyle(AppTheme.red)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 36)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 20)
            }

            Spacer()

            Button {
                focused = false
                authVM.submitName()
            } label: {
                HStack(spacing: 10) {
                    Text(loc("auth.continue"))
                        .font(.system(.callout, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(.subheadline, weight: .semibold))
                }
                .foregroundStyle(authVM.userName.count >= 2 ? AppTheme.onVividFill : AppTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    authVM.userName.count >= 2 ? AppTheme.accent : AppTheme.textSecondary.opacity(0.25),
                    in: RoundedRectangle(cornerRadius: AppRadius.lg)
                )
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, 32)
            .padding(.bottom, 52)
            .disabled(authVM.userName.count < 2)
            .opacity(appeared ? 1 : 0)
        }
        .onAppear { focused = true }
    }
}

// MARK: - Biometric Gate View
// Ditampilkan saat app dibuka dan saat kembali dari background (jika biometric aktif).
// Tidak ada PIN fallback — user hanya bisa retry biometric atau tunggu sistem mengizinkan.

struct BiometricGateView: View {
    @Bindable var authVM: AuthViewModel
    @State private var appeared = false

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()

            RadialGradient(
                colors: [AppTheme.accent.opacity(0.07), .clear],
                center: .init(x: 0.5, y: 0.35),
                startRadius: 0, endRadius: 320
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 32) {
                    // Biometric icon with pulse
                    BiometricPulseIcon(authVM: authVM, appeared: appeared)

                    VStack(spacing: 8) {
                        Text(loc("auth.welcome_back"))
                            .font(.system(.callout))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(authVM.savedName)
                            .font(.system(.title, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 16)
                    .animation(AppMotion.appear, value: appeared)

                    // Error + retry button
                    if let err = authVM.errorMessage {
                        VStack(spacing: 16) {
                            Text(err)
                                .font(.system(.footnote))
                                .foregroundStyle(AppTheme.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 40)

                            Button {
                                authVM.errorMessage = nil
                                authVM.triggerBiometric()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: authVM.biometricIcon)
                                        .font(.system(.subheadline, weight: .semibold))
                                    Text(loc("auth.try_again"))
                                        .font(.system(.subheadline, weight: .semibold))
                                }
                                .foregroundStyle(AppTheme.bg)
                                .padding(.horizontal, 28)
                                .padding(.vertical, 14)
                                .background(AppTheme.accentFill, in: Capsule())
                            }
                            .buttonStyle(ScaleButtonStyle())
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }

                Spacer()

                Text(loc("auth.biometric_hint"))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.bottom, 52)
                    .opacity(appeared ? 1 : 0)
                    .animation(AppMotion.appear, value: appeared)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { appeared = true }
        }
    }
}

// MARK: - Biometric Pulse Icon

struct BiometricPulseIcon: View {
    @Bindable var authVM: AuthViewModel
    let appeared: Bool
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            authVM.errorMessage = nil
            authVM.triggerBiometric()
        } label: {
            ZStack {
                ForEach(0..<2) { i in
                    Circle()
                        .stroke(AppTheme.accent.opacity(0.12 - Double(i) * 0.04), lineWidth: 1)
                        .frame(width: CGFloat(80 + i * 28), height: CGFloat(80 + i * 28))
                        .scaleEffect(pulsing ? 1.2 : 1)
                        .opacity(pulsing ? 0 : 1)
                        .animation(
                            .easeOut(duration: 2.0)
                                .repeatForever(autoreverses: false)
                                .delay(Double(i) * 0.5),
                            value: pulsing
                        )
                }
                Circle()
                    .fill(AppTheme.cardDark)
                    .frame(width: 72, height: 72)
                    .overlay(Circle().stroke(AppTheme.accent.opacity(0.3), lineWidth: 1.5))

                if authVM.isLoading {
                    ProgressView()
                        .tint(AppTheme.accent)
                } else {
                    Image(systemName: authVM.biometricIcon)
                        .font(.system(.title))
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
.accessibilityLabel(String(format: loc("a11y.unlock_with"), authVM.biometricLabel))
        .buttonStyle(ScaleButtonStyle())
        .onAppear { pulsing = !reduceMotion }
    }
}

// end of AuthViews.swift
