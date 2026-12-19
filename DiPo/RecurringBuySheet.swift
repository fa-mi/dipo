import SwiftUI

// MARK: - What a Pengeluaran Bulanan buys

/// "Membeli investasi": the sheet behind the form's investment row. ChatGPT
/// drew it (dipo-mcp PR #41, 2026-12-18): "Tidak ditautkan" on its own with a
/// neutral icon, then the holdings a payment can buy under "Aset investasi",
/// so not buying anything no longer reads like one of the holdings. Built from
/// the final mockup (dipo-mcp handoff 2026-12-19), which Fahmi approved.
///
/// The choice is live, as in Pilih Tanggal: the form follows each tap, and the
/// cross and Selesai both keep it. The chosen row's mark is the plan's
/// calendar colour (ADR-037): green for Free, gold for Royal.
struct RecurringBuySheet: View {
    /// Holdings a payment can buy (`RecurringInvestment.canBuy`).
    let holdings: [InvestmentHolding]
    @Binding var selection: UUID?
    var tint = BrandTint()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TxPickerSheet(title: loc("recurring.buys_label"), tint: tint) {
            VStack(alignment: .leading, spacing: 0) {
                row(id: nil,
                    icon: "minus.circle", iconColor: AppTheme.textSecondary, tile: AppTheme.cardMid,
                    title: loc("recurring.not_linked"), subtitle: loc("recurring.not_linked_sub"))
                if !holdings.isEmpty {
                    Text(loc("recurring.buys_assets"))
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 18)
                        .padding(.bottom, 6)
                    ForEach(Array(holdings.enumerated()), id: \.element.id) { i, h in
                        if i > 0 {
                            Rectangle().fill(AppTheme.cardMid.opacity(0.7)).frame(height: 1)
                                .padding(.leading, 46)
                        }
                        row(id: h.id,
                            icon: h.type.icon, iconColor: h.type.color, tile: h.type.color.opacity(0.15),
                            title: h.name, subtitle: h.type.displayName)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(id: UUID?, icon: String, iconColor: Color, tile: Color,
                     title: String, subtitle: String) -> some View {
        let on = selection == id
        return Button {
            HapticManager.shared.select()
            selection = id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 34, height: 34)
                    .background(tile, in: RoundedRectangle(cornerRadius: AppRadius.sm))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                mark(on)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A filled disc with the check cut in the ink that sits on the plan's
    /// colour: white on Royal's deep gold in light mode (4.96:1), dark on the
    /// metal's deep stop in dark mode (6.89:1). An empty ring when not chosen.
    @ViewBuilder private func mark(_ on: Bool) -> some View {
        if on {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(.title3))
                .symbolRenderingMode(.palette)
                .foregroundStyle(AppTheme.onVividFill, tint.calendar(dark: scheme == .dark))
        } else {
            Image(systemName: "circle")
                .font(.system(.title3))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }
}
