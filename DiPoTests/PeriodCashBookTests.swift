import XCTest
import SwiftData
@testable import DiPo

/// The period's cash book: start + income + other money in − spent − other
/// money out ± own moves = end. Pinned on a made-up period shaped like the
/// case that prompted it; none of the figures or names are a real person's.
@MainActor
final class PeriodCashBookTests: XCTestCase {

    private var container: ModelContainer!

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func tx(_ name: String, _ amount: Double, _ category: TxCategory = .other,
                    subtype: TxSubtype = .normal, icon: String = "X", notes: String = "") -> TxRecord {
        let t = TxRecord(name: name, date: .now, amount: amount, type: "tx.type.purchase", icon: icon,
                         iconBgHex: "#000000", category: category, currency: "IDR", notes: notes, subtype: subtype)
        container.mainContext.insert(t)
        return t
    }

    /// A debit card's pay period: the salary spent and Rp 250.000 more, a
    /// friend repaying Rp 3 jt, three moves to the person's own wallet and
    /// accounts. Statistics once said "Left to spend Rp 0" beside a balance
    /// like this one's Rp 2.187.600.
    private func overspentPeriod() -> [TxRecord] {
        [
            tx("Main Salary - Salary", 8_000_000, .salary),
            // Before the spending that passed the salary: rows are stamped in
            // the order they are made, and the walk reads dates.
            tx("Repaid by a friend", 3_000_000, subtype: .transfer, notes: "tx.note.receivable_repaid"),
            tx("rent", -1_800_000, .bills),
            tx("Store CC bill payment", -1_500_000, .debtPayment, notes: "tx.note.cc_payment"),
            tx("family", -700_000, .commitment),
            tx("gift", -600_000, .other),
            tx("rest of the period", -3_650_000, .food),
            tx("Transfer to e-wallet", -40_000, subtype: .transfer, icon: "⇄"),
            tx("Transfer to •••• 1234", -300_000, subtype: .transfer, icon: "⇄"),
            tx("Transfer to •••• 5678", -160_000, subtype: .transfer, icon: "⇄"),
        ]
    }

    func testTheRealPeriodAddsUpToTheCardBalance() {
        let book = PeriodCashBook.build(overspentPeriod(), start: -62_400, convert: { $0.amount })
        XCTAssertEqual(book.income, 8_000_000, accuracy: 0.5)
        XCTAssertEqual(book.spent, 8_250_000, accuracy: 0.5)
        XCTAssertEqual(book.net, -250_000, accuracy: 0.5)
        XCTAssertEqual(book.otherIn, [.init(label: "Repaid by a friend", amount: 3_000_000, count: 1)])
        XCTAssertTrue(book.otherOut.isEmpty, "moves to the person's own accounts are not money out")
        XCTAssertEqual(book.ownMoves, -500_000, accuracy: 0.5)
        XCTAssertEqual(book.end, 2_187_600, accuracy: 0.5)
    }

    func testClosingAgainstTheBalanceRecoversTheStart() {
        let book = PeriodCashBook.build(overspentPeriod(), end: 2_187_600, convert: { $0.amount })
        XCTAssertEqual(book.start, -62_400, accuracy: 0.5)
        XCTAssertEqual(book.end, 2_187_600, accuracy: 0.5)
    }

    /// The sentence the screen needs: the balance is up because of the
    /// friend's repayment — and by how much of it, not all of it.
    func testOverspendCoveredByMoneyThatIsNotIncomeNamesIt() {
        let book = PeriodCashBook.build(overspentPeriod(), start: -62_400, convert: { $0.amount })
        XCTAssertEqual(book.overspend(deficit: 250_000), .coveredBy(label: "Repaid by a friend", amount: 250_000))
        XCTAssertEqual(book.cover.coveredBy, [.init(label: "Repaid by a friend", amount: 250_000)])
    }

    func testOverspendFromSavingsAndPlain() {
        let fromSavings = PeriodCashBook.build([tx("Gaji", 1_000_000, .salary), tx("Belanja", -1_500_000, .shopping)],
                                               start: 2_000_000, convert: { $0.amount })
        XCTAssertEqual(fromSavings.overspend(deficit: 500_000), .savings)

        let broke = PeriodCashBook.build([tx("Gaji", 1_000_000, .salary), tx("Belanja", -1_500_000, .shopping)],
                                         start: 0, convert: { $0.amount })
        XCTAssertEqual(broke.overspend(deficit: 500_000), .plain, "the balance itself is below zero")

        XCTAssertNil(fromSavings.overspend(deficit: 0), "nothing to explain within income")
    }

