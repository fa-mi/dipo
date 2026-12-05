import XCTest
@testable import DiPo

/// Every bank and e-wallet DiPo lists has its picture on Home's account chips
/// (BankTile): the bank's logo, or the app icon of an e-wallet or digital
/// bank. They name the user's own accounts and nothing else.
@MainActor
final class BankLogoTests: XCTestCase {

    func testEveryBankHasItsLogo() {
        for issuer in BankIssuer.all {
            XCTAssertNotNil(UIImage(named: "bank-" + issuer.id), issuer.id)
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
        let keys = BankIssuer.all.map(\.id) + ["gopay", "ovo", "dana", "linkaja", "paypal"]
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

    /// An account with no bank chosen wears the bank its name ends with, as
    /// accounts from before the bank picker were named; a chosen bank or
    /// wallet still wins, and a plain colour is no bank.
    func testABankInTheNameGivesTheLogo() {
        XCTAssertEqual(BankTile.logoKey(isWallet: false, wallet: "", issuer: "", holder: "Budi Santoso BRI"), "bri")
        XCTAssertEqual(BankTile.logoKey(isWallet: false, wallet: "", issuer: "", holder: "Tabungan BCA"), "bca")
        XCTAssertEqual(BankTile.logoKey(isWallet: false, wallet: "", issuer: "", holder: "Gaji Mandiri"), "mandiri")
        XCTAssertEqual(BankTile.logoKey(isWallet: false, wallet: "", issuer: "neutral-2", holder: "Budi BCA"), "bca")
        XCTAssertEqual(BankTile.logoKey(isWallet: false, wallet: "", issuer: "bni", holder: "Budi BCA"), "bni")
        XCTAssertEqual(BankTile.logoKey(isWallet: true, wallet: "GoPay", issuer: "", holder: "Budi BCA"), "gopay")
        XCTAssertNil(BankTile.logoKey(isWallet: false, wallet: "", issuer: "", holder: "Dana Darurat"),
                     "an everyday word is not a bank")
        XCTAssertNil(BankTile.logoKey(isWallet: false, wallet: "", issuer: "", holder: "Tabungan"))
        for key in ["bri", "bca", "mandiri"] {
            XCTAssertNotNil(UIImage(named: "bank-" + key), key)
        }
    }
}
