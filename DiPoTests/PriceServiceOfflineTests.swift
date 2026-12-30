import XCTest
import SwiftData
@testable import DiPo

/// A test run never fetches investment prices.
///
/// The Investasi screen and the savings-goal screens refresh prices as they
/// appear. Under XCTest that reached the production Worker and Yahoo, so a
/// review screenshot of a goal kept in shares showed whatever the market said
/// that minute, not the price the test set.
@MainActor
final class PriceServiceOfflineTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    func testARefreshInATestRunFetchesNothing() async {
        XCTAssertFalse(RunContext.isOnline)
        let shares = InvestmentHolding(type: .stock, name: "Saham Contoh", symbol: "TLKM", currency: "IDR",
                                       lastPrice: 3_000, prevClose: 3_000)
        let gold = InvestmentHolding(type: .gold, name: "Tabungan Emas", symbol: GoldFeed.symbol,
                                     currency: "IDR", lastPrice: 2_100_000, prevClose: 2_100_000)
        // A new gold holding starts priced by hand; following Pegadaian is a
        // choice, made as the app makes it.
        gold.setGoldSource(.savings)
        context.insert(shares)
        context.insert(gold)
        XCTAssertTrue(shares.isAutoPriced)
        XCTAssertTrue(gold.isAutoPriced)

        let out = await PriceService.refresh([shares, gold], context: context)
        XCTAssertEqual(out.checked, 0)
        XCTAssertEqual(out.changed, 0)
        XCTAssertEqual(shares.lastPrice, 3_000)
        XCTAssertEqual(gold.lastPrice, 2_100_000)
        XCTAssertNil(shares.priceUpdatedAt)
        XCTAssertNil(gold.priceUpdatedAt)
    }

    /// The guard sits before any request is built, so no caller can get past it.
    func testTheGuardComesFirst() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DiPo/PriceService.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let guardAt = try XCTUnwrap(src.range(of: "guard RunContext.isOnline else { return out }"))
        let firstFetch = try XCTUnwrap(src.range(of: "await workerQuotes(for: targets)"))
        XCTAssertLessThan(guardAt.lowerBound, firstFetch.lowerBound)
    }
}
