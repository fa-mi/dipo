import XCTest
@testable import DiPo

/// Gold added before the Pegadaian feed existed (3 Oct 2026) never chose a
/// source, so it stayed priced by hand and its price stopped where it was
/// last typed, though the feed itself kept working (2026-12-21). Such gold is
/// now asked, once, whether to follow Pegadaian's daily price. Made-up
/// figures only.
final class GoldFeedNudgeTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_797_800_000)
    private let day: TimeInterval = 86_400

    /// Gold as the app made it before 3 Oct 2026: no source, priced by hand.
    private func oldGold(updatedDaysAgo days: Double?) -> InvestmentHolding {
        let h = InvestmentHolding(type: .gold, name: "Emas", currency: "IDR",
                                  lastPrice: 1_600_000, prevClose: 1_600_000)
        h.priceUpdatedAt = days.map { now.addingTimeInterval(-$0 * day) }
        return h
    }

    func testOldGoldWithAWeekOldPriceIsAsked() {
        let h = oldGold(updatedDaysAgo: 30)
        XCTAssertTrue(h.manualPrice, "gold made by the initialiser starts by hand")
        XCTAssertEqual(h.goldSource, .manual)
        XCTAssertTrue(h.goldPriceIsStaleByHand(now: now))
        XCTAssertTrue(oldGold(updatedDaysAgo: nil).goldPriceIsStaleByHand(now: now),
                      "a price never stamped is as stale as can be")
    }

    func testARecentHandPriceIsLeftAlone() {
        XCTAssertFalse(oldGold(updatedDaysAgo: 2).goldPriceIsStaleByHand(now: now))
        XCTAssertFalse(oldGold(updatedDaysAgo: 7).goldPriceIsStaleByHand(now: now))
        XCTAssertTrue(oldGold(updatedDaysAgo: 7.5).goldPriceIsStaleByHand(now: now))
    }

    /// Following the feed, or pausing it, is a choice already made.
    func testGoldWithASourceIsNotAsked() {
        let following = oldGold(updatedDaysAgo: 30)
        following.setGoldSource(.savings)
        XCTAssertTrue(following.isAutoPriced)
        XCTAssertFalse(following.goldPriceIsStaleByHand(now: now))

        let paused = oldGold(updatedDaysAgo: 30)
        paused.setGoldSource(.bar(.antam))
        paused.setGoldFeed(false)
        XCTAssertFalse(paused.isAutoPriced)
        XCTAssertFalse(paused.goldPriceIsStaleByHand(now: now))
    }

    func testOnlyRupiahGold() {
        let usd = InvestmentHolding(type: .gold, name: "XAU", currency: "USD", lastPrice: 100)
        usd.priceUpdatedAt = now.addingTimeInterval(-30 * day)
        XCTAssertFalse(usd.goldPriceIsStaleByHand(now: now))

        let fund = InvestmentHolding(type: .mutualFund, name: "Reksadana", currency: "IDR", lastPrice: 1_500)
        fund.priceUpdatedAt = now.addingTimeInterval(-30 * day)
        XCTAssertFalse(fund.goldPriceIsStaleByHand(now: now))
    }

    /// "Keep it manual" is remembered for that holding only.
    func testKeepingItManualIsRememberedPerHolding() {
        let kept = oldGold(updatedDaysAgo: 30), other = oldGold(updatedDaysAgo: 30)
        let keys = [kept.id, other.id].map { "gold.feedNudgeDismissed.\($0.uuidString)" }
        defer { keys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }

        XCTAssertFalse(GoldPricing.feedNudgeDismissed(kept.id))
        GoldPricing.dismissFeedNudge(kept.id)
        XCTAssertTrue(GoldPricing.feedNudgeDismissed(kept.id))
        XCTAssertFalse(GoldPricing.feedNudgeDismissed(other.id))
    }

    /// The picker showed gold kept by hand as Tabungan Emas, over a note that
    /// it follows Pegadaian's daily price. It shows under Other, Manual.
    func testThePickerShowsGoldKeptByHandAsManual() {
        XCTAssertTrue(GoldSourcePicker.opensOther(.manual, isOther: false))
        XCTAssertFalse(GoldSourcePicker.opensOther(.savings, isOther: false))
        XCTAssertFalse(GoldSourcePicker.opensOther(.bar(.antam), isOther: false))
        XCTAssertTrue(GoldSourcePicker.opensOther(.bar(.antam), isOther: true))
    }

    func testStringsInBothLanguages() {
        for key in ["invest.gold_feed_nudge_dated", "invest.gold_feed_nudge", "invest.gold_feed_nudge_follow",
                    "invest.gold_feed_nudge_keep", "invest.gold_feed_followed",
                    "invest.gold_feed_followed_price", "invest.gold_feed_followed_later"] {
            for lang in LanguageManager.Language.allCases {
                LanguageManager.shared.withLanguage(lang) {
                    XCTAssertNotEqual(loc(key), key, "\(lang) \(key)")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertTrue(loc("invest.gold_feed_nudge_dated").contains("%@"))
            XCTAssertFalse(loc("invest.gold_feed_nudge_dated").contains("Anda"))
        }
    }

    /// Fahmi (2026-12-22): "jangan ada embel2 emas pegadaian di redaksinya".
    /// The nudge, its button and its toast name no brand: the price is
    /// simply the daily one.
    func testTheNudgeNamesNoBrand() {
        let keys = ["invest.gold_feed_nudge_dated", "invest.gold_feed_nudge", "invest.gold_feed_nudge_follow",
                    "invest.gold_feed_nudge_keep", "invest.gold_feed_followed",
                    "invest.gold_feed_followed_price", "invest.gold_feed_followed_later"]
        for lang in LanguageManager.Language.allCases {
            LanguageManager.shared.withLanguage(lang) {
                for key in keys {
                    XCTAssertFalse(loc(key).localizedCaseInsensitiveContains("pegadaian"), "\(lang) \(key)")
                    XCTAssertFalse(loc(key).localizedCaseInsensitiveContains("tabungan emas"), "\(lang) \(key)")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("invest.gold_feed_nudge_follow"), "Ikuti harga harian")
            XCTAssertEqual(loc("invest.gold_feed_followed"), "Sekarang mengikuti harga harian")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(loc("invest.gold_feed_nudge_follow"), "Follow the daily price")
        }
    }
}

/// The detail's header said "Update harian" (or "Harga live") on a holding
/// the app never prices, such as gold kept by hand (2026-12-22). Only a feed
/// earns those words; a hand price says so.
@MainActor
final class PricedByHandLabelTests: XCTestCase {

    func testGoldByHandOrPausedSaysSo() {
        let old = InvestmentHolding(type: .gold, name: "Emas", currency: "IDR", lastPrice: 1_600_000)
        XCTAssertTrue(old.pricedByHandNotFeed, "gold from before the feed")

        let following = InvestmentHolding(type: .gold, name: "Emas", currency: "IDR", lastPrice: 1_600_000)
        following.setGoldSource(.savings)
        XCTAssertFalse(following.pricedByHandNotFeed)

        let paused = InvestmentHolding(type: .gold, name: "Emas", currency: "IDR", lastPrice: 1_600_000)
        paused.setGoldSource(.bar(.antam))
        paused.setGoldFeed(false)
        XCTAssertTrue(paused.pricedByHandNotFeed, "a paused feed doesn't update it")

        let usd = InvestmentHolding(type: .gold, name: "XAU", currency: "USD", lastPrice: 100)
        XCTAssertTrue(usd.pricedByHandNotFeed, "dollar gold has no feed")
    }

    func testStocksAndCoinsFollowTheirSymbol() {
        let quoted = InvestmentHolding(type: .stock, name: "Contoh", symbol: "TLKM.JK", currency: "IDR", lastPrice: 4_000)
        XCTAssertFalse(quoted.pricedByHandNotFeed)
        let byHand = InvestmentHolding(type: .stock, name: "Contoh", currency: "IDR", lastPrice: 4_000, manualPrice: true)
        XCTAssertTrue(byHand.pricedByHandNotFeed)
        let coin = InvestmentHolding(type: .crypto, name: "Contoh", symbol: "BTC", currency: "USD", lastPrice: 1)
        XCTAssertFalse(coin.pricedByHandNotFeed)
    }

    /// No feed exists for these, so their cadence stays.
    func testFundsBondsPensionsAndDepositsKeepTheirCadence() {
        for type in [InvestmentType.mutualFund, .bond, .pension, .deposit] {
            let h = InvestmentHolding(type: type, name: "Contoh", currency: "IDR", lastPrice: 1_000)
            XCTAssertFalse(h.pricedByHandNotFeed, "\(type)")
        }
    }

    func testTheWords() {
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("invest.cadence.by_hand"), "Harga diisi sendiri")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(loc("invest.cadence.by_hand"), "Price you enter")
        }
    }
}
