import SwiftUI
import SwiftData

// MARK: - Daily check-in
//
// A day with no transactions is ambiguous, and the app used to settle that
// ambiguity by guessing: no rows meant no spending. So "3 no-spend days this
// week" could describe three careful days or three days the user never opened
// the app, and nothing on screen told them apart. Every figure built on days —
// the weekly average, the daily allowance, the pace line — inherited the guess.
//
// So DiPo asks once, in the evening: was there really nothing, or was it just
// not written down? An answer turns an unknown day into a known one. A day left
// unanswered stays unknown, and the screens that count days say so instead of
// rounding it down to zero.

/// One day the user confirmed as having no spending.
///
/// Only that answer is stored. A day with transactions answers itself, and
/// "later" is the user dismissing a card, not a statement about the day —
/// writing either one down would invent a record of something nobody said.
@Model
final class DayCheckIn {
    /// `yyyy-MM-dd` in the phone's own calendar. A `Date` would carry a time of
    /// day this does not mean, and would land on a different day when read in
    /// another time zone.
    var dayKey: String
    var answeredAt: Date

    init(dayKey: String, answeredAt: Date = .now) {
        self.dayKey = dayKey
        self.answeredAt = answeredAt
    }
}

/// What is known about one day.
enum DayKnowledge {
    /// The day has transactions, so it speaks for itself.
    case logged
    /// No transactions, and the user said there was nothing to log.
    case confirmedEmpty
    /// No transactions and no answer. NOT the same as a day with no spending.
    case unknown
}

enum DailyCheckIn {

    /// The card only asks in the evening. Asking at nine in the morning
    /// whether the whole day was spend-free invites a wrong answer, and a
    /// question that arrives before it can be answered is just nagging.
    static let askAfterHour = 18

    /// How far back the streak and the day index look. Long enough for any
    /// streak worth showing, short enough that Home never scans a whole ledger.
    static let historyDays = 120

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The days that carry at least one transaction, as keys. Built once and
    /// passed around rather than filtering the ledger per day.
    static func loggedDays(_ transactions: [TxRecord], now: Date = .now,
                           calendar: Calendar = .current) -> Set<String> {
        let floor = calendar.date(byAdding: .day, value: -historyDays, to: now) ?? .distantPast
        var out: Set<String> = []
        for tx in transactions where tx.date >= floor {
            out.insert(key(tx.date, calendar: calendar))
        }
        return out
    }

    static func knowledge(of day: Date, logged: Set<String>, answered: Set<String>,
                          calendar: Calendar = .current) -> DayKnowledge {
        let k = key(day, calendar: calendar)
        if logged.contains(k) { return .logged }
        if answered.contains(k) { return .confirmedEmpty }
        return .unknown
    }

