import SwiftUI
import SwiftData

// MARK: - Statistics View

struct StatisticsView: View {
    @Bindable var appVM: AppViewModel

    /// Written out rather than synthesized: the stored properties are no longer
    /// private (the extensions in DiPo/StatisticsView+*.swift need them), and
    /// a synthesized memberwise init would change shape with them. This keeps
    /// `StatisticsView(appVM:)` to the one argument.
    init(appVM: AppViewModel) {
        _appVM = Bindable(wrappedValue: appVM)
    }
    @Query var cardBudgetConfigs: [CardBudgetConfig]
    @Query(sort: \SalarySchedule.createdAt) var salarySchedules: [SalarySchedule]
    @Query var recurringPlans: [RecurringExpense]
    @Query var savingsGoals: [SavingsGoal]
    /// The days the user answered as spend-free. Without them a week's quiet
    /// days cannot be told from its unrecorded ones.
    @Query var checkIns: [DayCheckIn]
    @State var selectedPeriod: StatPeriod = .thisMonth
    /// Held in @State so SwiftUI observes plan changes; reading
    /// `PremiumManager.shared` inline inside `body` registers no dependency,
    /// leaving a user who just upgraded stuck behind the blur until they
    /// navigate away and back.
    @State var premiumMgr = PremiumManager.shared
    /// Guards the one-time "default to pay cycle" so it can't override a manual
    /// period choice on later re-appears.
    @State var didDefaultPeriod = false
    // Memoized heavy derivations. `filteredTx` was recomputed by EVERY derived
    // property (income, expenses, weekly avg, categories, list) — the date
    // filter ran ~6× per render. `netWorthTrend` scans all tx across 6 buckets.
    // We now compute both once, only when inputs change (see recomputeStats).
    @State var cachedFilteredTx: [TxRecord] = []
    /// `cachedFilteredTx` less the credit-card purchases: the pot's own rows,
    /// which the cash book adds up to the balance.
    @State var cachedFilteredCashTx: [TxRecord] = []
    @State var cachedRhythm = SpendingRhythm(history: []) { _ in 0 }
    @State var cachedFigures = SpendingFigures()
    /// The period before the selected one, while the selected one is under a
    /// week old. See `computePriorPeriod`.
    @State var cachedPriorPeriod: PriorPeriod? = nil
    @State var cachedNetWorthTrend: [CycleTrendPoint] = []
    @State var customStart: Date = Calendar.current.safeDate(byAdding: .month, value: -1, to: Date())
    @State var customEnd: Date = Date()
    @State var showCustomPicker = false
    @State var selectedCardID: String? = nil // Kept only as a recompute trigger; the card itself comes from MainCard.
    /// Observed so switching the main card in the Wallet redraws this screen.
    @State var sb = SmartBudgetManager.shared
    /// Two on a wide panel — the main page then lays out in two columns.
    @Environment(\.pageColumns) var pageColumns
    /// Bumped when a row changes in place — an edit, a row made a loan.
    @State var ledger = LedgerRevision.shared
    @State var showExportSheet = false
    /// The card whose balance is being matched to the bank, from the cash
    /// book's negative-opening hint.
    @State var matchBalanceCard: BankCard? = nil
    /// Whether the cash book's "between your own accounts" line is open.
    @State var showOwnMoves = false
    /// Which day of the Weekly page is open, and which of its rows was tapped.
    @State var expandedDay: Date? = nil
    /// Category filter on the cycle page. Cleared whenever a different cycle opens.
    /// `others` is the tail below the top four, kept as its own case so the chips
    /// stay a single row and the totals still reconcile: all = top four + others.
    enum CycleFilter: Hashable {
        case all
        case category(TxCategory)
        case others
    }
    @State var cycleFilter: CycleFilter = .all
    @State var weekFilter: CycleFilter = .all
    /// Royal only: the Smart Insights Home last worked out (ADR-020).
    @State var insightFeed = SmartInsightFeed.shared
    /// Ask DiPo, opened from the Royal Smart Insights card.
    @State var showAskDiPo = false
    /// The web dashboard's sync screen, from the Royal link under the insight.
    @State var showWebSync = false
    /// Full analysis, part 1: the cash book under the overview, opened on tap.
    @State var analysisBookOpen = false
    /// Full analysis, part 6: the commitments' working, opened on tap.
    @State var analysisCommitmentsOpen = false
    /// Gold for Royal, DiPo's green for Free: the overview's bar and action.
    @Environment(\.brandTint) var brand

