import Foundation
import SwiftData

// MARK: - A monthly expense that buys an investment
//
// Fahmi saves into Pegadaian gold every month through a Monthly Expense
// (2026-12-14). The expense took the money out of his account, but his gold
// holding still showed one purchase: nothing turned the payment into grams.
// A plan can now name the holding it buys (`RecurringExpense.holdingID`), and
// every charge the engine posts then also adds a Buy lot to it. The lot
// keeps the charge's id, the way a hand-entered purchase paid from an account
// does (`InvestmentLot.linkedCardTxID`), so deleting the lot reverses the charge.
//
// The units are an estimate. DiPo knows the price on the day the app runs, not
// the exact price the provider filled at. Pegadaian sells gold at its BUY price,
// a few percent above the buyback price the holding is valued at; using the
// buyback price would add that much too many grams, so the buy price is used
// when the feed has given a believable one. The lot can be corrected on the
// holding.

enum RecurringInvestment {

    /// A buy price more than this far above the holding's buyback price is
    /// not a current one: Pegadaian's spread is a few percent (the Worker
    /// drops a page that reads wider than 15%).
    static let maxBuySpread = 1.15

    /// Kinds a fixed sum buys a share of. Not stocks: they trade in whole
    /// lots, so a fixed sum doesn't buy a share of one.
    static func canBuy(_ holding: InvestmentHolding) -> Bool {
        holding.type != .stock
    }

    /// What one unit costs when the plan buys, in the holding's currency.
    /// 0 when DiPo has no price for it yet.
    static func unitPrice(for holding: InvestmentHolding,
                          savingsBuyPrice: Double = GoldPricing.savingsBuyPrice) -> Double {
        if holding.type.isAmountBased { return 1 }
        let held = holding.effectivePrice
        if holding.goldSource == .savings, savingsBuyPrice > 0 {
            // Only next to a buyback price it belongs with; a buy price left
            // from months ago would buy the wrong grams.
            if held <= 0 || (savingsBuyPrice >= held && savingsBuyPrice <= held * maxBuySpread) {
                return savingsBuyPrice
            }
        }
        return held
    }

    /// Units `cost` buys at `price`. Grams and coins are kept to 0,0001, as a
    /// Pegadaian balance is, rounded down so a balance is never overstated.
    static func units(cost: Double, price: Double, type: InvestmentType) -> Double {
        guard cost > 0, price > 0 else { return 0 }
        if type.isAmountBased { return cost / price }
        return ((cost / price) * 10_000 + 1e-9).rounded(.down) / 10_000
    }

    /// What a plan's payment of `amount` in `currency` is worth in the
    /// holding's currency.
    static func cost(_ amount: Double, currency: String, for holding: InvestmentHolding) -> Double {
        CurrencyManager.shared.convert(abs(amount), from: currency, to: holding.currency)
    }

    /// Adds the purchase a charge paid for: a Buy lot on `holding`, linked to
    /// `paidBy`. Its cost basis is the whole payment, so the price per unit
    /// carries the rounding. nil, and nothing added, when no price is known:
    /// a lot of made-up units would be worse than none.
    @discardableResult
    static func recordBuy(cost: Double, holding: InvestmentHolding, date: Date,
                          paidBy tx: TxRecord, note: String, context: ModelContext) -> InvestmentLot? {
        let price = unitPrice(for: holding)
        let units = units(cost: cost, price: price, type: holding.type)
        guard units > 0 else { return nil }
        let lot = InvestmentLot(kind: .buy, date: date, units: units,
                                pricePerUnit: holding.type.isAmountBased ? 1 : cost / units,
                                note: note, linkedCardTxID: tx.id.uuidString)
        // Insert before appending, as the engine does for the charge itself.
        context.insert(lot)
        holding.lots.append(lot)
        return lot
    }
}

// MARK: - The line under the form's row

extension RecurringInvestment {

    /// What the Pengeluaran Bulanan form says under the chosen holding
    /// (ChatGPT, dipo-mcp PR #41: 15 pt, the figure in semibold ink, and no
    /// red or panel when there is no price).
    enum BuyLine: Equatable {
        /// A sentence, and the figure in it to set in bold: the grams or the
        /// sum. nil before an amount is typed.
        case estimate(String, figure: String?)
        /// No price yet: said beside an info icon, not as an error.
        case noPrice(String)
    }

    /// A figure that never breaks across lines: "Rp 2.080.000" and
    /// "0,1201 gr" stay whole (build 223 put "Rp" at the end of one line and
    /// the number on the next).
    static func unbroken(_ s: String) -> String {
        s.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// The line for a plan paying `amount` in `currency` into `holding`,
    /// worked out the way the engine will.
    static func buyLine(for holding: InvestmentHolding, amount: Double, currency: String,
                        savingsBuyPrice: Double = GoldPricing.savingsBuyPrice) -> BuyLine {
        guard amount > 0 else { return .estimate(loc("recurring.buys_sub"), figure: nil) }
        let price = unitPrice(for: holding, savingsBuyPrice: savingsBuyPrice)
        guard price > 0 else { return .noPrice(loc("recurring.buys_no_price")) }
        let paid = cost(amount, currency: currency, for: holding)
        if holding.type.isAmountBased {
            let sum = unbroken(investMoney(paid, holding.currency))
            return .estimate(String(format: loc("recurring.buys_amount"), sum, holding.name), figure: sum)
        }
        let unit = holding.type.unitLabel
        let bought = unbroken(investUnits(units(cost: paid, price: price, type: holding.type)) + " " + unit)
        // The word joiner keeps "/gr" on the price's line.
        return .estimate(String(format: loc("recurring.buys_preview"),
                                bought, unbroken(investMoney(price, holding.currency)), "\u{2060}" + unit),
                         figure: bought)
    }
}
