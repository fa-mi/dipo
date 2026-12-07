import XCTest
import SwiftData
@testable import DiPo

/// A billed instalment goes onto the bill, and only a payment takes it off.
///
/// A credit card with an older balance and a 12× instalment at 0%. The
/// instalment used to leave "locked" by the calendar alone, as though paid,
/// and the payment that really covered it came off the rest of the balance
/// too: one month's instalment short for every month paid.
@MainActor
final class CardInstallmentBillingTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private let cal = Calendar.current

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func day(_ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))!
    }

    private func storeCC() -> BankCard {
        let c = BankCard(holderName: "Store CC", cardNumber: "5221840000002047", balance: 0, expireDate: "11/29",
                         gradientStart: "#000000", gradientEnd: "#111111", sortOrder: 0, currency: "IDR")
        c.isCreditCard = true
        c.creditLimit = 30_000_000
        c.openingOwed = 4_500_000
        c.creditSince = .distantPast
        context.insert(c)
        return c
    }

    @discardableResult
    private func laptop(on card: BankCard, start: Date, recorded: Date? = nil) -> CardInstallment {
        let i = CardInstallment(cardID: card.id, merchant: "Laptop", totalAmount: 9_000_000, tenorMonths: 12,
                                startDate: start, currency: "IDR")
        i.createdAt = recorded ?? start
        context.insert(i)
        return i
    }

    private func pay(_ amount: Double, on card: BankCard, at date: Date) {
        let t = TxRecord(name: "Payment received — Store CC", date: date, amount: amount, type: "tx.type.income",
                         icon: "CC", iconBgHex: TxCategory.other.iconBg, category: .other, currency: "IDR",
                         notes: "tx.note.cc_payment", subtype: .transfer)
        context.insert(t)
        card.transactions.append(t)
    }

    private let monthly = 9_000_000.0 / 12

    // MARK: The bill

    func testBeforeTheFirstBillTheWholeInstalmentIsLocked() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        let b = card.bill([laptop], asOf: day(10, 20))
        XCTAssertEqual(b.installmentDue, 0)
        XCTAssertEqual(b.revolving, 4_500_000, accuracy: 0.5)
        XCTAssertEqual(b.locked, 9_000_000, accuracy: 0.5)
        XCTAssertEqual(b.total, 13_500_000, accuracy: 0.5)
    }

    /// The month turns: Rp 750.000 moves from locked onto the bill, and the
    /// total stays where it was until something is paid.
    func testABilledInstalmentMovesOntoTheBillAndTheTotalHolds() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        let b = card.bill([laptop], asOf: day(11, 12))
        XCTAssertEqual(b.installmentDue, monthly, accuracy: 0.5)
        XCTAssertEqual(b.locked, 9_000_000 - monthly, accuracy: 0.5)
        XCTAssertEqual(b.revolving, 4_500_000, accuracy: 0.5)
        XCTAssertEqual(b.bill, 5_250_000, accuracy: 0.5)
        XCTAssertEqual(b.total, 13_500_000, accuracy: 0.5, "nothing paid, nothing less owed")
        XCTAssertEqual(card.totalOwed([laptop]), card.bill([laptop]).total, accuracy: 0.5)
    }

    /// Paying the instalment settles the instalment — and only it. The rest of
    /// the balance used to drop by the same Rp 750.000 as well.
    func testPayingTheInstalmentLeavesTheRestOfTheBalanceAlone() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        pay(750_000, on: card, at: day(11, 13))
        let b = card.bill([laptop], asOf: day(11, 14))
        XCTAssertEqual(b.installmentDue, 0)
        XCTAssertEqual(b.revolving, 4_500_000, accuracy: 1, "not Rp 3.750.000")
        XCTAssertEqual(b.total, 12_750_000, accuracy: 1)
        XCTAssertEqual(card.creditLimit - b.total, 17_250_000, accuracy: 1, "the limit comes back by what was paid")
    }

    func testAPaymentSettlesTheInstalmentFirstThenTheRest() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        pay(1_000_000, on: card, at: day(11, 13))
        let b = card.bill([laptop], asOf: day(11, 14))
        XCTAssertEqual(b.installmentDue, 0)
        XCTAssertEqual(b.revolving, 4_500_000 - (1_000_000 - monthly), accuracy: 0.5)
    }

    func testPayingTheWholeBillLeavesOnlyTheLockedPrincipal() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        pay(5_250_000, on: card, at: day(11, 13))
        let b = card.bill([laptop], asOf: day(11, 14))
        XCTAssertEqual(b.bill, 0, accuracy: 0.5)
        XCTAssertEqual(b.total, 9_000_000 - monthly, accuracy: 0.5)
    }

    func testAnUnpaidInstalmentStaysOnTheBillMonthAfterMonth() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        let b = card.bill([laptop], asOf: cal.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: 12))!)
        XCTAssertEqual(b.installmentDue, 3 * monthly, accuracy: 0.5)
        XCTAssertEqual(b.total, 13_500_000, accuracy: 0.5)
    }

    /// Months billed before DiPo knew of the instalment are already in the
    /// owed figure the user typed in, paid or not.
    func testMonthsBilledBeforeTheInstalmentWasRecordedAreNotAddedAgain() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(7, 9), recorded: day(10, 9))
        let b = card.bill([laptop], asOf: day(10, 20))
        XCTAssertEqual(b.installmentDue, 0)
        XCTAssertEqual(b.locked, 9_000_000 * 9 / 12, accuracy: 0.5)
        XCTAssertEqual(b.total, 4_500_000 + 9_000_000 * 9 / 12, accuracy: 0.5)
    }

    /// Editing the card's owed figure re-bases it: what was billed before is
    /// in the new figure.
    func testMonthsBilledBeforeTheOwedFigureWasLastSetAreNotAddedAgain() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        card.openingOwed = 5_250_000
        card.creditSince = day(11, 20)
        let b = card.bill([laptop], asOf: day(11, 25))
        XCTAssertEqual(b.installmentDue, 0)
        XCTAssertEqual(b.bill, 5_250_000, accuracy: 0.5)
    }

    // MARK: Paying more than the bill

    private func buy(_ amount: Double, on card: BankCard, at date: Date) {
        let t = TxRecord(name: "Belanja", date: date, amount: -amount, type: "tx.type.purchase", icon: "BE",
                         iconBgHex: TxCategory.shopping.iconBg, category: .shopping, currency: "IDR")
        context.insert(t)
        card.transactions.append(t)
    }

    /// The card as the pay screen shows it: what is used, the part of it that
    /// is the instalment not billed yet, this month's purchases and the older
    /// balance on the bill.
    private func cardBeforeThePayment() -> (BankCard, CardInstallment) {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        buy(300_000, on: card, at: day(10, 15))
        pay(300_000, on: card, at: day(10, 17))
        pay(1_200_000, on: card, at: day(10, 23))
        buy(180_000, on: card, at: day(10, 27))
        return (card, laptop)
    }

    /// Paying Rp 200.000 more than the bill: the pay screen said the extra was
    /// kept on the card, and the card then read the whole instalment owed: the
    /// extra had been dropped from the total.
    func testPayingMoreThanTheBillComesOffTheTotal() {
        let (card, laptop) = cardBeforeThePayment()
        let before = card.bill([laptop], asOf: day(10, 27))
        XCTAssertEqual(before.total, 12_480_000, accuracy: 0.5)
        let split = CardPaymentDebt.split(payment: 3_680_000, on: card, installments: [laptop], asOf: day(10, 27))
        XCTAssertEqual(split.purchases, 180_000, accuracy: 0.5)
        XCTAssertEqual(split.debt, 3_300_000, accuracy: 0.5)
        XCTAssertEqual(split.extra, 200_000, accuracy: 0.5)

        pay(3_680_000, on: card, at: day(10, 27).addingTimeInterval(60))
        let after = card.bill([laptop], asOf: day(10, 28))
        XCTAssertEqual(after.bill, 0, accuracy: 0.5)
        XCTAssertEqual(after.credit, 200_000, accuracy: 0.5)
        XCTAssertEqual(after.locked, 9_000_000, accuracy: 0.5)
        XCTAssertEqual(after.total, 8_800_000, accuracy: 0.5, "Rp 12.480.000 less the Rp 3.680.000 paid, not Rp 9.000.000")
        XCTAssertEqual(card.creditLimit - after.total, 21_200_000, accuracy: 0.5, "the limit comes back by all of it")
    }

    /// The extra comes off the next bill: when the laptop is billed, Rp 200.000
    /// of its Rp 750.000 is paid already, and the total holds.
    func testTheExtraComesOffTheNextBill() {
        let (card, laptop) = cardBeforeThePayment()
        pay(3_680_000, on: card, at: day(10, 27).addingTimeInterval(60))
        let next = card.bill([laptop], asOf: day(11, 12))
        XCTAssertEqual(next.credit, 0, accuracy: 0.5)
        XCTAssertEqual(next.bill, monthly - 200_000, accuracy: 0.5)
        XCTAssertEqual(next.total, 8_800_000, accuracy: 0.5)
    }

    /// More paid than everything owed, instalments included: nothing is owed,
    /// never less than nothing.
    func testACreditBeyondEverythingOwedLeavesNothingOwed() {
        let card = storeCC()
        pay(4_700_000, on: card, at: day(10, 17))
        let b = card.bill([], asOf: day(10, 18))
        XCTAssertEqual(b.credit, 200_000, accuracy: 0.5)
        XCTAssertEqual(b.total, 0)
        XCTAssertEqual(card.creditLimit - b.total, 30_000_000, accuracy: 0.5)
    }

    /// Saving the card's form without touching what it owes — to rename it,
    /// say — used to re-base the card on the figure shown, Rp 0, and the
    /// Rp 200.000 paid ahead went with it.
    func testSavingTheCardUnchangedKeepsTheOverpayment() {
        let (card, laptop) = cardBeforeThePayment()
        pay(3_680_000, on: card, at: day(10, 27).addingTimeInterval(60))
        let shown = card.bill([laptop], asOf: day(10, 28)).bill
        XCTAssertEqual(shown, 0, accuracy: 0.5, "what the form shows: nothing billed")
        card.setOwed(shown, shown: shown, at: day(10, 28))
        XCTAssertEqual(card.bill([laptop], asOf: day(10, 29)).total, 8_800_000, accuracy: 0.5)
    }

    /// A changed figure is the new start, from now.
    func testChangingWhatTheCardOwesReBasesIt() {
        let (card, laptop) = cardBeforeThePayment()
        card.setOwed(1_000_000, shown: 3_480_000, at: day(10, 28))
        XCTAssertEqual(card.openingOwed, 1_000_000)
        XCTAssertEqual(card.creditSince, day(10, 28))
        XCTAssertEqual(card.bill([laptop], asOf: day(10, 29)).total, 1_000_000 + 9_000_000, accuracy: 0.5)
    }

    func testTheOverpaidWordsKeepTheirAmounts() {
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                let both = String(format: loc("cc.unbilled_less_credit"), "Rp 9.000.000", "Rp 200.000")
                XCTAssertTrue(both.contains("Rp 9.000.000") && both.contains("Rp 200.000"), both)
                XCTAssertTrue(String(format: loc("cc.credit_on_card"), "Rp 200.000").contains("Rp 200.000"))
                XCTAssertTrue(String(format: loc("cc.current_owed_hint"), "Rp 9.000.000").contains("Rp 9.000.000"))
            }
        }
    }

    func testWithoutInstalmentsTheBillIsTheLoggedBalance() {
        let card = storeCC()
        pay(200_000, on: card, at: day(10, 17))
        let b = card.bill([], asOf: day(10, 18))
        XCTAssertEqual(b, CardBill(installmentDue: 0, revolving: 4_300_000, locked: 0))
    }

    // MARK: From the card's own store, as the screens read it

    /// Dated from today, since these read the calendar themselves.
    private func billedOnceAgo(_ card: BankCard) {
        let start = cal.date(byAdding: .day, value: -2, to: cal.date(byAdding: .month, value: -1, to: .now)!)!
        laptop(on: card, start: start)
    }

    func testTheOwedFigureEveryScreenShowsIncludesTheBilledInstalment() {
        let card = storeCC()
        billedOnceAgo(card)
        XCTAssertEqual(card.storedInstallments.count, 1)
        XCTAssertEqual(card.owedBalance(), 4_500_000 + monthly, accuracy: 0.5)
        XCTAssertEqual(card.totalOwed(card.storedInstallments), 13_500_000, accuracy: 0.5)
    }

    /// The balance charged interest is the carried one — the instalment is
    /// neither carried nor charged, and paying it does not shrink the carried
    /// balance.
    func testABilledInstalmentIsNotCarriedAndPayingItKeepsTheCarriedBalance() {
        let card = storeCC()
        billedOnceAgo(card)
        let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: .now))!
        let lastMonth = cal.date(byAdding: .month, value: -1, to: thisMonth)!
        XCTAssertEqual(ObligationLoad.carried(on: card, since: lastMonth), 4_500_000, accuracy: 0.5)
        pay(750_000, on: card, at: cal.date(byAdding: .minute, value: -5, to: .now)!)
        XCTAssertEqual(ObligationLoad.carried(on: card, since: lastMonth), 4_500_000, accuracy: 1)
        XCTAssertEqual(ObligationLoad.cardCarried(cards: [card], currency: "IDR"), 4_500_000, accuracy: 1)
    }

    // MARK: Recording a payment

    /// The instalment part of a payment is a debt payment: the laptop was never
    /// counted as spending when it was bought, so this is where it is counted.
    func testTheInstalmentPartOfAPaymentIsADebtPayment() {
        // Rp 4.500.000 besides the instalment: Rp 380.000 bought this month,
        // Rp 4.120.000 older.
        XCTAssertEqual(CardPaymentDebt.split(payment: 750_000, installmentDue: monthly,
                                             unpaidPurchases: 380_000, olderBalance: 4_120_000).debt,
                       750_000, accuracy: 0.5)
        // The whole bill: the instalment and the older balance are debt; the
        // Rp 380.000 bought this month is the transfer.
        let whole = CardPaymentDebt.split(payment: 5_250_000, installmentDue: monthly,
                                          unpaidPurchases: 380_000, olderBalance: 4_120_000)
        XCTAssertEqual(whole.debt, monthly + 4_120_000, accuracy: 0.5)
        XCTAssertEqual(whole.purchases, 380_000, accuracy: 1)
        // Without instalments the purchases are settled first: of Rp 2 jt,
        // Rp 380.000 pays for them and Rp 1.620.000 comes off the older balance.
        let part = CardPaymentDebt.split(payment: 2_000_000, installmentDue: 0,
                                         unpaidPurchases: 380_000, olderBalance: 4_120_000)
        XCTAssertEqual(part.purchases, 380_000, accuracy: 0.5)
        XCTAssertEqual(part.debt, 1_620_000, accuracy: 0.5)
    }

    /// On the card's own ledger: a payment fills the billed instalment first,
    /// then this month's purchase, and only then the older balance.
    func testOnTheLedgerAPaymentFillsTheInstalmentThenPurchases() {
        let card = storeCC()
        let laptop = laptop(on: card, start: day(10, 9))
        let shoes = TxRecord(name: "Sepatu", date: day(11, 5), amount: -380_000, type: "tx.type.purchase",
                             icon: "SE", iconBgHex: TxCategory.shopping.iconBg, category: .shopping, currency: "IDR")
        context.insert(shoes)
        card.transactions.append(shoes)
        XCTAssertEqual(CardPaymentDebt.unpaidPurchases(on: card, installments: [laptop], asOf: day(11, 12)),
                       380_000, accuracy: 0.5)
        let s = CardPaymentDebt.split(payment: 1_500_000, on: card, installments: [laptop], asOf: day(11, 12))
        XCTAssertEqual(s.purchases, 380_000, accuracy: 0.5)
        XCTAssertEqual(s.debt, 1_500_000 - 380_000, accuracy: 0.5, "the instalment and Rp 370.000 of the older balance")

        pay(1_500_000, on: card, at: day(11, 13))
        XCTAssertEqual(CardPaymentDebt.unpaidPurchases(on: card, installments: [laptop], asOf: day(11, 14)), 0)
        let b = card.bill([laptop], asOf: day(11, 14))
        XCTAssertEqual(b.installmentDue, 0)
        XCTAssertEqual(b.revolving, 4_500_000 + 380_000 - (1_500_000 - monthly), accuracy: 0.5)
    }

    // MARK: Words

    func testTheCounterSaysBilledNotPaid() {
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(String(format: loc("inst.progress"), 1, 12), "1 of 12 billed")
            XCTAssertNotEqual(loc("inst.due"), "inst.due")
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(String(format: loc("inst.progress"), 1, 12), "1 dari 12 sudah ditagih")
            XCTAssertNotEqual(loc("inst.due"), "inst.due")
            XCTAssertTrue(loc("cc.pay_hint").contains("cicilan"))
        }
    }
}
