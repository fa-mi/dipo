import XCTest
@testable import DiPo

/// Forms offer rupiah and dollar only (Fahmi, 2026-12-14). Records already in
/// another currency still convert, show their symbol, and keep their currency
/// when edited.
@MainActor
final class CurrencyChoicesTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
            .joined(separator: "\n")
    }

    func testFormsOfferRupiahAndDollar() {
        XCTAssertEqual(CurrencyManager.pickerCurrencies().map(\.code), ["IDR", "USD"])
        XCTAssertEqual(CurrencyManager.pickerCurrencies(keeping: "IDR").map(\.code), ["IDR", "USD"])
        XCTAssertEqual(CurrencyManager.pickerCurrencies(keeping: "USD").map(\.code), ["IDR", "USD"])
    }

    /// An older euro record stays euro when it is opened to edit.
    func testAnOlderCurrencyStaysInItsOwnForm() {
        XCTAssertEqual(CurrencyManager.pickerCurrencies(keeping: "EUR").map(\.code), ["IDR", "USD", "EUR"])
        XCTAssertEqual(CurrencyManager.pickerCurrencies(keeping: "XYZ").map(\.code), ["IDR", "USD"])
    }

    /// The full table stays: old records keep their symbol and flag.
    func testOldRecordsStillReadRight() {
        XCTAssertEqual(CurrencyManager.supportedCurrencies.count, 12)
        XCTAssertEqual(CurrencyManager.symbol(for: "EUR"), "€")
        XCTAssertEqual(CurrencyManager.symbol(for: "SGD"), "S$")
        XCTAssertEqual(CurrencyManager.flag(for: "JPY"), "🇯🇵")
    }

    func testTheFormViewModelsFollow() {
        let recurring = RecurringExpenseViewModel()
        recurring.formCurrency = "IDR"
        XCTAssertEqual(recurring.currencies, ["IDR", "USD"])
        recurring.formCurrency = "SGD"
        XCTAssertEqual(recurring.currencies, ["IDR", "USD", "SGD"])

        let receivable = ReceivableViewModel()
        receivable.formCurrency = "USD"
        XCTAssertEqual(receivable.currencies, ["IDR", "USD"])

        let debt = DebtViewModel()
        debt.formCurrency = "IDR"
        XCTAssertEqual(debt.currencies, ["IDR", "USD"])
        debt.formCurrency = "GBP"
        XCTAssertEqual(debt.currencies, ["IDR", "USD", "GBP"])
    }

    /// No currency menu lists the whole table any more.
    func testNoMenuListsEveryCurrency() throws {
        let files = [
            "DiPo/AddTransactionSheet.swift", "CardManagementView.swift", "WishlistView.swift",
            "ReceiptPreviewSheet.swift", "RecurringExpense.swift", "Receivables.swift", "DebtManager.swift",
        ]
        for file in files {
            let text = try source(file)
            XCTAssertFalse(text.contains("ForEach(CurrencyManager.supportedCurrencies"), file)
            XCTAssertFalse(text.contains("supportedCurrencies.map(\\.code)"), file)
            XCTAssertTrue(text.contains("CurrencyManager.pickerCurrencies(keeping:"), file)
        }
    }
}
