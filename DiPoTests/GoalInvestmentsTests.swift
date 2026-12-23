import XCTest
import SwiftData
@testable import DiPo

/// A savings goal kept in investments counts them at today's price.
///
/// A goal saved in shares held at two brokers said a sum typed in once, while
/// the shares sat on the Investments screen: the goal never moved with the
/// price, and Home counted the same money twice — once in the goal, once in
/// the portfolio.
@MainActor
final class GoalInvestmentsTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func holding(_ name: String, _ type: InvestmentType = .stock,
                         units: Double, boughtAt: Double, price: Double) -> InvestmentHolding {
        let h = InvestmentHolding(type: type, name: name, symbol: "TLKM", currency: "IDR",
                                  lastPrice: price, prevClose: price)
        context.insert(h)
        let lot = InvestmentLot(kind: .buy, units: units, pricePerUnit: boughtAt)
        context.insert(lot)
        h.lots.append(lot)
        return h
    }

    private func holiday(saved: Double = 0, due: Date? = nil) -> SavingsGoal {
        let g = SavingsGoal(name: "Holiday", emoji: "✈️", targetAmount: 120_000_000, savedAmount: saved,
                            targetDate: due, monthlyContribution: 1_000_000)
        context.insert(g)
        return g
    }

    /// Broker A: 8.000 shares bought at 4.100, now 2.750. Broker B: 1.500 at 5.200, now 4.800.
    private func brokers() -> (ajaib: InvestmentHolding, brights: InvestmentHolding) {
        (holding("Broker A", units: 8_000, boughtAt: 4_100, price: 2_750),
         holding("Broker B", units: 1_500, boughtAt: 5_200, price: 4_800))
    }

    // MARK: Counting them

    func testAGoalKeptInSharesCountsThemAtTodaysPrice() throws {
        let goal = holiday()
        let b = brokers()
        goal.keep(in: [b.ajaib, b.brights])
        try context.save()

        XCTAssertTrue(goal.isInvested)
        XCTAssertEqual(goal.investedValue, 22_000_000 + 7_200_000, accuracy: 0.5)
        XCTAssertEqual(goal.investedCost, 32_800_000 + 7_800_000, accuracy: 0.5)
        XCTAssertEqual(goal.currentValue, 29_200_000, accuracy: 0.5)
        XCTAssertEqual(goal.progress, 29_200_000.0 / 120_000_000, accuracy: 1e-9)
        XCTAssertEqual(goal.remaining, 90_800_000, accuracy: 0.5)
        XCTAssertEqual(goal.monthsToGoal, 91, "from today's value and the monthly plan, no return guessed")
    }

    func testThePriceMovesTheGoal() throws {
        let goal = holiday()
        let b = brokers()
        goal.keep(in: [b.ajaib])
        try context.save()
        let before = goal.progress

        b.ajaib.lastPrice = 4_100
        XCTAssertEqual(goal.currentValue, 32_800_000, accuracy: 0.5)
        XCTAssertGreaterThan(goal.progress, before)
    }

    /// The goal's own cash and its investments add up; net worth takes only
    /// the cash from the goal, because the investments line already has them.
    func testCashAndInvestmentsAddUpButNetWorthCountsThemOnce() throws {
        let goal = holiday(saved: 5_000_000)
        let b = brokers()
        goal.keep(in: [b.ajaib])
        try context.save()

        XCTAssertEqual(goal.currentValue, 5_000_000 + 22_000_000, accuracy: 0.5)
        XCTAssertEqual(goal.netWorthContribution(from: []), 5_000_000, accuracy: 0.5)
    }

    // MARK: One goal per holding

    func testAHoldingIsKeptForOneGoalAtATime() throws {
        let trip = holiday()
        let house = SavingsGoal(name: "Rumah", emoji: "🏠", targetAmount: 300_000_000)
        context.insert(house)
        let b = brokers()
        trip.keep(in: [b.ajaib, b.brights])
        try context.save()

        house.keep(in: [b.ajaib])
        try context.save()

        XCTAssertTrue(b.ajaib.goal === house, "it moves")
        XCTAssertEqual(trip.holdings.map(\.name), ["Broker B"])
        XCTAssertEqual(trip.investedValue, 7_200_000, accuracy: 0.5, "and stops counting for the goal it left")

        trip.keep(in: [])
        try context.save()
        XCTAssertNil(b.brights.goal)
        XCTAssertFalse(trip.isInvested)
    }

    func testDeletingTheGoalLeavesItsInvestments() throws {
        let goal = holiday()
        let b = brokers()
        goal.keep(in: [b.ajaib, b.brights])
        try context.save()

        context.delete(goal)
        try context.save()

        let left = try context.fetch(FetchDescriptor<InvestmentHolding>())
        XCTAssertEqual(left.count, 2)
        XCTAssertTrue(left.allSatisfy { $0.goal == nil })
    }

    func testDeletingAHoldingTakesItOffTheGoal() throws {
        let goal = holiday()
        let b = brokers()
        goal.keep(in: [b.ajaib, b.brights])
        try context.save()

        context.delete(b.ajaib)
        try context.save()

        XCTAssertEqual(goal.holdings.map(\.name), ["Broker B"])
        XCTAssertEqual(goal.currentValue, 7_200_000, accuracy: 0.5)
    }

    // MARK: Prices that can fall back

    /// At the target on today's price is not the goal done: the card says so,
    /// and the goal waits to be marked done.
    func testReachingTheTargetOnTodaysPrice() throws {
        let goal = SavingsGoal(name: "Motor", emoji: "🛵", targetAmount: 20_000_000)
        context.insert(goal)
        let b = brokers()
        goal.keep(in: [b.ajaib])
        try context.save()

        XCTAssertTrue(goal.reachedOnTodaysPrice)
        XCTAssertFalse(goal.isCompleted)

        let gold = holding("Emas", .gold, units: 20, boughtAt: 1_500_000, price: 1_600_000)
        goal.keep(in: [gold])
        try context.save()
        XCTAssertEqual(goal.progress, 1, "gold alone reaches it too")
        XCTAssertFalse(goal.reachedOnTodaysPrice, "but gold isn't counted as a price that swings")
    }

    /// Within two years of its date, the goal says what a 20% fall would take
    /// off. Further out there is time for prices to come back.
    func testAFallIsSpelledOutNearTheDate() throws {
        let now = Date(timeIntervalSince1970: 1_793_232_000)   // 29 Oct 2026
        let soon = Calendar.current.date(byAdding: .month, value: 18, to: now)!
        let goal = holiday(due: soon)
        let b = brokers()
        goal.keep(in: [b.ajaib, b.brights])
        try context.save()

        let note = try XCTUnwrap(goal.fallNote(now: now))
        XCTAssertEqual(note.date, soon)
        XCTAssertEqual(note.loss, 29_200_000 * 0.2, accuracy: 0.5)

        goal.targetDate = Calendar.current.date(byAdding: .month, value: 36, to: now)
        XCTAssertNil(goal.fallNote(now: now), "three years out")

        goal.targetDate = nil
        XCTAssertNil(goal.fallNote(now: now), "no date of its own, and the plan reaches it in over seven years")
    }

    // MARK: On the card

    /// The card names what the goal is kept in, in a word: the kind when
    /// there is one, "Investments" for a mix.
    func testItsKindInAWord() throws {
        let goal = holiday()
        let b = brokers()
        goal.keep(in: [b.ajaib, b.brights])
        try context.save()
        XCTAssertEqual(goal.investedKindLabel, InvestmentType.stock.displayName)

        let gold = holding("Emas", .gold, units: 2, boughtAt: 1_500_000, price: 1_600_000)
        goal.keep(in: [b.ajaib, gold])
        try context.save()
        XCTAssertEqual(goal.investedKindLabel, loc("savings.invest_kinds"))
    }

    // MARK: Prices

    /// Opening a goal fetches only prices older than a quarter of an hour, and
    /// never one the person keeps by hand.
    func testOnlyStalePricesAreFetched() {
        let now = Date(timeIntervalSince1970: 1_793_232_000)
        let b = brokers()
        b.ajaib.priceUpdatedAt = now.addingTimeInterval(-5 * 60)
        b.brights.priceUpdatedAt = now.addingTimeInterval(-40 * 60)
        let never = holding("Bibit", units: 100, boughtAt: 5_000, price: 5_200)
        let byHand = holding("Emas", .gold, units: 2, boughtAt: 1_500_000, price: 1_600_000)
        XCTAssertFalse(byHand.isAutoPriced, "gold typed in by hand")

        let stale = GoalPrices.stale([b.ajaib, b.brights, never, byHand], now: now).map(\.name)
        XCTAssertEqual(Set(stale), ["Broker B", "Bibit"])
    }

    // MARK: Backup

    /// A backup carries the goal a holding is kept for; one from before goals
    /// could be kept in investments reads as kept for none.
    func testABackupCarriesTheGoalAHoldingIsKeptFor() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let old = Data("""
            {"id":"\(UUID().uuidString)","typeRaw":"stock","name":"Broker A","symbol":"TLKM","currency":"IDR",
             "createdAt":"2026-01-05T05:00:00Z","lastPrice":2750,"prevClose":2700,"manualPrice":false,
             "priceHistory":[],"sortOrder":0,"lots":[]}
            """.utf8)
        XCTAssertNil(try decoder.decode(BackupHolding.self, from: old).goalID)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let goalID = UUID()
        let h = BackupHolding(id: UUID().uuidString, typeRaw: "stock", name: "Broker A", symbol: "TLKM", currency: "IDR",
                              createdAt: now(), lastPrice: 2_750, prevClose: 2_700, priceUpdatedAt: nil,
                              manualPrice: false, priceHistory: [], sortOrder: 0, lots: [], goalID: goalID)
        XCTAssertEqual(try decoder.decode(BackupHolding.self, from: encoder.encode(h)).goalID, goalID)
    }

    private func now() -> Date { Date(timeIntervalSince1970: 1_793_232_000) }

    // MARK: Words

    func testTheWordsAreInBothLanguages() {
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in ["savings.reached_today_price", "savings.invest_kinds", "savings.invest_title",
                            "savings.invest_empty", "savings.invest_choose", "savings.invest_change",
                            "savings.invest_worth", "savings.invest_cost", "savings.invest_how",
                            "savings.invest_fall", "savings.invest_pick_title", "savings.invest_pick_sub",
                            "savings.invest_for_other", "savings.invest_cash_title", "savings.invest_cash_msg",
                            "savings.invest_cash_yes", "savings.invest_cash_no", "savings.already_cash_hint",
                            "savings.invest_deposit_hint"] {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                }
                let fall = String(format: loc("savings.invest_fall"), "Apr 2028", "Rp 5.840.000")
                XCTAssertTrue(fall.contains("Apr 2028") && fall.contains("Rp 5.840.000") && fall.contains("20%"), fall)
            }
        }
    }

    /// Royal has ended (the rule Fahmi set for a Pengeluaran Bulanan's link,
    /// 2026-12-21, ADR-052): the goal's investments keep counting, but the
    /// button wears Royal's gold padlock and opens the plans page instead of
    /// the picker.
    func testWithoutRoyalTheInvestmentsCantBeChanged() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let wishlist = try String(contentsOf: root.appendingPathComponent("WishlistView.swift"), encoding: .utf8)
        XCTAssertTrue(wishlist.contains("private var investmentsLocked: Bool { !pm.canAccess(.investments) }"))
        XCTAssertTrue(wishlist.contains("GoalInvestmentsCard(goal: goal, locked: investmentsLocked)"))
        XCTAssertTrue(wishlist.contains("if investmentsLocked { showPaywall = true } else { choosingHoldings = true }"))

        let card = try String(contentsOf: root.appendingPathComponent("DiPo/GoalInvestments.swift"), encoding: .utf8)
        let start = try XCTUnwrap(card.range(of: "struct GoalInvestmentsCard: View"))
        let body = String(card[start.upperBound...].prefix(3200))
        XCTAssertTrue(body.contains("Image(systemName: \"lock.fill\")"))
        XCTAssertTrue(body.contains(".foregroundStyle(PremiumPlan.royal.color)"), "the padlock is Royal's gold")

        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("savings.invest_locked"),
                           "Mengubah investasi tujuan ini perlu Royal. Nilainya tetap dihitung untuk tujuanmu.")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(loc("savings.invest_locked"),
                           "Changing these investments needs Royal. Their value still counts toward the goal.")
        }
    }

    /// The investments are still counted at today's price without Royal.
    func testAnInvestedGoalStillCountsWithoutRoyal() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
        }
        PremiumManager.shared.plan = .free
        UserSession.shared.userID = "royal-ended"
        XCTAssertFalse(PremiumManager.shared.canAccess(.investments))

        let g = holiday()
        let h = holding("Broker A", units: 100, boughtAt: 2_500, price: 2_750)
        g.holdings.append(h)
        XCTAssertTrue(g.isInvested)
        XCTAssertEqual(g.investedValue, 275_000, accuracy: 0.01)
    }
}
