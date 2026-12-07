import XCTest
@testable import DiPo

/// The top of Home: the streak's week, today's missions, DiPo's line about
/// the money and the ladder's track.
@MainActor
final class HomeSceneTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }

    /// Thursday 3 December 2026, mid-morning.
    private var thursday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))!
    }

    private func key(_ day: Int, month: Int = 12) -> String {
        DailyCheckIn.key(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!,
                         calendar: calendar)
    }

    // MARK: The week

    /// Monday to Sunday: logged days ticked, today open until it is
    /// accounted for, the rest of the week still to come.
    func testTheWeekRunsMondayToSundayWithTodayOpen() {
        let week = StreakWeek.days(now: thursday, logged: [key(30, month: 11), key(1), key(2)], answered: [],
                                   calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.map(\.number), [30, 1, 2, 3, 4, 5, 6])
        XCTAssertEqual(week.map(\.state), [.done, .done, .done, .open, .ahead, .ahead, .ahead])
        XCTAssertEqual(week.map(\.isToday), [false, false, false, true, false, false, false])
        XCTAssertEqual(week.first?.label, "Mon")
        XCTAssertEqual(week.last?.label, "Sun")
    }

    /// A day the user said nothing was spent counts like a logged one; a day
    /// that went by unaccounted for is missed; today logged is done.
    func testAnsweredDaysCountAndUnaccountedOnesAreMissed() {
        let week = StreakWeek.days(now: thursday, logged: [key(2), key(3)], answered: [key(1)],
                                   calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(Array(week.map(\.state).prefix(4)), [.missed, .done, .done, .done])
    }

    /// The week starts on Monday whatever the phone's calendar says, and the
    /// days are named in the app's language.
    func testTheWeekStartsOnMondayInIndonesianToo() {
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        let week = StreakWeek.days(now: thursday, logged: [], answered: [],
                                   calendar: sundayFirst, locale: Locale(identifier: "id_ID"))
        XCTAssertEqual(week.first?.number, 30)
        XCTAssertEqual(week.first?.label, "Sen")
        XCTAssertEqual(week.last?.label, "Min")
    }

    func testTheStreakIsSaidInDays() {
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(StreakWeek.length(1), "1 day")
            XCTAssertEqual(StreakWeek.length(12), "12 days")
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(StreakWeek.length(12), "12 hari")
        }
        XCTAssertEqual(StreakWeek.badge(0), "🌱")
        XCTAssertEqual(StreakWeek.badge(3), "🔥")
        XCTAssertEqual(StreakWeek.badge(7), "🏅")
    }

    // MARK: Missions

    private func bill(_ daysLeft: Int) -> DiPoNudge.Bill {
        DiPoNudge.Bill(label: "Listrik", amount: "Rp 350.000", daysLeft: daysLeft, autoRecord: false)
    }

    /// Logging today is always a mission; it is done once today is
    /// accounted for, either way.
    func testLoggingTodayIsAlwaysAMission() {
        LanguageManager.shared.withLanguage(.english) {
            let open = HomeMissions.list(days: HomeDays(streak: 4, today: .unknown), bill: nil,
                                         hasEMoneyCard: false, emoneyLastRead: nil, now: thursday, calendar: calendar)
            XCTAssertEqual(open.map(\.kind), [.log])
            XCTAssertEqual(open[0].state, .open)
            XCTAssertEqual(open[0].detail, "Streak so far: 4 days")

            let fresh = HomeMissions.list(days: HomeDays(streak: 0, today: .unknown), bill: nil,
                                          hasEMoneyCard: false, emoneyLastRead: nil, now: thursday, calendar: calendar)
            XCTAssertEqual(fresh[0].detail, loc("mission.log_start"))

            let logged = HomeMissions.list(days: HomeDays(streak: 5, today: .logged), bill: nil,
                                           hasEMoneyCard: false, emoneyLastRead: nil, now: thursday, calendar: calendar)
            XCTAssertEqual(logged[0].state, .done)
            XCTAssertEqual(logged[0].detail, "Streak kept: 5 days")

            let empty = HomeMissions.list(days: HomeDays(streak: 5, today: .confirmedEmpty), bill: nil,
                                          hasEMoneyCard: false, emoneyLastRead: nil, now: thursday, calendar: calendar)
            XCTAssertEqual(empty[0].state, .done)
            XCTAssertEqual(empty[0].detail, loc("checkin.confirmed"))
        }
    }

    private func missions(_ b: DiPoNudge.Bill) -> [HomeMission] {
        HomeMissions.list(days: HomeDays(), bill: b, hasEMoneyCard: false, emoneyLastRead: nil,
                          now: thursday, calendar: calendar)
    }

    /// A bill joins within three days of falling due, orange from the day
    /// before; further off it isn't today's business.
    func testABillJoinsWithinThreeDays() {
        LanguageManager.shared.withLanguage(.english) {
            let tomorrow = missions(bill(1))
            XCTAssertEqual(tomorrow.map(\.kind), [.log, .bill])
            XCTAssertEqual(tomorrow[1].title, "Pay Listrik")
            XCTAssertEqual(tomorrow[1].detail, "Due tomorrow · Rp 350.000")
            XCTAssertEqual(tomorrow[1].state, .attention)
            XCTAssertEqual(missions(bill(0))[1].state, .attention)
            XCTAssertEqual(missions(bill(3))[1].state, .open)
            XCTAssertEqual(missions(bill(3))[1].detail, "Due in 3 days · Rp 350.000")
            XCTAssertEqual(missions(bill(4)).map(\.kind), [.log])
        }
    }

    /// An e-money card is due a read once a week: never read or a week ago
    /// is a mission, read today is a done one, in between there is none.
    func testAnEMoneyCardIsDueAReadOnceAWeek() {
        let day: (Int) -> Date = { self.calendar.date(byAdding: .day, value: -$0, to: self.thursday)! }
        XCTAssertEqual(HomeMissions.emoneyState(lastRead: nil, now: thursday, calendar: calendar), .open)
        XCTAssertEqual(HomeMissions.emoneyState(lastRead: day(0), now: thursday, calendar: calendar), .done)
        XCTAssertNil(HomeMissions.emoneyState(lastRead: day(3), now: thursday, calendar: calendar))
        XCTAssertEqual(HomeMissions.emoneyState(lastRead: day(7), now: thursday, calendar: calendar), .open)

        LanguageManager.shared.withLanguage(.english) {
            let none = HomeMissions.list(days: HomeDays(), bill: nil, hasEMoneyCard: false,
                                         emoneyLastRead: nil, now: thursday, calendar: calendar)
            XCTAssertFalse(none.contains { $0.kind == .emoney }, "no e-money card, no mission")
            let read = HomeMissions.list(days: HomeDays(today: .logged), bill: bill(1), hasEMoneyCard: true,
                                         emoneyLastRead: day(0), now: thursday, calendar: calendar)
            XCTAssertEqual(read.map(\.kind), [.log, .bill, .emoney])
            XCTAssertEqual(HomeMissions.progress(read), "2 of 3 done")
        }
    }

    /// A read from the e-money sheet is what marks the mission done.
    func testTheSheetNotesARead() {
        let defaults = UserDefaults.standard
        let before = defaults.object(forKey: HomeMissions.emoneyReadKey)
        defer { defaults.set(before, forKey: HomeMissions.emoneyReadKey) }
        HomeMissions.noteEMoneyRead(thursday)
        XCTAssertEqual(defaults.double(forKey: HomeMissions.emoneyReadKey), thursday.timeIntervalSince1970)
    }

    /// Each mission wears its category's circle, as the mock has it.
    func testMissionsWearTheirCategorysColour() {
        let list = HomeMissions.list(days: HomeDays(), bill: bill(1), hasEMoneyCard: true,
                                     emoneyLastRead: nil, now: thursday, calendar: calendar)
        XCTAssertEqual(list.map(\.category), [.food, .bills, .transport])
    }

    /// ADR-003: Home has no picture and no 3D DiPo. He is a card. ADR-014:
    /// the header is the Royal gold picture's, the logo and the wordmark and
    /// the bell over the greeting and one line under it, with no mascot face.
    /// Profile has a tab now, so the photo and the plan's pill left; the name
    /// still opens Profile.
    func testHomeHasNoPictureAndDiPoIsACard() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("DiPo/HomeScene.swift").path))
        let home = try String(contentsOf: root.appendingPathComponent("HomeView.swift"), encoding: .utf8)
        XCTAssertFalse(home.contains("HomeSceneBackdrop"))
        XCTAssertFalse(home.contains("DiPoDragonView"))
        XCTAssertTrue(try String(contentsOf: root.appendingPathComponent("DiPo/DailyCheckIn.swift"), encoding: .utf8)
            .contains("DiPoInsightCard(items:"))
        let header = try String(contentsOf: root.appendingPathComponent("DiPo/HomeCards.swift"), encoding: .utf8)
        XCTAssertTrue(header.contains("DiPoWordmark()"))
        XCTAssertFalse(header.contains("HomeTierPill"), "the plan's pill left the header")
        XCTAssertFalse(header.contains("profileButton"), "Profile is a tab")
        XCTAssertTrue(header.contains("loc(\"home.greeting_sub\")"))
        XCTAssertFalse(header.contains("openProfile"), "the name opens nothing; Profile is its tab")
        XCTAssertFalse(header.contains("DiPoFace("))
        XCTAssertFalse(header.contains("Image(\"DiPoMascot\")"))
    }

    // MARK: DiPo's line
    // MARK: DiPo's line

    private func nudge(_ id: String, _ action: DiPoNudge.Action) -> DiPoNudge {
        DiPoNudge(id: id, mood: .info, exclamation: "Psst", text: "Bill due", action: action, link: "")
    }

    private func line(_ id: String, title: String = "", text: String) -> DiPoLine {
        DiPoLine(id: id, mood: .info, exclamation: "", title: title, text: text)
    }

    /// A reminder that can't wait comes first, then what Smart Budget
    /// noticed. Royal's "more tomorrow" line stays in Ask DiPo.
    func testDiPoCardSaysRemindersThenInsights() {
        let items = DiPoInsightCard.items(
            nudges: [nudge("bill", .bills)],
            lines: [line("insight-Food", title: "Food is up", text: "Try fewer snacks"),
                    line("insight-One", text: "One sentence"),
                    line("royal-2", text: "2 more for Royal")],
            hasLogged: true)
        XCTAssertEqual(items.map(\.id), ["bill", "insight-Food", "insight-One"])
        XCTAssertEqual(items[0].action, .bills, "a reminder opens where it points")
        XCTAssertNil(items[1].action, "an insight opens Ask DiPo")
        XCTAssertEqual(items[1].title, "Food is up")
        XCTAssertEqual(items[1].detail, "Try fewer snacks")
        XCTAssertEqual(items[2].title, "One sentence", "a single sentence is the title")
        XCTAssertNil(items[2].detail)
    }

    /// With no insight yet he gives the day's tip; with nothing logged he
    /// makes nothing up and asks for a first transaction instead.
    func testDiPoCardMakesNothingUp() {
        LanguageManager.shared.withLanguage(.indonesian) {
            let tip = DiPoInsightCard.items(nudges: [], lines: [line("tip-3", text: "Tunggu satu malam.")],
                                            hasLogged: true)
            XCTAssertEqual(tip.map(\.title), ["Tips hari ini"])
            XCTAssertEqual(tip.first?.detail, "Tunggu satu malam.")

            let empty = DiPoInsightCard.items(nudges: [nudge("bill", .bills)],
                                              lines: [line("insight-Food", text: "Food is up")],
                                              hasLogged: false)
            XCTAssertEqual(empty.map(\.id), ["bill", "empty"], "no insight is drawn from no data")
            XCTAssertEqual(empty.last?.title, "Belum ada cukup data untuk membuat insight.")
            XCTAssertEqual(empty.last?.detail, "Catat transaksi dulu, ya.")
        }
    }

    // MARK: The ladder's track

    /// The green reaches the current stop and on toward the next by that
    /// step's progress; all done fills the line.
    func testTheTrackReachesTheCurrentStep() {
        var i = LadderInputs()
        i.monthlyIncome = 4_000_000
        i.monthlyConsumption = 3_200_000
        i.monthlyEssentials = 2_400_000
        i.cash = 3_000_000
        i.liquidHoldings = 1_320_000
        let emergency = FinancialLadder.evaluate(i)
        XCTAssertEqual(emergency.current, .emergency)
        XCTAssertEqual(LadderTrack.reach(emergency), (2 + 0.6) / 4, accuracy: 0.001)

        i.cash = 6_000_000
        i.investedMonthly = 400_000
        i.pensionValue = 1_000_000
        let done = FinancialLadder.evaluate(i)
        XCTAssertNil(done.current)
        XCTAssertEqual(LadderTrack.reach(done), 1)

        i.monthlyConsumption = 4_500_000
        let first = FinancialLadder.evaluate(i)
        XCTAssertEqual(first.current, .spending)
        XCTAssertLessThan(LadderTrack.reach(first), 0.25)
    }

    /// The ladder's track is drawn once. Plan drew it a second time; it
    /// keeps a row that opens the full ladder. Home shows the step as
    /// ChatGPT drew it, five dots (HomeLadderCard).
    func testTheLadderIsDrawnOnce() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let fm = FileManager.default
        var drawn: [String] = []
        for dir in [root, root.appendingPathComponent("DiPo")] {
            for name in try fm.contentsOfDirectory(atPath: dir.path) where name.hasSuffix(".swift") {
                let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
                for line in text.components(separatedBy: "\n") {
                    let code = line.components(separatedBy: "//").first ?? line
                    if code.contains("LadderTrack(result:") { drawn.append(name) }
                }
            }
        }
        XCTAssertEqual(drawn, ["MoneyRunway.swift"])
        XCTAssertTrue(try file("HomeView.swift").contains("HomeLadderCard(ladder: ladder"))
        let plan = try String(contentsOf: root.appendingPathComponent("PlanView.swift"), encoding: .utf8)
        XCTAssertTrue(plan.contains("vm.planPath.append(PlanRoute.ladder)"), "Plan still opens the ladder")
    }

    // MARK: The first screen

    private func file(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The money comes straight after the greeting (and the one attention
    /// slot), then the quick actions and DiPo's card as the Royal gold
    /// picture has them (ADR-014), then the period, the ladder and the list.
    /// The spending ring left Home (ADR-019). In build 189 the streak and the
    /// missions were two cards above it, so the first screen held no money
    /// at all. They open from the flame now, and neither layout lists them.
    func testTheMoneyComesFirst() throws {
        let home = try file("HomeView.swift")
        let phone = home.components(separatedBy: "if !hasCards {").dropFirst().first?
            .components(separatedBy: "} else {").dropFirst().first?
            .components(separatedBy: "Spacer(minLength: 120)").first ?? ""
        let order = ["attentionCards", "moneyTop", "quickActions", "dipoSection",
                     "flowCard", "standingCard", "transactionsCard"]
        let at = order.map { phone.range(of: $0)?.lowerBound }
        XCTAssertFalse(at.contains(nil), "the phone column lists \(order)")
        XCTAssertEqual(at.compactMap { $0 }, at.compactMap { $0 }.sorted(), "in this order")
        XCTAssertFalse(home.contains("spendingCard"), "the spending ring left Home (ADR-019)")
        XCTAssertFalse(home.contains("StreakCard("), "the streak's week is in the flame's sheet")
        XCTAssertFalse(home.contains("MissionsCard("), "the missions are in the flame's sheet")
        XCTAssertTrue(home.contains("TodaySheet(days: homeDays, missions: homeMissions"))
        // With the missions off the page, DiPo says the bill on it again.
        XCTAssertTrue(home.contains("bill: dipoBill,"))
    }

    /// The flame is a button that opens the sheet, its figure is never cut
    /// short ("🔥 …" in build 189), and it greys until today is accounted for.
    func testTheFlameOpensTodayAndShowsItsFigure() throws {
        let header = try file("DiPo/HomeCards.swift")
        XCTAssertTrue(header.contains("onStreak()"))
        XCTAssertTrue(header.contains(".fixedSize()"))
        XCTAssertTrue(header.contains(".grayscale(todayDone ? 0 : 1)"))
        XCTAssertTrue(header.contains(".layoutPriority(1)"))
    }

    /// The category filter is a menu on the list's title, not a grid of
    /// tiles over it, and net worth sits in Wallet under the accounts: Home
    /// keeps to the money to spend now.
    func testTheFilterIsAMenuAndNetWorthIsInWallet() throws {
        let home = try file("HomeView.swift")
        XCTAssertFalse(home.contains("CategoryFilterBar("))
        XCTAssertFalse(home.contains("home.net_worth"))
        XCTAssertTrue(home.contains("onFilter:"))
        XCTAssertTrue(try file("DiPo/HomeTransactions.swift").contains("Menu {"))
        XCTAssertTrue(try file("CardManagementView.swift").contains("WalletNetWorth(cards: vm.cards)"))
        let offered = TransactionSection.filterCategories
        XCTAssertEqual(Set(offered).count, offered.count, "each category once")
        XCTAssertTrue(offered.contains(.food) && offered.contains(.salary))
    }

    /// Wallet shows net worth only where it says something the pockets
    /// don't (there are debts) and to whom it may (Royal's goals and debts).
    func testNetWorthShowsWithDebtsAndAccess() {
        var parts = NetWorthParts()
        parts.balance = 1_000
        XCTAssertFalse(WalletNetWorth.shows(parts, canSee: true), "no debts: only the cash total again")
        parts.liabilities = 400
        XCTAssertTrue(WalletNetWorth.shows(parts, canSee: true))
        XCTAssertFalse(WalletNetWorth.shows(parts, canSee: false))
    }

    /// The total is the hero (ADR-003, ADR-008, ADR-014): a card of its own
    /// with the large title figure, its line and the range under it, still
    /// hideable, and shown with one account too; the accounts follow as
    /// chips, and both open Wallet.
    func testTheTotalIsTheHero() throws {
        let hero = try file("DiPo/HomeDesign.swift")
        XCTAssertTrue(hero.contains(".font(.system(.largeTitle, weight: .bold).monospacedDigit())"))
        XCTAssertTrue(hero.contains("AppTheme.cardDark"))
        XCTAssertTrue(hero.contains("hidden.toggle()"))
        let home = try file("HomeView.swift")
        XCTAssertTrue(home.contains("HomeBalanceHero(total: worth.balance"))
        XCTAssertTrue(home.contains("HomeAccountChips(vm: vm"))
        XCTAssertFalse(home.contains("if showsTotalRow"), "the hero is there with one account too")
        XCTAssertTrue(hero.contains("HomeRangePicker(range: $range)"))
        XCTAssertEqual(home.components(separatedBy: "onOpen: { vm.openWallet() }").count - 1, 2,
                       "the total's arrow and the chips")
    }

    // MARK: Words

    func testEveryNewStringIsInBothLanguages() {
        let keys = ["streak.title", "streak.days", "streak.day_one", "streak.a11y", "streak.a11y_week", "streak.a11y_open", "home.filter_category", "home.all_categories",
                    "mission.title", "mission.sub", "mission.progress", "mission.log", "mission.log_start",
                    "mission.log_keep", "mission.log_kept", "mission.bill", "mission.due_today",
                    "mission.due_tomorrow", "mission.due_in", "mission.emoney", "mission.emoney_how",
                    "mission.emoney_done", "mission.a11y_done", "mission.a11y_open",
                    "dipo.card_empty_title", "dipo.card_empty", "dipo.card_tip",
                    "ladder.short.spending", "ladder.short.debt", "ladder.short.emergency",
                    "ladder.short.investing", "ladder.short.future",
                    "dipo.assistant", "dipo.get_tips", "home.vs_last_month", "home.over_short",
                    "home.ladder_step", "home.open_wallet", "home.total_balance", "home.this_period",
                    "tab.bar_stats", "tab.bar_plan", "home.greeting_sub",
                    "home.range_1m", "home.range_3m", "home.range_6m", "home.range_1y",
                    "home.range_1m_a11y", "home.range_3m_a11y", "home.range_6m_a11y", "home.range_1y_a11y",
                    "home.vs_3_months", "home.vs_6_months", "home.vs_last_year",
                    "home.quick_scan", "home.quick_scan_sub", "home.quick_more", "home.quick_more_sub",
                    "home.more_search"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(key) in \(language)") }
            }
        }
    }
}