    // MARK: - Layout
    //
    // The first page is a calm check-in (ADR-020): how much went out this
    // period, against what came in, whether that is fine, and where the most
    // of it went. One figure, one bar, two supporting figures, one sentence,
    // three categories. Royal adds one Smart Insight with Ask DiPo, and the way
    // to the web dashboard. Free sees no AI and no blurred card here.
    //
    // Everything the first page used to carry (the cash book and balance, the
    // day figures, Weekly and Trends) is one tap away in Full analysis
    // (ADR-025). The old cards that drew them were removed once Full analysis
    // was redrawn.
    func money(_ v: Double) -> String {
        CurrencyManager.shared.formatted(v, currency: displayCurrency)
    }

    var body: some View {
        NavigationStack(path: $appVM.statsPath) {
            mainPage
                .navigationTitle(loc("stats.title"))
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: StatsRoute.self) { route in
                    // One column, whatever the panel (AppLayout).
                    Group {
                        switch route {
                        case .analysis: fullAnalysis
                        case .weekly:   weeklyDetail
                        case .trends:   trendsDetail
                        case .cycle(let s, let e, let label):
                            cycleDetail(start: s, end: e, label: label)
                        }
                    }
                    .phoneColumn()
                }
        }
        .onAppear {
            // Default the period to the pay cycle (payday → today) when the
            // user has a salary schedule — their financial month runs from
            // payday, not the calendar 1st. One-time so it never overrides a
            // manual choice.
            if !didDefaultPeriod {
                didDefaultPeriod = true
                if payCycleDay != nil { selectedPeriod = .payCycle }
            }
            selectedPeriod = selectedPeriod.kept(payDay: payCycleDay)
            selectedCardID = MainCard.reconcile(cards: appVM.cards)?.id.uuidString
            recomputeStats()
        }
        // Re-running reconcile when activity first appears catches a first card
        // added after this tab mounted — otherwise the screen reports Rp 0 with
        // the data sitting right there. Keyed by `count` so it doesn't churn.
        .onChange(of: cardsWithActivity.count) { _, _ in
            selectedCardID = MainCard.reconcile(cards: appVM.cards)?.id.uuidString
        }
        .onChange(of: sb.budgetCardID) { _, newID in
            selectedCardID = newID
        }
        // A bill card added or dropped changes the pot every figure reads.
        .onChange(of: sb.billCardIDs) { _, _ in
            recomputeStats()
        }
        .onChange(of: ledger.value) { _, _ in
            recomputeStats()
        }
        .trackScreen(.statistics)
        // The salary schedule removed or paused while the pay cycle is shown:
        // its chip goes, so the screen moves to this month with it.
        .onChange(of: payCycleDay) { _, day in
            selectedPeriod = selectedPeriod.kept(payDay: day)
        }
        .onChange(of: selectedPeriod) { _, _ in
            selectedCardID = MainCard.reconcile(cards: appVM.cards)?.id.uuidString
            recomputeStats()
        }
        .onChange(of: selectedCardID) { _, _ in
            recomputeStats()
        }
        .onChange(of: customStart) { _, _ in
            recomputeStats()
        }
        .onChange(of: customEnd) { _, _ in
            recomputeStats()
        }
        // A tx added/removed anywhere → refresh the memoized derivations.
        .onChange(of: statTxCount) { _, _ in
            recomputeStats()
        }
        .sheet(item: $matchBalanceCard) { card in
            MatchBalanceSheet(card: card)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showCustomPicker) {
            CustomDateRangeSheet(startDate: $customStart, endDate: $customEnd)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        // Royal only: the card that opens these is not drawn for Free.
        .sheet(isPresented: $showAskDiPo) {
            AIChatView(initialMessage: nil, insights: insightFeed.all,
                       isRoyal: premiumMgr.canAccess(.aiAdvisor))
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showWebSync) {
            WebSyncView().presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showExportSheet) {
            // The headline's own figures and sentences, so the image says what
            // the screen says. Everything here is on the free screen.
            let book = cashBook
            StatsExportSheet(
                periodSubtitle: periodSubtitle,
                selectedCard: selectedCard,
                currency: displayCurrency,
                living: book?.living ?? periodLiving,
                livingFunds: livingFunds,
                progress: periodProgress,
                change: periodLivingChange,
                debtLine: book?.debtSentence(money: money),
                paceLine: paceLine(book),
                categories: livingCategories,
                pdfReport: monthlyReport
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(AppTheme.bg)
            .preferredColorScheme(appColorScheme())
        }
    }

}
