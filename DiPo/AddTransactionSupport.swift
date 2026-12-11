import SwiftUI

// Support views for the redesigned Add Transaction sheet (ChatGPT's final
// "Catat Transaksi" design, handoff 2026-12-10, endorsed by Fahmi in chat
// 2026-12-11): a searchable category picker and the post-save success modal.
//
// No new colour tokens: every surface and accent reuses an existing AppTheme
// token, the way the form's own Save button does (green for everyone — the
// transaction form has never switched its primary action to gold for Royal).

// MARK: - Saved transaction summary

/// What the success modal reports — built from the record that was actually
/// written, never from the form's optimistic state (handoff §4).
struct SavedTxSummary: Identifiable {
    let id = UUID()
    /// "Pengeluaran" / "Pemasukan", already localised at capture time.
    let typeLabel: String
    let isExpense: Bool
    /// Absolute amount in the currency it was saved in.
    let amount: Double
    let currency: String
    let category: TxCategory
    let date: Date
    let cardLabel: String
}

// MARK: - Success modal

/// "Transaksi Berhasil Disimpan" — shown only after the SwiftData save returns,
/// over a scrim, with the real figure, category and date. Primary returns to
/// where the sheet was opened from; secondary clears the form for another entry.
struct TransactionSuccessModal: View {
    let summary: SavedTxSummary
    let onBackHome: () -> Void
    let onAddAnother: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            card
                .frame(maxWidth: 420)
                .padding(.horizontal, 28)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(AppTheme.accent.opacity(0.15))
                    .frame(width: 72, height: 72)
                Image(systemName: "checkmark")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(.top, 26)

            Text(loc("tx.saved_title"))
                .font(.system(.title2, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 16)

            Text(String(format: loc("tx.saved_msg"), summary.typeLabel,
                        CurrencyManager.shared.formatted(summary.amount, currency: summary.currency)))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 22)
                .padding(.top, 8)

            receipt
                .padding(.horizontal, 18)
                .padding(.top, 18)

            Button {
                HapticManager.shared.tap()
                onBackHome()
            } label: {
                Text(loc("tx.saved_back_home"))
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(AppTheme.onVividFill)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(AppTheme.accentFill, in: RoundedRectangle(cornerRadius: AppRadius.lg))
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, 18)
            .padding(.top, 18)

            Button {
                HapticManager.shared.tap()
                onAddAnother()
            } label: {
                Text(loc("tx.saved_add_another"))
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, 18)
            .padding(.top, 2)
            .padding(.bottom, 18)
        }
        .background(AppTheme.bg, in: RoundedRectangle(cornerRadius: 28))
    }

    private var receipt: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(hex: summary.category.iconBg).opacity(0.16))
                    .frame(width: 40, height: 40)
                Image(systemName: summary.category.icon)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(Color(hex: summary.category.iconBg))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.category.displayLabel)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(Self.dateText(summary.date))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
    }

    private static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: LanguageManager.shared.current == .indonesian ? "id_ID" : "en_US")
        f.dateFormat = "d MMMM yyyy"
        return f.string(from: date)
    }
}

// MARK: - Category picker (searchable)

/// A bottom sheet with a search field and the category list (handoff §1.2):
/// the user can type to narrow, then tap to pick. Replaces the inline tile
/// strip on the form — tiles cannot be searched, which the acceptance criteria
/// require. The smart category suggestion still lives on the form, so a picked
/// or suggested category shows in the form's category row either way.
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
        NavigationStack {
            ZStack {
                AppTheme.bg.ignoresSafeArea()
                VStack(spacing: 0) {
                    searchField
                    if filtered.isEmpty {
                        Spacer(minLength: 0)
                        Text(loc("tx.category_none"))
                            .font(.system(.subheadline))
                            .foregroundStyle(AppTheme.textSecondary)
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
                            .padding(.horizontal, 18)
                            .padding(.top, 8)
                            // Clamp the column so a long category name can't let
                            // the list slide sideways (ScrollWidthTests).
                            .containerRelativeFrame(.horizontal)
                        }
                    }
                }
            }
            .navigationTitle(loc("common.category"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("common.cancel")) { HapticManager.shared.tap(); dismiss() }
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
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
                }
                .accessibilityLabel(loc("common.cancel"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private func row(_ cat: TxCategory) -> some View {
        let on = selection == cat
        let hue = Color(hex: cat.iconBg)
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(on ? hue : hue.opacity(0.16))
                    .frame(width: 38, height: 38)
                Image(systemName: cat.icon)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(on ? .white : hue)
            }
            Text(cat.displayLabel)
                .font(.system(.body, weight: on ? .semibold : .regular))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer(minLength: 0)
            if on {
                Image(systemName: "checkmark")
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Divider().background(AppTheme.cardMid).padding(.leading, 56)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
