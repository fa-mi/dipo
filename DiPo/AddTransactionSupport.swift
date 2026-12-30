import SwiftUI

// Support views for the Add Transaction sheet, laid out as ChatGPT's final
// "Catat Transaksi" mockup draws them (desain/chatgpt/2026-12-09-transaction-
// sheet-compact.html in fa-mi/dipo-mcp; ADR-033): plain rows with the field's
// name on the left and its value on the right, and bottom sheets for category,
// card and date. A save closes the form and the app's confirmation toast says
// what was recorded (ActionFeedback.swift); the mockup's success modal was
// dropped at Fahmi's request (2026-12-30).
//
// No new colour tokens. The mockup was drawn on DiPo's own: its page is `bg`,
// its card `cardDark`, its track `cardMid`, its ink `textPrimary` and
// `textSecondary`, its green `accent`, and its dark green text `accentText`.
// The filled action takes the brand colour, `BrandTint`: green for Free and
// gold for Royal, as the mockup's Royal variant draws it (ADR-034).

// MARK: - The amount as it is typed

/// Rupiah grouped while it is typed — "45.000", not "45000" — as the mockup
/// shows the figure. Rupiah only: it is written without a fraction, so its
/// field takes the number pad and every key is a digit. Other currencies keep
/// their decimals and show what was typed.
enum AmountGrouping {
    static func groups(_ currency: String) -> Bool { currency == "IDR" }

    /// What the field shows for what it holds: "45000" → "45.000".
    static func display(_ raw: String, currency: String) -> String {
        guard groups(currency), !raw.isEmpty, raw.allSatisfy(isDigit) else { return raw }
        var out: [Character] = []
        for (i, ch) in raw.reversed().enumerated() {
            if i > 0, i % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return String(out.reversed())
    }

    /// What the field holds for what is on screen: the grouping dots dropped,
    /// so a digit typed after "45.000" makes 450001, not 45.0001.
    static func raw(_ shown: String, currency: String) -> String {
        guard groups(currency) else { return shown }
        let undotted = shown.filter { $0 != "." }
        let digits: String
        if undotted.allSatisfy(isDigit) {
            digits = undotted
        } else {
            // Pasted with a currency mark or a fraction ("Rp 45.000,50"): read
            // it as every amount field does (NumberInput), whole rupiah only.
            let value = NumberInput.amount(shown)
            digits = value < 1 ? ""
                : value < 1e15 ? String(Int(value))
                : String(undotted.filter(isDigit))
        }
        let trimmed = digits.drop { $0 == "0" }
        return trimmed.isEmpty ? (digits.isEmpty ? "" : "0") : String(trimmed)
    }

    private static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
}

// MARK: - Dates as the form says them

enum TxDateText {
    /// The date row: "Hari ini, 11 Des 2026", or "9 Des 2026" for another day.
    static func row(_ date: Date) -> String {
        let text = formatter("d MMM yyyy").string(from: date)
        return Calendar.current.isDateInToday(date)
            ? String(format: loc("tx.date_today"), text) : text
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: LanguageManager.shared.current == .indonesian ? "id_ID" : "en_US")
        f.dateFormat = format
        return f
    }
}

// MARK: - Form rows

/// One line of the form: the field's name in ink on the left, its value on the
/// right, at least 56pt tall. The hairline under it is the caller's, so the
/// last row and the rows above it are drawn the same way.
struct TxFieldRow<Value: View>: View {
    let label: String
    let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 8)
            value
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// A row that opens a picker: the current choice and a chevron. A locked row
/// shows a padlock instead and does nothing, so it reads as on purpose.
struct TxPickerRow: View {
    let label: String
    let value: String
    var locked = false
    let action: () -> Void

    var body: some View {
        Button {
            HapticManager.shared.tap()
            action()
        } label: {
            TxFieldRow(label) {
                HStack(spacing: 8) {
                    Text(value)
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                    Image(systemName: locked ? "lock.fill" : "chevron.right")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
        .accessibilityAddTraits(locked ? [] : .isButton)
    }
}

// MARK: - Bottom sheets

/// A bottom sheet's head: its title on the left, a close cross on the right.
struct TxSheetHeader: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(.headline, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button {
                HapticManager.shared.tap()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("common.close"))
        }
    }
}

/// The date picker's sheet: a header, the picker, and Done. The choice is
/// live — the form follows as the user taps — so the cross and Done both keep
/// it.
///
/// The sheet is as tall as what it holds (PR #282 review: no empty band
/// between the time and Done). The three parts are measured and the detent is
/// their sum; if that is more than the screen allows (the largest text sizes),
/// the sheet stops at full height and the middle scrolls, Done still in view.
struct TxPickerSheet<Content: View>: View {
    let title: String
    /// Done is filled in the brand colour, like the form's Simpan (ADR-034).
    let tint: BrandTint
    let content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var headerHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var doneHeight: CGFloat = 0

