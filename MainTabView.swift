import SwiftUI
import SwiftData

// MARK: - Main Tab View

struct MainTabView: View {
    @Bindable var vm: AppViewModel
    @Bindable var authVM: AuthViewModel
    @Namespace private var tabNS
    @State private var showAddSheet = false
    /// The review queue is shown once per foreground, not once per render —
    /// a sheet that reappears every time the user dismisses it is a trap.
    @State private var showPendingInbox = false
    @Query private var pendingItems: [PendingTransaction]
    @State private var showNoCardBanner = false
    /// Bound by the widget's Royal paywall deep-link via
    /// `.requestOpenPaywall` notification (see below). Owned here so any
    /// tab can trigger the paywall without owning its own sheet state.
    @State private var showPaywall = false
    /// Driven by `.requestOpenSupport` (a support-reply notification deep link
    /// `dipo://support`). Presented here so the user reaches their ticket
    /// thread from any tab.
    @State private var showSupport = false
    /// Ask DiPo opened by the Back Tap / Siri shortcut, already listening.
    @State private var showVoiceEntry = false
    /// A captured sentence waiting for Ask DiPo. `item:` rather than a Bool so
    /// the sheet cannot exist without the text it was opened to send.
    @State private var spokenEntry: SpokenEntry? = nil
    /// Screenshot from the Back Tap shortcut, presented straight to the scanner.
    @State private var shortcutScan: ScanPayload? = nil
    /// Last month's summary, opened from its reminder or its card in the bell.
    @State private var showMonthlyRecap = false
    @Environment(\.scenePhase) private var scenePhase
    /// Tabs the user has opened this session. Home is always mounted.
    @State private var visitedTabs: Set<AppTab> = [.home]
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// The width the tabs' pages get: the screen, less the rail when it shows.
    @State private var pageWidth: CGFloat = 0
    /// And the height, for the short pages of the Duo folded and an iPhone SE.
    @State private var pageHeight: CGFloat = 0

    /// A wide panel — the iPhone Duo opened, a large iPhone turned on its
    /// side — stands the tabs in a rail on the leading edge, where Apple's
    /// own apps put them there. The bottom bar would stretch across it, its
    /// five buttons drifting apart. Every iPhone held upright keeps the bar.
    private var usesRail: Bool { horizontalSizeClass == .regular }

    /// Observed so the gate reacts the moment a main card is chosen or cleared.
    @State private var sb = SmartBudgetManager.shared
    /// Observed so the brand's colour turns gold the moment Royal starts.
    @State private var premium = PremiumManager.shared

    /// The gate is derived, never stored. A `@State` flag would go stale the
    /// instant a card is deleted from another screen, and the failure mode of a
    /// stale flag here is the whole app locked behind a modal that no longer
    /// has a reason to exist.
    private var needsMainCard: Bool {
        let _ = sb.budgetCardID
        return MainCard.needsChoice(cards: vm.cards)
    }

    /// Currency the parser falls back to when the receipt carries no marker.
    private var shortcutCardCurrency: String {
        guard !vm.cards.isEmpty else { return CurrencyManager.shared.preferredCurrency }
        return vm.cards[min(vm.selectedCardIndex, vm.cards.count - 1)].resolvedCurrency
    }

