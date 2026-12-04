import XCTest
@testable import DiPo

/// Home's standing card: how many days the money lasts at the usual spending,
/// whether that reaches payday, and how the days are said.
@MainActor
final class MoneyRunwayTests: XCTestCase {

    /// Rp 3 jt a month is Rp 100 rb a day; Rp 4,85 jt lasts 48 whole days.
    func testTheDaysAreTheMoneyOverTheUsualDay() throws {
        let r = try XCTUnwrap(MoneyRunway.read(cash: 4_850_000, cardBills: 0, monthlySpending: 3_000_000))
        XCTAssertEqual(r.perDay, 100_000, accuracy: 0.001)
        XCTAssertEqual(r.days, 48)
        XCTAssertEqual(r.money, 4_850_000, accuracy: 0.001)
    }

    /// A credit card's bill is paid from the cash, so it comes off first.
    func testCardBillsComeOffTheCash() throws {
        let r = try XCTUnwrap(MoneyRunway.read(cash: 5_000_000, cardBills: 1_000_000, monthlySpending: 3_000_000))
        XCTAssertEqual(r.money, 4_000_000, accuracy: 0.001)
        XCTAssertEqual(r.days, 40)
        XCTAssertEqual(r.cardBills, 1_000_000, accuracy: 0.001)
    }

    /// Someone who has only just started logging has no usual spending yet:
    /// no days are counted, and the card shows the ladder alone.
    func testNoUsualSpendingNoDays() {
        XCTAssertNil(MoneyRunway.read(cash: 2_000_000, cardBills: 0, monthlySpending: 0))
        XCTAssertNil(MoneyRunway.read(cash: 2_000_000, cardBills: 0, monthlySpending: 0.4))
    }

    /// Bills larger than the cash leave nothing: no days, no payday line.
    func testBillsBeyondTheCashLeaveNothing() throws {
        let r = try XCTUnwrap(MoneyRunway.read(cash: 800_000, cardBills: 1_200_000, monthlySpending: 3_000_000))
        XCTAssertEqual(r.days, 0)
        XCTAssertNil(MoneyRunway.payday(r, daysToPayday: 10))
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(MoneyRunway.headline(r), loc("runway.empty"))
        }
        let plain = try XCTUnwrap(MoneyRunway.read(cash: -50_000, cardBills: 0, monthlySpending: 3_000_000))
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(MoneyRunway.headline(plain), loc("runway.empty_plain"))
        }
    }

    /// Lasting to payday or past it is covered; short says by how many days.
    func testPaydayCoveredOrShort() throws {
        let long = try XCTUnwrap(MoneyRunway.read(cash: 4_850_000, cardBills: 0, monthlySpending: 3_000_000))
        XCTAssertEqual(MoneyRunway.payday(long, daysToPayday: 12), .covered)
        XCTAssertEqual(MoneyRunway.payday(long, daysToPayday: 48), .covered)
        let short = try XCTUnwrap(MoneyRunway.read(cash: 900_000, cardBills: 0, monthlySpending: 3_000_000))
        XCTAssertEqual(MoneyRunway.payday(short, daysToPayday: 20), .short(11))
        XCTAssertNil(MoneyRunway.payday(short, daysToPayday: nil), "no salary schedule, no payday line")
    }

    /// Days while they are easy to picture, months after two of them, and no
    /// number past two years.
    func testTheDaysInWords() {
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(MoneyRunway.durationText(days: 0), "kurang dari sehari")
            XCTAssertEqual(MoneyRunway.durationText(days: 1), "1 hari")
            XCTAssertEqual(MoneyRunway.durationText(days: 45), "45 hari")
            XCTAssertEqual(MoneyRunway.durationText(days: 60), "60 hari")
            XCTAssertEqual(MoneyRunway.durationText(days: 150), "±5 bulan")
            XCTAssertEqual(MoneyRunway.durationText(days: 800), "lebih dari 2 tahun")
            XCTAssertEqual(MoneyRunway.statusText(.short(1)), "Bisa habis sehari sebelum gajian")
            XCTAssertEqual(MoneyRunway.statusText(.short(11)), "Bisa habis 11 hari sebelum gajian")
        }
    }

    /// A huge balance against a tiny spend doesn't overflow.
    func testAHugeBalanceStaysCounted() throws {
        let r = try XCTUnwrap(MoneyRunway.read(cash: 1e15, cardBills: 0, monthlySpending: 30))
        XCTAssertEqual(r.days, MoneyRunway.longest)
    }

    func testTheCardsWordsInBothLanguages() {
        let keys = ["runway.lasts", "runway.less_than_day", "runway.day_one", "runway.days", "runway.months",
                    "runway.years", "runway.per_day", "runway.after_cards", "runway.to_payday", "runway.short",
                    "runway.short_one", "runway.empty", "runway.empty_plain", "runway.open_ladder",
                    "ladder.title", "ladder.card_step", "ladder.card_done"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(key) in \(language)") }
            }
        }
    }
}
