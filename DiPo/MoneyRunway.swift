import SwiftUI

// MARK: - How long the money lasts, and the step on the ladder
//
// A card on Home under the period card. Its top half answers "if nothing new
// came in, how many days would my money last at my usual spending?" and
// whether that reaches payday. Its bottom half is the step the person is on
// in the financial ladder. Both come from the ladder's own reading of the
// records (FinancialLadder.gather), so Home and the Plan tab never disagree.
//
// The money is the cash in every non-credit account, less what paying the
// credit cards off today would take: a card's bill is paid from that cash, so
// counting it as spendable would promise days that aren't there.
//
// The usual spending is the ladder's: Daily needs plus Lifestyle, the median
// of the last complete months, card purchases included. A bill, a debt payment
// or money put away is not in it: they are planned, and the period card and
// Smart Budget show them.
//
// The idea came from Savvr's runway figure. DiPo's version counts to payday,
// because DiPo's month runs from one payday to the next.

enum MoneyRunway {
    /// The days in the month the usual spending is a total for, as the
    /// ladder counts it.
    static let daysPerMonth = 30.0
    /// Past this the number of days says nothing more.
    static let longest = 100_000

    struct Reading: Equatable {
        /// Cash less what the credit cards owe now.
        let money: Double
        /// The usual spending, for one day.
        let perDay: Double
        /// Whole days the money lasts at that rate; 0 when it is used up.
        let days: Int
        /// What was taken off for the credit cards.
        let cardBills: Double
    }

    /// Nil until there is a usual spending to measure against: someone who
    /// has just started logging has no rate yet, and a figure from two
    /// purchases would be noise.
    static func read(cash: Double, cardBills: Double, monthlySpending: Double) -> Reading? {
        guard monthlySpending >= 1 else { return nil }
        let money = cash - max(0, cardBills)
        let perDay = monthlySpending / daysPerMonth
        let days = money > 0 ? min(Double(longest), (money / perDay).rounded(.down)) : 0
        return Reading(money: money, perDay: perDay, days: Int(days), cardBills: max(0, cardBills))
    }

    enum Payday: Equatable {
        /// The money lasts at least until payday.
        case covered
        /// It runs out this many days before payday.
        case short(Int)
    }

    /// Nil without a payday, or with no money left (the headline says that).
    static func payday(_ r: Reading, daysToPayday: Int?) -> Payday? {
        guard let daysToPayday, daysToPayday >= 0, r.money > 0 else { return nil }
        return r.days >= daysToPayday ? .covered : .short(daysToPayday - r.days)
    }

    /// "12 days", "about 5 months": days while they are easy to picture,
    /// months after two of them, and no number at all past two years.
    static func durationText(days: Int) -> String {
        switch days {
        case ..<1:     return loc("runway.less_than_day")
        case 1:        return loc("runway.day_one")
        case 2...60:   return String(format: loc("runway.days"), days)
        case 61...730: return String(format: loc("runway.months"), Int((Double(days) / 30).rounded()))
        default:       return loc("runway.years")
        }
    }

    static func headline(_ r: Reading) -> String {
        guard r.money > 0 else {
            return loc(r.cardBills >= 0.5 ? "runway.empty" : "runway.empty_plain")
        }
        return String(format: loc("runway.lasts"), durationText(days: r.days))
    }

    static func statusText(_ p: Payday) -> String {
        switch p {
        case .covered:   return loc("runway.to_payday")
        case .short(1):  return loc("runway.short_one")
        case .short(let n): return String(format: loc("runway.short"), n)
        }
    }
}

// MARK: - The card

struct HomeStandingCard: View {
    /// Nil until there is a usual spending; then only the ladder shows.
    let runway: MoneyRunway.Reading?
    let payday: MoneyRunway.Payday?
    let ladder: LadderResult
    let currency: String
    /// Home's figures are behind dots: the days say how much money there is,
    /// so they go too, and the ladder stays.
    let hidden: Bool
    var onOpen: () -> Void

    var body: some View {
        Button {
            HapticManager.shared.tap()
            onOpen()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let runway, !hidden {
                    runwayPart(runway)
                    Rectangle().fill(AppTheme.cardMid).frame(height: 1)
                        .padding(.top, 14).padding(.bottom, 12)
                }
                ladderPart
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(loc("runway.open_ladder"))
    }

    @ViewBuilder
    private func runwayPart(_ r: MoneyRunway.Reading) -> some View {
        // A figure is ink; only running out takes a colour.
        Text(MoneyRunway.headline(r))
            .font(.system(.headline))
            .foregroundStyle(r.money > 0 ? AppTheme.textPrimary : AppTheme.orange)
            .fixedSize(horizontal: false, vertical: true)
        if r.money > 0 {
            Text(String(format: loc("runway.per_day"),
                        CurrencyManager.shared.formatted(r.perDay.rounded(), currency: currency)))
                .font(.system(.caption))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
            if r.cardBills >= 0.5 {
                Text(loc("runway.after_cards"))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 1)
            }
        }
        if let payday {
            let short = payday != .covered
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: short ? "exclamationmark.triangle.fill" : "checkmark")
                    .font(.system(.caption, weight: .semibold))
                Text(MoneyRunway.statusText(payday))
                    .font(.system(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(short ? AppTheme.orange : AppTheme.textPrimary)
            .padding(.top, 10)
        }
    }

    private var ladderPart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("ladder.title"))
                        .font(.system(.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(LadderCopy.cardSubtitle(ladder))
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            LadderTrack(result: ladder)
                .padding(.top, 2)
        }
    }
}
