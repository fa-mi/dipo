import SwiftUI
import RevenueCat
import SwiftData
import UserNotifications
import WidgetKit

// MARK: - Widget Data Bridge
//
// The iOS Home Screen widget (`DiPoMonthlyExpensesWidget`) runs in a
// separate process and can't read SwiftData directly. We mirror the few
// numbers it needs (this month's expenses + income, currency, pretty month
// label) into an App Group-shared `UserDefaults`, then poke `WidgetKit`
// so the widget redraws.
//
// Triggers are intentionally conservative — refresh on app launch, on
// foreground, and on `liveCards` / `liveTxs` count changes (see below).
// Over-refreshing burns the iOS widget budget without user benefit.
//
// The matching keys + App Group ID live in `DiPoWidgetSharedKeys.swift`
// inside the widget target. Changing one without the other silently
// breaks the bridge.

@MainActor
enum WidgetDataSync {
    /// Must match the App Group enabled on BOTH the app target and the
    /// widget target.
    static let appGroupID = "group.com.fahmiaquinas.DiPo"

    enum Key {
        // Always-on numbers (free + Royal users alike).
        static let monthlyExpenses          = "widget.monthlyExpenses"
        static let monthlyExpensesFormatted = "widget.monthlyExpensesFormatted"
        static let monthlyIncome            = "widget.monthlyIncome"
        static let monthlyIncomeFormatted   = "widget.monthlyIncomeFormatted"
        static let currency                 = "widget.currency"
        static let monthLabel               = "widget.monthLabel"
        static let lastUpdated              = "widget.lastUpdated"

        // Royal-only insights. Written for everyone but read only when
        // `isRoyal` is true — keeps the bridge simple while letting us
        // unlock UI in the widget without another refresh hop.
        static let isRoyal                  = "widget.isRoyal"
        static let topCategoryLabel         = "widget.topCategoryLabel"
        static let topCategoryFormatted     = "widget.topCategoryFormatted"
        static let topCategoryPercent       = "widget.topCategoryPercent"
        static let weeklyAvgFormatted       = "widget.weeklyAvgFormatted"

        // Localized labels — written by the app so the widget doesn't need
        // its own LanguageManager. Mirrors current `LanguageManager.shared`
        // language; updated on every `refresh`.
        static let labelExpenses            = "widget.label.expenses"
        static let labelIncome              = "widget.label.income"
        static let labelQuickAdd            = "widget.label.quickAdd"
        static let labelTopCategory         = "widget.label.topCategory"
        static let labelWeeklyAvg           = "widget.label.weeklyAvg"
        static let labelInsights            = "widget.label.insights"
        static let labelUpgrade             = "widget.label.upgrade"
        static let labelLeft                = "widget.label.left"
        static let labelOver                = "widget.label.over"
        /// What is left of income, or how far past it — unsigned; the label says which.
        static let leftFormatted            = "widget.leftFormatted"
    }

