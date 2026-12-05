import XCTest
@testable import DiPo

/// Every bank and e-wallet DiPo lists has its picture on Home's account chips
/// (BankTile): the bank's logo, or the app icon of an e-wallet or digital
/// bank. They name the user's own accounts and nothing else.
@MainActor
final class BankLogoTests: XCTestCase {

    /// No usable picture was found yet for these: their app icons show the
    /// app's own brand (JakOne, JConnect), not the bank. Their tile keeps the letter on the
    /// card's colours until a logo is added; then the id leaves this list.
    static let stillOnTheLetter: Set<String> = ["dki", "jatim"]

    func testEveryBankHasItsLogo() {
        for issuer in BankIssuer.all where !Self.stillOnTheLetter.contains(issuer.id) {
            XCTAssertNotNil(UIImage(named: "bank-" + issuer.id), issuer.id)
        }
    }

    func testTheListOfBanksOnTheLetterIsCurrent() {
        let ids = Set(BankIssuer.all.map(\.id))
        for id in Self.stillOnTheLetter {
            XCTAssertTrue(ids.contains(id), "\(id) is not a bank DiPo lists")
            XCTAssertNil(UIImage(named: "bank-" + id), "\(id) has a logo now: take it off the list")
        }
    }

    func testEveryWalletHasItsLogo() {
        for provider in WalletProvider.allCases where provider != .other {
            let key = BankTile.logoKey(isWallet: true, wallet: provider.rawValue, issuer: "")
            XCTAssertNotNil(key.flatMap { UIImage(named: "bank-" + $0) }, provider.rawValue)
        }
    }

    /// Square, and sharp at the chip's size on a 3x screen.
    func testTheLogosAreSquareAndSharp() throws {
        let keys = BankIssuer.all.map(\.id).filter { !Self.stillOnTheLetter.contains($0) }
            + ["gopay", "ovo", "dana", "linkaja", "paypal"]
        for key in keys {
            let logo = try XCTUnwrap(UIImage(named: "bank-" + key), key)
            XCTAssertEqual(logo.size.width, logo.size.height, key)
            XCTAssertGreaterThanOrEqual(logo.size.width * logo.scale, 60, key)
        }
    }

    /// blu and Neo are listed both as banks and as e-wallets and share one
    /// picture; "Other" and a card with no issuer keep the letter.
    func testTheKeys() {
        XCTAssertEqual(BankTile.logoKey(isWallet: true, wallet: "blu by BCA", issuer: ""), "blu")
        XCTAssertEqual(BankTile.logoKey(isWallet: true, wallet: "Neo Bank", issuer: ""), "neo")
        XCTAssertEqual(BankTile.logoKey(isWallet: true, wallet: "GoPay", issuer: ""), "gopay")
        XCTAssertEqual(BankTile.logoKey(isWallet: true, wallet: "SeaBank", issuer: ""), "seabank")
        XCTAssertNil(BankTile.logoKey(isWallet: true, wallet: "Other", issuer: ""))
        XCTAssertNil(BankTile.logoKey(isWallet: true, wallet: "", issuer: ""))
        XCTAssertNil(BankTile.logoKey(isWallet: false, wallet: "", issuer: ""))
        XCTAssertEqual(BankTile.logoKey(isWallet: false, wallet: "", issuer: "bri"), "bri")
    }
}