    /// A credit card bill that is a transfer is money out, not spending, and
    /// is listed as such.
    func testCardBillTransferIsListedAsOtherMoneyOut() {
        let book = PeriodCashBook.build([tx("Gaji", 5_000_000, .salary),
                                         tx("Pay card", -1_000_000, subtype: .transfer, icon: "CC",
                                            notes: "tx.note.cc_payment")],
                                        start: 0, convert: { $0.amount })
        XCTAssertEqual(book.spent, 0, accuracy: 0.5)
        XCTAssertEqual(book.otherOut.map(\.label), [loc("stats.nonflow.cc_payment")])
        XCTAssertEqual(book.ownMoves, 0, accuracy: 0.5)
        XCTAssertEqual(book.end, 4_000_000, accuracy: 0.5)
    }

    /// Two card payments (Rp 2.750.000) push spending Rp 1.620.000 over the
    /// salary, and the screens used to put that in red. Living costs are
    /// Rp 6.870.000 — under the salary — and are read apart from the debt
    /// being paid down.
    func testDebtPaidIsKeptApartFromLiving() {
        let txs = overspentPeriod() + [
            tx("Store CC bill payment", -1_250_000, .debtPayment, notes: "tx.note.cc_payment"),
            tx("more of the period", -120_000, .food),
            tx("Transfer from •••• 1234", 1_900_000, subtype: .transfer, icon: "⇄"),
        ]
        let book = PeriodCashBook.build(txs, start: -62_400, convert: { $0.amount })
        XCTAssertEqual(book.spent, 9_620_000, accuracy: 0.5)
        XCTAssertEqual(book.debtPaid, 2_750_000, accuracy: 0.5)
        XCTAssertEqual(book.living, 6_870_000, accuracy: 0.5)
        XCTAssertEqual(book.livingNet, 1_130_000, accuracy: 0.5, "living costs are under the salary")
        XCTAssertEqual(book.ownMoves, 1_400_000, accuracy: 0.5)
        XCTAssertEqual(book.end, 2_717_600, accuracy: 0.5)
    }

    func testInvestedAndRefundsAreReadByCategory() {
        let txs = [tx("Gaji", 5_000_000, .salary),
                   tx("Reksa dana", -500_000, .investment),
                   tx("Cicilan HP", -600_000, .debtPayment),
                   tx("Refund cicilan", 100_000, .debtPayment, subtype: .refund),
                   tx("Makan", -300_000, .food)]
        let book = PeriodCashBook.build(txs, start: 0, convert: { $0.amount })
        XCTAssertEqual(book.invested, 500_000, accuracy: 0.5)
        XCTAssertEqual(book.debtPaid, 500_000, accuracy: 0.5)
        XCTAssertEqual(book.living, 300_000, accuracy: 0.5)
    }

    func testMatchingTheBankMovesTheSeedByTheDifference() {
        XCTAssertEqual(MatchBalance.seed(current: 0, computed: 2_125_200, bankBalance: 2_187_600), 62_400, accuracy: 0.5)
        XCTAssertEqual(MatchBalance.seed(current: 100_000, computed: 500_000, bankBalance: 450_000), 50_000, accuracy: 0.5)
    }

    func testNewStringsInBothLanguages() {
        let keys = ["stats.pct_of_income", "stats.vs_last_period",
                    "stats.book_start", "stats.book_not_income", "stats.book_not_spending",
                    "stats.book_own_moves", "stats.metric_of_income",
                    "stats.metric_typical_day", "stats.metric_top_named",
                    "stats.safe_until", "stats.risk_until", "stats.balance_now", "stats.at_payday",
                    "stats.living_under", "stats.living_over", "stats.over_covered", "stats.over_saved",
                    "stats.debt_box", "stats.invest_box", "stats.debt_helped", "stats.book_living",
                    "stats.book_debt", "stats.book_debt_note", "stats.book_invest",
                    "stats.book_neg_start", "stats.match_cta",
                    "home.spending", "home.left_of_income", "home.over_income_label",
                    "home.debt_note", "home.invest_note", "home.balance_ok",
                    "home.over_in", "home.over_saved", "home.over_plain", "home.flow_details",
                    "match.title", "match.intro", "match.dipo_balance", "match.bank_balance",
                    "match.diff_up", "match.diff_down", "match.already", "match.forgot_hint", "match.apply",
                    "pending.source.recurring", "pending.recurring_note", "pending.recurring_gone"]
        for lang in LanguageManager.Language.allCases {
            LanguageManager.shared.withLanguage(lang) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(lang) \(key)") }
            }
        }
    }
}
