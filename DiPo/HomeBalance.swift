import SwiftUI

// MARK: - Home: the total, above the cards
//
// Home opens on one short row: what every cash account holds together, and
// the days to payday. The card carousel under it shows one account at a
// time, so the total was never on screen before. What is left of the period
// is NOT said here: the period card below says it, with its parts, and the
// same figure twice on one screen is noise (build 110 said it twice).

/// Home's preferences. Kept on this device, like the appearance mode: they
/// are choices about one screen, not records worth a backup.
enum HomePrefs {
    /// Every figure on Home behind dots, from the eye on the total row.
    static let hideBalancesKey = "home_hide_balances"
}

/// "TOTAL · 3 ACCOUNTS  Rp 4.830.607 … 9 days to payday". Only shown with two
/// cash accounts or more: with one, the total is that card's balance, shown
/// right below it on the card.
struct HomeTotalRow: View {
    let total: Double
    let currency: String
    /// Cash accounts in the total. Credit cards are left out — what is owed
    /// on them is not money held — as Net Worth already does.
    let accounts: Int
    let payday: String?
    @Binding var hidden: Bool

    /// Worth a row of its own only when it says something the card does not.
    static func shows(cashAccounts: Int) -> Bool { cashAccounts >= 2 }

    /// The days to payday, in words. Nil without a salary schedule.
    static func paydayText(days: Int?) -> String? {
        guard let days, days >= 0 else { return nil }
        switch days {
        case 0:  return loc("home.hero.payday_today")
        case 1:  return loc("home.hero.payday_tomorrow")
        default: return String(format: loc("home.hero.payday_in"), days)
        }
    }

    private var amountText: String {
        (total < 0 ? "-" : "") + CurrencyManager.shared.formatted(Swift.abs(total), currency: currency)
    }

    /// ADR-003: the total is Home's hero, a card of its own over the cards
    /// to swipe through. A plain card like the rest of Home: no glow behind
    /// the figure (HomeMinimalTests).
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                // In sentence case, like every other label: spaced-out
                // capitals were harder to read and shouted the one word
                // above the money.
                Text(String(format: loc("home.total_accounts"), accounts))
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                Button {
                    HapticManager.shared.tap()
                    withAnimation(.easeOut(duration: 0.2)) { hidden.toggle() }
                } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 44, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(loc(hidden ? "home.show_all" : "home.hide_all"))
            }
            Text(hidden ? "••••••" : amountText)
                .font(.system(.largeTitle, weight: .bold).monospacedDigit())
                .foregroundStyle(total < 0 && !hidden ? AppTheme.red : AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.45), value: total)
                .accessibilityLabel(loc("home.total_balance"))
                // Hidden means not read out either.
                .accessibilityValue(hidden ? "" : amountText)
            if let payday {
                Text(payday)
                    .font(.system(.caption, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(AppTheme.cardMid, in: Capsule())
                    .padding(.top, 6)
            }
        }
        .padding(.leading, 18).padding(.trailing, 12).padding(.top, 10).padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
    }
}
