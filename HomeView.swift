import SwiftUI
import SwiftData

// MARK: - Home View

struct HomeView: View {
    @Bindable var vm: AppViewModel
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    /// Two on a wide panel: Home then lays out in two columns (Sections).
    @Environment(\.pageColumns) private var pageColumns
    /// A short page (the Duo folded, an iPhone SE): the period card comes up
    /// under the cards, so what is left is seen without scrolling.
    @Environment(\.pageIsShort) private var pageIsShort
    @State private var wasInBackground = false
    @Query(sort: \SalarySchedule.createdAt) private var salarySchedules: [SalarySchedule]
    @Query(sort: \BankCard.sortOrder) private var queriedCards: [BankCard]
    @Query(filter: #Predicate<SavingsGoal> { $0.isPinned && !$0.isCompleted }) private var pinnedGoals: [SavingsGoal]
    /// All active goals — used by the SmartBudget engine for goal-linked
    /// insight ("cut X% lifestyle → goal lands N weeks earlier").
    @Query(filter: #Predicate<SavingsGoal> { !$0.isCompleted }) private var activeGoals: [SavingsGoal]
    @Query(filter: #Predicate<Receivable> { !$0.isSettled }) private var receivables: [Receivable]
    /// Per-card budget configurations. Each row stores Smart Budget ratios for
    /// one card; cards without a config row use SmartBudgetManager's global
    /// defaults. Looked up by `cardID == BankCard.id.uuidString`.
    @Query private var cardBudgetConfigs: [CardBudgetConfig]
    /// For the Net Worth line: liabilities = credit-card owed + active debts.
    @Query(filter: #Predicate<DebtRecord> { $0.isActive }) private var activeDebts: [DebtRecord]
    /// Instalment principal counts as owed. Without it net worth read as if a
    /// 12-month instalment were not debt at all until each charge posted.
    @Query private var installments: [CardInstallment]
    @Query private var investmentHoldings: [InvestmentHolding]
    @Query private var physicalAssets: [PhysicalAsset]
    /// Declared Monthly Expenses — surfaced on Home when a charge is imminent,
    /// so the balance drop never comes as a surprise.
    @Query private var recurringExpenses: [RecurringExpense]
    /// What the user marked as on purpose (CycleIntentView), so DiPo on Home
    /// says it the same way Deep Analysis does.
    @Query private var cycleIntents: [CycleIntent]

    /// The next DECLARED recurring charge due within 3 days (soonest first).
    private var upcomingDeclaredRecurring: RecurringExpense? {
        recurringExpenses
            .filter { $0.isActive && !$0.isChargedForCurrentDue }
            .map { ($0, RecurringDateEngine.daysUntil(dayOfMonth: $0.dayOfMonth)) }
            .filter { $0.1 <= 3 }
            .min { $0.1 < $1.1 }?.0
    }
    // Observed so HomeView re-renders whenever budgetCardID changes
    @State private var budgetManager = SmartBudgetManager.shared
    /// Bumped when a row changes in place, which the tx count cannot see.
    @State private var ledger = LedgerRevision.shared

    /// What changes the pot or the money in it without changing the tx count:
    /// a row edited in place, a bill card added, money in added to the budget.
    private struct ScopeSignal: Equatable {
        let ledger: Int
        let bills: [String]
        let extra: [String]
    }
    private var scopeSignal: ScopeSignal {
        ScopeSignal(ledger: ledger.value, bills: budgetManager.billCardIDs,
                    extra: budgetManager.extraFundTxIDs)
    }

    /// Smart Budget's switch and split — what the insights are judged by.
    private struct BudgetSettingsSignal: Equatable {
        let enabled: Bool
        let daily: Double
        let lifestyle: Double
        let investDebt: Double
        /// A choice marked or unmarked as on purpose changes what DiPo says.
        let intents: Int
    }
    private var budgetSettingsSignal: BudgetSettingsSignal {
        BudgetSettingsSignal(enabled: budgetManager.isEnabled, daily: budgetManager.dailyRatio,
                             lifestyle: budgetManager.lifestyleRatio, investDebt: budgetManager.investDebtRatio,
                             intents: cycleIntents.count)
    }
    /// Held in @State so SwiftUI observes plan changes — reading the singleton
    /// inline inside a computed property registers no dependency, so the net
    /// worth chip would linger after a subscription lapsed until a redraw.
    @State private var premiumMgr = PremiumManager.shared
    /// The eye on the total row: every figure on Home behind dots.
    @AppStorage(HomePrefs.hideBalancesKey) private var hideBalances = false
    /// DiPo's asset price reminder, left for a month once seen.
    @AppStorage(AssetMarketCheck.snoozeKey) private var assetCheckSnoozedUntil: Double = 0
    /// When an e-money card was last read, for today's missions.
    @AppStorage(HomeMissions.emoneyReadKey) private var emoneyReadAt: Double = 0
    /// The streak, today and this week, handed up by DiPo's section.
    @State private var homeDays = HomeDays()
    /// DiPo on the scene is on screen; off, the 3D figure stops drawing.
    @State private var dipoOnScreen = true
    /// The e-money card a mission is reading.
    @State private var emoneyTarget: BankCard?
    /// The streak's week and today's missions, opened from the flame.
    @State private var showToday = false

    @State private var showSearch           = false
    @State private var showNotifications    = false
    @State private var showAskDiPo          = false
    /// A question to send as Ask DiPo opens — from one of DiPo's ideas.
    @State private var askDiPoPrompt: String? = nil
    @State private var showAddCard          = false
    @State private var showAddSalary        = false
    @State private var categoryFilter: TxCategory? = nil
    /// Home showed every banner that had something to say — up to nine
    /// full-width cards before the user reached their own money. Each was
    /// individually reasonable; nothing ranked them, so everything shouted and
    /// nothing was heard. Now only the most urgent gets a card and the rest
    /// collapse behind one quiet row.
    /// Income and expense for the selected card this month, derived ONCE and
    /// held. Computing them inside the card's body would re-walk that card's
    /// whole history on every body pass — the exact pattern that made the
    /// transaction list stall. Refreshed from the same places the insight
    /// cache is refreshed.
    /// Net worth and its parts, refreshed on save rather than per render (see
    /// `onStoreChange`): each part reads the whole history.
    @State private var worth = NetWorthParts()
    @State private var monthIncome: Double = 0
    @State private var monthExpense: Double = 0
    @State private var flowPeriodLabel: String = ""
    /// Today as day N of the period's M: the subtitle and the line's mark.
    @State private var flowCycleDay: (day: Int, of: Int)? = nil
    @State private var flowNote: String? = nil
    @State private var flowNoteTone: MonthFlowCard.NoteTone = .info
    /// Debt paid and money put away this period, kept out of "Spending".
    @State private var flowPutAway: Double = 0
    /// Flagged money in this period, added to the flow card's budget.
    @State private var flowExtra: Double = 0
    @State private var showAllAttention = false
    /// The ladder read from the records, for the standing card under the
    /// period card (MoneyRunway.swift). Refreshed on save, like net worth.
    @State private var standing: LadderResult? = nil
    /// What paying every credit card off today would take, in the preferred
    /// currency: taken off the cash before counting the days it lasts.
    @State private var cardBillsNow: Double = 0
    @State private var headerAppeared    = false
    @State private var contentAppeared   = false
    // Memoized Smart-Budget analyses. Each engine iterates ALL transactions
    // (× categories), and they were previously recomputed on EVERY body render
    // — the main source of scroll/carousel lag as the transaction count grows.
    // Now they run only when inputs actually change (see recomputeHomeInsights).
    @State private var cachedInsights:  [SmartInsight] = []
    @State private var cachedAnomalies: [SmartInsight] = []
    @State private var cachedRecurring: [SmartBudgetManager.RecurringPattern] = []

    private var nearestSalary: SalarySchedule? {
        salarySchedules.filter { $0.isActive }
            .sorted { SalaryDateEngine.daysUntilPay(dayOfMonth: $0.dayOfMonth)
                    < SalaryDateEngine.daysUntilPay(dayOfMonth: $1.dayOfMonth) }
            .first
    }

    /// Net worth aggregates data from two Royal-only features — savings goals
    /// and debt tracking. The chip had no entitlement check at all, so a user
    /// who lapsed from Royal (or restored a backup made on Royal) kept seeing
    /// both figures spelled out. Require access to BOTH sources it reads.
    private var canSeeNetWorth: Bool {
        premiumMgr.canAccess(.savingsGoals) && premiumMgr.canAccess(.smartDebt)
    }

    /// Net worth and its parts (DiPo/NetWorth.swift), the same figure the web
    /// dashboard prints.
    private func recomputeNetWorth() {
        let parts = NetWorth.parts(cards: vm.cards, goals: activeGoals, receivables: receivables,
                                   holdings: investmentHoldings, assets: physicalAssets,
                                   debts: activeDebts, installments: installments,
                                   currency: CurrencyManager.shared.preferredCurrency)
        if parts != worth { worth = parts }
    }

    /// The ladder and the credit cards' bills, for the standing card.
    private func recomputeStanding() {
        let currency = CurrencyManager.shared.preferredCurrency
        let ladder = FinancialLadder.evaluate(.gather(cards: queriedCards, debts: activeDebts,
                                                      holdings: investmentHoldings, goals: activeGoals,
                                                      salaries: salarySchedules, currency: currency,
                                                      installments: installments))
        let bills = queriedCards.filter(\.isCreditCard).reduce(0.0) {
            $0 + CurrencyManager.shared.convert($1.bill(installments).bill,
                                                from: $1.resolvedCurrency, to: currency)
        }
        if ladder != standing { standing = ladder }
        if bills != cardBillsNow { cardBillsNow = bills }
    }

    // Transactions for the currently selected card only
    private var selectedCard: BankCard? {
        guard !queriedCards.isEmpty else { return nil }
        let idx = min(vm.selectedCardIndex, queriedCards.count - 1)
        return queriedCards[idx]
    }

    /// Unsorted on purpose — `TransactionSection` orders these itself, and
    /// sorting here as well meant the same array was sorted twice on every
    /// body pass. This is the section's only consumer.
    private var selectedCardTransactions: [TxRecord] {
        selectedCard?.transactions ?? []
    }

    // Negative balance is per selected card
    private var selectedCardBalance: Double {
        guard let card = selectedCard else { return 0 }
        // `computedBalance()` is the canonical figure the card face shows and it
        // converts each transaction into the card's currency. Re-summing raw
        // amounts here made the negative-balance warning disagree with the
        // balance printed right above it whenever a card held a foreign-currency
        // transaction.
        return card.computedBalance()
    }

    private var selectedCardCurrency: String {
        selectedCard?.transactions.first?.currency ?? CurrencyManager.shared.preferredCurrency
    }

    private var hasCards: Bool { !vm.cards.isEmpty }
    private var hasSalary: Bool { !salarySchedules.isEmpty }

    /// The card "Wawasan Cerdas" insights are computed for: the MAIN card.
    ///
    /// It used to follow the carousel — swipe to a card, see that card's
    /// insights. That reads well and stopped being true the moment income was
    /// anchored: swiping to a second account measured THAT card's spending
    /// against the main card's salary, so the allowances belonged to one
    /// account and the spending to another. The carousel still swipes for
    /// balance and transactions; the budget block does not follow it, because a
    /// budget is a statement about one pot of money.
    ///
    /// nil only when there are no cards, where downstream props fall back to
    /// aggregate/preferred-currency defaults.
    private var budgetCard: BankCard? {
        MainCard.resolve(in: queriedCards) ?? selectedCard
    }
    
    /// Currency the budget insights are denominated in. If a budget card is
    /// selected, use its currency; otherwise fall back to user's preferred.
    private var budgetCurrency: String {
        budgetCard?.resolvedCurrency ?? CurrencyManager.shared.preferredCurrency
    }

    /// What the budget is sized from: the salary landing on the main card, or
    /// the income logged in the window when there is none. `MainCard.budgetIncome`
    /// is the rule the Smart Budget screen, the purchase warning and the alerts
    /// use, so Home's insights and that screen agree about every limit.
    private func budgetIncome(from start: Date, to end: Date?) -> Double {
        MainCard.budgetIncome(schedules: salarySchedules, transactions: budgetTransactions,
                              from: start, to: end, currency: budgetCurrency).amount
    }

    /// Transactions to feed into insight engines. When a budget card is set,
    /// only that card's tx are returned — keeps spending analysis aligned with
    /// the income computation above.
    private var budgetTransactions: [TxRecord] {
        if let card = budgetCard {
            // The main card reads with the cards it pays bills from, and with
            // what was bought on a credit card (MainCard.creditCardSpending).
            return MainCard.isMain(card) ? MainCard.budgetSpendingTransactions(in: queriedCards) : card.transactions
        }
        return vm.cards.flatMap { $0.transactions }
    }

    /// Cheap change-signal for the memoized insights: total transaction count
    /// across all cards. Recompute fires when a tx is added or removed.
    private var totalTxCount: Int { vm.cards.reduce(0) { $0 + $1.transactions.count } }

    /// Statistics reads the main card; the link is offered only when that is
    /// the card on screen, or it would open on another card's figures.
    private var flowDetails: (() -> Void)? {
        guard let card = selectedCard, MainCard.isMain(card) else { return nil }
        return {
            vm.statsPath = []
            vm.activeTab = .stats
        }
    }

    /// The line under the period figures, from the same cash book Statistics
    /// prints: debt paid down and money put away (named, in blue, because
    /// neither is overspending), and — when living costs passed income — what
    /// covered it. Orange for that; red only when the balance itself is gone.
    /// Reads the card's ledger once, off the render path.
    private func flowNoteParts(card: BankCard, scope: [BankCard], from start: Date, currency cur: String,
                               income: Double, expense: Double, extra: Double = 0)
        -> (text: String?, tone: MonthFlowCard.NoteTone, putAway: Double) {
        let fmt = { (v: Double) in CurrencyManager.shared.formatted(v, currency: cur) }
        let cm = CurrencyManager.shared
        // Over the whole pot when the main card has bill cards: the kos paid
        // from BCA is in the spending, so the balance that covers it is too.
        // Money moved in from a card outside it (BRI into Mandiri, with
        // Mandiri on screen) is named as where the spending's money came from.
        // Credit-card purchases since the period opened, when this is the
        // main card's pot: spending, but not money out of its balance.
        let cardSpending = MainCard.isMain(card)
            ? MainCard.creditCardSpending(in: queriedCards).filter { $0.date >= start } : []
        let book = PeriodCashBook.build(scope.flatMap(\.transactions).filter { $0.date >= start },
                                        end: scope.reduce(0.0) {
                                            $0 + cm.convert($1.computedBalance(), from: $1.resolvedCurrency, to: cur)
                                        },
                                        convert: { cm.convert(
                                            $0.amount, from: $0.currency.isEmpty ? cur : $0.currency, to: cur) },
                                        movedFrom: OwnMoves.arrivals(into: scope, cards: queriedCards),
                                        cardSpending: cardSpending)
        let putAway = book.debtPaid + book.invested
        let over = max(expense - putAway, 0) - income - extra
        // The part of that the balance paid for; the rest is on a card's bill.
        let cashOver = over - book.onCard
        // A credit card's "balance" is what is owed; nothing there "covers" anything.
        let balanceUp = !card.isCreditCard && book.end >= 0.5
        var parts: [String] = []
        if extra >= 0.5 { parts.append(String(format: loc("home.extra_note"), fmt(extra))) }
        if book.debtPaid >= 0.5 { parts.append(String(format: loc("home.debt_note"), fmt(book.debtPaid))) }
        if book.invested >= 0.5 { parts.append(String(format: loc("home.invest_note"), fmt(book.invested))) }
        if over >= 0.5 {
            // Only what the balance paid for is explained by where its money
            // came from; a card's part is said by the card sentence below.
            switch (card.isCreditCard || cashOver < 0.5 ? nil : book.overspend(deficit: cashOver)) ?? .plain {
            case .coveredBy(let label, let amount):
                parts.append(String(format: loc("home.over_in"), fmt(over), label, fmt(amount)))
            case .partly(let label, let amount):
                parts.append(String(format: loc("home.over_partly"), fmt(over), label, fmt(amount)))
            case .savings:
                parts.append(String(format: loc("home.over_saved"), fmt(over)))
            case .plain:
                parts.append(String(format: loc("home.over_plain"), fmt(over)))
            }
        }
        if let onCard = book.cardSentence(money: fmt) { parts.append(onCard) }
        if !parts.isEmpty, balanceUp {
            // With bill cards the balance is the pot's, not the card on
            // screen's alone, so the sentence names the cards it adds up.
            parts.append(scope.count > 1
                ? String(format: loc("home.balance_ok_pot"),
                         BankCard.joinedNames(scope, among: queriedCards), fmt(book.end))
                : String(format: loc("home.balance_ok"), fmt(book.end)))
        }
        let tone: MonthFlowCard.NoteTone = over >= 0.5 ? (balanceUp ? .warn : .danger) : .info
        return (parts.isEmpty ? nil : parts.joined(separator: " "), tone, putAway)
    }

    /// Runs the three Smart-Budget analyses ONCE, off the render path, storing
    /// the results in @State. Called on appear and whenever the inputs change
    /// (selected card, tx count, budget on/off, ratios) — never per render.
    /// One linear pass over the selected card's transactions, converted into
    /// that card's currency — the same conversion the card face and the list
    /// use, so the three figures on this screen cannot contradict each other.
    ///
    /// The window is the PAY CYCLE, the same one Smart Budget and the Home
    /// insights already use. For someone paid on the 25th a calendar month is
    /// the wrong unit twice over: on the 3rd it shows three days of spending
    /// and no salary, and it splits one paycheque's spending across two months.
    /// No salary schedule → no cycle to speak of, so it falls back to the month.
    private func recomputeMonthFlow() {
        let cal = Calendar.current
        let windowStart: Date
        if let payDay = MainCard.payDay(salarySchedules) {
            // The cycle Statistics and Smart Budget use: opened on the day the
            // salary landed on the main card.
            let cycle = StatPeriod.cycle(payDay: payDay,
                                         salaryDates: StatPeriod.salaryDates(on: budgetCard))
            windowStart = cycle.start
            flowCycleDay = StatPeriod.cycleDay(cycle)
            let df = DateFormatter()
            df.locale = LanguageManager.shared.currentLocale
            df.setLocalizedDateFormatFromTemplate("d MMM")
            flowPeriodLabel = String(format: loc("home.since_payday"), df.string(from: windowStart))
        } else {
            windowStart = cal.safeDate(from: cal.dateComponents([.year, .month], from: Date()))
            flowPeriodLabel = loc("home.this_month")
            flowCycleDay = (cal.component(.day, from: Date()),
                            cal.range(of: .day, in: .month, for: Date())?.count ?? 30)
        }

        guard let card = selectedCard else {
            monthIncome = 0; monthExpense = 0; flowNote = nil; flowPutAway = 0; flowExtra = 0
            return
        }
        // Read the pre-aggregated daily buckets instead of scanning the card's
        // whole ledger (see RollupEngine). This runs on the tx-count / balance /
        // payday change signals — off the render path — so keeping the cache
        // fresh here is safe.
        let buckets = RollupStore.shared.rebuildIfStale(context: context, txCount: totalTxCount)
        let flow = periodFlow(for: card, from: windowStart, buckets: buckets)
        monthIncome = flow.income
        monthExpense = flow.expense
        flowExtra = flow.extra
        flowNote = flow.note
        flowNoteTone = flow.tone
        flowPutAway = flow.putAway
    }

    /// One card's pot over the period: what the period card shows for it.
    private struct PeriodFlow {
        var income = 0.0, expense = 0.0, extra = 0.0, putAway = 0.0
        var note: String? = nil
        var tone: MonthFlowCard.NoteTone = .info
    }

    /// Statistics' rules: income is real income only and a refund takes back
    /// its expense. Counting a refund as income here made Home's two figures
    /// disagree with Statistics' for the same days.
    private func periodFlow(for card: BankCard, from windowStart: Date,
                            buckets: [DailyBucket]) -> PeriodFlow {
        let cur = card.resolvedCurrency
        // The main card is shown with the cards it pays bills from, the same
        // pot Smart Budget and Statistics read; any other card on its own.
        let scope = MainCard.isMain(card) ? MainCard.budgetCards(in: queriedCards) : [card]
        // The main card's spending also counts what was bought on a credit
        // card (MainCard.creditCardSpending): it is spent, though it left no
        // card in the pot yet. Its bill, paid from the pot later, is a
        // transfer, so nothing is counted twice. The balance stays the pot's.
        let spendIDs = MainCard.isMain(card)
            ? MainCard.budgetSpendingCardIDs(in: queriedCards) : Set(scope.map(\.id.uuidString))
        let window = RollupEngine.buckets(buckets, cardIDs: spendIDs, from: windowStart)
        let totals = RollupEngine.totals(for: window, targetCurrency: cur,
                                         convert: { CurrencyManager.shared.convert($0, from: $1, to: $2) })
        var flow = PeriodFlow(income: totals.income, expense: max(totals.expenses, 0))
        // Only the main card's pot has a budget to add to.
        flow.extra = MainCard.isMain(card)
            ? ExtraFunds.total(in: scope.flatMap(\.transactions), from: windowStart, currency: cur) : 0
        let note = flowNoteParts(card: card, scope: scope, from: windowStart, currency: cur,
                                 income: flow.income, expense: flow.expense, extra: flow.extra)
        flow.note = note.text
        flow.tone = note.tone
        flow.putAway = note.putAway
        return flow
    }

    private func recomputeHomeInsights() {
        guard SmartBudgetManager.shared.hasActiveBudget else {
            cachedInsights = []; cachedAnomalies = []; cachedRecurring = []
            return
        }
        let tx = budgetTransactions
        // Scope insights to the PAY CYCLE (same window the Smart Budget screen
        // uses) so Home and Smart Budget can't disagree about being over budget.
        let payDay = MainCard.payDay(salarySchedules)
        let cycle = payDay.map {
            StatPeriod.cycle(payDay: $0, salaryDates: StatPeriod.salaryDates(on: budgetCard))
        }
        let cycleStart = cycle?.start
        // Where this period's spending is heading — Statistics' own projection,
        // so the warning here quotes the figure that screen shows.
        let projected: Double? = {
            guard let day = payDay, let card = budgetCard else { return nil }
            return StatisticsView.projectedCycleSpend(card: card,
                                                      billCards: MainCard.isMain(card) ? MainCard.billCards(in: queriedCards) : [],
                                                      creditCards: MainCard.isMain(card) ? queriedCards.filter(\.isCreditCard) : [],
                                                      payDay: day,
                                                      recurrings: recurringExpenses,
                                                      currency: budgetCurrency,
                                                      livingOnly: true)
        }()
        // Debt still due each month, so the surplus advice can put it before
        // investing: debt minimums plus credit-card instalments and minimums,
        // the same figure the Fixed Monthly Payments card counts.
        let cm = CurrencyManager.shared
        SmartBudgetManager.shared.debtDueMonthly =
            activeDebts.filter { !$0.manuallyClosed }
                .reduce(0.0) { $0 + cm.convert($1.minimumPayment, from: $1.currency, to: budgetCurrency) }
            + ObligationLoad.cardPayments(cards: vm.cards, installments: installments,
                                          debts: activeDebts, currency: budgetCurrency)
        // Money in the person chose to budget with this period (ExtraFunds).
        let cal = Calendar.current
        let extraFrom: Date = cycleStart ?? cal.safeDate(from: cal.dateComponents([.year, .month], from: Date()))
        let onMain: Bool = budgetCard.map { MainCard.isMain($0) } ?? false
        let extra: Double = onMain
            ? ExtraFunds.total(in: tx, from: extraFrom, to: cycle?.end, currency: budgetCurrency)
            : 0
        // What the user marked as on purpose for this period: DiPo says it
        // as a choice, not a slip.
        let intents = CycleIntentSet.running(cycleIntents, periodStart: extraFrom)
        cachedInsights = SmartBudgetManager.shared.evaluateAll(
            allTransactions: tx, income: budgetIncome(from: extraFrom, to: cycle?.end) + extra,
            cardID: budgetCard?.id.uuidString, configs: cardBudgetConfigs,
            targetCurrency: budgetCurrency, goals: activeGoals,
            periodStart: cycleStart, periodEnd: cycle?.end,
            projectedSpend: projected, intents: intents)
        // Same `cycleStart` the insights above use — without it this ran on
        // calendar months and contradicted the card directly beside it.
        cachedAnomalies = SmartBudgetManager.shared.spendingAnomalies(
            allTransactions: tx, periodStart: cycleStart, intents: intents)
        cachedRecurring = SmartBudgetManager.shared.detectRecurring(allTransactions: tx)
    }

    /// Everything on Home with something to say, most urgent first.
    ///
    /// `rank` is urgency × actionability: a negative balance is both, a pinned
    /// savings goal is neither. The ranks are unique and the order below IS the
    /// policy — it is meant to be read as one list and argued with as one list,
    /// rather than being implied by where each banner happened to sit in the
    /// view hierarchy.
    private var attentionItems: [HomeAttentionItem] {
        var items: [HomeAttentionItem] = []

        if selectedCardBalance < 0 {
            items.append(.init(id: "negative", rank: 0, view: AnyView(
                NegativeBalanceBanner(balance: selectedCardBalance,
                                      currency: selectedCardCurrency))))
        }
        if !hasSalary {
            items.append(.init(id: "setup-salary", rank: 1, view: AnyView(
                SetupSalaryBanner(showAddSalary: $showAddSalary))))
        }
        // Smart Insights and anomalies are no longer banners here: DiPo says
        // them when Ask DiPo opens (DiPoTalk.swift, AIChatView).
        // A declared schedule is a certainty; the detected pattern below is a
        // guess. Certainty outranks guess.
        // A bill falling due and payday are no longer banners: DiPo says them
        // in his bubble at the top (DiPoNudge) — two cards saying the same was
        // noise, and payday sixteen days away is not news.
        if let next = cachedRecurring.first(where: { $0.isDueSoon }) {
            items.append(.init(id: "recurring", rank: 6, view: AnyView(
                RecurringReminderBanner(pattern: next,
                                        onDismiss: { recomputeHomeInsights() }))))
        }
        if let pinned = pinnedGoals.first {
            items.append(.init(id: "goal-\(pinned.id)", rank: 8, view: AnyView(
                Button { HapticManager.shared.tap(); vm.open(PlanRoute.goals) } label: {
                    PinnedGoalBanner(goal: pinned, tappable: true)
                }
                .buttonStyle(ScaleButtonStyle()))))
        }
        return items.sorted { $0.rank < $1.rank }
    }

    private static let topAnchor = "home.top"

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()

            ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                Group {
                    if pageColumns == 2 && hasCards {
                        HStack(alignment: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                homeHeader
                                moneyTop
                                flowCard
                                standingCard
                                netWorthCard
                            }
                            .frame(maxWidth: AppLayout.phoneContentMaxWidth)
                            VStack(spacing: 0) {
                                dipoSection(.row)
                                attentionCards
                                filterBar
                                transactionsCard
                            }
                            // DiPo's line starts level with the header beside it.
                            .padding(.top, 4)
                            .frame(maxWidth: AppLayout.phoneContentMaxWidth)
                        }
                        .padding(.bottom, 40)
                        .frame(maxWidth: .infinity)
                    } else {
                        // The picture first, with the header and DiPo on it;
                        // then the money, straight away. The streak and
                        // today's missions open from the flame in the header
                        // (.mock/home-calm.html): as two cards above the money
                        // they filled the first screen (build 189).
                        VStack(spacing: 0) {
                            homeScene
                            VStack(spacing: 0) {
                                if !hasCards {
                                    noCardState
                                } else {
                                    attentionCards
                                    moneyTop
                                    flowCard
                                    standingCard
                                    netWorthCard
                                    filterBar
                                    transactionsCard
                                }
                                Spacer(minLength: 120)
                            }
                            // Centred AND capped. Without the cap the column simply
                            // stretched to 626 pt on the Duo's inner display.
                            .phoneWidthCapped()
                        }
                    }
                }
                // Pin the column to the scroll view's OWN width. Under iOS 26 a
                // vertical ScrollView proposes an unbounded width to its content,
                // so every `.frame(maxWidth: .infinity)` child (the income/expense
                // card, the category row) expanded to its ideal size instead of
                // the viewport — the column grew past the screen and the whole
                // page could be dragged sideways. This clamps it to the container.
                .containerRelativeFrame(.horizontal)
            }
            // Tapping Home while already on Home brings the page back to the top.
            .onChange(of: vm.homeScrollToTop) { _, _ in
                withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
                    proxy.scrollTo(Self.topAnchor, anchor: .top)
                }
            }
            }

