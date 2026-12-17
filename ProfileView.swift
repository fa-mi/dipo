import SwiftUI
import SwiftData
import PhotosUI

// MARK: - Profile View
//
// ADR-046 (fa-mi/dipo-mcp): Profile as ChatGPT drew it on 2026-12-16, Free
// in green and Royal in gold. Top to bottom:
//   1. "Profile" and the gear that opens Settings (DiPo/SettingsView.swift);
//   2. the photo or the name's first letter, the name, and the plan;
//   3. the card that leads to the plans: the way to Royal, or Royal itself;
//   4. Account: the sign-in, the email and the DiPo ID;
//   5. Your DiPo: Wallet, Sync to Web, and the other features that live here.
// The look, the languages, the lock, notifications, backups, support and
// leaving moved to Settings. The header's pieces are in
// DiPo/ProfileHeader.swift; the colours come from `BrandTint`.

struct ProfileView: View {
    @Bindable var authVM: AuthViewModel
    /// Bumped by a feature that needs an account (AppViewModel.openSignIn):
    /// the sign-in sheet opens for someone not signed in. Profile is a tab
    /// and stays mounted, so each request is a new number, not a flag.
    var signInRequest = 0
    @State private var offeredSignIn = 0
    @Environment(\.brandTint) private var brand

    @State private var isEditingName      = false
    @State private var editNameText       = ""
    @State private var showEmailEdit      = false
    @State private var idCopied           = false
    @State private var emailText          = ""
    @State private var showBackTapGuide = false
    @State private var showInterests = false
    @State private var showWebSync        = false
    @State private var showCleanup        = false
    @State private var showPaywall        = false
    @State private var premiumMgr  = PremiumManager.shared
    @State private var session     = UserSession.shared
    @State private var signIn      = ProfileSignInFlow()
    @State private var showSignInSheet   = false

    @State private var photoItem: PhotosPickerItem? = nil
    @State private var profileImage: UIImage? = Self.loadProfileImage()
    @State private var showPhotoOptions = false

    static func loadProfileImage() -> UIImage? {
        guard let data = UserDefaults.standard.data(forKey: "profile_photo"),
              let img = UIImage(data: data) else { return nil }
        return img
    }

    static func saveProfileImage(_ image: UIImage) {
        let data = image.jpegData(compressionQuality: 0.8)
        UserDefaults.standard.set(data, forKey: "profile_photo")
        NotificationCenter.default.post(name: .profilePhotoDidChange, object: nil)
    }

    /// The address support replies to. Profile's Email row and Settings'
    /// Contact Support both ask for it.
    static func saveEmail(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The same check the server makes, so what is accepted here is kept there.
        guard ContactEmail.isValid(trimmed) else {
            HapticManager.shared.warning()
            return
        }
        UserSession.shared.updateEmail(trimmed)
        HapticManager.shared.success()
    }

    // MARK: - Body