    /// Returns nil if the App Group capability isn't enabled yet — fail
    /// silent rather than crash, since the host app should still work
    /// without the widget bridge.
    static var shared: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    /// Recompute monthly totals from SwiftData, write pre-formatted strings
    /// to the shared store, and tell WidgetKit to redraw.
    /// Push just the entitlement flag and reload. Used when the subscription
    /// changes: the numbers are unchanged, only who may read them.
    static func setRoyalFlag(_ isRoyal: Bool) {
        guard let store = UserDefaults(suiteName: appGroupID) else { return }
        store.set(isRoyal, forKey: Key.isRoyal)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Erase everything the Home Screen widget shows.
    ///
    /// This bridge only ever WROTE. It lives in the App Group container, which
    /// is a different store from `UserDefaults.standard`, so none of the three
    /// wipe paths touched it — they cleared SwiftData and the standard defaults
    /// and left the widget holding the previous state. Consequences, in order
    /// of severity:
    ///   • A different account signing in on this device saw the PREVIOUS
    ///     user's monthly spending, top category and weekly average on the
    ///     Home Screen until the app next refreshed.
    ///   • After sign-out the cached `isRoyal` flag stayed true, so Royal-only
    ///     insights kept rendering on a surface with no paywall in front of it.
    ///   • "Reset All Data" and account deletion both left the old figures up.
    ///
    /// Removing the keys (rather than zeroing them) makes the widget fall back
    /// to its neutral placeholder, which is the honest state for "no data".
    static func clear() {
        guard let store = UserDefaults(suiteName: appGroupID) else { return }
        let keys = [
            Key.monthlyExpenses, Key.monthlyExpensesFormatted,
            Key.monthlyIncome, Key.monthlyIncomeFormatted,
            Key.currency, Key.monthLabel, Key.lastUpdated,
            Key.isRoyal, Key.topCategoryLabel, Key.topCategoryFormatted,
            Key.topCategoryPercent, Key.weeklyAvgFormatted,
            Key.labelExpenses, Key.labelIncome, Key.labelQuickAdd,
            Key.labelTopCategory, Key.labelWeeklyAvg,
            Key.labelInsights, Key.labelUpgrade,
            Key.labelLeft, Key.labelOver, Key.leftFormatted,
            WidgetPeriodDetail.storeKey,
        ]
        for key in keys { store.removeObject(forKey: key) }
        WidgetCenter.shared.reloadAllTimelines()
        // And the watch forgets the figures it was sent.
        WatchBridge.shared.clear()
    }

    static func refresh(context: ModelContext) {
        guard let store = shared else { return }

        let cal = Calendar.current
        let now = Date()
        let schedules: [SalarySchedule] = (try? context.fetch(FetchDescriptor<SalarySchedule>())) ?? []
        let allCards: [BankCard] = (try? context.fetch(FetchDescriptor<BankCard>())) ?? []

        // The widget claimed below to mirror StatisticsView. It did not, on
        // three separate axes: every card instead of the main one, every salary
        // schedule instead of the ones paid into it, and the calendar month
        // instead of the pay cycle. On a payday of the 25th that is a different
        // window, a different denominator and a different set of transactions —
        // three ways for the lock screen to contradict the app behind it.
        let cycle: (start: Date, end: Date)? = MainCard.payDay(schedules).map {
            StatPeriod.cycle(payDay: $0, salaryDates: StatPeriod.salaryDates(on: MainCard.resolve(in: allCards)),
                             now: now)
        }
        let monthStart: Date = cycle?.start
            ?? cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let allTxs: [TxRecord] = (try? context.fetch(FetchDescriptor<TxRecord>())) ?? []
        // The pot's rows and what was bought on a credit card, as Home's period
        // card reads them (MainCard.budgetSpendingTransactions): card shopping
        // is spending. The pot alone left it out and "Left" read too high.
        let txs: [TxRecord] = MainCard.resolve(in: allCards) == nil
            ? allTxs : MainCard.budgetSpendingTransactions(in: allCards)

        let preferred = CurrencyManager.shared.preferredCurrency
        var expenses: Double = 0
        var income: Double   = 0
        // Salary income actually received this month — tracked so we can swap in
        // the STATED schedule below without double-counting a salary that has
        // already landed.
        var salaryIncome: Double = 0
        // Day-to-day (variable) spend only — excludes fixed monthly commitments
        // so the weekly average matches StatisticsView (a one-off rent/debt
        // shouldn't inflate a "per week" figure).
        var variableExpenses: Double = 0
        /// Day-to-day totals per date, for the same median the app reports.
        var variablePerDay: [Date: Double] = [:]
        // The SAME engine the app uses, over the same card's history. The widget
        // had its own hardcoded list of "fixed" categories and its own mean —
        // so once Statistics moved to a learned rhythm and a median, the lock
        // screen and the app were computing different weekly figures from the
        // same transactions, with the widget's the one nobody would think to
        // question.
        let rhythm = SpendingRhythm(history: txs) { t in
            CurrencyManager.shared.convert(
                t.amount, from: t.currency.isEmpty ? preferred : t.currency, to: preferred)
        }
        let fixedCats = StatisticsView.fixedMonthlyCats
        func isDayToDay(_ t: TxRecord) -> Bool {
            guard !fixedCats.contains(t.category) else { return false }
            let a = abs(CurrencyManager.shared.convert(
                t.amount, from: t.currency.isEmpty ? preferred : t.currency, to: preferred))
            return !rhythm.verdict(for: t, amount: a).isIrregular
        }
        // Per-category running totals for Royal users' "top spend" insight.
        var perCategory: [TxCategory: Double] = [:]

        // Subtype-aware, matching StatisticsView — which it now genuinely does,
        // over the same window and the same account.
        for tx in txs where tx.date >= monthStart && tx.date <= now {
            let txCurrency = tx.currency.isEmpty ? preferred : tx.currency
            let converted  = CurrencyManager.shared.convert(tx.amount, from: txCurrency, to: preferred)
            let isVariable = isDayToDay(tx)
            switch tx.txSubtype {
            case .transfer:
                continue
            case .refund:
                expenses -= abs(converted)
                perCategory[tx.category, default: 0] -= abs(converted)
                if isVariable { variableExpenses -= abs(converted) }
            case .normal:
                if converted < 0 {
                    expenses += abs(converted)
                    perCategory[tx.category, default: 0] += abs(converted)
                    if isVariable {
                        variableExpenses += abs(converted)
                        variablePerDay[cal.startOfDay(for: tx.date), default: 0] += abs(converted)
                    }
                } else {
                    income += converted
                    if tx.category == .salary { salaryIncome += converted }
                }
            }
        }
        if expenses < 0 { expenses = 0 }
        if variableExpenses < 0 { variableExpenses = 0 }

        // Match the app: income is your STATED monthly income (salary schedule)
        // when you have one, so the widget shows Rp 10.000.000 all month instead
        // of Rp 0 until payday. Non-salary income (bonus/freelance) logged this
        // month is added on top; the salary already received is swapped out for
        // the schedule so it isn't counted twice.
        let scheduled = MainCard.salaries(schedules)
            .reduce(0.0) { $0 + CurrencyManager.shared.convert($1.amount, from: $1.currency, to: preferred) }
        if scheduled > 0 {
            income = scheduled + max(income - salaryIncome, 0)
        }

        let expensesFormatted = CurrencyManager.shared.formatted(expenses, currency: preferred)
        let incomeFormatted   = CurrencyManager.shared.formatted(income,   currency: preferred)

        // The window the total covers, in the words Home uses for the same
        // figure. This printed the MONTH NAME of the window's start, so with a
        // payday on the 25th the widget said "August 2026" all through
        // September, over a total that was September's spending.
        let periodFmt = DateFormatter()
        periodFmt.locale = LanguageManager.shared.currentLocale
        let monthLabel: String
        if MainCard.payDay(schedules) != nil {
            periodFmt.setLocalizedDateFormatFromTemplate("d MMM")
            monthLabel = String(format: loc("home.since_payday"), periodFmt.string(from: monthStart))
        } else {
            periodFmt.setLocalizedDateFormatFromTemplate("MMMMyyyy")
            monthLabel = periodFmt.string(from: monthStart)
        }

        // ── Royal-only insights ────────────────────────────────────────
        // Top category by spend in the current month + its % share.
        // Plus a weekly average ("how much do I burn per week") which
        // mirrors `StatisticsView.weeklyAverage`. These are gated in the
        // widget UI by `isRoyal`, but we always compute + write them so
        // the moment a user upgrades, the widget unlocks on the next
        // refresh without needing schema changes here.
        // `canAccess` rather than a bare plan check — it also requires a signed-in
        // session, so a signed-out device can't keep serving Royal insights on
        // the Home Screen where there's no paywall to stop it.
        let isRoyal = PremiumManager.shared.canAccess(.smartBudget)
        let topEntry = perCategory.filter { $0.value > 0 }.max { $0.value < $1.value }
        let topCategoryLabel     = topEntry?.key.displayLabel ?? ""
        let topCategoryFormatted = topEntry.map {
            CurrencyManager.shared.formatted($0.value, currency: preferred)
        } ?? ""
        let topCategoryPercent: Int = {
            guard let top = topEntry?.value, expenses > 0 else { return 0 }
            return Int((top / expenses * 100).rounded())
        }()

        // Weekly avg = VARIABLE (day-to-day) spend ÷ weeks elapsed this month.
        // Excludes fixed monthly commitments (bills/investment/debt/commitment)
        // to match StatisticsView. Floor at 1.0 week: early in the month
        // `daysElapsed` is tiny and a 0.1 floor made this explode ×10 (day 1 →
        // ÷ 0.1). The widget has no room for the "partial period" caveat, so we
        // treat the first week as one whole week — never over-projecting.
        // Median of the daily totals × 7, not the sum over weeks. A mean is
        // dragged by one expensive day; on real data it read more than double a
        // typical day. `weeks` stays used by nothing else here.
        let dailyTotals = variablePerDay.values.sorted()
        let typicalDaily: Double = {
            guard !dailyTotals.isEmpty else { return 0 }
            let m = dailyTotals.count / 2
            return dailyTotals.count % 2 == 0
                ? (dailyTotals[m - 1] + dailyTotals[m]) / 2
                : dailyTotals[m]
        }()
        let weeklyAvg   = typicalDaily * 7
        let weeklyAvgFormatted = CurrencyManager.shared.formatted(weeklyAvg, currency: preferred)

        // ── Localized labels ───────────────────────────────────────────
        // The widget can't import LanguageManager (separate process), so
        // we pre-resolve all UI strings here. They get updated on every
        // refresh which means switching language in-app propagates to the
        // widget the next time `refresh` runs (foreground / launch / tx
        // change). Worst case: 1-hour fallback timer eventually picks it up.
        let labelExpenses    = loc("widget.label.expenses")
        let labelIncome      = loc("widget.label.income")
        let labelQuickAdd    = loc("widget.label.quickAdd")
        let labelTopCategory = loc("widget.label.topCategory")
        let labelWeeklyAvg   = loc("widget.label.weeklyAvg")
        let labelInsights    = loc("widget.label.insights")
        let labelUpgrade     = loc("widget.label.upgrade")

        // ── Write everything ───────────────────────────────────────────
        store.set(expenses,             forKey: Key.monthlyExpenses)
        store.set(expensesFormatted,    forKey: Key.monthlyExpensesFormatted)
        store.set(income,               forKey: Key.monthlyIncome)
        store.set(incomeFormatted,      forKey: Key.monthlyIncomeFormatted)
        store.set(preferred,            forKey: Key.currency)
        store.set(monthLabel,           forKey: Key.monthLabel)
        store.set(now,                  forKey: Key.lastUpdated)

        store.set(isRoyal,              forKey: Key.isRoyal)
        store.set(topCategoryLabel,     forKey: Key.topCategoryLabel)
        store.set(topCategoryFormatted, forKey: Key.topCategoryFormatted)
        store.set(topCategoryPercent,   forKey: Key.topCategoryPercent)
        store.set(weeklyAvgFormatted,   forKey: Key.weeklyAvgFormatted)

        store.set(labelExpenses,    forKey: Key.labelExpenses)
        store.set(labelIncome,      forKey: Key.labelIncome)
        store.set(labelQuickAdd,    forKey: Key.labelQuickAdd)
        store.set(labelTopCategory, forKey: Key.labelTopCategory)
        store.set(labelWeeklyAvg,   forKey: Key.labelWeeklyAvg)
        store.set(labelInsights,    forKey: Key.labelInsights)
        store.set(labelUpgrade,     forKey: Key.labelUpgrade)
        store.set(loc("stats.left"), forKey: Key.labelLeft)
        store.set(loc("stats.over"), forKey: Key.labelOver)
        store.set(CurrencyManager.shared.formatted(abs(income - expenses), currency: preferred),
                  forKey: Key.leftFormatted)

        // ── The large widget's period (DiPo/WidgetPeriodDetail.swift) ──
        let convert: (TxRecord) -> Double = {
            CurrencyManager.shared.convert($0.amount, from: $0.currency.isEmpty ? preferred : $0.currency,
                                           to: preferred)
        }
        let periodEnd = cycle?.end
            ?? cal.date(byAdding: .month, value: 1, to: monthStart) ?? now
        let plans: [RecurringExpense] = (try? context.fetch(FetchDescriptor<RecurringExpense>())) ?? []
        let bills = ScheduledBills.upcoming(plans: plans, cards: allCards,
                                            cardIDs: MainCard.budgetSpendingCardIDs(in: allCards),
                                            periodStart: monthStart, periodEnd: periodEnd,
                                            currency: preferred, now: now)
        let detail = WidgetPeriodDetail.make(
            spending: txs.filter { $0.date >= monthStart && $0.date <= now }, income: income,
            period: (monthStart, periodEnd), now: now,
            daysToPayday: cycle.map { StatPeriod.daysLeft(in: $0, now: now) },
            bills: bills, currency: preferred, convert: convert)
        if let data = try? JSONEncoder().encode(detail) {
            store.set(data, forKey: WidgetPeriodDetail.storeKey)
        }

        // The same period for the Apple Watch (DiPo/WatchSnapshot.swift),
        // with the card a watch entry is saved to.
        WatchBridge.shared.send(WatchSnapshot.make(
            detail: detail, income: income, expenses: expenses,
            daysToPayday: cycle.map { StatPeriod.daysLeft(in: $0, now: now) },
            currency: preferred, main: DiPoIntentSupport.mainCard(in: allCards), cards: allCards,
            history: txs, now: now))

        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - Root View
// @Query here means ANY change to BankCard in SwiftData
// instantly propagates to appVM.cards across the whole app.

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase)   private var scenePhase

    // This @Query is the live observer — SwiftData notifies it
    // the moment any card is inserted, updated, or deleted
    /// Cash accounts only. Credit cards are liabilities — they belong in Debts
    /// & Credits where the limit, instalments and bill live together, not in a
    /// carousel next to money you actually have. Showing them side by side made
    /// "balance" mean two opposite things one swipe apart.
    @Query(filter: #Predicate<BankCard> { !$0.isCreditCard },
           sort: \BankCard.sortOrder) private var liveCards: [BankCard]

    // Watching transactions directly (not just cards) is what lets the
    // widget bridge refresh when a tx is added/edited/deleted — `liveCards`
    // doesn't fire on relationship-only changes, so we'd otherwise miss
    // those events. We only need the count for change detection, not the
    // rows themselves, so the read cost is trivial.
    @Query private var liveTxs: [TxRecord]
    /// Salary schedules decide the window the widget totals (the pay cycle).
    @Query private var liveSalaries: [SalarySchedule]

    /// Everything about the schedules that moves the widget's window or its
    /// income: a change to any of it re-renders the Home Screen widget.
    private var salarySignature: String {
        liveSalaries.map {
            "\($0.id)|\($0.dayOfMonth)|\($0.amount)|\($0.currency)|\($0.isActive)|\($0.isPinned)|\($0.cardID?.uuidString ?? "")"
        }.joined(separator: ",")
    }

    @State private var appVM  = AppViewModel()
    @State private var authVM = AuthViewModel()
    /// Launch work runs once per process. RootView can be rebuilt (a new scene,
    /// a state restoration), and none of it is safe twice: RevenueCat asserts on
    /// a second configure, and the expiry check fires a push every time.
    private static var didLaunch = false
    /// Observe the support service so the maintenance gate flips live when the
    /// admin toggles it.
    @State private var support = FirebaseSupportService.shared
    /// The admin's maintenance page, while the app is closed for it.
    private var maintenance: MaintenanceNotice? {
        support.isUnderMaintenance
            ? MaintenanceNotice(title: support.maintenanceTitle, message: support.maintenanceMessage)
            : nil
    }
    private func updateCover(sceneActive: Bool) {
        CoverWindow.shared.update(authVM: authVM, sceneActive: sceneActive, maintenance: maintenance)
    }
    /// Set when this launch had to set an unopenable store aside and start
    /// empty (DiPo/StoreRecovery.swift). Shown once the user is past the lock,
    /// so they learn it before they start re-entering data.
    @State private var storeNotice = StoreRecovery.pendingNotice

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()

            // Keyed on the language so every string redraws the moment it
            // changes — but only the screens are rebuilt. RootView, its view
            // models (the open tab, pushed screens) and its launch work stay.
            Group {
            switch authVM.authState {
            case .splash:
                SplashView().transition(.opacity)
            case .setup:
                SetupView(authVM: authVM)
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .opacity))
            case .biometric, .authenticated:
                // Keep MainTabView MOUNTED across the biometric re-lock that
                // fires on every app-switch. Previously `.biometric` and
                // `.authenticated` were separate cases, so re-locking destroyed
                // MainTabView and recreated it on unlock, wiping the user's
                // place (active tab reset to Home, open sheets/pushed screens
                // dismissed). The lock, and the app-switcher cover, stand in a
                // window of their own above this one (DiPo/CoverWindow.swift),
                // so they cover open sheets too.
                MainTabView(vm: appVM, authVM: authVM)
                    .transition(.opacity)
            }
            }
            .id(LanguageManager.shared.renderID)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: authVM.authState)
        .overlay { NoInternetOverlay() }      // small "offline" pill; the app stays usable
        .overlay(alignment: .top) { ReconnectedToast() }  // brief "Back online" toast
        // The admin's maintenance page, which closes the whole app when
        // `app_config/maintenance.enabled` is on, stands in the cover window
        // (DiPo/CoverWindow.swift). As an overlay here it sat under any open
        // sheet, which stayed usable on top of it.
        .alert(loc("store_recovery.title"), isPresented: Binding(
            get: { storeNotice != nil && authVM.authState == .authenticated },
            set: { shown in
                if !shown {
                    StoreRecovery.acknowledge()
                    storeNotice = nil
                }
            }
        )) {
            Button(loc("store_recovery.ok"), role: .cancel) {}
        } message: {
            Text(loc("store_recovery.body"))
        }

        // KEY: whenever SwiftData adds/removes/edits any BankCard,
        // liveCards updates automatically → sync straight into appVM
        .onChange(of: liveCards) { _, newCards in
            appVM.cards = newCards
            if appVM.selectedCardIndex >= newCards.count {
                appVM.selectedCardIndex = max(0, newCards.count - 1)
            }
            // Re-check expiry whenever cards are added/edited/deleted
            Task { @MainActor in
                NotificationManager.scheduleCardExpiryReminders(for: newCards)
            }
            // Card changes can affect widget totals (e.g. card deletion
            // cascades to its transactions). Refresh the bridge here too.
            WidgetDataSync.refresh(context: context)
        }
        // Refresh widget whenever a tx is added/edited/deleted. We key on
        // `count` so we don't churn on every field edit — the widget only
        // cares about totals, not individual row mutations.
        // The widget's labels are written by the app, so a language switch has
        // to rewrite them — otherwise the Home Screen kept the old language
        // until something else happened to refresh it.
        .onChange(of: LanguageManager.shared.current) { _, _ in
            WidgetDataSync.refresh(context: context)
        }
        // The window and the account the widget reads: pay cycle and main card.
        .onChange(of: salarySignature) { _, _ in
            WidgetDataSync.refresh(context: context)
        }
        .onChange(of: SmartBudgetManager.shared.budgetCardID) { _, _ in
            WidgetDataSync.refresh(context: context)
        }
        .onChange(of: liveTxs.count) { _, _ in
            WidgetDataSync.refresh(context: context)
            // A new/removed transaction shifts the weekly/monthly totals
            // and resets the inactivity clock — reschedule smart reminders.
            NotificationScheduler.refresh(context: context)
        }

        // ✅ Restart the Firestore replies listener whenever userID changes.
        // onAppear only fires once — if the user is a guest on first launch and
        // logs in later, the listener would never start without this reactive hook.
        .onChange(of: UserSession.shared.userID) { _, newID in
            if let newID {
                // Privacy guard: if a DIFFERENT user just signed in on this
                // device, wipe the previous user's local SwiftData + caches
                // BEFORE any UI binds to the data. Same user re-signing-in
                // doesn't trigger a wipe (UserSwitchDetector compares IDs).
                // This must come before the notification listener below so the
                // notifications queue is also cleared.
                UserSwitchDetector.handleSignIn(userID: newID, context: context)
                // Tag crash reports with the signed-in user for correlation.
                CrashReporter.setUser(newID)
                // Admin broadcast + ticket-reply listener — replays anything
                // the admin sent (including support replies, which the admin
                // panel writes to user_notifications) straight into the bell.
                // NOTE: we intentionally no longer run a separate
                // `startListeningForReplies()` here. That older path posted its
                // OWN local push + bell entry for ticket replies, which — now
                // that the admin panel also fires an FCM push and writes a
                // user_notifications doc — produced TWO banners and TWO bell
                // rows per reply. The single dual-channel path below (FCM
                // banner + this Firestore-backed bell) is the source of truth.
                // Online only: never from a test run (DiPo/RunContext.swift).
                if RunContext.isOnline {
                    FirebaseSupportService.shared.startListeningForAdminNotifications()
                    // Register this device's push token under the freshly
                    // signed-in user so the admin panel can target them, once
                    // the email they typed before has been brought back.
                    Task {
                        await UserSession.shared.restoreEmail()
                        await FirebaseSupportService.shared.registerCurrentDeviceToken()
                    }
                }
            } else {
                FirebaseSupportService.shared.stopListening()
                CrashReporter.setUser(nil)
            }
        }

        // The lock, the app-switcher cover and the maintenance page
        // (DiPo/CoverWindow.swift).
        .onChange(of: authVM.authState) { _, _ in
            updateCover(sceneActive: scenePhase == .active)
        }
        .onChange(of: maintenance) { _, _ in
            updateCover(sceneActive: scenePhase == .active)
        }
        .onChange(of: scenePhase) { _, newPhase in
            authVM.handleScenePhase(newPhase)
            // After the line above, which locks on the way back in.
            updateCover(sceneActive: newPhase == .active)
            // Leaving the app is when the Home Screen is about to be seen, and
            // it catches every edit the count-based trigger misses (an amount
            // or a category changed, a transaction moved to another day).
            if newPhase == .background {
                WidgetDataSync.refresh(context: context)
                // At most once a day; see DiPo/AutoBackup.swift.
                AutoBackup.runIfDue(context: context)
                // Queue the next background check of the reminders (budget
                // overspend and the like). Leaving the app is the one moment a
                // request is sure to be pending: iOS drops them on force-quit
                // and after each run. This used to sit in AppDelegate's
                // applicationDidEnterBackground, which a scene-based app never
                // receives, so no check was ever queued.
                BackgroundRefresh.schedule()
            }
            if newPhase == .active {
                appVM.cards = liveCards
                SalaryCreditEngine.processIfNeeded(context: context)
                RecurringExpenseEngine.processIfNeeded(context: context)
                // Re-check entitlement every time app comes to foreground.
                // This catches Royal activation after the deferred billing date
                // without needing a backend webhook or push notification.
                PremiumManager.shared.checkActiveSubscription()
                // A plan that became known while the app was away changes the
                // Home Screen icon now: iOS only allows it while active.
                AppIconSwitcher.applyPending()
                // Reconcile the app-icon badge with real unread count — clears
                // the stuck "1" badge that local pushes left behind.
                NotificationManager.shared.syncAppBadge()
                // Foregrounding is a cheap opportunity to recompute widget
                // totals — handles month rollover, FX rate refresh, and any
                // background-modified data we missed.
                WidgetDataSync.refresh(context: context)
                // Re-bake the smart reminders with fresh numbers too. Their
                // one-shot notifications carry live figures, so the more
                // recently they're rescheduled, the more accurate the recap.
                NotificationScheduler.refresh(context: context)
            }
        }

        .onAppear {
            appVM.cards = liveCards
            guard !Self.didLaunch else { return }
            Self.didLaunch = true
            StoreRecovery.reportIfNeeded()
            // Cards saved by an older build still hold their middle digits.
            // Idempotent, so it costs nothing once there is nothing to trim.
            CardNumber.trimStoredCards(context: context)
            UserSession.shared.checkAppleCredentialState { _ in }
            // Same rationale for the name: Apple only hands it over on the first
            // authorization, so recover it from the Firebase user when missing.
            UserSession.shared.backfillNameFromFirebaseIfNeeded()
            authVM.bootstrap()
            HapticManager.shared.prepare()
            // The lines marked "online" below talk to Firebase, RevenueCat or
            // another service, and are skipped when XCTest launched the app
            // (DiPo/RunContext.swift). Everything else runs either way.
            let online = RunContext.isOnline
            if online { CurrencyManager.shared.fetchRate() }
            SalaryCreditEngine.processIfNeeded(context: context)
            RecurringExpenseEngine.processIfNeeded(context: context)
            // Seed the daily-rollup cache (see RollupEngine). Loads the persisted
            // buckets when they still match the ledger, else recomputes — so a
            // normal launch pays nothing and a diverged one self-heals. Runs
            // after the credit/recurring engines above, which may post new
            // transactions this launch.
            RollupStore.shared.loadOrRebuild(context: context)
            // First write of widget data so the Home Screen shows real
            // numbers instead of the gallery placeholder on first launch.
            WidgetDataSync.refresh(context: context)
            // Schedule the smart reminders (weekly recap, monthly summary,
            // inactivity nudge, overspend alert) on launch too.
            NotificationScheduler.refresh(context: context)
            // First-launch stamp anchors the "you have never backed up" nudge
            // so it lands a week after install rather than sliding forward on
            // every app open.
            if UserDefaults.standard.object(forKey: "dipo_first_launch_date") == nil {
                UserDefaults.standard.set(Date(), forKey: "dipo_first_launch_date")
            }
            NotificationManager.scheduleBackupReminder()
            // Check card expiry on every launch
            NotificationManager.scheduleCardExpiryReminders(for: liveCards)
            // Single, authoritative RevenueCat configure — must stay here (post-SwiftUI init).
            // Never call Purchases.configure() a second time anywhere else in the app.
            // Previously a duplicate call existed in App.init() with a test key, which caused
            // an EXC_BREAKPOINT crash (SDK assertionFailure) within ~3 ms of launch.
            // Online: under tests RevenueCat stays unconfigured, and every
            // Purchases call in PremiumManager and CreditPacks checks first.
            if online {
                let rcKey = Bundle.main.object(forInfoDictionaryKey: "REVENUECAT_API_KEY") as? String ?? ""
                Purchases.configure(withAPIKey: rcKey)
                PremiumManager.shared.checkActiveSubscription()
            }
            // Clear any stuck app-icon badge left by a prior local push.
            NotificationManager.shared.syncAppBadge()
            // Tag crash reports with the current user (covers returning users
            // restored from Keychain, where the userID onChange doesn't fire).
            CrashReporter.setUser(UserSession.shared.userID)
            // Listen for an admin-triggered maintenance window (real-time).
            if online {
                FirebaseSupportService.shared.startListeningForMaintenance()
                ScreenAnalytics.shared.startListening()
            }
            // Admin broadcast + ticket-reply listener — on launch its initial
            // snapshot replays any admin notification (broadcasts AND support
            // replies) written to user_notifications while the app was closed,
            // guaranteeing it lands in the in-app bell. The matching FCM push
            // (sent by the admin panel) handles the lock-screen banner. See the
            // userID `.onChange` above for why the older startListeningForReplies
            // path was removed (it double-fired notifications).
            if online { FirebaseSupportService.shared.startListeningForAdminNotifications() }
            // Register this device's push token on every launch too — the
            // userID `.onChange` above does NOT fire for users restored
            // from Keychain at startup, so returning users would otherwise
            // never get into `device_tokens` and admin push couldn't reach
            // them. The email the user typed in Profile is restored from the
            // server first (UserSession.restoreEmail), so the token's doc
            // carries it rather than Apple's relay address.
            if online {
                Task {
                    await UserSession.shared.restoreEmail()
                    await FirebaseSupportService.shared.registerCurrentDeviceToken()
                }
                // ✅ Pre-fetch Indonesian public holidays for this year + next year
                // from api-harilibur.vercel.app (free, no auth). Cached for offline use.
                IndonesianHolidayService.shared.prefetch()
                // ✅ Register for remote (APNs/FCM) push notifications.
                // This is what allows notifications even when the app is fully closed.
                NotificationManager.registerForRemotePushNotifications()
            }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                // Arm the evening check-in as soon as there is permission. The
                // Home card corrects today's as soon as it renders, which is
                // immediately — this only has to cover the first launch.
                guard granted else { return }
                Task { @MainActor in
                    NotificationManager.refreshCheckInReminders(accountedToday: false)
                }
            }
        }
    }
}

