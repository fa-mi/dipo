import XCTest
@testable import DiPo

/// ChatGPT's answer on dipo-mcp PR #41 (2026-12-21) for the Pengeluaran
/// Bulanan form: its words in both languages, and which of its greens turn
/// gold for Royal. Only the form; the feature's name elsewhere stays.
@MainActor
final class RecurringFormCopyTests: XCTestCase {

    private func words(_ language: LanguageManager.Language) -> [String: String] {
        var out: [String: String] = [:]
        LanguageManager.shared.withLanguage(language) {
            for key in ["recurring.new_title", "recurring.edit_title", "recurring.label",
                        "recurring.save", "recurring.save_changes", "recurring.not_linked",
                        "recurring.not_linked_sub", "recurring.buys_assets", "recurring.buys_sub",
                        "recurring.buys_no_price", "recurring.buys_preview", "recurring.buys_amount"] {
                out[key] = loc(key)
            }
        }
        return out
    }

    func testIndonesian() {
        let w = words(.indonesian)
        XCTAssertEqual(w["recurring.new_title"], "Pengeluaran Bulanan")
        XCTAssertEqual(w["recurring.edit_title"], "Ubah Pengeluaran Bulanan")
        XCTAssertEqual(w["recurring.label"], "Nama pengeluaran")
        XCTAssertEqual(w["recurring.save"], "Simpan pengeluaran")
        XCTAssertEqual(w["recurring.save_changes"], "Simpan perubahan")
        XCTAssertEqual(w["recurring.not_linked"], "Tidak ditautkan")
        XCTAssertEqual(w["recurring.not_linked_sub"], "Ini hanya pengeluaran bulanan")
        XCTAssertEqual(w["recurring.buys_assets"], "Aset investasi")
    }

    func testEnglish() {
        let w = words(.english)
        XCTAssertEqual(w["recurring.new_title"], "Recurring Expense")
        XCTAssertEqual(w["recurring.edit_title"], "Edit Recurring Expense")
        XCTAssertEqual(w["recurring.label"], "Expense name")
        XCTAssertEqual(w["recurring.save"], "Save expense")
        XCTAssertEqual(w["recurring.save_changes"], "Save changes")
        XCTAssertEqual(w["recurring.not_linked"], "Not linked")
        XCTAssertEqual(w["recurring.not_linked_sub"], "This is only a recurring expense")
        XCTAssertEqual(w["recurring.buys_assets"], "Investments")
        XCTAssertEqual(w["recurring.buys_sub"], "Each payment will also be added to this investment.")
        XCTAssertEqual(w["recurring.buys_no_price"],
                       "This investment doesn't have a price yet. Payments will still be recorded, but no purchase will be added until a price is available.")
        XCTAssertEqual(w["recurring.buys_preview"],
                       "Each payment adds about %@ at %@/%@. If your provider shows a different amount, you can adjust it on the investment page.")
        XCTAssertEqual(w["recurring.buys_amount"], "Each payment adds %@ to %@.")
    }

    /// Gold only where it marks Royal: Simpan (ADR-035) and the chosen day
    /// (ADR-037). The calendar icon and the card dots are neutral; the
    /// auto-record switch and the category tiles keep what they had.
    func testOnlyTheTierMarksTurnGold() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("RecurringExpense.swift"), encoding: .utf8)
        let form = try XCTUnwrap(src.range(of: "struct RecurringFormSheet"))
        let body = String(src[form.lowerBound...])

        XCTAssertTrue(body.contains("PaydayGrid(day: $vm.formDay, tint: brand)"), "the chosen day takes the plan's calendar colour")
        XCTAssertTrue(body.contains(".brandAction(brand, in: RoundedRectangle(cornerRadius: AppRadius.lg))"), "Simpan wears the plan's action fill")
        XCTAssertTrue(body.contains("loc(isEditing ? \"recurring.save_changes\" : \"recurring.save\")"))

        let day = try XCTUnwrap(body.range(of: "private var daySection: some View"))
        let dayBody = String(body[day.upperBound...].prefix(1600))
        XCTAssertTrue(dayBody.contains(".foregroundStyle(AppTheme.textSecondary)\n                        .frame(width: 32, height: 32)\n                        .background(AppTheme.cardMid, in: Circle())"),
                      "the calendar icon is neutral")
        XCTAssertFalse(dayBody.contains("accentFill"))

        XCTAssertTrue(body.contains("currentDot: AppTheme.textPrimary"), "the card dots are neutral")

        // Free keeps its green: the grid's calendar colour is the accent.
        XCTAssertEqual(BrandTint().calendar(dark: false), AppTheme.accent)
        XCTAssertEqual(BrandTint().calendar(dark: true), AppTheme.accent)
        XCTAssertEqual(BrandTint(isRoyal: true).calendar(dark: false), AppTheme.royalGoldText)
        XCTAssertEqual(BrandTint(isRoyal: true).calendar(dark: true), AppTheme.royalMetalDeep)
    }
}