    /// Opens sign-in once per request, for someone not signed in.
    private func offerSignIn() {
        guard signInRequest > offeredSignIn else { return }
        offeredSignIn = signInRequest
        guard !session.isLoggedIn else { return }
        showSignInSheet = true
    }

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    titleRow
                        .padding(.top, 8)
                    header
                        .padding(.top, 10)
                    if !session.isLoggedIn {
                        signInSection
                            .padding(.top, 22)
                    }
                    // Signed out, Log In above is the green action, so the
                    // way to Royal waits in neutral (ADR-045).
                    ProfilePlanCard(plan: premiumMgr.plan, isQuiet: !session.isLoggedIn) {
                        showPaywall = true
                    }
                    .padding(.top, 22)
                    VStack(alignment: .leading, spacing: 26) {
                        if session.isLoggedIn {
                            accountSection
                        }
                        featuresSection
                    }
                    .padding(.top, 26)
                    Spacer(minLength: 110)
                }
                .padding(.horizontal, 22)
                // The light behind the header, measured from the top of the
                // screen. It scrolls with the photo, so the rim stays under it.
                .background(alignment: .top) {
                    ProfileGlow().offset(y: -ProfileGlow.statusBar)
                }
                // Hard-clamp the column to the scroll viewport. A card without
                // maxWidth takes its content's natural width, so one unbreakable
                // string (an email address, a long translated line) widened the
                // whole page — and a vertical ScrollView still scrolls sideways
                // once its content is wider than its bounds. Clamping makes the
                // children compress instead, whichever one misbehaves.
                .containerRelativeFrame(.horizontal)
            }
        }
        // A tab of its own (ADR-014). The page draws its own title, as Plan
        // does; the bar's title stays as the back button's label below.
        .navigationTitle(loc("tab.profile"))
        .toolbar(.hidden, for: .navigationBar)
        .onReceive(NotificationCenter.default.publisher(for: .profilePhotoDidChange)) { _ in
            // Reset All Data in Settings removes the photo.
            profileImage = Self.loadProfileImage()
        }
        .sheet(isPresented: $showInterests) {
            DiPoInterestsView()
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showCleanup) {
            DataCleanupView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showBackTapGuide) {
            BackTapGuideView()
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showWebSync) {
            WebSyncView().presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView().presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .onAppear { offerSignIn() }
        .onChange(of: signInRequest) { _, _ in offerSignIn() }
        .sheet(isPresented: $showSignInSheet) {
            ProfileSignInSheet(
                isSigningIn: $signIn.isSigningIn, loginError: $signIn.loginError,
                onApple: {
                    signIn.signInWithApple()
                    showSignInSheet = false
                },
                onGoogle: {
                    signIn.signInWithGoogle()
                    showSignInSheet = false
                },
                context: .general
            )
            .presentationDetents([.height(420)]).presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
            .presentationCornerRadius(28)
        }
        .trackScreen(.profile)
    }

    // MARK: - Title

    /// "Profile" on the left, where Plan's title sits, and on the right the
    /// gear that opens Settings.
    private var titleRow: some View {
        HStack {
            Text(loc("tab.profile"))
                .font(.system(.title, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            NavigationLink {
                SettingsView(authVM: authVM, signIn: signIn)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(.title3, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel(loc("profile.section_settings"))
        }
    }

    // MARK: - Header

    /// The photo or the first letter, the name, and the plan.
    @ViewBuilder
    private var header: some View {
        VStack(spacing: 12) {
            ProfileAvatar(image: profileImage, name: authVM.savedName) {
                showPhotoOptions = true
            }
            .photosPicker(isPresented: $showPhotoOptions, selection: $photoItem,
                          matching: .images, photoLibrary: .shared())
            .onChange(of: photoItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run { profileImage = img; Self.saveProfileImage(img) }
                    }
                }
            }
            nameSection
            ProfilePlanPill(plan: premiumMgr.plan)
        }
        .frame(maxWidth: .infinity)
    }

    /// The name. A tap edits it.
    @ViewBuilder
    private var nameSection: some View {
        if isEditingName {
            HStack(spacing: 8) {
                TextField(loc("auth.name_placeholder"), text: $editNameText)
                    .font(.system(.title2, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
                    .submitLabel(.done).onSubmit { saveName() }
                Button { saveName() } label: {
                    Image(systemName: "checkmark.circle.fill").font(.system(.title)).foregroundStyle(brand.mark)
                }
                .accessibilityLabel(loc("a11y.save_name")).buttonStyle(ScaleButtonStyle())
                Button { isEditingName = false; editNameText = authVM.savedName } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(.title)).foregroundStyle(AppTheme.textSecondary)
                }
                .accessibilityLabel(loc("common.cancel")).buttonStyle(ScaleButtonStyle())
            }
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        } else {
            Button {
                editNameText = authVM.savedName
                withAnimation(.spring(response: 0.35)) { isEditingName = true }
            } label: {
                // The whole row, and a little smaller rather than cut short:
                // the Royal review shots drew a four-letter name as "Us...".
                Text(authVM.savedName)
                    .font(.system(.title2, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityHint(loc("profile.edit_name_hint"))
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
    }

    /// Signed out, signing in is what this screen is for — it turns on
    /// backup, support and savings goals — so it is the one green button.
    @ViewBuilder
    private var signInSection: some View {
        VStack(spacing: 10) {
            if signIn.isSigningIn {
                HStack(spacing: 10) {
                    ProgressView().tint(AppTheme.accent)
                    Text(loc("profile.signing_in")).font(.system(.subheadline)).foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 16)
            } else {
                Button {
                    HapticManager.shared.tap()
                    showSignInSheet = true
                } label: {
                    Text(loc("profile.login"))
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(AppTheme.onVividFill)
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(AppTheme.accentFill, in: RoundedRectangle(cornerRadius: AppRadius.lg))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            if let err = signIn.loginError {
                InlineBanner(tone: .error, message: err)
            }
        }
    }

    // MARK: Account

    /// What the user signs in with, the address support replies to, and the
    /// DiPo ID. Only while signed in.
    @ViewBuilder
    private var accountSection: some View {
        ListSection(loc("profile.account")) {
            accountRow
            ListDivider()
            emailRow
            ListDivider()
            dipoIDRow
        }
    }

    /// The account the app signs in with, and that it is connected. Signing
    /// out is at the bottom of Settings, once.
    private var accountRow: some View {
        let isApple = session.provider == .apple
        return ListRow(title: loc(isApple ? "profile.account_apple" : "profile.account_google"),
                       subtitle: loc("profile.connected")) {
            if isApple {
                Image(systemName: "apple.logo")
                    .font(.system(.title3, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
            } else {
                Text("G")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(Color(hex: "#4285F4"))
            }
        } trailing: {
            // "Connected" under the name says it in words.
            Image(systemName: "checkmark.circle.fill")
                .font(.system(.title3))
                .symbolRenderingMode(.palette)
                .foregroundStyle(brand.onMark, brand.mark)
                .accessibilityHidden(true)
        }
    }

    /// The address support replies to. A tap edits it; without one, the
    /// line under it says why it is needed.
    private var emailRow: some View {
        let email = session.email ?? ""
        let hasEmail = !email.isEmpty
        return Button {
            HapticManager.shared.tap()
            emailText = email
            showEmailEdit = true
        } label: {
            ListRow(icon: hasEmail ? "envelope" : "envelope.badge",
                    tint: hasEmail ? brand.ink : AppTheme.orange,
                    title: loc("profile.email_title"),
                    subtitle: hasEmail ? email : loc("profile.email_not_set"),
                    subtitleTint: hasEmail ? AppTheme.textSecondary : AppTheme.orange) {
                ListChevron()
            }
        }
        .buttonStyle(.plain)
        .alert(loc("profile.email_title"), isPresented: $showEmailEdit) {
            TextField("you@example.com", text: $emailText)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(loc("common.save")) { Self.saveEmail(emailText) }
            Button(loc("common.cancel"), role: .cancel) {}
        } message: {
            Text(loc("profile.email_desc"))
        }
    }

    /// The user's stable, shareable DiPo ID, read-only. A tap copies it.
    private var dipoIDRow: some View {
        let id = session.dipoID ?? "—"
        return Button {
            HapticManager.shared.tap()
            UIPasteboard.general.string = id
            withAnimation(.spring(response: 0.3)) { idCopied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                withAnimation(.easeOut) { idCopied = false }
            }
        } label: {
            ListRow(icon: "person.text.rectangle", tint: brand.ink,
                    title: loc("profile.dipo_id_title"), subtitle: id,
                    subtitleTint: AppTheme.textPrimary) {
                Image(systemName: idCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(.body, weight: .medium))
                    .foregroundStyle(idCopied ? brand.ink : AppTheme.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(loc(idCopied ? "common.copied" : "common.copy"))
        .disabled(session.dipoID == nil)
    }

    // MARK: Your DiPo

    /// Wallet, Sync to Web, and the other features that open from here,
    /// each icon in the plan's colour as drawn. Money features (budget,
    /// salary, bills, savings, Ask DiPo) live on the Plan tab.
    @ViewBuilder
    private var featuresSection: some View {
        ListSection(loc("profile.your_dipo")) {
            // Wallet moved here from the + sheet (ChatGPT's final transaction
            // design, handoff 2026-12-10 §6). It opens the existing Wallet page.
            // Free, no gate.
            ProfileFeatureLink(icon: "wallet.bifold", color: brand.ink,
                               title: loc("plus.wallet"), subtitle: loc("profile.wallet_sub")) {
                NotificationCenter.default.post(name: .requestOpenWallet, object: nil)
            }
            ListDivider()
            // Gated by Smart Budget's Royal entitlement — the same one the
            // Worker checks before serving the dashboard, so the row can't
            // offer something the server will refuse — but drawn as itself,
            // a phone-to-laptop glyph.
            PremiumLockedFeatureLink(
                feature: .smartBudget, title: loc("profile.websync"),
                subtitle: loc("profile.websync_sub"),
                iconOverride: "laptopcomputer.and.iphone", tintOverride: brand.ink,
                showPaywall: $showPaywall) { showWebSync = true }
            ListDivider()
            // Scanning is the Royal-gated part, so the row is gated the same
            // way — the walkthrough would otherwise teach a gesture that dies
            // at the last step.
            PremiumLockedFeatureLink(
                feature: .scanReceipt, title: loc("profile.backtap"),
                subtitle: loc("profile.backtap_sub"),
                iconOverride: "hand.tap", tintOverride: brand.ink,
                showPaywall: $showPaywall) { showBackTapGuide = true }
            ListDivider()
            // What DiPo knows the user enjoys; he guesses, they decide.
            PremiumLockedFeatureLink(
                feature: .aiAdvisor, title: loc("interest.profile_title"),
                subtitle: loc("interest.profile_sub"),
                iconOverride: "heart.text.square", tintOverride: brand.ink,
                showPaywall: $showPaywall) { showInterests = true }
            ListDivider()
            // Tidy and the spending audit: rewriting the rows behind
            // Statistics' conclusions is a separate job from reading them.
            // Gated as it was there.
            PremiumLockedFeatureLink(
                feature: .smartBudget, title: loc("cleanup.title"),
                subtitle: loc("cleanup.sub"),
                iconOverride: "wand.and.stars", tintOverride: brand.ink,
                showPaywall: $showPaywall) { showCleanup = true }
        }
    }

    // MARK: - Actions

    private func saveName() {
        let trimmed = editNameText.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return }
        Keychain.save(trimmed, key: "user_name")
        // Home greets the user by name and caches it; tell it the name moved.
        NotificationCenter.default.post(name: .profilePhotoDidChange, object: nil)
        HapticManager.shared.success()
        withAnimation(.spring(response: 0.35)) { isEditingName = false }
    }
}