    /// The form's margin, so the sheet's edges line up with the form's.
    private let margin: CGFloat = 20
    /// Title to picker: small, because the calendar already opens with its own
    /// space above the month (simulator screenshots, PR #284).
    private let headGap: CGFloat = 4
    private let gap: CGFloat = 16
    private let top: CGFloat = 20
    private let bottom: CGFloat = 12

    init(title: String, tint: BrandTint = BrandTint(), @ViewBuilder content: () -> Content) {
        self.title = title
        self.tint = tint
        self.content = content()
    }

    private var fittedHeight: CGFloat {
        top + headerHeight + headGap + contentHeight + gap + doneHeight + bottom
    }

    var body: some View {
        VStack(spacing: 0) {
            // The cross sits in a 44pt target; its glyph, not the target,
            // lines up with Done's edge.
            TxSheetHeader(title: title) { dismiss() }
                .padding(.leading, margin)
                .padding(.trailing, margin - 13)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                .padding(.bottom, headGap)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    content
                }
                .padding(.horizontal, margin)
                .containerRelativeFrame(.horizontal)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Never taller than what it holds; shorter only when the sheet is.
            .frame(maxHeight: contentHeight > 0 ? contentHeight : nil)
            Button {
                HapticManager.shared.tap()
                dismiss()
            } label: {
                Text(loc("common.done"))
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(tint.onMark)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .brandAction(tint, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, margin)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { doneHeight = $0 }
            .padding(.top, gap)
        }
        .padding(.top, top)
        .padding(.bottom, bottom)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents(contentHeight > 0 ? [.height(fittedHeight)] : [.large])
    }
}

/// "Pilih Tanggal": the month as a calendar, today by default, and the time
/// under it — the form kept a time before, and still does.
struct TxDateSheet: View {
    @Binding var date: Date
    var tint = BrandTint()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TxPickerSheet(title: loc("tx.pick_date"), tint: tint) {
            // Green for Free, gold for Royal (ADR-037).
            DatePicker("", selection: $date, displayedComponents: .date)
                .environment(\.locale, LanguageManager.shared.currentLocale)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(tint.calendar(dark: scheme == .dark))
            ListDivider(flush: true)
            TxFieldRow(loc("tx.time_label")) {
                DatePicker("", selection: $date, displayedComponents: .hourAndMinute)
                    .environment(\.locale, LanguageManager.shared.currentLocale)
                    .labelsHidden()
                    .tint(tint.calendar(dark: scheme == .dark))
            }
        }
    }
}

// MARK: - Category picker (searchable)

/// "Pilih Kategori": a search field over the category list (handoff §1.2).
/// Typing narrows the list, a tap picks and closes. The smart suggestion under
/// the name still sets the category too, and the form's row follows either way.
struct CategoryPickerSheet: View {
    let categories: [TxCategory]
    @Binding var selection: TxCategory
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [TxCategory] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return categories }
        return categories.filter { $0.displayLabel.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TxSheetHeader(title: loc("tx.pick_category")) { dismiss() }
                .padding(.horizontal, 16)
                .padding(.top, 18)
            searchField
                .padding(.horizontal, 16)
                .padding(.top, 8)
            if filtered.isEmpty {
                Text(loc("tx.category_none"))
                    .font(.system(.subheadline))
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.top, 40)
                Spacer(minLength: 0)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered, id: \.self) { cat in
                            Button {
                                HapticManager.shared.tap()
                                selection = cat
                                dismiss()
                            } label: {
                                row(cat)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                    // Clamp the column so a long category name can't let
                    // the list slide sideways (ScrollWidthTests).
                    .containerRelativeFrame(.horizontal)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
            TextField(loc("tx.category_search"), text: $query)
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textPrimary)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("common.cancel"))
            }
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 46)
        .background(AppTheme.bg, in: RoundedRectangle(cornerRadius: AppRadius.sm))
    }

    /// A category: its icon in its own colour (category circles keep their
    /// colours), its name, and for the chosen one a green wash and a tick.
    private func row(_ cat: TxCategory) -> some View {
        let on = selection == cat
        let hue = Color(hex: cat.iconBg)
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(hue.opacity(0.16))
                    .frame(width: 36, height: 36)
                Image(systemName: cat.icon)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(hue)
            }
            Text(cat.displayLabel)
                .font(.system(.subheadline, weight: on ? .semibold : .regular))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer(minLength: 0)
            if on {
                Image(systemName: "checkmark")
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(AppTheme.accentText)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .background {
            if on {
                RoundedRectangle(cornerRadius: AppRadius.sm)
                    .fill(AppTheme.accent.opacity(0.12))
            }
        }
        .overlay(alignment: .bottom) {
            if !on { ListDivider(flush: true) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