    /// The bar's + and the rail's: the add form over whichever tab is open,
    /// as the + always did (ADR-017). With no account yet, the banner says
    /// to add one first.
    private func addFromBar() {
        guard !vm.cards.isEmpty else {
            HapticManager.shared.error()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showNoCardBanner = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                withAnimation { showNoCardBanner = false }
            }
            return
        }
        HapticManager.shared.success()
        showAddSheet = true
    }

    /// Same two gates the in-app scan entry applies. Skipping them here would
    /// open the scanner for someone with no card to save to, or for a
    /// non-Royal user whose scan dies at the last step.
    /// iOS silently drops a cover presented on top of an open sheet, so an
    /// open Add Transaction sheet is closed first.
    private func routeScan(_ image: UIImage) {
        if showAddSheet {
            showAddSheet = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { presentShortcutScan(image) }
        } else {
            presentShortcutScan(image)
        }
    }

    private func presentShortcutScan(_ image: UIImage) {
        guard !vm.cards.isEmpty else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showNoCardBanner = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                withAnimation { showNoCardBanner = false }
            }
            return
        }
        guard PremiumManager.shared.canAccess(.scanReceipt) else {
            showPaywall = true
            return
        }
        shortcutScan = ScanPayload(image: image)
    }

    /// The tabs plus everything that routes INTO them from outside — shortcuts,
    /// the share extension, notifications. Split from `body` because the single
    /// chain of ~30 modifiers had grown past what the type checker will infer.
    private var core: some View {
        HStack(spacing: 0) {
            if usesRail {
                TabRail(vm: vm, namespace: tabNS, onAdd: addFromBar)
                    .padding(.leading, 12)
                    .padding(.vertical, 12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            pages
        }
        .background(AppTheme.bg.ignoresSafeArea())
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: usesRail)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: vm.isInsideFeature)
        // Everything downstream reads the main card, so nothing downstream can
        // be trusted until one exists. Presented without a dismiss path on
        // purpose — the gate hosts the only action that legitimately gets you
        // past it (adding an account), and swiping away would leave the user in
        // an app quietly reporting on an account it picked for them.
        .fullScreenCover(isPresented: Binding(get: { needsMainCard }, set: { _ in })) {
            MainCardGate(vm: vm)
        }
        // Gated on `isLoaded`: reconciling against a list that has not arrived
        // yet is how the saved choice got erased at launch.
        .onAppear { if vm.isLoaded { MainCard.reconcile(cards: vm.cards) } }
        .onChange(of: vm.isLoaded) { _, loaded in
            if loaded { MainCard.reconcile(cards: vm.cards) }
        }
        .onChange(of: vm.cards.count) { _, _ in
            if vm.isLoaded { MainCard.reconcile(cards: vm.cards) }
        }
        // Clearing a debt is celebrated from here for the same reason: the debt
        // card that triggered it is filtered out of its own list the instant it
        // stops being active, so it cannot host its own moment.
        .fullScreenCover(item: Bindable(ActionFeedbackCenter.shared).debtPayoff) { summary in
            DebtPayoffCelebration(summary: summary) {
                ActionFeedbackCenter.shared.debtPayoff = nil
            }
            .presentationBackground(.clear)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showNoCardBanner)
        // Back Tap: scanner directly. `item:` rather than a Bool so the image
        // and the presentation cannot drift apart — the cover only exists when
        // there is something to read.
        .fullScreenCover(item: $shortcutScan) { payload in
            ReceiptScanFlow(
                cardCurrency: shortcutCardCurrency,
                initialImage: payload.image,
                onCompleted: { shortcutScan = nil }
            )
            .preferredColorScheme(appColorScheme())
        }
        .task {
            // Cold launch: the intent fired (or the share extension handed an
            // image over) before this view existed, so the notification landed
            // with nobody listening.
            if let img = QuickScanRoute.shared.consume() ?? SharedScanInbox.take() {
                try? await Task.sleep(for: .milliseconds(400))
                presentShortcutScan(img)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenScanFromShortcut)) { _ in
            guard let img = QuickScanRoute.shared.consume() else { return }
            routeScan(img)
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenSharedScan)) { _ in
            guard let img = SharedScanInbox.take() else { return }
            routeScan(img)
        }
        // The share extension's fallback: if it could not bring DiPo forward,
        // the image is still waiting, and coming back to the app collects it.
        // `take()` removes the file, so this and the URL route never both fire.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let img = SharedScanInbox.take() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { routeScan(img) }
        }
        // Anything read in the background is waiting here. Shown on arrival,
        // after a beat so it lands on a drawn screen rather than over a blank
        // one, and never while another sheet already has the user.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard !pendingItems.isEmpty, !showAddSheet, !showSupport, !showPaywall else { return }
                showPendingInbox = true
            }
        }
        .sheet(isPresented: $showPendingInbox) {
            PendingInboxSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
    }

    /// The tabs' pages, with the bottom bar under them on a phone, and the
    /// banners and toasts that sit above every tab.
    private var pages: some View {
        ZStack(alignment: .bottom) {
            tabPages
            // Steps aside while a feature is pushed, so it never covers the
            // bottom of a screen that was laid out as a full page. Never
            // shown beside the rail, which stands clear of every page. Laid
            // out inside the safe area, so its tabs sit above the home
            // indicator and its ground runs on to the screen's edge.
            if !usesRail && !vm.isInsideFeature {
                CustomTabBar(vm: vm, namespace: tabNS, onAdd: addFromBar)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Confirmation toasts. Mounted here — above every tab, below every
            // sheet — so one overlay serves the whole app and no screen has to
            // own its own success UI.
            ActionFeedbackOverlay()
        }
        // A keyboard comes up over the bar, as it always has, not under it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// Every tab's page, run down to the screen's bottom edge.
    private var tabPages: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    // Mounted on first visit, then kept. All five used to mount at
                    // launch and stay live behind Home at opacity 0, so every
                    // transaction added on Home also re-evaluated Statistics (the
                    // largest screen in the app) and Profile. Kept after the first
                    // visit so scroll position and choices survive switching back.
                    if vm.activeTab == tab || visitedTabs.contains(tab) {
                        Group {
                            switch tab {
                            case .home:    homeStack
                            case .stats:   StatisticsView(appVM: vm)
                            case .plan:    PlanView(vm: vm)
                            case .profile: profileStack
                            }
                        }
                        // Only the tab coming in fades, and quickly; the one
                        // leaving goes at once. Fading and scaling two whole
                        // screens together meant compositing both offscreen
                        // for 0.4 s, which is where the switch stuttered.
                        .opacity(vm.activeTab == tab ? 1 : 0)
                        .animation(vm.activeTab == tab ? .easeOut(duration: 0.18) : nil, value: vm.activeTab)
                        // A tab at opacity 0 is still in the tree; without this,
                        // VoiceOver could land on buttons of a screen nobody can see.
                        .accessibilityHidden(vm.activeTab != tab)
                        .allowsHitTesting(vm.activeTab == tab)
                    }
                }
            }
            .onChange(of: vm.activeTab) { _, tab in visitedTabs.insert(tab) }
            // Home and Statistics split into two columns where two phone
            // columns fit beside the rail (AppLayout.fitsTwoColumns).
            .environment(\.pageColumns, AppLayout.fitsTwoColumns(pageWidth) ? 2 : 1)
            .environment(\.pageIsShort, AppLayout.isShortPage(pageHeight))

            // No-card toast banner
            if showNoCardBanner {
                HStack(spacing: 10) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.accent)
                    Text(loc("home.add_card_first"))
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
                .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(AppTheme.accent.opacity(0.3), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                .padding(.bottom, 110)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in proxy.size } action: {
            pageWidth = $0.width
            pageHeight = $0.height
        }
        .ignoresSafeArea(edges: .bottom)
    }

    /// Home, with Wallet pushed from the account chips and the total.
    private var homeStack: some View {
        NavigationStack(path: $vm.homePath) {
            HomeView(vm: vm)
                .navigationTitle(loc("tab.home"))
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: HomeRoute.self) { _ in
                    CardListView(vm: vm)
                        .featureBar(pushed: true)
                        .pushedFeature()
                }
        }
    }

    /// Profile, a tab of its own (ADR-014). Its page ends above the bar.
    private var profileStack: some View {
        NavigationStack {
            ProfileView(authVM: authVM, signInRequest: vm.signInRequest)
                .phoneColumn()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: usesRail ? 0 : 84)
                }
        }
    }

    /// A notification's "what to do next" lands on the feature in its own tab.
    /// An open Add Transaction sheet is closed first so the jump is visible.
    private func route(_ go: @escaping () -> Void) {
        if showAddSheet {
            showAddSheet = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: go)
        } else {
            go()
        }
    }

    var body: some View {
        core
        // Green for Free, gold for Royal, read by Home and the tab bar
        // (BrandTint, DiPo/HomeDesign.swift; ADR-008).
        .environment(\.brandTint, BrandTint(isRoyal: premium.plan == .royal))
        .sheet(isPresented: $showAddSheet) {
            AddTransactionSheet(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        // Royal paywall — driven by the widget's Smart Insights teaser
        // deep-link. Detents/styling kept consistent with the in-app
        // paywall presentation in ProfileView so users get a familiar
        // sheet regardless of entry point.
        .sheet(isPresented: $showPaywall) {
            PaywallView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showSupport) {
            ContactAdminSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenSupport)) { _ in
            // Only logged-in users can use support; if logged out, ignore
            // (the notification shouldn't exist for them anyway).
            guard UserSession.shared.isLoggedIn else { return }
            if showAddSheet { showAddSheet = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showSupport = true
            }
        }
        .fullScreenCover(isPresented: $showVoiceEntry) {
            VoiceCaptureView { text in
                spokenEntry = SpokenEntry(text: text)
            }
            .preferredColorScheme(appColorScheme())
        }
        // Ask DiPo opens only once there is something to send, so the gesture
        // never lands the user in a chat they then have to talk into.
        .sheet(item: $spokenEntry) { entry in
            AIChatView(initialMessage: entry.text)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        // Cold launch from the voice shortcut: the intent fires before any
        // view exists, so the notification lands with nobody listening. The
        // flag it also set is picked up here instead.
        .task {
            if QuickVoiceRoute.shared.consume() {
                try? await Task.sleep(for: .milliseconds(400))
                showVoiceEntry = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenVoiceEntry)) { _ in
            _ = QuickVoiceRoute.shared.consume()
            // Same guard the paywall uses: iOS silently drops a sheet presented
            // on top of another one, so close first and let the animation finish.
            if showAddSheet { showAddSheet = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showVoiceEntry = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenSmartBudget)) { _ in
            route { vm.open(PlanRoute.budget) }
        }
        // Wallet now opens from its row in Profile (ChatGPT's final transaction
        // design moved it off the + sheet). The route is the existing one.
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenWallet)) { _ in
            route { vm.openWallet() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenDebt)) { _ in
            route { vm.open(PlanRoute.obligations) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenSavingsGoals)) { _ in
            route { vm.open(PlanRoute.goals) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenMonthlyRecap)) { _ in
            _ = MonthlyRecapRoute.shared.consume()
            route { showMonthlyRecap = true }
        }
        // Cold launch from the reminder: the tap was reported before anything
        // here was listening, so the flag it left is picked up instead.
        .task {
            if MonthlyRecapRoute.shared.consume() {
                try? await Task.sleep(for: .milliseconds(400))
                showMonthlyRecap = true
            }
        }
        .sheet(isPresented: $showMonthlyRecap) {
            MonthlyRecapView(cards: vm.cards)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenPaywall)) { _ in
            // If the AddTransaction sheet happens to be open (rare — would
            // need user to already have tapped quick-add then immediately
            // pulled down notification center), close it first so the
            // paywall doesn't try to present on top of another sheet
            // (iOS refuses and silently drops the second presentation).
            if showAddSheet { showAddSheet = false }
            // Small delay lets the close animation finish before we open
            // the paywall — without it iOS skips the second sheet entirely.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showPaywall = true
            }
        }
        // Empty-state CTAs in HomeView / StatisticsView post this notification
        // when the user taps "Add Transaction". MainTabView owns the sheet
        // binding, so we bridge via NotificationCenter rather than threading
        // a binding through every view.
        .onReceive(NotificationCenter.default.publisher(for: .requestOpenAddTransaction)) { _ in
            // The one way in to the add form: Home's "Add", the empty-state
            // CTA on Stats, a mission. With zero cards the sheet would open
            // in its disabled state with no clear next step; the no-card
            // banner routes them to add a card first instead.
            guard !vm.cards.isEmpty else {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    showNoCardBanner = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    withAnimation { showNoCardBanner = false }
                }
                return
            }
            // Switch to Home's root so the user actually sees the new tx land —
            // popping Profile if it happened to be pushed on the Home stack.
            vm.homePath.removeAll()
            vm.activeTab = .home
            showAddSheet = true
        }
    }
}

