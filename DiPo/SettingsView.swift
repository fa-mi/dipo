import SwiftUI
import SwiftData
import UniformTypeIdentifiers   // for `.json` UTType in fileImporter

// MARK: - Settings
//
// ADR-046 (fa-mi/dipo-mcp): Settings is its own page, opened from the gear
// at the top of Profile, as ChatGPT drew it on 2026-12-16. In the picture's
// order: Preferences (the look and both languages, each on a page of its
// own), Security, Notifications, Backup & Restore, and Support. Signing out,
// erasing this phone's data and deleting the account close the page, apart
// from the rest, with the same confirmations as before.
// Everything here moved from ProfileView; what each row does is unchanged.

struct SettingsView: View {
    @Bindable var authVM: AuthViewModel
    @Bindable var signIn: ProfileSignInFlow
    @Environment(\.modelContext) private var context
    @Environment(\.brandTint) private var brand

    /// Live card list, for `shouldShowBackupReminder`: whether there is
    /// anything worth reminding the user to back up.
    @Query(sort: \BankCard.sortOrder) private var liveCards: [BankCard]

    @State private var session = UserSession.shared
    @State private var voiceLanguage = VoiceLanguage.saved
    @State private var biometricEnabled: Bool = UserDefaults.standard.object(forKey: "biometric_enabled") == nil
        ? true
        : UserDefaults.standard.bool(forKey: "biometric_enabled")
    @State private var showNotificationPrefs = false
    @State private var showContact = false
    @State private var showContactAfterLogin = false  // opens support after login completes
    @State private var showSignInSheet = false
    @State private var showEmailEdit = false
    @State private var emailText = ""
    @State private var showSignOut = false
    @State private var showResetConfirm = false
    @State private var showDeleteAccount = false
    @State private var deletingAccount = false
    @State private var deleteAccountError: String? = nil
    // Backup / restore state
    @State private var backupShareItem: ShareItem? = nil
    @State private var showImportPicker = false
    @State private var pendingImportURL: URL? = nil
    @State private var showImportConfirm = false
    /// Backup/restore result banner. Carries its OWN tone so a success can
    /// never be mistaken for an error.
    @State private var backupToast: BackupBanner? = nil
    /// Newest first. Read once here and refreshed after a restore.
    @State private var autoBackups: [AutoBackup.Entry] = AutoBackup.entries()
    private struct BackupBanner { let isError: Bool; let message: String }
    /// Loading overlay state. `nil` = idle; otherwise the operation's label.
    @State private var backupBusyLabel: String? = nil
    /// Preview of the picked import file: seen before the destructive wipe.
    @State private var importPreview: BackupPreview? = nil
    /// Last export, for the reminder row.
    @State private var lastExportDate: Date? = UserDefaults.standard.object(forKey: "last_backup_export_date") as? Date

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    preferencesSection
                    securitySection
                    notificationsSection
                    backupSection
                    supportSection
                    leaveSection
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 110)
                .containerRelativeFrame(.horizontal)
            }
        }
        .navigationTitle(loc("profile.section_settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.bg, for: .navigationBar)
        // The title sits in the middle of the bar, as drawn. No
        // `.toolbarRole(.editor)`: on iOS 26 it moved the title to the left.
        .phoneColumn()
        .overlay { backupBusyOverlay }
        // Sign-out confirmation — warning tone (orange) since it's reversible:
        // the user can sign back in, and on-device data is preserved.
        .sheet(isPresented: $showSignOut) {
            DangerConfirmSheet(
                icon: "rectangle.portrait.and.arrow.right.fill",
                tone: .warning,
                title: loc("auth.sign_out"),
                message: loc("auth.sign_out_confirm"),
                confirmLabel: loc("auth.sign_out"),
                onConfirm: {
                    let uid = UserSession.shared.userID
                    if let uid { PremiumManager.shared.onLogout(userID: uid) }
                    HapticManager.shared.warning()
                    // Detach this device's push token from the account BEFORE the
                    // session (and Firebase auth) is torn down — otherwise the
                    // next person to sign in on this phone keeps receiving the
                    // previous account's notifications.
                    if let uid {
                        Task { await FirebaseSupportService.shared.unregisterDeviceToken(userId: uid) }
                    }
                    authVM.resetApp()
                }
            )
            .presentationDetents([.height(380)])
            .presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg)
            .presentationCornerRadius(28)
            .preferredColorScheme(appColorScheme())
        }
        // Reset-all confirmation — danger tone (red) since it's irreversible
        // and wipes every local record.
        .sheet(isPresented: $showResetConfirm) {
            DangerConfirmSheet(
                icon: "trash.fill",
                tone: .danger,
                title: loc("profile.reset_all"),
                message: loc("profile.reset_confirm"),
                confirmLabel: loc("profile.reset_btn"),
                onConfirm: { resetAllData() }
            )
            .presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg)
            .presentationCornerRadius(28)
            .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showDeleteAccount) {
            DangerConfirmSheet(
                icon: "trash.fill",
                tone: .danger,
                title: loc("delete_acct.title"),
                message: loc("delete_acct.message"),
                confirmLabel: loc("delete_acct.confirm"),
                onConfirm: { runDeleteAccount() }
            )
        }
        .alert(loc("delete_acct.title"), isPresented: Binding(
            get: { deleteAccountError != nil },
            set: { if !$0 { deleteAccountError = nil } }
        )) {
            Button(loc("common.done"), role: .cancel) { deleteAccountError = nil }
        } message: {
            Text(deleteAccountError ?? "")
        }
        .overlay {
            if deletingAccount {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().tint(.white).scaleEffect(1.2)
                        Text(loc("delete_acct.working"))
                            .font(.system(.subheadline, weight: .medium)).foregroundStyle(.white)
                    }
                    .padding(28)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: AppRadius.lg))
                }
                .transition(.opacity)
            }
        }
        // Backup share sheet — fires when export succeeds.
        .sheet(item: $backupShareItem) { item in
            ActivityShareSheet(items: [item.url])
        }
        // File picker for a saved JSON backup. The file is PARSED first (no
        // DB writes) and summarised before the destructive confirmation, so
        // picking the wrong file can't wipe the current data unseen.
        .fileImporter(
            isPresented: $showImportPicker,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            // A stale "invalid file" from the last pick would read as this
            // pick failing too.
            backupToast = nil
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                pendingImportURL = url
                do {
                    importPreview = try BackupService.previewBackup(from: url)
                } catch {
                    backupToast = BackupBanner(isError: true, message: UserFacingError.message(error))
                    pendingImportURL = nil
                }
            case .failure(let err):
                backupToast = BackupBanner(isError: true, message: UserFacingError.message(err))
            }
        }
        // Preview sheet — what's in the picked file BEFORE wiping.
        .sheet(item: $importPreview) { preview in
            BackupPreviewSheet(
                preview: preview,
                onContinue: {
                    importPreview = nil
                    // Lets the preview's dismissal finish before the
                    // confirmation presents.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        showImportConfirm = true
                    }
                },
                onCancel: {
                    importPreview = nil
                    pendingImportURL = nil
                }
            )
            .presentationDetents([.height(560)])
            .presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg)
            .presentationCornerRadius(28)
            .preferredColorScheme(appColorScheme())
        }
        // Destructive confirmation before local data is replaced.
        .sheet(isPresented: $showImportConfirm) {
            DangerConfirmSheet(
                icon: "square.and.arrow.down.fill",
                tone: .danger,
                title: loc("backup.import_confirm_title"),
                message: loc("backup.import_confirm_body"),
                confirmLabel: loc("backup.import"),
                onConfirm: {
                    guard let url = pendingImportURL else { return }
                    runImport(from: url)
                }
            )
            .presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg)
            .presentationCornerRadius(28)
            .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showNotificationPrefs) {
            NotificationSettingsView()
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showContact) {
            ContactAdminSheet().presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showSignInSheet) {
            ProfileSignInSheet(
                isSigningIn: $signIn.isSigningIn, loginError: $signIn.loginError,
                onApple: {
                    signIn.signInWithApple()
                    showSignInSheet = false
                    openSupportAfterSignIn()
                },
                onGoogle: {
                    signIn.signInWithGoogle()
                    showSignInSheet = false
                    openSupportAfterSignIn()
                },
                context: showContactAfterLogin ? .support : .general
            )
            .presentationDetents([.height(420)]).presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
            .presentationCornerRadius(28)
        }
        .alert(loc("profile.email_title"), isPresented: $showEmailEdit) {
            TextField("you@example.com", text: $emailText)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(loc("common.save")) { ProfileView.saveEmail(emailText) }
            Button(loc("common.cancel"), role: .cancel) {}
        } message: {
            Text(loc("profile.email_desc"))
        }
    }

    /// Contact Support tapped while signed out opens it once sign-in is done.
    private func openSupportAfterSignIn() {
        guard showContactAfterLogin else { return }
        showContactAfterLogin = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            showContact = true
        }
    }

    // MARK: Preferences

    /// The look and both languages, each a row that opens its own page with
    /// the controls that used to sit inline. The line under each says what
    /// is chosen, or for the look, what can be.
    @ViewBuilder
    private var preferencesSection: some View {
        let lang = LanguageManager.shared
        ListSection(loc("settings.preferences")) {
            NavigationLink {
                AppearanceSettingsPage()
            } label: {
                ListRow(icon: "circle.lefthalf.filled", tint: AppTheme.textPrimary,
                        title: loc("profile.appearance"), subtitle: loc("settings.appearance_sub")) {
                    ListChevron()
                }
            }
            .buttonStyle(.plain)
            ListDivider()
            NavigationLink {
                LanguageSettingsPage()
            } label: {
                ListRow(icon: "globe", tint: AppTheme.textPrimary,
                        title: loc("profile.language"), subtitle: lang.current.nativeName) {
                    ListChevron()
                }
            }
            .buttonStyle(.plain)
            ListDivider()
            NavigationLink {
                VoiceLanguageSettingsPage(selection: $voiceLanguage)
            } label: {
                ListRow(icon: "waveform", tint: AppTheme.textPrimary,
                        title: loc("voice.lang_title"), subtitle: voiceLanguageStatus) {
                    ListChevron()
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// "Follow app (English)", or the language chosen for the voice.
    private var voiceLanguageStatus: String {
        switch voiceLanguage {
        case .app: return String(format: loc("voice.lang_app_short"), LanguageManager.shared.current.nativeName)
        default:   return voiceLanguage.label
        }
    }

    // MARK: Security

    @ViewBuilder
    private var securitySection: some View {
        let available = authVM.isBiometricAvailable
        // One line, always: a status that wraps resizes the row under the
        // switch mid-animation.
        ListSection(loc("settings.security")) {
            ListRow(icon: authVM.biometricIcon,
                    tint: available ? brand.ink : AppTheme.textSecondary,
                    title: authVM.biometricLabel,
                    subtitle: available
                        ? String(format: loc("settings.biometric_sub"), authVM.biometricLabel)
                        : loc("biometric.unavailable"),
                    subtitleLines: 1) {
                if available {
                    DiPoSwitch(isOn: $biometricEnabled,
                               tint: brand.isRoyal ? brand.mark : AppTheme.accentFill)
                        .onChange(of: biometricEnabled) { _, on in
                            UserDefaults.standard.set(on, forKey: "biometric_enabled")
                        }
                }
            }
        }
    }

    // MARK: Notifications

    /// Which reminders DiPo sends, a switch for each kind.
    @ViewBuilder
    private var notificationsSection: some View {
        ListSection(loc("notifpref.title")) {
            ProfileFeatureLink(icon: "bell", color: brand.ink,
                               title: loc("notifpref.title"), subtitle: loc("notifpref.link_sub")) {
                showNotificationPrefs = true
            }
        }
    }

    // MARK: Backup & Restore

    /// Save a snapshot of the entire dataset to a JSON file, or replace local
    /// data with a saved one: the way to move to a new phone, since the app
    /// keeps no server-side copy.
    @ViewBuilder
    private var backupSection: some View {
        // Backups are tied to the signed-in user (each export embeds
        // `userID`, each import checks it), so every row waits for sign-in.
        let isLoggedIn = session.isLoggedIn
        let isDisabled = backupBusyLabel != nil || !isLoggedIn
        VStack(alignment: .leading, spacing: 10) {
            ListSection(loc("backup.section_title")) {
                // Only when there is data worth protecting and no recent copy.
                if shouldShowBackupReminder {
                    Button {
                        HapticManager.shared.tap()
                        runExport()
                    } label: {
                        ListRow(icon: lastExportDate == nil ? "exclamationmark.circle.fill" : "clock.arrow.circlepath",
                                tint: AppTheme.orange,
                                title: lastExportDate == nil
                                    ? loc("backup.reminder.never_title")
                                    : loc("backup.reminder.stale_title"),
                                subtitle: backupReminderSubtitle) {
                            ListChevron()
                        }
                        .opacity(isDisabled ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(isDisabled)
                    ListDivider()
                }
                Button {
                    HapticManager.shared.tap()
                    runExport()
                } label: {
                    ListRow(icon: "icloud.and.arrow.up", tint: brand.ink,
                            title: loc("backup.export"), subtitle: loc("backup.export_sub")) {
                        ListChevron()
                    }
                    .opacity(isDisabled ? 0.5 : 1)
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                ListDivider()
                Button {
                    HapticManager.shared.tap()
                    showImportPicker = true
                } label: {
                    ListRow(icon: "icloud.and.arrow.down", tint: brand.ink,
                            title: loc("backup.import"), subtitle: loc("backup.import_sub")) {
                        ListChevron()
                    }
                    .opacity(isDisabled ? 0.5 : 1)
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
            }

            Group {
                // DiPo's own daily copies (DiPo/AutoBackup.swift). Restoring one
                // goes through the same preview → confirm steps as a picked file.
                if isLoggedIn, let latest = autoBackups.first {
                    HStack(spacing: 8) {
                        Text(String(format: loc("backup.auto.last"), Self.autoBackupDate(latest.date)))
                            .font(.system(.caption, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Menu {
                            ForEach(autoBackups) { entry in
                                Button {
                                    previewAutoBackup(entry)
                                } label: {
                                    Text(entry.reason == .beforeRestore
                                         ? String(format: loc("backup.auto.before_restore"), Self.autoBackupDate(entry.date))
                                         : Self.autoBackupDate(entry.date))
                                }
                            }
                        } label: {
                            Text(loc("backup.auto.restore"))
                                .font(.system(.caption, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .disabled(backupBusyLabel != nil)
                    }
                    Text(loc("backup.auto.note"))
                }
                if !isLoggedIn {
                    // Says why the rows are dimmed. Not an error, so not red.
                    Text(loc("backup.login_required"))
                }
                Text(loc("backup.subtitle"))
            }
            .font(.system(.caption2))
            .foregroundStyle(AppTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)

            if let toast = backupToast {
                // Tone from the banner's own flag, never from its text.
                InlineBanner(tone: toast.isError ? .error : .success, message: toast.message)
            }
        }
    }

    // MARK: Support

    /// Support needs both sign-in AND an email on file — the email is how
    /// the reply arrives. Signed in without one, the row asks for it first.
    @ViewBuilder
    private var supportSection: some View {
        let needsEmail = session.isLoggedIn && (session.email ?? "").isEmpty
        ListSection(loc("plan.section_help")) {
            if needsEmail {
                Button {
                    HapticManager.shared.tap()
                    emailText = ""
                    showEmailEdit = true
                } label: {
                    ListRow(icon: "questionmark.circle", tint: AppTheme.textSecondary,
                            title: loc("profile.support"),
                            subtitle: loc("profile.support_needs_email"),
                            subtitleTint: AppTheme.orange) {
                        ListChevron()
                    }
                }
                .buttonStyle(.plain)
            } else {
                ProfileFeatureLink(icon: "questionmark.circle", color: brand.ink,
                                   title: loc("profile.support"),
                                   subtitle: loc("profile.subcs")) {
                    // Signed in before support opens: Firestore rules need
                    // request.auth != null to allow writes.
                    if session.isLoggedIn {
                        showContact = true
                    } else {
                        showContactAfterLogin = true
                        showSignInSheet       = true
                    }
                }
            }
        }
    }

    // MARK: Leaving

    /// At the end of the page, where they can't be hit on the way to
    /// something else: sign out (the data stays on this phone), erase this
    /// phone's data, and delete the account.
    @ViewBuilder
    private var leaveSection: some View {
        VStack(spacing: 12) {
            ListSection {
                if session.isLoggedIn {
                    Button {
                        HapticManager.shared.tap()
                        showSignOut = true
                    } label: {
                        ListButtonLabel(title: loc("profile.logout"))
                    }
                    .buttonStyle(.plain)
                    ListDivider(flush: true)
                }
                Button {
                    HapticManager.shared.warning()
                    showResetConfirm = true
                } label: {
                    ListButtonLabel(title: loc("profile.reset_all"))
                }
                .buttonStyle(.plain)
            }
            // Account deletion. Understated (a text link, not a button) since
            // it's irreversible, but always there while signed in, which the
            // App Store requires for any app that creates accounts.
            if session.isLoggedIn {
                Button {
                    HapticManager.shared.tap()
                    showDeleteAccount = true
                } label: {
                    Text(loc("profile.delete"))
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.red.opacity(0.85))
                        .underline()
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Actions

    private func runDeleteAccount() {
        deletingAccount = true
        Task {
            if let uid = UserSession.shared.userID {
                PremiumManager.shared.onLogout(userID: uid)
            }
            let result = await AccountDeletionService.shared.deleteAccount(context: context)
            deletingAccount = false
            switch result {
            case .success:
                HapticManager.shared.success()
                authVM.resetApp()
            case .requiresRecentLogin:
                HapticManager.shared.error()
                deleteAccountError = loc("delete_acct.relogin")
            case .failed(let msg):
                HapticManager.shared.error()
                deleteAccountError = String(format: loc("delete_acct.failed"), msg)
            }
        }
    }

    private func resetAllData() {
        // Every record of every model, and the pushes that speak about them
        // (DiPo/LocalDataWipe.swift).
        LocalDataWipe.deleteAllRecords(in: context)
        // The photo goes too; Profile hears the change and shows the letter.
        UserDefaults.standard.removeObject(forKey: "profile_photo")
        // Smart Budget settings too: "Reset All Data" is exhaustive, and its
        // ratios would otherwise reapply to whoever signs in next.
        SmartBudgetManager.shared.resetAllSettings()
        // "Already sent this cycle" flags are keyed by cycle/debt/day. Left
        // behind, a reset mid-cycle silences the budget and overspend alerts
        // until the next payday.
        NotificationManager.clearDeliveryDedupState()
        // The widget would keep showing the figures just erased.
        WidgetDataSync.clear()
        NotificationCenter.default.post(name: .profilePhotoDidChange, object: nil)
        // Deliberately NOT `authVM.resetApp()`: reset wipes the financial
        // data only. Session, keychain setup and the Royal subscription stay;
        // signing out is its own action.
        HapticManager.shared.warning()
    }

    // MARK: - Backup Reminder Logic

    /// Days before a backup counts as stale: long enough not to nag active
    /// users, short enough that a loss after it feels avoidable.
    private static let reminderStaleDays = 30

    /// Shown when there is data (≥1 card) and either no export yet or the
    /// last one is over 30 days old.
    private var shouldShowBackupReminder: Bool {
        guard !liveCards.isEmpty else { return false }
        guard let last = lastExportDate else { return true }
        let daysSince = Calendar.current.dateComponents([.day], from: last, to: Date()).day ?? 0
        return daysSince >= Self.reminderStaleDays
    }

    private var backupReminderSubtitle: String {
        if let last = lastExportDate {
            let f = DateFormatter()
            f.locale = LanguageManager.shared.currentLocale
            f.dateStyle = .medium
            f.timeStyle = .none
            return String(format: loc("backup.reminder.stale_subtitle"), f.string(from: last))
        }
        return loc("backup.reminder.never_subtitle")
    }

    // MARK: - Backup / Restore Runners

    /// Shown while `backupBusyLabel != nil`. The scrim blocks every tap,
    /// which matters during import, since it deletes data first.
    @ViewBuilder
    private var backupBusyOverlay: some View {
        if let label = backupBusyLabel {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea()
                VStack(spacing: 16) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    Text(label)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 26)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: AppRadius.lg))
            }
            .transition(.opacity)
        }
    }

    /// Same first step as a picked file: parse, then show the preview sheet.
    private func previewAutoBackup(_ entry: AutoBackup.Entry) {
        backupToast = nil
        pendingImportURL = entry.url
        do {
            importPreview = try BackupService.previewBackup(from: entry.url)
        } catch {
            backupToast = BackupBanner(isError: true, message: UserFacingError.message(error))
            pendingImportURL = nil
        }
    }

    private static func autoBackupDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = LanguageManager.shared.currentLocale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// `BackupService.exportBackup` behind a loading overlay: with thousands
    /// of transactions the encode and write can pause the UI for a second.
    private func runExport() {
        backupBusyLabel = loc("backup.exporting")
        backupToast = nil
        // Next runloop tick, so the overlay renders before the work begins.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            do {
                let url = try BackupService.exportBackup(context: context)
                backupBusyLabel = nil
                backupShareItem = ShareItem(url: url)
                HapticManager.shared.success()
                // Only on success: a failed export mustn't reset the timer.
                let now = Date()
                UserDefaults.standard.set(now, forKey: "last_backup_export_date")
                // Clears any pending nudge and restarts the 30-day clock.
                NotificationManager.markBackupTaken()
                NotificationManager.scheduleBackupReminder()
                lastExportDate = now
            } catch {
                backupBusyLabel = nil
                backupToast = BackupBanner(isError: true, message: UserFacingError.message(error))
                HapticManager.shared.error()
            }
        }
    }

    /// `BackupService.importBackup` behind the same overlay. Import wipes the
    /// existing data first, so a frozen screen would feel broken.
    private func runImport(from url: URL) {
        backupBusyLabel = loc("backup.importing")
        backupToast = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            do {
                // Import replaces everything. Keep what is here first, so
                // restoring the wrong file can itself be undone. Fails
                // harmlessly (noData) on an empty device.
                try? AutoBackup.write(context: context, reason: .beforeRestore)
                try BackupService.importBackup(from: url, context: context)
                autoBackups = AutoBackup.entries()
                backupBusyLabel = nil
                backupToast = BackupBanner(isError: false, message: loc("backup.import_success"))
                HapticManager.shared.success()
            } catch {
                backupBusyLabel = nil
                backupToast = BackupBanner(isError: true, message: UserFacingError.message(error))
                HapticManager.shared.error()
            }
            pendingImportURL = nil
        }
    }
}

// MARK: - The pages under Preferences

/// A page under Settings: its title in the bar, its controls on cards.
private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                    .padding(.bottom, 110)
                    .containerRelativeFrame(.horizontal)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.bg, for: .navigationBar)
        .phoneColumn()
    }
}

/// Light, Dark, or System: the day/night scene and the System switch, as
/// they were on Profile.
struct AppearanceSettingsPage: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var appearanceMode: String = UserDefaults.standard.string(forKey: "appearance_mode") ?? "system"

    /// What the screen is actually showing right now. While the mode is
    /// "system" the environment carries the system's answer, and while it is
    /// pinned the environment carries that pin — either way, what the user sees.
    private var effectiveDark: Bool {
        appearanceMode == "dark" || (appearanceMode != "light" && colorScheme == .dark)
    }

    private var appearanceStatus: String {
        switch appearanceMode {
        case "system": return loc("appearance.following_system")
        case "dark":   return loc("appearance.dark_mode")
        default:       return loc("appearance.light_mode")
        }
    }

    var body: some View {
        SettingsPage(title: loc("profile.appearance")) {
            ListSection {
                ListRow(icon: "circle.lefthalf.filled", tint: AppTheme.textPrimary,
                        title: loc("profile.appearance"), subtitle: appearanceStatus)
                // The scene carries the two modes a switch can hold. Which side
                // it shows is always the truth about the screen, including while
                // the system is choosing — then it is muted, and a tap pins the
                // opposite of what is on screen, because a tap asks for a change.
                DayNightToggle(isDark: effectiveDark, isLive: appearanceMode != "system") {
                    HapticManager.shared.tap()
                    let next = effectiveDark ? "light" : "dark"
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { appearanceMode = next }
                    performAppearanceTransition(to: next)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 2)
                // The third mode, as its own switch rather than a third
                // position on a two-position control.
                ListRow(icon: "iphone", tint: AppTheme.textSecondary, title: loc("appearance.system")) {
                    DiPoSwitch(isOn: Binding(
                        get: { appearanceMode == "system" },
                        set: { on in
                            // Turning it off keeps what is on screen rather
                            // than snapping to a default nobody asked for.
                            let next = on ? "system" : (colorScheme == .dark ? "dark" : "light")
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { appearanceMode = next }
                            performAppearanceTransition(to: next)
                        }), onIcon: "gearshape.fill", offIcon: "hand.point.up.left.fill")
                }
            }
        }
    }
}

/// The app's language, as the row of flags it was on Profile.
struct LanguageSettingsPage: View {
    var body: some View {
        // LanguageManager is @Observable — reading it here tracks it.
        let lang = LanguageManager.shared
        SettingsPage(title: loc("profile.language")) {
            ListSection {
                ListRow(icon: "globe", tint: AppTheme.textPrimary, title: loc("profile.language"))
                SlidingSegments(options: LanguageManager.Language.allCases,
                                selection: lang.current,
                                onSelect: { LanguageManager.shared.current = $0 }) { language, on in
                    VStack(spacing: 5) {
                        Text(language.flag).font(.system(.title2))
                        Text(language.nativeName)
                            .font(.system(size: 11, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? BrandTint.current.onMark : AppTheme.textSecondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .padding([.horizontal, .bottom], ListRowMetrics.inset)
            }
        }
    }
}

/// What the user speaks when logging by voice: follow the app, or a language
/// of its own. Same control as the app's language, because it is the same
/// kind of decision.
struct VoiceLanguageSettingsPage: View {
    @Binding var selection: VoiceLanguage

    var body: some View {
        let lang = LanguageManager.shared
        SettingsPage(title: loc("voice.lang_title")) {
            ListSection {
                ListRow(icon: "waveform", tint: AppTheme.textPrimary,
                        title: loc("voice.lang_title"), subtitle: loc("voice.lang_sub"))
                SlidingSegments(options: VoiceLanguage.allCases,
                                selection: selection,
                                onSelect: { selection = $0; VoiceLanguage.saved = $0 }) { option, on in
                    VStack(spacing: 5) {
                        Group {
                            switch option {
                            case .app:        Image(systemName: "link").font(.system(.title3, weight: .semibold))
                            case .indonesian: Text(LanguageManager.Language.indonesian.flag).font(.system(.title2))
                            case .english:    Text(LanguageManager.Language.english.flag).font(.system(.title2))
                            }
                        }
                        .frame(height: 28)
                        .foregroundStyle(on ? BrandTint.current.onMark : AppTheme.textSecondary)
                        Text(option == .app
                             ? String(format: loc("voice.lang_app_short"), lang.current == .indonesian ? "ID" : "EN")
                             : option.label)
                            .font(.system(size: 11, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? BrandTint.current.onMark : AppTheme.textSecondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityLabel(option.label)
                }
                .padding([.horizontal, .bottom], ListRowMetrics.inset)
            }
        }
    }
}
