import XCTest
@testable import DiPo

/// A sale or buy typed as a rupiah total, with the units left empty, and a
/// sale of more than is held (2026-12-19). A gold-savings sale was typed as
/// "Total received" with the grams unknown; the form couldn't work them out,
/// so 1 g went in, against about a tenth of a gram held, and the holding read
/// 0 g and Rp 0 invested. Made-up figures only.
final class SellFromTotalTests: XCTestCase {

    // MARK: Units from a total

    /// Rp 100.000 at Rp 2.100.000 a gram is 0,047619… g. A sale keeps 0,0477
    /// (more sold, never more left than there is); a buy keeps 0,0476.
    func testATotalWorksOutToUnitsRoundedTheSafeWay() {
        XCTAssertEqual(InvestmentInput.units(fromTotal: 100_000, fee: 0, price: 2_100_000, isSell: true),
                       0.0477, accuracy: 1e-12)
        XCTAssertEqual(InvestmentInput.units(fromTotal: 100_000, fee: 0, price: 2_100_000, isSell: false),
                       0.0476, accuracy: 1e-12)
    }

    /// An exact figure stays exact both ways, despite float drift.
    func testAnExactTotalIsNotNudged() {
        XCTAssertEqual(InvestmentInput.units(fromTotal: 120_000, fee: 0, price: 1_600_000, isSell: true),
                       0.075, accuracy: 1e-12)
        XCTAssertEqual(InvestmentInput.units(fromTotal: 120_000, fee: 0, price: 1_600_000, isSell: false),
                       0.075, accuracy: 1e-12)
    }

    /// A total received is net of the fee and a total paid includes it.
    func testTheFeeIsAccountedForAsInThePriceField() {
        XCTAssertEqual(InvestmentInput.units(fromTotal: 79_000, fee: 1_000, price: 1_600_000, isSell: true),
                       0.05, accuracy: 1e-12)
        XCTAssertEqual(InvestmentInput.units(fromTotal: 81_000, fee: 1_000, price: 1_600_000, isSell: false),
                       0.05, accuracy: 1e-12)
    }

    func testNothingWithoutATotalOrAPrice() {
        XCTAssertEqual(InvestmentInput.units(fromTotal: 0, fee: 0, price: 1_600_000, isSell: true), 0)
        XCTAssertEqual(InvestmentInput.units(fromTotal: 100_000, fee: 0, price: 0, isSell: true), 0)
        XCTAssertEqual(InvestmentInput.units(fromTotal: 1_000, fee: 5_000, price: 1_600_000, isSell: false), 0)
    }

    // MARK: Selling more than is held

    func testASaleCannotBeMoreThanIsHeld() {
        XCTAssertTrue(InvestmentInput.sellsMoreThanHeld(1, held: 0.15))
        XCTAssertTrue(InvestmentInput.sellsMoreThanHeld(0.1501, held: 0.15))
        XCTAssertFalse(InvestmentInput.sellsMoreThanHeld(0.15, held: 0.15), "selling everything is fine")
        XCTAssertFalse(InvestmentInput.sellsMoreThanHeld(0.15 + 1e-12, held: 0.15), "float drift is not a sale")
        XCTAssertFalse(InvestmentInput.sellsMoreThanHeld(0.05, held: 0.15))
    }

    /// Selling the whole value at the same price sells every gram, no more.
    func testSellingTheWholeValueSellsExactlyWhatIsHeld() {
        let held = 0.15, price = 1_600_000.0
        let units = InvestmentInput.units(fromTotal: held * price, fee: 0, price: price, isSell: true)
        XCTAssertEqual(units, held, accuracy: 1e-12)
        XCTAssertFalse(InvestmentInput.sellsMoreThanHeld(units, held: held))
    }

    // MARK: What the holding reads afterwards

    /// 0,15 g bought, Rp 80.000 sold from the total at Rp 1.600.000 a gram:
    /// 0,05 g sold and 0,10 g left, worth Rp 160.000. Before, the same sale
    /// typed as 1 g left nothing.
    func testTheRestStaysHeldAfterASaleFromTheTotal() {
        let price = 1_600_000.0
        let sold = InvestmentInput.units(fromTotal: 80_000, fee: 0, price: price, isSell: true)
        let day = Date(timeIntervalSince1970: 1_796_472_000)
        let lots = [
            LotFact(date: day, kind: "buy", units: 0.15, pricePerUnit: 1_500_000, fee: 0, cashAmount: 0),
            LotFact(date: day.addingTimeInterval(86_400), kind: "sell", units: sold,
                    pricePerUnit: 80_000 / sold, fee: 0, cashAmount: 0),
        ]
        let s = PortfolioEngine.stats(lots: lots, lastPrice: price)
        XCTAssertEqual(s.unitsHeld, 0.10, accuracy: 1e-9)
        XCTAssertEqual(s.marketValue, 160_000, accuracy: 0.01)
        XCTAssertEqual(s.costBasis, 150_000, accuracy: 0.01)
    }
}
