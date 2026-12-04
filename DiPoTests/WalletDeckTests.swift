import XCTest
@testable import DiPo

/// A card pulled out of its pocket: where it and the pocket's other cards go,
/// and how far a pull past the top of the Wallet page spreads the pocket.
@MainActor
final class WalletDeckTests: XCTestCase {

    private var top: CGFloat { WalletDeckLayout.top }
    private var edge: CGFloat { WalletDeckLayout.edge }
    private var shrink: CGFloat { WalletDeckLayout.shrink }

    /// The tapped card is at the front, full size, under the bar with Done,
    /// wherever it was in the pocket.
    func testTheTappedCardComesToTheFront() {
        for selected in 0..<4 {
            let spot = WalletDeckLayout.spot(of: selected, selected: selected, count: 4)
            XCTAssertEqual(spot.y, top)
            XCTAssertEqual(spot.scale, 1)
            for other in (0..<4) where other != selected {
                let behind = WalletDeckLayout.spot(of: other, selected: selected, count: 4)
                XCTAssertLessThan(behind.z, spot.z, "card \(other) behind card \(selected)")
            }
        }
    }

    /// Two edges show above it, each a little higher and a little smaller.
    /// Any card further back hides behind the higher edge.
    func testTwoEdgesShowBehindIt() {
        // Four cards, the second tapped: the others are 0, 2 and 3.
        let near = WalletDeckLayout.spot(of: 3, selected: 1, count: 4)
        let far = WalletDeckLayout.spot(of: 2, selected: 1, count: 4)
        let hidden = WalletDeckLayout.spot(of: 0, selected: 1, count: 4)

        XCTAssertEqual(near.y, top - edge)
        XCTAssertEqual(near.scale, 1 - shrink, accuracy: 0.0001)
        XCTAssertEqual(far.y, top - edge * 2)
        XCTAssertEqual(far.scale, 1 - shrink * 2, accuracy: 0.0001)
        XCTAssertEqual(hidden.y, far.y)
        XCTAssertEqual(hidden.scale, far.scale, accuracy: 0.0001)
        XCTAssertLessThan(hidden.z, far.z)
        XCTAssertLessThan(far.z, near.z)
    }

    /// A pocket of two shows one edge; a pocket of one, none to place.
    func testAPairShowsOneEdge() {
        let other = WalletDeckLayout.spot(of: 0, selected: 1, count: 2)
        XCTAssertEqual(other.y, top - edge)
        XCTAssertEqual(other.scale, 1 - shrink, accuracy: 0.0001)
        XCTAssertEqual(WalletDeckLayout.spot(of: 0, selected: 0, count: 1).y, top)
    }

    /// The edges stay on the page, clear of its top.
    func testTheEdgesStayOnThePage() {
        let highest = WalletDeckLayout.spot(of: 0, selected: 4, count: 5)
        XCTAssertGreaterThan(highest.y, 0)
    }

    /// A pull past the top spreads the pocket by most of the pull, up to a
    /// limit; scrolling the other way spreads nothing.
    func testAPullStretchesThePocketUpToALimit() {
        XCTAssertEqual(WalletDeckLayout.stretch(fromPull: -40), 0)
        XCTAssertEqual(WalletDeckLayout.stretch(fromPull: 0), 0)
        XCTAssertEqual(WalletDeckLayout.stretch(fromPull: 50), 40, accuracy: 0.0001)
        XCTAssertEqual(WalletDeckLayout.stretch(fromPull: 1_000), WalletDeckLayout.maxStretch)
    }

    /// The first card stays put, the last moves the whole stretch, the ones
    /// between are spread evenly; a lone card doesn't move.
    func testTheStretchSpreadsTheCardsEvenly() {
        XCTAssertEqual(WalletDeckLayout.stretchOffset(of: 0, count: 4, stretch: 90), 0)
        XCTAssertEqual(WalletDeckLayout.stretchOffset(of: 1, count: 4, stretch: 90), 30)
        XCTAssertEqual(WalletDeckLayout.stretchOffset(of: 2, count: 4, stretch: 90), 60)
        XCTAssertEqual(WalletDeckLayout.stretchOffset(of: 3, count: 4, stretch: 90), 90)
        XCTAssertEqual(WalletDeckLayout.stretchOffset(of: 0, count: 1, stretch: 90), 0)
    }

    /// The bar over the deck keeps a full tap target and sits above the
    /// highest edge, so Done never covers a card.
    func testTheBarFitsAboveTheDeck() {
        XCTAssertGreaterThanOrEqual(WalletDeckLayout.barHeight, 44)
        let highest = WalletDeckLayout.spot(of: 0, selected: 4, count: 5)
        XCTAssertLessThanOrEqual(WalletDeckLayout.barHeight, highest.y)
    }

    /// The panel's words, in both languages.
    func testThePanelsWordsInBothLanguages() {
        let keys = ["common.done", "a11y.close", "wallet.recent", "wallet.recent_hidden",
                    "wallet.no_recent", "wallet.act_main", "wallet.act_match", "main.make_main",
                    "main.is_main", "match.title", "emoney.act_read", "common.edit", "common.delete",
                    "wallet.pocket_conventional", "wallet.pocket_digital"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(key) in \(language)") }
            }
        }
    }
}
