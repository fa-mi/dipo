import SwiftUI

// MARK: - Today's missions on Home
//
// "Misi hari ini": the few things worth doing today, each taken from the
// user's own records, never invented to fill a list: log today (the streak
// rides on it), a bill falling due within three days, and holding an
// e-money card to the phone when it has not been read for a week. A mission
// opens the place where it is done. Approved in .mock/desain-referensi.html.

struct HomeMission: Identifiable, Equatable {
    enum Kind: Hashable { case log, bill, emoney }
    enum State: Equatable {
        case done
        case open
        /// Due today or tomorrow: orange, "needs attention".
        case attention
    }
    let kind: Kind
    let emoji: String
    let title: String
    let detail: String
    let state: State
    var id: Kind { kind }

    /// The category each mission is about, whose colour its circle wears,
    /// as the mock has it: logging is mostly meals, a bill is Bills, an
    /// e-money card is what pays the toll and the train.
    var category: TxCategory {
        switch kind {
        case .log:    return .food
        case .bill:   return .bills
        case .emoney: return .transport
        }
    }
}

enum HomeMissions {
    /// An e-money card is due a read once a week. Read today, the mission
    /// shows as done; read in the days between, it is not a mission at all.
    static let emoneyEvery = 7
    /// When the last e-money read came back (EMoneySheet), per device.
    static let emoneyReadKey = "emoney_last_read"

    static func noteEMoneyRead(_ when: Date = .now) {
        UserDefaults.standard.set(when.timeIntervalSince1970, forKey: emoneyReadKey)
    }

    static func emoneyState(lastRead: Date?, now: Date = .now,
                            calendar: Calendar = .current) -> HomeMission.State? {
        guard let lastRead else { return .open }
        if calendar.isDate(lastRead, inSameDayAs: now) { return .done }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastRead),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return days >= emoneyEvery ? .open : nil
    }

    static func list(days: HomeDays, bill: DiPoNudge.Bill?, hasEMoneyCard: Bool,
                     emoneyLastRead: Date?, now: Date = .now,
                     calendar: Calendar = .current) -> [HomeMission] {
        var out: [HomeMission] = []

        let logDetail: String
        switch days.today {
        case .logged:
            logDetail = days.streak >= 2
                ? String(format: loc("mission.log_kept"), StreakWeek.length(days.streak))
                : loc("checkin.logged")
        case .confirmedEmpty:
            logDetail = loc("checkin.confirmed")
        case .unknown:
            logDetail = days.streak >= 1
                ? String(format: loc("mission.log_keep"), StreakWeek.length(days.streak))
                : loc("mission.log_start")
        }
        out.append(HomeMission(kind: .log, emoji: "🍜", title: loc("mission.log"), detail: logDetail,
                               state: days.today == .unknown ? .open : .done))

        if let bill, bill.daysLeft >= 0, bill.daysLeft <= DiPoNudge.window {
            let when: String
            switch bill.daysLeft {
            case 0:  when = loc("mission.due_today")
            case 1:  when = loc("mission.due_tomorrow")
            default: when = String(format: loc("mission.due_in"), bill.daysLeft)
            }
            out.append(HomeMission(kind: .bill, emoji: "🧾",
                                   title: String(format: loc("mission.bill"), bill.label),
                                   detail: when + " · " + bill.amount,
                                   state: bill.daysLeft <= 1 ? .attention : .open))
        }

        if hasEMoneyCard, let state = emoneyState(lastRead: emoneyLastRead, now: now, calendar: calendar) {
            out.append(HomeMission(kind: .emoney, emoji: "💳", title: loc("mission.emoney"),
                                   detail: loc(state == .done ? "mission.emoney_done" : "mission.emoney_how"),
                                   state: state))
        }
        return out
    }

    /// "1 of 3 done".
    static func progress(_ missions: [HomeMission]) -> String {
        String(format: loc("mission.progress"), missions.filter { $0.state == .done }.count, missions.count)
    }
}

/// The list, one row per mission: an emoji on its category's circle (the
/// circles keep their colours, as everywhere a category is shown), what to
/// do and why, and a tick. Green only for done; orange for due today or
/// tomorrow; the rest is ink.
struct MissionsCard: View {
    let missions: [HomeMission]
    var onOpen: (HomeMission.Kind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("mission.title"))
                        .font(.system(.headline))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(loc("mission.sub"))
                        .font(.system(.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer(minLength: 8)
                Text(HomeMissions.progress(missions))
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(AppTheme.cardMid, in: Capsule())
            }
            .padding(.bottom, 6)

            ForEach(Array(missions.enumerated()), id: \.element.id) { i, mission in
                if i > 0 {
                    Rectangle().fill(AppTheme.cardMid).frame(height: 1).padding(.leading, 50)
                }
                row(mission)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private func row(_ m: HomeMission) -> some View {
        let done = m.state == .done
        return Button {
            HapticManager.shared.tap()
            onOpen(m.kind)
        } label: {
            HStack(spacing: 12) {
                Text(verbatim: m.emoji)
                    .font(.system(size: 18))
                    .frame(width: 38, height: 38)
                    .background(Color(hex: m.category.iconBg), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.title)
                        .strikethrough(done, color: AppTheme.textSecondary)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(done ? AppTheme.textSecondary : AppTheme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(m.detail)
                        .font(.system(.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                MissionTick(state: m.state)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(loc(done ? "mission.a11y_done" : "mission.a11y_open"))
    }
}

private struct MissionTick: View {
    let state: HomeMission.State

    var body: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(AppTheme.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.onVividFill)
            case .attention:
                Circle().strokeBorder(AppTheme.orange, lineWidth: 2)
            case .open:
                Circle().strokeBorder(AppTheme.textSecondary.opacity(0.45), lineWidth: 2)
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

// MARK: - DiPo's line about the money

/// What DiPo says on his hill when he has nothing to remind: the money
/// across the accounts, and whether it lasts until payday at the usual
/// spending (MoneyRunway).
enum HomeMoneyLine {
    static func text(total: String, payday: MoneyRunway.Payday?) -> String {
        switch payday {
        case .covered?:
            return String(format: loc("scene.money_safe"), total)
        case .short(let days)?:
            return days == 1
                ? String(format: loc("scene.money_short_one"), total)
                : String(format: loc("scene.money_short"), total, days)
        case nil:
            return String(format: loc("scene.money"), total)
        }
    }
}
