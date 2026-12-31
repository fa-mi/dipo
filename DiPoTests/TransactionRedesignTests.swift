import XCTest
@testable import DiPo

/// ChatGPT's final "Catat Transaksi" design (handoff 2026-12-10, endorsed by
/// Fahmi in chat 2026-12-11): the + sheet is the transaction form alone — no
/// add-on shortcuts — category is a searchable picker, Save has a loading
/// guard, and Wallet moved to Profile. The success modal it drew was dropped
/// on 2026-12-30 for the app's toast (testSaveClosesWithAToast).
/// Reads the sources, the way WriteConfirmTests / HomeMinimalTests do, so the
/// wiring can't quietly come undone.
@MainActor
final class TransactionRedesignTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
            .joined(separator: "\n")
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
    }

    /// The add-on shortcut grid is gone from the screen and from the codebase,
    /// and the + sheet no longer wires its router.
    func testShortcutsRemoved() throws {
        XCTAssertFalse(exists("DiPo/PlusShortcuts.swift"), "shortcut source should be deleted")
        XCTAssertFalse(exists("DiPoTests/PlusShortcutsTests.swift"), "its tests should be deleted")

        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertFalse(form.contains("PlusShortcutGrid"), "no shortcut grid on the form")
        XCTAssertFalse(form.contains("shortcutsSection"), "no shortcut section on the form")

        let tab = try code("MainTabView.swift")
        XCTAssertFalse(tab.contains("PlusShortcutRoutes"), "no shortcut router")
    }

    /// The searchable category picker is still a tap away, behind the
    /// magnifier beside Kategori; a pick there counts as the user's own.
    func testCategoryIsASearchablePicker() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("showCategorySheet = true"), "the magnifier raises the picker")
        XCTAssertTrue(form.contains("CategoryPickerSheet(categories: availableCategories, selection: categoryByHand)"))

        let support = try code("DiPo/AddTransactionSupport.swift")
        XCTAssertTrue(support.contains("struct CategoryPickerSheet"))
        XCTAssertTrue(support.contains("loc(\"tx.category_search\")"), "the picker has a search field")
        XCTAssertTrue(support.contains("filter { $0.displayLabel.lowercased().contains(q) }"),
                      "typing narrows the list")
    }

    /// Fahmi, 2026-12-30, on the success card: "terlalu banyak konfirmasi
    /// secara ux buatkan animasi saja sukses begitu". A save closes the form
    /// and the app's toast says what was recorded, then goes by itself: no
    /// card to dismiss. Save still guards against a double commit.
    func testSaveClosesWithAToast() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("guard !isSaving else { return }"), "double-submit guard")
        XCTAssertTrue(form.contains("isSaving = true"))

        // The toast comes after the real save, from the record that was
        // written, and then the form closes.
        let save = try XCTUnwrap(form.range(of: "try context.save()"))
        let toast = try XCTUnwrap(form.range(of: "ActionFeedbackCenter.shared.transactionSaved("))
        XCTAssertLessThan(save.lowerBound, toast.lowerBound, "the toast follows the write")
        let after = form[toast.upperBound...]
        XCTAssertTrue(after.hasPrefix("\n            amount: record.amount, currency: record.currency,"),
                      "the figure is read back off the saved record")
        XCTAssertTrue(after.contains("dismiss()"), "the form closes")

        for gone in ["TransactionSuccessModal", "savedSummary", "SavedTxSummary",
                     "resetForAnother", "backToHome"] {
            XCTAssertFalse(form.contains(gone), gone)
        }
        let support = try code("DiPo/AddTransactionSupport.swift")
        XCTAssertFalse(support.contains("struct TransactionSuccessModal"))
        XCTAssertFalse(support.contains("struct SavedTxSummary"))
    }

    /// A save that doesn't reach the store (the phone out of space) says so:
    /// no "tercatat" toast, the entry and the debt are put back, and the form
    /// stays open with a red line, as a scanned receipt already does.
    func testAFailedSaveSaysSo() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertFalse(form.contains("try? context.save()"), "a failed save passes as saved")
        let save = try XCTUnwrap(form.range(of: "try context.save()"))
        let failed = try XCTUnwrap(form.range(of: "} catch {", range: save.upperBound..<form.endIndex))
        let toast = try XCTUnwrap(form.range(of: "ActionFeedbackCenter.shared.transactionSaved("))
        let handler = String(form[failed.upperBound..<toast.lowerBound])
        for step in ["card.transactions.removeAll { $0 === record }",
                     "paidDebt.debt.currentBalance = paidDebt.balance",
                     "CrashReporter.recordSDK(error, at: \"store.save_transaction\")",
                     "saveFailed = true", "isSaving = false", "return"] {
            XCTAssertTrue(handler.contains(step), step)
        }
        XCTAssertFalse(handler.contains("dismiss()"), "the form stays, to try again")
        XCTAssertTrue(form.contains("InlineBanner(tone: .error, message: loc(\"tx.save_failed\"))"))
        let words = try code("LanguageManager.swift")
        XCTAssertEqual(words.components(separatedBy: "\"tx.save_failed\":").count - 1, 2, "both tables")
    }

    /// The generic confirm-before-write (build 208/209) still gates the save:
    /// Fahmi chose to drop the card after the save, not the confirm before it.
    func testPreSaveConfirmStillWired() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("showSaveConfirm = true"))
        XCTAssertTrue(form.contains("confirmLabel: loc(\"common.save\")) { commitTransaction() }"))
    }

    /// Wallet opens from Profile now, through the existing Wallet route.
    func testWalletMovedToProfile() throws {
        let profile = try code("ProfileView.swift")
        XCTAssertTrue(profile.contains("NotificationCenter.default.post(name: .requestOpenWallet, object: nil)"))
        XCTAssertTrue(profile.contains("loc(\"plus.wallet\")"))

        let tab = try code("MainTabView.swift")
        XCTAssertTrue(tab.contains("requestOpenWallet"), "the tab routes it")
        XCTAssertTrue(tab.contains("vm.openWallet()"))

        let names = try code("DiPo/AppNotificationNames.swift")
        XCTAssertTrue(names.contains("requestOpenWallet"))
    }

    /// The form is laid out as ChatGPT's mockup draws it, not the old stacked
    /// boxes: the switch, the amount, then the fields in order — Nama,
    /// Kategori, Kartu, Tanggal, Catatan — with the date behind a bottom sheet
    /// and Save held at the bottom. Build 210 shipped the behaviour with the
    /// old layout still on screen; this keeps the two together.
    func testLayoutFollowsTheMockup() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("navigationTitle(loc(\"tx.add_title\"))"), "titled Catat Transaksi")
        XCTAssertTrue(form.contains("loc(\"tx.amount_label\")"), "Nominal over the figure")
        XCTAssertTrue(form.contains("TxFieldRow(loc(\"tx.name_label\"))"), "Nama is a row")
        XCTAssertTrue(form.contains("TxPickerRow(label: loc(\"common.date\")"), "Tanggal is a row")
        XCTAssertTrue(form.contains("TxFieldRow(loc(\"tx.notes\"))"), "Catatan is a row")
        XCTAssertTrue(form.contains("showDateSheet = true"), "the date row opens Pilih Tanggal")

        // In the mockup's order.
        let fields = try XCTUnwrap(form.range(of: "private var fieldsSection: some View {"))
        let order = ["nameRow", "categorySection", "cardSection", "loc(\"common.date\")", "notesRow"]
        let at = order.map { form.range(of: $0, range: fields.upperBound..<form.endIndex)?.lowerBound }
        XCTAssertFalse(at.contains(nil), "\(order)")
        XCTAssertEqual(at.compactMap { $0 }, at.compactMap { $0 }.sorted(), "Nama, Kategori, Kartu, Tanggal, Catatan")
        XCTAssertTrue(form.contains("TxDateSheet(date: $selectedDate, tint: brand)"))
        XCTAssertTrue(form.contains(".safeAreaInset(edge: .bottom, spacing: 0) { submitSection }"),
                      "Simpan is held at the bottom")
        XCTAssertTrue(form.contains("Text(loc(\"common.save\"))"), "the action reads Simpan")

        // The old boxes are gone from the form.
        for old in ["IconField(", "DateTimeFields(", "FormSectionLabel(", "currencyButtonLabel"] {
            XCTAssertFalse(form.contains(old), "\(old) is the old layout")
        }

        let support = try code("DiPo/AddTransactionSupport.swift")
        for part in ["struct TxFieldRow", "struct TxPickerRow", "struct TxSheetHeader",
                     "struct TxPickerSheet", "struct TxDateSheet"] {
            XCTAssertTrue(support.contains(part), part)
        }
        XCTAssertTrue(support.contains("loc(\"tx.pick_category\")"), "Pilih Kategori")
        XCTAssertTrue(support.contains(".datePickerStyle(.graphical)"), "the date sheet is a calendar")
    }

    /// Rupiah is grouped while it is typed ("45.000"), on the number pad, and
    /// the field holds bare digits, so the saved amount is what was shown.
    func testRupiahGroupsAsItIsTyped() throws {
        XCTAssertEqual(AmountGrouping.display("45000", currency: "IDR"), "45.000")
        XCTAssertEqual(AmountGrouping.display("1250000", currency: "IDR"), "1.250.000")
        XCTAssertEqual(AmountGrouping.display("450", currency: "IDR"), "450")
        XCTAssertEqual(AmountGrouping.display("12.5", currency: "USD"), "12.5", "decimals stay as typed")

        XCTAssertEqual(AmountGrouping.raw("45.0001", currency: "IDR"), "450001",
                       "a digit after the grouping is a digit, not a fraction")
        XCTAssertEqual(AmountGrouping.raw("45.00", currency: "IDR"), "4500", "backspace")
        XCTAssertEqual(AmountGrouping.raw("Rp 45.000,50", currency: "IDR"), "45000", "pasted")
        XCTAssertEqual(AmountGrouping.raw("05", currency: "IDR"), "5")
        XCTAssertEqual(AmountGrouping.raw("", currency: "IDR"), "")
        XCTAssertEqual(AmountGrouping.raw("12.5", currency: "USD"), "12.5")

        // Typed key by key and deleted key by key, the field and what it
        // holds stay in step.
        var held = ""
        for key in "1250000" {
            held = AmountGrouping.raw(AmountGrouping.display(held, currency: "IDR") + String(key),
                                      currency: "IDR")
        }
        XCTAssertEqual(AmountGrouping.display(held, currency: "IDR"), "1.250.000")
        XCTAssertEqual(NumberInput.amount(held), 1_250_000)
        for _ in 0..<7 {
            held = AmountGrouping.raw(String(AmountGrouping.display(held, currency: "IDR").dropLast()),
                                      currency: "IDR")
        }
        XCTAssertEqual(held, "")

        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("TextField(\"0\", text: amountField)"))
        XCTAssertTrue(form.contains("AmountGrouping.groups(currency) ? .numberPad : .decimalPad"))
    }

    /// Royal sees the form's filled actions in gold, Free in green (ADR-034,
    /// Fahmi in chat 2026-12-11: "royal berwarna emas"): Simpan and Done on the
    /// date sheet. The card sheet is gone: the cards are on the form (PR #282
    /// review), and so is the success modal (2026-12-30).
    func testRoyalActionsAreGold() throws {
        XCTAssertEqual(BrandTint(isRoyal: true).mark, AppTheme.royalGold)
        XCTAssertEqual(BrandTint(isRoyal: true).onMark, AppTheme.onRoyalFill)
        XCTAssertEqual(BrandTint().mark, AppTheme.accent)
        XCTAssertEqual(BrandTint().onMark, AppTheme.onVividFill)

        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains(".brandAction(brand, in: RoundedRectangle(cornerRadius: 15), enabled: canSubmit)"),
                      "Simpan, dimmed until it can save")
        XCTAssertTrue(form.contains("canSubmit ? brand.onMark"), "Simpan's label")
        XCTAssertTrue(form.contains("recommendTint: brand.ink"), "the sparkle on the detected tile")
        XCTAssertFalse(form.contains("AppTheme.accentFill"), "no fixed green fill left on the form")

        let support = try code("DiPo/AddTransactionSupport.swift")
        XCTAssertEqual(support.components(separatedBy: ".brandAction(tint, in:").count - 1, 1,
                       "Done on the date sheet")
        XCTAssertTrue(support.contains("TxPickerSheet(title: loc(\"tx.pick_date\"), tint: tint)"))
        XCTAssertFalse(support.contains("AppTheme.accentFill"), "no fixed green fill left in the sheets")
    }

    /// Fahmi asked for a "neon" gold (2026-12-12) and chose B, Royal's action
    /// buttons only: the splash's gold metal with a glow, as the tab bar's +
    /// wears it (ADR-035). Free's buttons stay plain green; lines, charts
    /// and marks keep `mark`.
    func testRoyalActionsWearTheGoldMetal() throws {
        XCTAssertEqual(BrandTint(isRoyal: true).metal, [AppTheme.royalMetalLight, AppTheme.royalMetalDeep])
        XCTAssertEqual(BrandTint(isRoyal: true).mark, AppTheme.royalGold, "marks keep the gold they had")
        XCTAssertEqual(BrandTint().actionGlow(dark: true), .clear, "Free has no glow")
        XCTAssertEqual(BrandTint().actionGlow(dark: false), .clear, "Free has no glow")
        XCTAssertNotEqual(BrandTint(isRoyal: true).actionGlow(dark: true), .clear)
        XCTAssertNotEqual(BrandTint(isRoyal: true).actionGlow(dark: false), .clear)

        let tint = try code("DiPo/HomeDesign.swift")
        XCTAssertTrue(tint.contains("AnyShapeStyle(LinearGradient(colors: metal, startPoint: .top, endPoint: .bottom))"),
                      "Royal's fill is the metal, light at the top")
        XCTAssertTrue(tint.contains(": AnyShapeStyle(mark)"), "Free's fill is its green")
        XCTAssertTrue(tint.contains(".fill(tint.actionFill.opacity(enabled ? 1 : 0.35))"), "dimmed until it can run")
        XCTAssertTrue(tint.contains("color: enabled ? tint.actionGlow(dark: dark) : .clear"), "unlit until it can run")

        let files = ["DiPo/AddTransactionSheet.swift", "DiPo/AddTransactionSupport.swift",
                     "DiPo/StatisticsView+Overview.swift"]
        for path in files {
            let source = try code(path)
            XCTAssertFalse(source.contains(".background(brand.mark") || source.contains(".background(tint.mark"),
                           "\(path): a filled action takes brandAction")
        }
        XCTAssertTrue(try code("DiPo/StatisticsView+Overview.swift").contains(".brandAction(brand, in: Capsule())"),
                      "the first-transaction button")
    }

    /// The final alignment Fahmi agreed (relayed on PR #284, 2026-12-13): the
    /// chosen kind wears the brand, green for Free and gold for Royal, and the
    /// other stays neutral. Expense keeps ↑ and Income ↓.
    func testTheChosenKindWearsTheBrand() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        let start = try XCTUnwrap(form.range(of: "private var typeSection"))
        let end = try XCTUnwrap(form.range(of: "private var", range: start.upperBound..<form.endIndex))
        let section = String(form[start.upperBound..<end.lowerBound])
        // Fahmi on build 216 (2026-12-14): Royal's gold here matches the
        // tab bar's +, the metal; Free's `actionFill` is its plain green.
        XCTAssertTrue(section.contains(".fill(brand.actionFill)"), "the chosen kind is filled in the brand colour")
        XCTAssertFalse(section.contains(".fill(brand.mark)"), "not the flat gold that read muddy beside the +")
        XCTAssertFalse(section.contains("actionGlow"), "a selection, not an action: no glow")
        XCTAssertTrue(section.contains("on ? brand.onMark"), "its label is the ink that reads on that fill")
        XCTAssertTrue(section.contains(": AppTheme.textSecondary"), "the other kind stays neutral")
        XCTAssertFalse(section.contains("AppTheme.cardDark"), "no neutral pill left on the chosen kind")
        XCTAssertEqual(AddTransactionSheet.AddTxType.expense.icon, "arrow.up.circle.fill")
        XCTAssertEqual(AddTransactionSheet.AddTxType.income.icon, "arrow.down.circle.fill")
    }

    /// Fahmi, after build 213: "catat transaksi tanggal emas untuk royal", and
    /// no ROYAL label, since the gold already says it (ADR-037). The calendar
    /// takes the gold that reads on each ground; Free keeps its green.
    func testRoyalCalendarIsGold() throws {
        XCTAssertEqual(BrandTint().calendar(dark: true), AppTheme.accent)
        XCTAssertEqual(BrandTint().calendar(dark: false), AppTheme.accent)
        XCTAssertEqual(BrandTint(isRoyal: true).calendar(dark: true), AppTheme.royalMetalDeep)
        XCTAssertEqual(BrandTint(isRoyal: true).calendar(dark: false), AppTheme.royalGoldText)

        let support = try code("DiPo/AddTransactionSupport.swift")
        let start = try XCTUnwrap(support.range(of: "struct TxDateSheet"))
        let end = try XCTUnwrap(support.range(of: "struct CategoryPickerSheet"))
        let sheet = String(support[start.upperBound..<end.lowerBound])
        XCTAssertEqual(sheet.components(separatedBy: ".tint(tint.calendar(dark: scheme == .dark))").count - 1, 2,
                       "the calendar and the time")
        XCTAssertFalse(sheet.contains("AppTheme.accent"), "no fixed green left in Pilih Tanggal")
        XCTAssertFalse(try code("DiPo/AddTransactionSheet.swift").contains("ROYAL"), "no ROYAL label")
    }

    /// Fahmi's TestFlight review of build 211 (relayed on PR #282, 2026-12-12):
    /// Expense goes up, Income comes down, as the edit form and Home draw them.
    func testArrowsFollowDiPo() throws {
        XCTAssertEqual(AddTransactionSheet.AddTxType.expense.icon, "arrow.up.circle.fill")
        XCTAssertEqual(AddTransactionSheet.AddTxType.income.icon, "arrow.down.circle.fill")
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("Image(systemName: type.icon)"), "the switch draws them")
        let edit = try code("DiPo/TransactionDetailSheet.swift")
        XCTAssertTrue(edit.contains("self == .expense ? \"arrow.up.circle.fill\" : \"arrow.down.circle.fill\""),
                      "the edit form, which the add form matches")
    }

    /// Category and card are chosen by sight, not behind a row: the category
    /// tiles in their own colours, and the cards' own faces, swiped.
    func testCategoryAndCardAreShownAsThemselves() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("CategoryTilePicker(categories: availableCategories, selection: categoryByHand,"))
        XCTAssertTrue(form.contains("recommended: recommendedCategory"), "the detected tile is marked")
        XCTAssertTrue(form.contains("CardSwipePicker(cards: vm.cards, selectedIndex: $selectedCardIndex,"))
        XCTAssertTrue(form.contains("locked: lockToPreselectedCard, inset: 20)"), "a fixed card shows alone")
        XCTAssertTrue(form.contains("showCategorySheet = true"), "search is still a tap away")
        for gone in ["TxPickerRow(label: loc(\"common.category\")", "TxPickerRow(label: loc(\"debt.card\")",
                     "showCardSheet", "cardSheet"] {
            XCTAssertFalse(form.contains(gone), gone)
        }
        let shared = try code("AppShared.swift")
        XCTAssertTrue(shared.contains("var recommended: TxCategory? = nil"))
        XCTAssertTrue(shared.contains(".accessibilityValue(recommended == cat ? loc(\"tx.recommended\") : \"\")"),
                      "VoiceOver hears which tile was suggested")
    }

    /// Detection keeps choosing while the user leaves the category alone; once
    /// they pick one themselves, a name edit offers the detected one instead of
    /// taking it silently.
    func testAHandPickedCategoryStays() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertTrue(form.contains("if txType == .expense, !categoryPickedByHand,"))
        XCTAssertTrue(form.contains("set: { selectedCategory = $0; categoryPickedByHand = true }"))
        XCTAssertTrue(form.contains("CategoryPickerSheet(categories: availableCategories, selection: categoryByHand)"),
                      "a pick from the search counts as the user's")
        XCTAssertTrue(form.contains("showsWhenApplied: !categoryPickedByHand,"))
        XCTAssertTrue(form.contains("@State private var categoryPickedByHand = false"), "a fresh entry detects again")
    }

    /// The date sheet is as tall as what it holds, not a fixed share of the
    /// screen with an empty band above Done.
    func testDateSheetFitsItsContent() throws {
        let form = try code("DiPo/AddTransactionSheet.swift")
        XCTAssertFalse(form.contains(".fraction(0.8)"))
        let support = try code("DiPo/AddTransactionSupport.swift")
        XCTAssertTrue(support.contains(".presentationDetents(contentHeight > 0 ? [.height(fittedHeight)] : [.large])"))
        XCTAssertTrue(support.contains(".frame(maxHeight: contentHeight > 0 ? contentHeight : nil)"),
                      "the middle scrolls only when the sheet can't hold it")
    }

    /// The rows read the date the way the mockup does.
    func testDateRowSaysToday() {
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertTrue(TxDateText.row(.now).hasPrefix("Hari ini, "))
            let lastYear = Calendar.current.date(byAdding: .year, value: -1, to: .now)!
            XCTAssertFalse(TxDateText.row(lastYear).hasPrefix("Hari ini"))
        }
    }

    /// Every new string is in both language tables.
    func testNewWordsInBothLanguages() {
        let keys = ["feedback.tx_saved", "tx.category_search", "tx.category_none",
                    "profile.wallet_sub",
                    "tx.add_title", "tx.amount_label", "tx.name_row_placeholder",
                    "tx.optional_value", "tx.date_today", "tx.pick_category",
                    "tx.pick_date", "tx.time_label", "tx.recommended"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                    XCTAssertFalse(loc(key).isEmpty, "\(key) in \(language)")
                }
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("feedback.tx_saved"), "%@ tercatat")
            // Fahmi chose the title after build 214 (ADR-038).
            XCTAssertEqual(loc("tx.add_title"), "Catat Transaksi")
            XCTAssertEqual(loc("tx.amount_label"), "Nominal")
        }
        LanguageManager.shared.withLanguage(.english) {
            XCTAssertEqual(loc("tx.add_title"), "Log Transaction")
        }
        // The success card's words went with it, from both tables.
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in ["tx.saved_title", "tx.saved_msg", "tx.saved_back_home", "tx.saved_add_another"] {
                    XCTAssertEqual(loc(key), key, "\(key) in \(language)")
                }
            }
        }
    }
}