// MARK: - Maintenance View (full-screen admin-triggered block)
//
// Shown in the cover window (DiPo/CoverWindow.swift), above every sheet, whenever
// `app_config/maintenance.enabled` is true. Opaque
// and non-dismissable by design — the app is intentionally unusable until the
// admin turns maintenance off (the Firestore listener flips it back live, so
// the user doesn't even need to relaunch). Falls back to sensible localized
// copy when the admin doesn't provide a custom title/message.
struct MaintenanceView: View {
    let title: String
    let message: String

    private var resolvedTitle: String {
        title.isEmpty ? loc("maintenance.title") : title
    }
    private var resolvedMessage: String {
        message.isEmpty ? loc("maintenance.message") : message
    }

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            RadialGradient(colors: [AppTheme.orange.opacity(0.10), .clear],
                           center: .init(x: 0.5, y: 0.36), startRadius: 0, endRadius: 320)
                .ignoresSafeArea()

            VStack(spacing: 26) {
                Spacer()
                ZStack {
                    ForEach(0..<3) { i in
                        Circle()
                            .stroke(AppTheme.orange.opacity(0.08 - Double(i) * 0.02), lineWidth: 1)
                            .frame(width: CGFloat(120 + i * 44), height: CGFloat(120 + i * 44))
                    }
                    Circle().fill(AppTheme.orange.opacity(0.12)).frame(width: 104, height: 104)
                    Image(systemName: "wrench.and.screwdriver.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(AppTheme.orange)
                }

                VStack(spacing: 12) {
                    Text(resolvedTitle)
                        .font(.system(.title2, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(resolvedMessage)
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .padding(.horizontal, 36)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(.caption2)).imageScale(.small)
                    Text(loc("maintenance.footer")).font(.system(.caption))
                }
                .foregroundStyle(AppTheme.textSecondary.opacity(0.7))
                .padding(.bottom, 40)
            }
        }
    }
}