// MARK: - Custom Tab Bar

/// ChatGPT's four tabs (ADR-014), the open one in the plan's colour with
/// nothing behind it (Fahmi took the glow out, ADR-023), on a bar docked to
/// the bottom edge: Fahmi wanted no gap under it, where the floating bar let
/// the page show through (ADR-016).
/// The + stays in the middle, where everyone who used DiPo before knows it
/// (ADR-017).
struct CustomTabBar: View {
    @Bindable var vm: AppViewModel
    var namespace: Namespace.ID
    var onAdd: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// The strip under the bar for the home indicator: 34 pt on a phone
    /// without a Home button, 0 on one with.
    @State private var bottomInset: CGFloat = 0

    /// How far the tabs sit down into that strip. Laid out wholly above it,
    /// the bar stood 94 pt tall and read as too high (Fahmi, after build
    /// 198). Sunk 14 pt, the labels still clear the home indicator by about
    /// 17 pt. A phone with a Home button has no strip, and nothing moves.
    static func sink(bottomInset: CGFloat) -> CGFloat {
        max(0, min(bottomInset - 20, 14))
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                tabButton(tab)
                if tab == .stats { TabAddButton(action: onAdd) }
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .padding(.bottom, -Self.sink(bottomInset: bottomInset))
        .background {
            ground
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(AppTheme.textPrimary.opacity(scheme == .dark ? 0.08 : 0.06))
                        .frame(height: 0.5)
                }
                .ignoresSafeArea(edges: .bottom)
                // Read where the ground runs past the safe area: the bar
                // itself sits inside it, so its own inset is always 0.
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: {
                    bottomInset = $0
                }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: vm.activeTab)
    }

    /// PROTOTYPE, not approved (Fahmi, 2026-12-31: "condong ke A namun lebih
    /// bening dan juga menempel"; 2027-01-01: "untuk liquid glass coba
    /// lanjutkan"). Glass as column four of the comparison he saw: the mid
    /// surface at 55% over a blur, still docked to the edge (ADR-016). With
    /// Reduce Transparency on, the solid card it was. How the labels stay
    /// readable on clearer glass is ChatGPT's to draw; they are unchanged.
    @ViewBuilder private var ground: some View {
        if reduceTransparency {
            AppTheme.cardDark
        } else {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(AppTheme.cardMid.opacity(0.55))
        }
    }

    private func tabButton(_ tab: AppTab) -> some View {
        Button { vm.selectTab(tab) } label: {
            TabItemLabel(tab: tab, isActive: vm.activeTab == tab, namespace: namespace)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The tab bar stood on the leading edge, for a wide panel (see
/// `MainTabView.usesRail`): the same tabs in the same order, the + in the
/// middle.
struct TabRail: View {
    @Bindable var vm: AppViewModel
    var namespace: Namespace.ID
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button { vm.selectTab(tab) } label: {
                    TabItemLabel(tab: tab, isActive: vm.activeTab == tab, namespace: namespace)
                        .frame(width: 64, height: 60)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if tab == .stats { TabAddButton(action: onAdd) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .frame(width: 76)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .fill(AppTheme.cardDark)
                .shadow(color: .black.opacity(0.3), radius: 20, x: 4)
        }
    }
}

/// The + in the middle of the bar and the rail (ADR-017): the add form, in
/// a square of the plan's metal, the splash logo's gold for Royal and its
/// mint-to-green for Free (ADR-019). The bar's one filled thing, so it reads
/// as the action. The metal is light at its top on both plans, so the plus
/// is the dark ink on both: white on Free's mint would barely show.
struct TabAddButton: View {
    let action: () -> Void
    @Environment(\.brandTint) private var brand

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(AppTheme.onRoyalFill)
                .frame(width: 48, height: 48)
                // PROTOTYPE: round, as in A (ADR-017 has it square).
                .background(LinearGradient(colors: brand.metal, startPoint: .top, endPoint: .bottom),
                            in: Circle())
                .shadow(color: (brand.metal.last ?? brand.mark).opacity(0.45), radius: 8, y: 2)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(loc("a11y.add_transaction"))
    }
}

/// A tab's icon and name, marked when it is the open tab. Shared by the bar
/// and the rail so the two can't drift apart.
private struct TabItemLabel: View {
    let tab: AppTab
    let isActive: Bool
    var namespace: Namespace.ID
    @Environment(\.brandTint) private var brand

    var body: some View {
        VStack(spacing: 4) {
            // No tile behind the open tab: its icon fills in and takes the
            // plan's colour, as drawn.
            ZStack {
                Image(systemName: isActive ? tab.icon : tab.outlineIcon)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(isActive ? brand.mark : AppTheme.textSecondary)
                    // A single bounce marks the tab you just picked.
                    .symbolEffect(.bounce, options: .nonRepeating, value: isActive)
                    .scaleEffect(isActive ? 1.05 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isActive)
            }
            Text(tab.label)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                // Royal's gold label takes the darker text gold in light mode.
                .foregroundStyle(isActive ? (brand.isRoyal ? brand.ink : AppTheme.accent) : AppTheme.textSecondary)
        }
    }
}