            // Receipt scan moved into AddTransactionSheet as an entry button at
            // the top of the form — discoverable in the same place users go to
            // record any expense, instead of a separate floating button.
        }
        // Back from the background or a locked phone: work Home out again —
        // the pay cycle, today's figures and DiPo's insights may all have
        // moved on while the app slept.
        // (From the background the phase passes through .inactive, so the
        // trip away is remembered rather than read off the previous phase.)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                wasInBackground = true
            case .active where wasInBackground:
                wasInBackground = false
                recomputeHomeInsights()
                recomputeMonthFlow()
            default:
                break
            }
        }
        .onChange(of: vm.selectedCardIndex) { _, _ in
            withAnimation(.spring(response: 0.3)) { categoryFilter = nil }
            recomputeHomeInsights()
            recomputeMonthFlow()
        }
        // Recompute memoized insights only when their inputs actually change —
        // not on every render. Keeps Home smooth as transactions pile up.
        .onChange(of: totalTxCount)            { _, _ in recomputeHomeInsights(); recomputeMonthFlow() }
        .onStoreChange { recomputeNetWorth(); recomputeStanding() }
        // Editing an existing amount changes no COUNT, so the tx-count trigger
        // above misses it — the card face would move while income/expense sat
        // on a stale figure. The balance is already computed each body pass, so
        // watching it costs nothing and catches every edit that moves money.
        .onChange(of: selectedCardBalance)     { _, _ in recomputeMonthFlow() }
        // Setting up or moving the salary schedule moves where the cycle starts.
        .onChange(of: MainCard.payDay(salarySchedules)) { _, _ in recomputeMonthFlow() }
        // Grouped into two signals rather than one modifier each: this chain
        // is long enough that every extra `.onChange` costs the type checker
        // seconds, and past a point it gives up on the whole body.
        .onChange(of: scopeSignal)             { _, _ in recomputeHomeInsights(); recomputeMonthFlow() }
        .onChange(of: budgetSettingsSignal)    { _, _ in recomputeHomeInsights() }
        .trackScreen(.home)
        .onAppear {
            headerAppeared  = true
            contentAppeared = true
            // Open on the main card. The carousel remembers wherever it was
            // last swiped, which meant Home could greet the user with a card
            // that no other screen is talking about — the balance in front of
            // them belonged to one account while every insight below it
            // described another. Swiping away from it is still free; this only
            // sets where "no choice yet" lands.
            if let main = MainCard.resolve(in: queriedCards),
               let idx = queriedCards.firstIndex(where: { $0.id == main.id }) {
                vm.selectedCardIndex = idx
            }
            // Once: card payments that paid off a carried balance were filed
            // as transfers; re-file that part as the debt payment it was.
            CardPaymentDebt.reclassifyPastPayments(cards: queriedCards, context: context)
            recomputeHomeInsights()
            recomputeMonthFlow()
        }
        // A main card chosen in Wallet moves Home with it, rather than leaving
        // the two disagreeing until the next launch.
        .onChange(of: budgetManager.budgetCardID) { _, _ in
            if let main = MainCard.resolve(in: queriedCards),
               let idx = queriedCards.firstIndex(where: { $0.id == main.id }) {
                withAnimation(.spring(response: 0.4)) { vm.selectedCardIndex = idx }
            }
        }
        .sheet(isPresented: $vm.showCardManager) {
            CardListView(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showSearch) {
            SearchView(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showAskDiPo) {
            // DiPo opens with the Smart Insights; Free hears the top one and
            // sees what Royal adds when it tries to chat.
            AIChatView(initialMessage: askDiPoPrompt, insights: cachedInsights + cachedAnomalies, isRoyal: dipoIsRoyal)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showNotifications) {
            // "Open Smart Budget" and the like: close the list (and the
            // detail on it), then go. Closing only the detail left the list
            // covering the destination.
            NotificationCenterView(onRoute: { route in
                showNotifications = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    NotificationCenter.default.post(name: route.notificationName, object: nil)
                }
            })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showAddCard) {
            CardFormSheet(vm: vm, editCard: nil)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showAddSalary) {
            SalaryFormSheet(vm: SalaryViewModel(), context: context)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
    }

    // MARK: Sections
    //
    // One column on a phone, in this order: the picture with the header and
    // DiPo on it, what needs attention, the money, this period, how long it
    // lasts and the ladder, net worth, the list. The streak's week and today's
    // missions are a sheet from the header's flame. Two columns where two
    // phone columns fit (the Duo opened and turned): where the money stands
    // on the left, what needs doing and what moved on the right.

    private var homeHeader: some View {
        // Header always visible
        HomeHeader(vm: vm, showSearch: $showSearch, showNotifications: $showNotifications,
                   streak: hasCards ? homeDays.streak : 0,
                   todayDone: homeDays.today != .unknown,
                   onStreak: { showToday = true })
            .id(Self.topAnchor)
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .opacity(headerAppeared ? 1 : 0)
            .offset(y: headerAppeared ? 0 : -16)
            .animation(AppMotion.appear, value: headerAppeared)
            // The flame's sheet, and the e-money reader one of its missions
            // opens. Here rather than on the page's long chain of modifiers,
            // which the type checker already struggles with.
            .sheet(isPresented: $showToday) {
                TodaySheet(days: homeDays, missions: homeMissions, onOpen: openMission)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(AppTheme.bg)
                    .preferredColorScheme(appColorScheme())
            }
            .sheet(item: $emoneyTarget) { card in
                EMoneySheet(target: card)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(AppTheme.bg)
                    .preferredColorScheme(appColorScheme())
            }
    }

    /// The header and DiPo on the picture (HomeScene.swift). The picture
    /// spans the page; what stands on it keeps to the phone column.
    private var homeScene: some View {
        VStack(spacing: 0) {
            homeHeader
            dipoSection(.scene)
        }
        .padding(.bottom, 14)
        .phoneWidthCapped()
        .background(alignment: .bottom) {
            HomeSceneBackdrop()
                .padding(.top, -HomeSceneBackdrop.overhang)
        }
        .modifier(OnScreenReader { dipoOnScreen = $0 })
    }

    private func dipoSection(_ style: DiPoHomeSection.Style) -> some View {
        // DiPo's one line: reminds about unread notifications, a
        // bill falling due and payday, and opens Ask DiPo when his
        // face is tapped. The bill is a mission too, but the missions
        // sit in the flame's sheet now, so DiPo says it on the page.
        DiPoHomeSection(unread: NotificationManager.shared.unreadCount,
                        bill: dipoBill,
                        daysToPayday: nearestSalary.map { SalaryDateEngine.daysUntilPay(dayOfMonth: $0.dayOfMonth) },
                        payDate: nearestSalary.map { SalaryDateEngine.nextPayDate(dayOfMonth: $0.dayOfMonth) },
                        assetCheck: dipoAssetCheck,
                        isRoyal: dipoIsRoyal,
                        style: style,
                        moneyLine: dipoMoneyLine,
                        awake: dipoOnScreen && !showAskDiPo,
                        figure: pageIsShort ? 108 : 132,
                        onDays: { homeDays = $0 },
                        onAskDiPo: { askDiPoPrompt = nil; showAskDiPo = true },
                        onAction: { action in
                            switch action {
                            case .notifications: showNotifications = true
                            case .bills:         vm.open(PlanRoute.bills)
                            case .salary:        vm.open(PlanRoute.salary)
                            case .checkIn, .streak, .interestGuess: break   // handled inside DiPo's section
                            case .assetCheck:
                                assetCheckSnoozedUntil = AssetMarketCheck.snoozed()
                                vm.open(PlanRoute.assets)
                            case .interestTip(let interest):
                                askDiPoPrompt = interest.prompt
                                showAskDiPo = true
                            case .customInterestTip(let name):
                                askDiPoPrompt = String(format: loc("interest.custom.prompt"), name)
                                showAskDiPo = true
                            }
                        })
            .padding(.leading, 22)
            .padding(.trailing, style == .scene ? 10 : 22)
            // On the scene, a band of sky between the header and DiPo
            // holds the moon (or the sun).
            .padding(.top, style == .scene ? 30 : (hasCards ? 14 : 12))
            .opacity(headerAppeared ? 1 : 0)
            .animation(AppMotion.appear, value: headerAppeared)
    }

    /// An e-money card the phone can read, if the wallet has one.
    private var emoneyCard: BankCard? {
        guard EMoneyScanner.isAvailable else { return nil }
        return queriedCards.first { EMoneyIssuer.of($0) != nil }
    }

    private var homeMissions: [HomeMission] {
        HomeMissions.list(days: homeDays, bill: dipoBill, hasEMoneyCard: emoneyCard != nil,
                          emoneyLastRead: emoneyReadAt > 0 ? Date(timeIntervalSince1970: emoneyReadAt) : nil)
    }

    /// A mission from the flame's sheet: the sheet closes, then the mission
    /// opens. Opening while it covered the page left the next sheet with
    /// nowhere to show.
    private func openMission(_ kind: HomeMission.Kind) {
        showToday = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            switch kind {
            case .log:    NotificationCenter.default.post(name: .requestOpenAddTransaction, object: nil)
            case .bill:   vm.open(PlanRoute.bills)
            case .emoney: emoneyTarget = emoneyCard
            }
        }
    }

    /// What DiPo says on the scene when he has nothing to remind: the money
    /// and whether it lasts until payday. Nothing while any balance is hidden.
    private var dipoMoneyLine: String? {
        guard hasCards, !hideBalances, !vm.cards.contains(where: { $0.isHidden }) else { return nil }
        let currency = CurrencyManager.shared.preferredCurrency
        let reading = standing.flatMap { MoneyRunway.read(cash: $0.inputs.cash, cardBills: cardBillsNow,
                                                          monthlySpending: $0.inputs.monthlyConsumption) }
        let toPayday = nearestSalary.map { SalaryDateEngine.daysUntilPay(dayOfMonth: $0.dayOfMonth) }
        return HomeMoneyLine.text(total: CurrencyManager.shared.formatted(worth.balance, currency: currency),
                                  payday: reading.flatMap { MoneyRunway.payday($0, daysToPayday: toPayday) })
    }

    private var noCardState: some View {
        NoCardState(showAddCard: $showAddCard, showAddSalary: $showAddSalary)
            .padding(.top, 40)
            .opacity(contentAppeared ? 1 : 0)
            .offset(y: contentAppeared ? 0 : 30)
            .animation(AppMotion.appear, value: contentAppeared)
    }

    @ViewBuilder
    private var attentionCards: some View {
        // One attention slot. Candidates are ranked by how
        // urgent and how actionable they are; only the winner
        // gets a card. The rest sit behind a single row so
        // nothing is lost — it just stops competing.
        let attention = attentionItems
        if let top = attention.first {
            top.view
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))

            if showAllAttention {
                ForEach(attention.dropFirst()) { item in
                    item.view
                        .padding(.horizontal, 22)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }

            if attention.count > 1 {
                Button {
                    HapticManager.shared.tap()
                    withAnimation(AppMotion.appear) { showAllAttention.toggle() }
                } label: {
                    MoreAttentionRow(count: attention.count - 1,
                                     expanded: showAllAttention)
                }
                .buttonStyle(ScaleButtonStyle())
                .padding(.horizontal, 22)
                .padding(.top, 8)
            }
        }
    }

    private var flowCard: some View {
        // What came in and what went out this pay cycle. The
        // total above says where the money stands; this says
        // which direction it has been moving to get there.
        MonthFlowCard(income: monthIncome,
                      expense: monthExpense,
                      putAway: flowPutAway,
                      extra: flowExtra,
                      currency: selectedCard?.resolvedCurrency
                                ?? CurrencyManager.shared.preferredCurrency,
                      periodLabel: flowPeriodLabel,
                      cycleDay: flowCycleDay,
                      isHidden: hideAll || (selectedCard?.isHidden ?? false),
                      note: flowNote,
                      noteTone: flowNoteTone,
                      onDetails: flowDetails)
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .opacity(contentAppeared ? 1 : 0)
            .offset(y: contentAppeared ? 0 : 18)
            .animation(AppMotion.appear, value: contentAppeared)
    }

    /// How long the money lasts at the usual spending, and the step on the
    /// ladder; opens the ladder (MoneyRunway.swift).
    @ViewBuilder
    private var standingCard: some View {
        if let ladder = standing {
            let reading = MoneyRunway.read(cash: ladder.inputs.cash, cardBills: cardBillsNow,
                                           monthlySpending: ladder.inputs.monthlyConsumption)
            let toPayday = nearestSalary.map { SalaryDateEngine.daysUntilPay(dayOfMonth: $0.dayOfMonth) }
            HomeStandingCard(runway: reading,
                             payday: reading.flatMap { MoneyRunway.payday($0, daysToPayday: toPayday) },
                             ladder: ladder,
                             currency: CurrencyManager.shared.preferredCurrency,
                             hidden: hideAll,
                             onOpen: { vm.open(PlanRoute.ladder) })
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .opacity(contentAppeared ? 1 : 0)
                .offset(y: contentAppeared ? 0 : 18)
                .animation(AppMotion.appear, value: contentAppeared)
        }
    }

    @ViewBuilder
    private var netWorthCard: some View {
        // Net Worth — cash minus liabilities. Only shown when the
        // user actually has liabilities (credit cards / debts),
        // otherwise it's just the cash total again.
        if worth.liabilities > 0.5 && canSeeNetWorth && !hideAll {
            let netWorth = worth.total
            let fmt = { (v: Double) in CurrencyManager.shared.formatted(v, currency: CurrencyManager.shared.preferredCurrency) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Image(systemName: "chart.pie.fill").font(.system(.footnote)).foregroundStyle(AppTheme.purple)
                    Text(loc("home.net_worth")).font(.system(.caption, weight: .medium)).foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    Text((netWorth < 0 ? "-" : "") + fmt(Swift.abs(netWorth)))
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(netWorth >= 0 ? AppTheme.textPrimary : AppTheme.red)
                        // Roll the digits when a transaction
                        // moves this. Seeing the figure change
                        // is what links the action just taken
                        // to its effect on net worth.
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.45), value: netWorth)
                }
                // Spell out the arithmetic — a bare "net worth"
                // figure (especially a negative one) is alarming
                // and unreadable without its parts.
                Text(worth.goals > 0.5
                     ? String(format: loc("home.net_worth_breakdown_savings"),
                              fmt(worth.balance), fmt(worth.goals), fmt(worth.liabilities))
                     : String(format: loc("home.net_worth_breakdown"),
                              fmt(worth.balance), fmt(worth.liabilities)))
                    .font(.system(.caption2))
                    .foregroundStyle(AppTheme.textSecondary.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                // Investments live in their own menu, so name their
                // share of net worth here rather than leaving the
                // total unexplained.
                if worth.investments > 0.5 {
                    Text(String(format: loc("invest.networth_line"), fmt(worth.investments)))
                        .font(.system(.caption2, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                }
                if worth.assets > 0.5 {
                    Text(String(format: loc("asset.networth_line"), fmt(worth.assets)))
                        .font(.system(.caption2, weight: .medium))
                        .foregroundStyle(AppTheme.teal)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
            .padding(.horizontal, 22).padding(.top, 12)
            .opacity(contentAppeared ? 1 : 0)
        }
    }

    private var filterBar: some View {
        // Category filter — grid on iPad, scroll on iPhone
        CategoryFilterBar(selectedFilter: $categoryFilter)
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .opacity(contentAppeared ? 1 : 0)
            .offset(y: contentAppeared ? 0 : 20)
            .animation(AppMotion.appear, value: contentAppeared)
    }

    private var transactionsCard: some View {
        TransactionSection(
            transactions: selectedCardTransactions,
            cards: queriedCards,
            categoryFilter: categoryFilter,
            onClearFilter: { withAnimation { categoryFilter = nil } },
            sourceCard: selectedCard,
            onOpenSearch: { HapticManager.shared.tap(); showSearch = true }
        )
        .id(vm.selectedCardIndex)
        // The list reads as one surface now instead of floating
        // loose on the page — it is a single thing ("what you
        // spent") and its edges should say so.
        .padding(16)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl))
        .padding(.top, 14)
        .padding(.horizontal, 22)
        .opacity(contentAppeared ? 1 : 0)
        .offset(y: contentAppeared ? 0 : 24)
        .animation(AppMotion.appear, value: contentAppeared)
    }

    /// The total of every cash account in one short row, then the cards to
    /// swipe through. Choosing a card points the period card and the list
    /// below at it. Its own property so the body stays within what the type
    /// checker takes in.
    @ViewBuilder
    private var moneyTop: some View {
        if showsTotalRow {
            HomeTotalRow(total: worth.balance,
                         currency: CurrencyManager.shared.preferredCurrency,
                         accounts: cashAccountCount,
                         payday: HomeTotalRow.paydayText(days: nearestSalary.map {
                             SalaryDateEngine.daysUntilPay(dayOfMonth: $0.dayOfMonth) }),
                         hidden: $hideBalances)
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .opacity(headerAppeared ? 1 : 0)
                .animation(AppMotion.appear, value: headerAppeared)
        }

        CardCarousel(vm: vm, hideAll: hideAll, onShowAll: { hideBalances = false })
            .padding(.top, showsTotalRow ? 12 : 18)
            .opacity(contentAppeared ? 1 : 0)
            .scaleEffect(contentAppeared ? 1 : 0.94)
            .animation(AppMotion.appear, value: contentAppeared)
    }

    private var cashAccountCount: Int { vm.cards.filter { !$0.isCreditCard }.count }
    private var showsTotalRow: Bool { HomeTotalRow.shows(cashAccounts: cashAccountCount) }
    /// The eye lives on the total row; without the row there is no eye to
    /// undo it with, so it does not apply.
    private var hideAll: Bool { hideBalances && showsTotalRow }

    /// Royal can chat with DiPo; Free hears his top insight.
    private var dipoIsRoyal: Bool { premiumMgr.canAccess(.aiAdvisor) }

    /// Assets due a market check, for DiPo to mention: only with Assets
    /// unlocked (it opens that screen), and not again for a month once seen.
    private var dipoAssetCheck: [String] {
        guard premiumMgr.canAccess(.assets),
              !AssetMarketCheck.isSnoozed(until: assetCheckSnoozedUntil) else { return [] }
        return AssetMarketCheck.due(physicalAssets)
    }

    /// The bill DiPo mentions, when one falls due within three days.
    private var dipoBill: DiPoNudge.Bill? {
        upcomingDeclaredRecurring.map { bill in
            // What the paying card holds once the bill has gone out — the
            // thing worth knowing before it does. Only in the card's own
            // currency; a converted figure would be a guess.
            let card = bill.cardID.flatMap { id in queriedCards.first { $0.id == id } } ?? selectedCard
            let after: String? = card.flatMap { c in
                guard c.resolvedCurrency == (bill.currency.isEmpty ? c.resolvedCurrency : bill.currency),
                      !c.isCreditCard else { return nil }
                return CurrencyManager.shared.formatted(c.computedBalance() - bill.amount, currency: c.resolvedCurrency)
            }
            return DiPoNudge.Bill(label: bill.label,
                                  amount: CurrencyManager.shared.formatted(bill.amount, currency: bill.currency),
                                  daysLeft: RecurringDateEngine.daysUntil(dayOfMonth: bill.dayOfMonth),
                                  autoRecord: bill.autoRecord,
                                  balanceAfter: after)
        }
    }
}
