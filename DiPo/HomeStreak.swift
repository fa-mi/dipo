import SwiftUI

// MARK: - The logging streak on Home
//
// "Rantai catatan": how many days in a row are accounted for, and this week
// day by day. Read from the daily check-in (DailyCheckIn.swift): a day counts
// once something was logged on it or the user said nothing was spent. No
// points and no gems: the figure is the user's own record. Approved in
// .mock/desain-referensi.html (B and C).

/// What Home's top needs to know about the days. Worked out by DiPo's
/// section, which already reads the ledger for the check-in, and handed up,
/// so the ledger is read once.
struct HomeDays: Equatable {
    var streak = 0
    var today: DayKnowledge = .unknown
    var week: [StreakWeek.Day] = []
}

enum StreakWeek {
    enum State: Equatable {
        /// Something was logged, or the user said nothing was spent.
        case done
        /// Today, not accounted for yet.
        case open
        /// A day this week that went by unaccounted for.
        case missed
        /// Still to come.
        case ahead
    }

    struct Day: Equatable, Identifiable {
        let key: String
        /// "Mon", "Sen".
        let label: String
        let number: Int
        let state: State
        let isToday: Bool
        var id: String { key }
    }

    /// This week, Monday first, in the app's language.
    static func days(now: Date = .now, logged: Set<String>, answered: Set<String>,
                     calendar: Calendar = .current,
                     locale: Locale = LanguageManager.shared.currentLocale) -> [Day] {
        var cal = calendar
        cal.firstWeekday = 2
        let today = cal.startOfDay(for: now)
        let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let names = DateFormatter()
        names.calendar = cal
        names.locale = locale
        names.timeZone = cal.timeZone
        names.dateFormat = "EEE"
        var out: [Day] = []
        for i in 0..<7 {
            guard let d = cal.date(byAdding: .day, value: i, to: start) else { continue }
            let accounted = DailyCheckIn.knowledge(of: d, logged: logged, answered: answered,
                                                   calendar: cal) != .unknown
            let isToday = cal.isDate(d, inSameDayAs: today)
            let state: State
            if isToday {
                state = accounted ? .done : .open
            } else if d < today {
                state = accounted ? .done : .missed
            } else {
                state = .ahead
            }
            out.append(Day(key: DailyCheckIn.key(d, calendar: cal), label: names.string(from: d),
                           number: cal.component(.day, from: d), state: state, isToday: isToday))
        }
        return out
    }

    /// "12 days", "1 day".
    static func length(_ n: Int) -> String {
        n == 1 ? loc("streak.day_one") : String(format: loc("streak.days"), n)
    }

    /// The picture beside the figure: a sprout before the first day, a flame
    /// while it grows, a medal from a full week on.
    static func badge(_ n: Int) -> String {
        switch n {
        case 7...: return "🏅"
        case 1...: return "🔥"
        default:   return "🌱"
        }
    }

    /// The marks a chain is worth reaching. Past the last there is nothing
    /// to count down to; the streak itself stops counting at
    /// DailyCheckIn.historyDays.
    static let milestones = [3, 7, 14, 30, 60, 100]

    /// The next mark past `n`, or nil past the last.
    static func nextMilestone(after n: Int) -> Int? {
        milestones.first { $0 > n }
    }

    /// The flame is lit once today is accounted for, and grey until then,
    /// in the header and in its sheet alike. A sprout (no streak yet) has
    /// nothing to light, so it keeps its colour.
    static func isLit(streak: Int, today: DayKnowledge) -> Bool {
        streak == 0 || today != .unknown
    }

    /// The sentence under the figure: what today still needs, or that it is
    /// done. While the flame is grey it says why (Fahmi, after build 220:
    /// "kenapa apinya hitam putih?").
    static func todayLineKey(streak: Int, today: DayKnowledge) -> String {
        if today != .unknown { return "streak.today_done" }
        return streak == 0 ? "streak.start" : "streak.today_open"
    }

    /// "3 more days to 7 days".
    static func toGo(_ n: Int, next: Int) -> String {
        let left = next - n
        return left == 1
            ? String(format: loc("streak.next_one"), length(next))
            : String(format: loc("streak.next"), left, length(next))
    }

    /// Which days are linked to the next one in the chain: both accounted for.
    static func links(_ week: [Day]) -> [Bool] {
        guard week.count > 1 else { return [] }
        return (0..<(week.count - 1)).map { week[$0].state == .done && week[$0 + 1].state == .done }
    }
}