    /// Consecutive accounted-for days ending today.
    ///
    /// Today counts only once it is accounted for: at nine in the morning with
    /// nothing logged yet, a streak that has just been reset to zero would be
    /// punishing the user for a day that has not happened.
    static func streak(now: Date = .now, logged: Set<String>, answered: Set<String>,
                       calendar: Calendar = .current) -> Int {
        func accounted(_ d: Date) -> Bool {
            knowledge(of: d, logged: logged, answered: answered, calendar: calendar) != .unknown
        }
        var day = calendar.startOfDay(for: now)
        if !accounted(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while accounted(day), count < historyDays {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }
}

// MARK: - DiPo on Home

/// DiPo's row on Home, with the daily check-in folded into it: the "Today
/// is logged" card is gone. Whether today is accounted for and the streak
/// are what he says when he has nothing to remind; the evening question
/// ("nothing logged today — nothing spent, or not written down yet?") is one
/// of his reminders, after unread notifications and before bills and payday.
struct DiPoHomeSection: View {
    let unread: Int
    let bill: DiPoNudge.Bill?
    let daysToPayday: Int?
    let payDate: Date?
    /// Assets whose value is due a look, by name (AssetMarketCheck).
    var assetCheck: [String] = []
    var onAskDiPo: () -> Void
    var onAction: (DiPoNudge.Action) -> Void
    /// Royal gets to know DiPo better: interest guesses and ideas.
    var isRoyal = false
    /// The row under the accounts, or DiPo on the hills at the top of Home
    /// (HomeScene.swift) with his line in a bubble.
    var style: Style = .row
    /// In the scene: where the money stands, said when there is nothing to
    /// remind (HomeMoneyLine). Nil when balances are hidden.
    var moneyLine: String? = nil
    /// In the scene: false while he is scrolled away or covered, so the 3D
    /// figure stops drawing.
    var awake = true
    /// In the scene: how tall he stands; smaller on a short page.
    var figure: CGFloat = 132
    /// The days as the flame, its sheet and the missions need them, handed up
    /// whenever they change, so the ledger is read here only.
    var onDays: ((HomeDays) -> Void)? = nil

    enum Style { case row, scene }

    /// Every account's recent rows, read here rather than handed in. A day
    /// counts as logged when anything was recorded, whichever card paid.
    @Query private var transactions: [TxRecord]
    @Query private var checkIns: [DayCheckIn]
    @Environment(\.modelContext) private var context
    /// Per-device and per-day: dismissing the question is not an answer about
    /// the day, so it must not travel to another device or into a backup.
    @AppStorage("checkin_snoozed_day") private var snoozedDay: String = ""
    @State private var askingNow = false
    @Environment(\.scenePhase) private var scenePhase
    /// DiPo greets with the streak when the app is opened — at launch and on
    /// every return from the background or a locked phone — then, after a
    /// few seconds, moves on to whatever he has to remind about.
    @State private var greeting = true
    @State private var wasAway = false
    /// Bumped on return to the app, so "today", the evening question and the
    /// streak are worked out again — the day may have changed while it slept.
    @State private var refreshedAt = Date.now
    /// Read through AppStorage so an answer here or a change in Profile shows
    /// at once. Parsed by DiPoInterestStore's own rules.
    @AppStorage("dipo_interests_yes") private var likedRaw = ""
    @AppStorage("dipo_interests_no") private var declinedRaw = ""
    /// Read so a custom interest added in Profile takes its turn at once.
    @AppStorage("dipo_interests_custom") private var customRaw = ""
    @State private var askingInterest: DiPoInterest?

    init(unread: Int, bill: DiPoNudge.Bill?, daysToPayday: Int?, payDate: Date?,
         assetCheck: [String] = [], isRoyal: Bool = false,
         style: Style = .row, moneyLine: String? = nil, awake: Bool = true,
         figure: CGFloat = 132, onDays: ((HomeDays) -> Void)? = nil,
         onAskDiPo: @escaping () -> Void, onAction: @escaping (DiPoNudge.Action) -> Void) {
        self.assetCheck = assetCheck
        self.isRoyal = isRoyal
        self.style = style
        self.moneyLine = moneyLine
        self.awake = awake
        self.figure = figure
        self.onDays = onDays
        self.unread = unread
        self.bill = bill
        self.daysToPayday = daysToPayday
        self.payDate = payDate
        self.onAskDiPo = onAskDiPo
        self.onAction = onAction
        let floor = Calendar.current.date(byAdding: .day, value: -DailyCheckIn.historyDays, to: .now) ?? .distantPast
        _transactions = Query(filter: #Predicate<TxRecord> { $0.date >= floor })
    }

    private var todayKey: String { DailyCheckIn.key(.now) }
    private var logged: Set<String> { DailyCheckIn.loggedDays(transactions) }
    private var answered: Set<String> { Set(checkIns.map(\.dayKey)) }
    private var today: DayKnowledge { DailyCheckIn.knowledge(of: .now, logged: logged, answered: answered) }
    private var streak: Int { DailyCheckIn.streak(logged: logged, answered: answered) }
    private var asking: Bool {
        today == .unknown
            && Calendar.current.component(.hour, from: .now) >= DailyCheckIn.askAfterHour
            && snoozedDay != todayKey
    }

    /// Today in a few words, for beside DiPo when he has nothing to remind.
    private var status: String? {
        switch today {
        case .logged:         return loc("checkin.logged")
        case .confirmedEmpty: return loc("checkin.confirmed")
        case .unknown:        return nil
        }
    }

    /// The days for the flame, its sheet and the missions. Worked out from one read
    /// of the ledger.
    private var days: HomeDays {
        _ = refreshedAt   // the day may have changed while the app slept
        let logged = self.logged
        let answered = self.answered
        return HomeDays(streak: DailyCheckIn.streak(logged: logged, answered: answered),
                        today: DailyCheckIn.knowledge(of: .now, logged: logged, answered: answered),
                        week: StreakWeek.days(logged: logged, answered: answered))
    }

    private var nudges: [DiPoNudge] {
        // On the scene the streak is the flame in the header, so he doesn't
        // open with it as well.
        DiPoNudge.all(unread: unread, checkIn: asking,
                      streak: greeting && style == .row ? streak : 0,
                      bill: bill, daysToPayday: daysToPayday, payDate: payDate,
                      interestGuess: interestGuess, interestTip: interestTip?.preset,
                      customInterestTip: interestTip?.custom,
                      assetCheck: assetCheck)
    }

    private func handle(_ action: DiPoNudge.Action) {
        switch action {
        case .checkIn: askingNow = true
        case .streak:  withAnimation(.spring(response: 0.35)) { greeting = false }
        case .interestGuess(let interest): askingInterest = interest
        default:       onAction(action)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .row:
            DiPoHomeRow(nudges: nudges, status: status, onAskDiPo: onAskDiPo, onNudge: handle)
        case .scene:
            DiPoSceneRow(nudges: nudges, status: status, money: moneyLine, awake: awake,
                         figure: figure, onAskDiPo: onAskDiPo, onNudge: handle)
        }
    }

    var body: some View {
        content
        .onChange(of: days, initial: true) { _, now in onDays?(now) }
        .confirmationDialog(loc("checkin.ask_title"), isPresented: $askingNow, titleVisibility: .visible) {
            Button(loc("checkin.none")) {
                HapticManager.shared.success()
                context.insert(DayCheckIn(dayKey: todayKey))
                try? context.save()
            }
            Button(loc("checkin.later")) { snoozedDay = todayKey }
            Button(loc("ai.confirm.cancel"), role: .cancel) {}
        } message: {
            Text(loc("checkin.ask_body"))
        }
        .confirmationDialog(askingInterest?.question ?? "",
                            isPresented: Binding(get: { askingInterest != nil },
                                                 set: { if !$0 { askingInterest = nil } }),
                            titleVisibility: .visible, presenting: askingInterest) { interest in
            Button(loc("interest.yes")) {
                HapticManager.shared.success()
                DiPoInterestStore.set(interest, liked: true)
            }
            Button(loc("interest.no")) { DiPoInterestStore.set(interest, liked: false) }
            Button(loc("ai.confirm.cancel"), role: .cancel) {}
        } message: { _ in
            Text(loc("interest.ask_body"))
        }
        // The evening reminder is the same question, so it answers to the same
        // state: no push on a day that is already accounted for.
        .onAppear { refreshReminder() }
        .onChange(of: today) { _, _ in refreshReminder() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                wasAway = true
            case .active where wasAway:
                wasAway = false
                refreshedAt = .now
                greeting = true
                refreshReminder()
            default:
                break
            }
        }
        // The greeting steps aside on its own after a few seconds.
        .task(id: refreshedAt) {
            guard greeting, streak >= 2 else { return }
            try? await Task.sleep(for: .seconds(8))
            withAnimation(.spring(response: 0.35)) { greeting = false }
        }
    }

    private var likedInterests: Set<DiPoInterest> {
        _ = likedRaw   // read so a change re-renders
        return DiPoInterestStore.liked
    }

    /// A guess worth asking about, for Royal, from recent transactions.
    private var interestGuess: DiPoInterest? {
        _ = declinedRaw
        guard isRoyal else { return nil }
        return DiPoInterest.nextGuess(in: transactions, answered: DiPoInterestStore.answered)
    }

    /// One confirmed interest a day, in turn, for an idea from DiPo — the
    /// listed ones first, then those the user wrote themselves.
    private var interestTip: (preset: DiPoInterest?, custom: String?)? {
        guard isRoyal else { return nil }
        _ = customRaw   // read so a change re-renders
        let liked = DiPoInterest.allCases.filter(likedInterests.contains)
        let custom = DiPoInterestStore.custom
        let count = liked.count + custom.count
        guard count > 0 else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: refreshedAt) ?? 0
        let i = day % count
        return i < liked.count ? (liked[i], nil) : (nil, custom[i - liked.count])
    }

    private func refreshReminder() {
        NotificationManager.refreshCheckInReminders(accountedToday: today != .unknown)
    }
}
