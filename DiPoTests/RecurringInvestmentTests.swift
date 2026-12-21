import XCTest
import SwiftData
@testable import DiPo

/// A monthly expense that buys an investment: Fahmi's monthly saving into
/// Pegadaian gold debited his account but never added grams (2026-12-14). Each
/// charge of a linked plan now also adds a Buy lot to the holding.
@MainActor
final class RecurringInvestmentTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private let buyKey = "gold.pegadaianBuyPerGram"
    private var savedBuy: Any?

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        context = ModelContext(container)
        savedBuy = UserDefaults.standard.object(forKey: buyKey)
        UserDefaults.standard.removeObject(forKey: buyKey)
    }

    override func tearDownWithError() throws {
        if let savedBuy { UserDefaults.standard.set(savedBuy, forKey: buyKey) }
        else { UserDefaults.standard.removeObject(forKey: buyKey) }
        context = nil
        container = nil
    }

    // MARK: Helpers

    private func makeCard() -> BankCard {
        let c = BankCard(holderName: "Tabungan", cardNumber: "4111111111111111",
                         balance: 5_000_000, expireDate: "11/29",
                         gradientStart: "#000000", gradientEnd: "#111111",
                         sortOrder: 0, currency: "IDR")
        context.insert(c)
        return c
    }

    private func makeGold(buyback: Double = 2_000_000) -> InvestmentHolding {
        let h = InvestmentHolding(type: .gold, name: "Tabungan Emas", symbol: GoldFeed.symbol,
                                  currency: "IDR", lastPrice: buyback, prevClose: buyback)
        context.insert(h)
        return h
    }

    /// Day 1, so this month's due date has always arrived.
    private func makePlan(on card: BankCard, buying holding: InvestmentHolding?,
                          lastChargedMonthsAgo: Int) -> RecurringExpense {
        let e = RecurringExpense(label: "Nabung emas", amount: 250_000, dayOfMonth: 1,
                                 category: .commitment, currency: "IDR", cardID: card.id)
        e.createdAt = cal.date(byAdding: .month, value: -6, to: .now)!
        let last = cal.date(byAdding: .month, value: -lastChargedMonthsAgo, to: .now)!
        e.lastChargedMonth = cal.component(.month, from: last)
        e.lastChargedYear = cal.component(.year, from: last)
        e.holdingID = holding?.id
        context.insert(e)
        return e
    }

    private func charges(_ card: BankCard) -> [TxRecord] {
        card.transactions.filter { $0.notes == "tx.note.recurring_auto" }.sorted { $0.date < $1.date }
    }

    // MARK: The engine

    func testALinkedPlanAddsTheGramsThePaymentBought() throws {
        let card = makeCard()
        let gold = makeGold()
        GoldPricing.rememberSavingsBuyPrice(2_080_000)
        _ = makePlan(on: card, buying: gold, lastChargedMonthsAgo: 1)
        try context.save()

        RecurringExpenseEngine.processIfNeeded(context: context)

        let tx = try XCTUnwrap(charges(card).first)
        XCTAssertEqual(charges(card).count, 1)
        XCTAssertEqual(tx.amount, -250_000)
        XCTAssertEqual(tx.category, .investment, "Buying gold is investing, wherever the plan was filed")

        XCTAssertEqual(gold.lots.count, 1)
        let lot = try XCTUnwrap(gold.lots.first)
        XCTAssertEqual(lot.kind, .buy)
        // Rp 250.000 at Pegadaian's buy price of Rp 2.080.000 a gram
        // (0,120192 g), kept to 0,0001 g and rounded down.
        XCTAssertEqual(lot.units, 0.1201, accuracy: 1e-12)
        XCTAssertEqual(lot.units * lot.pricePerUnit, 250_000, accuracy: 0.01,
                       "The cost basis is the whole payment")
        XCTAssertEqual(lot.linkedCardTxID, tx.id.uuidString)
        XCTAssertEqual(lot.date, tx.date)
        XCTAssertEqual(lot.note, "Nabung emas")

        RecurringExpenseEngine.processIfNeeded(context: context)
        XCTAssertEqual(gold.lots.count, 1, "A month is bought once")
        XCTAssertEqual(charges(card).count, 1)
    }

    /// Months the app wasn't opened are caught up, a purchase for each.
    /// Royal has ended (2026-12-21, Fahmi): a link made on Royal keeps buying
    /// every month; only changing it is locked, in the form.
    func testALinkKeepsBuyingAfterRoyalEnds() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
        }
        PremiumManager.shared.plan = .free
        UserSession.shared.userID = "royal-ended"
        XCTAssertFalse(PremiumManager.shared.canAccess(.investments))

        let card = makeCard()
        let gold = makeGold()
        GoldPricing.rememberSavingsBuyPrice(2_080_000)
        _ = makePlan(on: card, buying: gold, lastChargedMonthsAgo: 1)
        try context.save()

        RecurringExpenseEngine.processIfNeeded(context: context)

        XCTAssertEqual(charges(card).count, 1)
        XCTAssertEqual(gold.lots.count, 1, "The monthly buy goes on without Royal")
    }

    /// Without Royal the linked row shows Royal's padlock and opens the plans
    /// page; the sheet that changes or removes the link never opens.
    func testWithoutRoyalTheLinkCantBeChanged() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("RecurringExpense.swift"), encoding: .utf8)
        XCTAssertTrue(src.contains("private var investmentLinkLocked: Bool { !pm.canAccess(.investments) }"))
        let section = try XCTUnwrap(src.range(of: "private var investmentSection: some View"))
        let body = String(src[section.upperBound...].prefix(2400))
        XCTAssertTrue(body.contains("if investmentLinkLocked { showPaywall = true } else { showBuySheet = true }"))
        XCTAssertTrue(body.contains("investmentLinkLocked ? \"lock.fill\" : \"chevron.right\""))
        XCTAssertTrue(body.contains("investmentLinkLocked ? PremiumPlan.royal.color : AppTheme.textSecondary"),
                      "the padlock is Royal's gold")
        XCTAssertTrue(body.contains("PaywallView()"))
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("recurring.link_locked"),
                           "Mengubah tautan ini perlu Royal. Pembelian bulanannya tetap berjalan.")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(loc("recurring.link_locked"),
                           "Changing this link needs Royal. It keeps buying every month.")
        }
    }

    func testEveryMissedMonthIsBought() throws {
        let card = makeCard()
        let gold = makeGold()
        _ = makePlan(on: card, buying: gold, lastChargedMonthsAgo: 3)
        try context.save()

        RecurringExpenseEngine.processIfNeeded(context: context)

        let txs = charges(card)
        XCTAssertEqual(txs.count, 3)
        XCTAssertEqual(gold.lots.count, 3)
        XCTAssertEqual(Set(gold.lots.map(\.linkedCardTxID)), Set(txs.map(\.id.uuidString)))
        // No buy price yet: the holding's own price.
        XCTAssertEqual(gold.lots.map(\.units), [0.125, 0.125, 0.125])
    }

    /// With no price there is nothing to work units out from: the payment is
    /// still recorded, and nothing is made up.
    func testNoPriceStillChargesButAddsNothing() throws {
        let card = makeCard()
        let fund = InvestmentHolding(type: .mutualFund, name: "Reksa dana", currency: "IDR", lastPrice: 0)
        context.insert(fund)
        _ = makePlan(on: card, buying: fund, lastChargedMonthsAgo: 1)
        try context.save()

        RecurringExpenseEngine.processIfNeeded(context: context)

        XCTAssertEqual(charges(card).count, 1)
        XCTAssertEqual(charges(card).first?.category, .investment)
        XCTAssertTrue(fund.lots.isEmpty)
    }

    func testAPlanThatBuysNothingIsAnOrdinaryBill() throws {
        let card = makeCard()
        let gold = makeGold()
        _ = makePlan(on: card, buying: nil, lastChargedMonthsAgo: 1)
        try context.save()

        RecurringExpenseEngine.processIfNeeded(context: context)

        XCTAssertEqual(charges(card).count, 1)
        XCTAssertEqual(charges(card).first?.category, .commitment)
        XCTAssertTrue(gold.lots.isEmpty)
    }

    /// A deleted holding leaves the plan paying, as a bill.
    func testAHoldingThatIsGoneLeavesAnOrdinaryBill() throws {
        let card = makeCard()
        let plan = makePlan(on: card, buying: nil, lastChargedMonthsAgo: 1)
        plan.holdingID = UUID()
        try context.save()

        RecurringExpenseEngine.processIfNeeded(context: context)

        XCTAssertEqual(charges(card).count, 1)
        XCTAssertEqual(charges(card).first?.category, .commitment)
    }

    // MARK: Price and units

    func testPegadaianGoldIsBoughtAtItsBuyPrice() {
        let gold = makeGold(buyback: 2_000_000)
        XCTAssertEqual(RecurringInvestment.unitPrice(for: gold, savingsBuyPrice: 2_080_000), 2_080_000)
        // None remembered: the buyback price.
        XCTAssertEqual(RecurringInvestment.unitPrice(for: gold, savingsBuyPrice: 0), 2_000_000)
        // Not believable next to today's buyback price: an old one.
        XCTAssertEqual(RecurringInvestment.unitPrice(for: gold, savingsBuyPrice: 2_600_000), 2_000_000)
        XCTAssertEqual(RecurringInvestment.unitPrice(for: gold, savingsBuyPrice: 1_900_000), 2_000_000)

        // Only Pegadaian savings gold has that buy price.
        let bar = InvestmentHolding(type: .gold, name: "Antam", symbol: "antam", currency: "IDR",
                                    lastPrice: 2_120_000)
        XCTAssertEqual(RecurringInvestment.unitPrice(for: bar, savingsBuyPrice: 2_080_000), 2_120_000)
        let deposit = InvestmentHolding(type: .deposit, name: "Deposito", currency: "IDR")
        XCTAssertEqual(RecurringInvestment.unitPrice(for: deposit, savingsBuyPrice: 2_080_000), 1)
    }

    func testUnitsAreKeptToATenThousandthRoundedDown() {
        XCTAssertEqual(RecurringInvestment.units(cost: 250_000, price: 2_080_000, type: .gold), 0.1201, accuracy: 1e-12)
        XCTAssertEqual(RecurringInvestment.units(cost: 260_000, price: 2_600_000, type: .gold), 0.1, accuracy: 1e-12)
        XCTAssertEqual(RecurringInvestment.units(cost: 250_000, price: 0, type: .gold), 0)
        XCTAssertEqual(RecurringInvestment.units(cost: 500_000, price: 1, type: .deposit), 500_000)
    }

    func testThePegadaianBuyPriceIsKeptFromTheFeed() {
        XCTAssertEqual(GoldPricing.savingsBuyPrice, 0)
        GoldPricing.rememberSavingsBuyPrice(2_080_000)
        GoldPricing.rememberSavingsBuyPrice(0)
        XCTAssertEqual(GoldPricing.savingsBuyPrice, 2_080_000, "A refresh without one changes nothing")
    }

    func testStocksAreNotOffered() {
        XCTAssertFalse(RecurringInvestment.canBuy(InvestmentHolding(type: .stock, name: "BBRI", currency: "IDR")))
        XCTAssertTrue(RecurringInvestment.canBuy(makeGold()))
        XCTAssertTrue(RecurringInvestment.canBuy(InvestmentHolding(type: .mutualFund, name: "RD", currency: "IDR")))
    }

    // MARK: The form

    func testLinkingFilesThePlanAsInvesting() {
        let vm = RecurringExpenseViewModel()
        vm.formCategory = .bills
        let id = UUID()
        vm.buy(id)
        XCTAssertEqual(vm.formHoldingID, id)
        XCTAssertEqual(vm.formCategory, .investment)
        vm.buy(nil)
        XCTAssertNil(vm.formHoldingID)
        XCTAssertEqual(vm.formCategory, .commitment)

        let card = makeCard()
        let plan = makePlan(on: card, buying: makeGold(), lastChargedMonthsAgo: 1)
        vm.loadForEdit(plan, cards: [card])
        XCTAssertEqual(vm.formHoldingID, plan.holdingID)
        vm.resetForm()
        XCTAssertNil(vm.formHoldingID)
    }

    /// The line under the row (ChatGPT, dipo-mcp PR #41): the grams or the
    /// sum is the figure set in bold, a figure never breaks across a line, and
    /// a holding with no price says so apart from an estimate.
    func testTheLineUnderTheRowNamesItsFigure() throws {
        let saved = LanguageManager.shared.current
        defer { LanguageManager.shared.current = saved }
        LanguageManager.shared.current = .indonesian
        let gold = makeGold(buyback: 2_000_000)

        guard case let .estimate(text, figure?) = RecurringInvestment.buyLine(
            for: gold, amount: 250_000, currency: "IDR", savingsBuyPrice: 2_080_000) else {
            return XCTFail("gold with a price gives an estimate")
        }
        XCTAssertEqual(figure, "0,1201\u{00A0}gr")
        XCTAssertTrue(text.contains(figure), text)
        XCTAssertTrue(text.contains("Rp\u{00A0}2.080.000/\u{2060}gr"), text)
        XCTAssertFalse(text.contains("Rp 2"), "never \"Rp\" at a line's end and the number on the next")

        let deposit = InvestmentHolding(type: .deposit, name: "Deposito Contoh", currency: "IDR")
        guard case let .estimate(sumText, sum?) = RecurringInvestment.buyLine(
            for: deposit, amount: 250_000, currency: "IDR") else {
            return XCTFail("a deposit gives the sum")
        }
        XCTAssertEqual(sum, "Rp\u{00A0}250.000")
        XCTAssertEqual(sumText, "Tiap pembayaran menambah Rp\u{00A0}250.000 ke Deposito Contoh.")

        let fund = InvestmentHolding(type: .mutualFund, name: "Reksa Dana Contoh", currency: "IDR", lastPrice: 0)
        XCTAssertEqual(RecurringInvestment.buyLine(for: fund, amount: 250_000, currency: "IDR"),
                       .noPrice(loc("recurring.buys_no_price")))
        XCTAssertEqual(RecurringInvestment.buyLine(for: gold, amount: 0, currency: "IDR"),
                       .estimate("Tiap pembayaran juga ditambahkan ke investasi ini.", figure: nil))
    }

    // MARK: Backup

    func testABackupCarriesTheLink() throws {
        let id = UUID()
        let made = Date(timeIntervalSince1970: 1_780_000_000)
        func plan(_ holding: UUID?) -> BackupRecurring {
            BackupRecurring(id: UUID(), label: "Nabung emas", amount: 250_000, dayOfMonth: 1,
                            currency: "IDR", categoryRaw: "Investment", isActive: true, cardID: nil,
                            createdAt: made, lastChargedMonth: 11, lastChargedYear: 2026,
                            autoRecord: true, holdingID: holding)
        }
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(BackupRecurring.self, from: encoder.encode(plan(id))).holdingID, id)

        // A backup from before the link reads as a plan that buys nothing.
        let old = try encoder.encode(plan(nil))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("holdingID"))
        XCTAssertNil(try decoder.decode(BackupRecurring.self, from: old).holdingID)
    }

    /// Export and both restores carry it.
    func testBackupServiceWritesAndRestoresTheLink() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("BackupService.swift"), encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "holdingID: r.holdingID").count - 1, 1)
        XCTAssertEqual(text.components(separatedBy: "rec.holdingID = r.holdingID").count - 1, 2)
    }
}