/// The streak, big, with what today still needs; this week as a chain, each
/// day accounted for linked to the next; and how far it is to the next mark.
/// Marks and links take the plan's colour (green for Free, gold for Royal):
/// they are progress, which is what that colour is for. Fahmi asked for it to
/// look better after build 198.
struct StreakCard: View {
    let days: HomeDays
    @Environment(\.brandTint) private var brand
    @ScaledMetric(relativeTo: .largeTitle) private var figureSize: CGFloat = 46

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(loc("streak.title"))
                    .font(.system(.caption, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                hero
            }

            Text(loc(StreakWeek.todayLineKey(streak: days.streak, today: days.today)))
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            week

            if let next = StreakWeek.nextMilestone(after: days.streak) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(StreakWeek.toGo(days.streak, next: next))
                        Spacer(minLength: 8)
                        Text(verbatim: "\(days.streak)/\(next)")
                            .monospacedDigit()
                    }
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(AppTheme.cardMid)
                            Capsule().fill(brand.mark)
                                .frame(width: max(g.size.width * CGFloat(days.streak) / CGFloat(next),
                                                  days.streak > 0 ? 6 : 0))
                        }
                    }
                    .frame(height: 6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(StreakWeek.toGo(days.streak, next: next))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private var lit: Bool { StreakWeek.isLit(streak: days.streak, today: days.today) }

    /// The badge and the figure, big: the streak is the point of the sheet.
    private var hero: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(verbatim: StreakWeek.badge(days.streak))
                .font(.system(size: 52))
                // Grey like the header's flame until today is accounted
                // for; the line below says why.
                .grayscale(lit ? 0 : 1)
                .opacity(lit ? 1 : 0.6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "\(days.streak)")
                    .font(.system(size: figureSize, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(AppTheme.textPrimary)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.4), value: days.streak)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(loc(days.streak == 1 ? "streak.in_a_row_one" : "streak.in_a_row"))
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("streak.a11y"), StreakWeek.length(days.streak)))
    }

    /// Monday to Sunday: the names, then the days on one line, a link drawn
    /// behind each pair accounted for in a row.
    private var week: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(days.week) { day in
                    Text(day.label)
                        .font(.system(.caption2, weight: day.isToday ? .bold : .medium))
                        .foregroundStyle(day.isToday ? AppTheme.textPrimary : AppTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 0) {
                ForEach(days.week) { day in
                    StreakDot(day: day).frame(maxWidth: .infinity)
                }
            }
            .background {
                GeometryReader { g in
                    let links = StreakWeek.links(days.week)
                    let column = g.size.width / CGFloat(max(days.week.count, 1))
                    ForEach(links.indices, id: \.self) { i in
                        if links[i] {
                            Capsule()
                                .fill(brand.mark.opacity(0.55))
                                .frame(width: column, height: 4)
                                .position(x: column * (CGFloat(i) + 1), y: g.size.height / 2)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("streak.a11y_week"),
                                   days.week.filter { $0.state == .done }.count))
    }
}

private struct StreakDot: View {
    let day: StreakWeek.Day
    @Environment(\.brandTint) private var brand

    var body: some View {
        ZStack {
            switch day.state {
            case .done:
                Circle().fill(brand.mark)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(brand.onMark)
            case .open:
                Circle().fill(AppTheme.cardDark)
                Circle().strokeBorder(brand.mark, lineWidth: 2)
                number(AppTheme.textPrimary)
            case .missed:
                Circle().fill(AppTheme.cardMid)
                number(AppTheme.textSecondary)
            case .ahead:
                number(AppTheme.textSecondary)
            }
        }
        .frame(width: 30, height: 30)
    }

    private func number(_ ink: Color) -> some View {
        Text(verbatim: "\(day.number)")
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(ink)
    }
}

// MARK: - The flame's sheet

/// The streak's week and today's missions, opened from the flame in Home's
/// header. They were two cards above the money (builds 188 and 189) and
/// filled the first screen; the flame already says the streak, so the rest
/// waits behind it, as a streak app keeps its calendar behind its flame
/// (.mock/home-calm.html).
struct TodaySheet: View {
    let days: HomeDays
    let missions: [HomeMission]
    var onOpen: (HomeMission.Kind) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                StreakCard(days: days)
                if !missions.isEmpty {
                    MissionsCard(missions: missions, onOpen: onOpen)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 30)
            // Pinned to the sheet's width, as every vertical scroll is
            // (ScrollWidthTests): under iOS 26 the column could grow past it
            // and slide sideways.
            .containerRelativeFrame(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}
