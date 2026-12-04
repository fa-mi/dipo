import SwiftUI
import SwiftData

// MARK: - Net worth, in Wallet
//
// Cash and savings minus debts (DiPo/NetWorth.swift). It was a card on Home,
// under the period card; Home keeps to the money to spend now, and this is
// about everything owned and owed, so it moved here, under the accounts it
// is made from (.mock/home-calm.html).

struct WalletNetWorth: View {
    let cards: [BankCard]

    @Query(filter: #Predicate<SavingsGoal> { !$0.isCompleted }) private var goals: [SavingsGoal]
    @Query(filter: #Predicate<Receivable> { !$0.isSettled }) private var receivables: [Receivable]
    @Query(filter: #Predicate<DebtRecord> { $0.isActive }) private var debts: [DebtRecord]
    @Query private var installments: [CardInstallment]
    @Query private var holdings: [InvestmentHolding]
    @Query private var assets: [PhysicalAsset]
    @State private var premium = PremiumManager.shared
    /// Worked out on appear and after each save, not on every redraw: it
    /// reads every transaction (DiPo/StoreChange.swift).
    @State private var worth = NetWorthParts()

    /// It reads two Royal features, savings goals and debts, so it needs
    /// both, as it did on Home.
    private var canSee: Bool {
        premium.canAccess(.savingsGoals) && premium.canAccess(.smartDebt)
    }

    /// Without debts it is only the cash total again, which the pockets
    /// already show.
    static func shows(_ worth: NetWorthParts, canSee: Bool) -> Bool {
        canSee && worth.liabilities > 0.5
    }

    /// Space above the card, only when there is a card.
    var top: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            // Always there, so the figure is worked out even while the card
            // is not: an empty Group never appears, and would never show it.
            Color.clear.frame(height: 0)
            if Self.shows(worth, canSee: canSee) {
                card.padding(.top, top)
            }
        }
        .onStoreChange(perform: recompute)
        .onChange(of: cards.count) { _, _ in recompute() }
    }

    private func recompute() {
        let parts = NetWorth.parts(cards: cards, goals: goals, receivables: receivables,
                                   holdings: holdings, assets: assets,
                                   debts: debts, installments: installments,
                                   currency: CurrencyManager.shared.preferredCurrency)
        if parts != worth { worth = parts }
    }

    private func fmt(_ v: Double) -> String {
        CurrencyManager.shared.formatted(v, currency: CurrencyManager.shared.preferredCurrency)
    }

    private var card: some View {
        let netWorth = worth.total
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(systemName: "chart.pie.fill").font(.system(.footnote)).foregroundStyle(AppTheme.purple)
                Text(loc("home.net_worth")).font(.system(.caption, weight: .medium)).foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text((netWorth < 0 ? "-" : "") + fmt(Swift.abs(netWorth)))
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(netWorth >= 0 ? AppTheme.textPrimary : AppTheme.red)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.45), value: netWorth)
            }
            // The arithmetic spelled out: a bare figure, a negative one most
            // of all, is alarming and unreadable without its parts.
            Text(worth.goals > 0.5
                 ? String(format: loc("home.net_worth_breakdown_savings"),
                          fmt(worth.balance), fmt(worth.goals), fmt(worth.liabilities))
                 : String(format: loc("home.net_worth_breakdown"),
                          fmt(worth.balance), fmt(worth.liabilities)))
                .font(.system(.caption2))
                .foregroundStyle(AppTheme.textSecondary.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            if worth.investments > 0.5 {
                Text(String(format: loc("invest.networth_line"), fmt(worth.investments)))
                    .font(.system(.caption2, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
            }
            if worth.assets > 0.5 {
                Text(String(format: loc("asset.networth_line"), fmt(worth.assets)))
                    .font(.system(.caption2, weight: .medium))
                    .foregroundStyle(AppTheme.teal)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .accessibilityElement(children: .combine)
    }
}
