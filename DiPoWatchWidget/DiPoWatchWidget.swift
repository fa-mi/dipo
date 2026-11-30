import WidgetKit
import SwiftUI

// MARK: - DiPo's complications
//
// The same three shapes as the iPhone's Lock Screen widget: a circle with
// the share of income left, a rectangle with what is left and Home's period
// line, and one line of text. They draw the snapshot the watch app keeps in
// the App Group (WatchStore), and the watch app reloads them when a new one
// arrives. Hidden on Home, hidden here.
//
// On a multicolour face they wear DiPo's colours, the watch app's: a green
// title and gauge, the figure in ink (orange past income), and Home's period
// line. On a face with one tint the system recolours them, so there they
// stay ink and opacity, with the parts that matter marked accentable.

struct WatchEntryData: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntryData {
        WatchEntryData(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntryData) -> Void) {
        completion(WatchEntryData(date: .now, snapshot: WatchSnapshot.stored()))
    }

    /// One entry. The watch app reloads the timeline whenever the iPhone
    /// sends new figures; the hourly refresh is only a fallback.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntryData>) -> Void) {
        let entry = WatchEntryData(date: .now, snapshot: WatchSnapshot.stored())
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

/// DiPo's colours on the wrist (AppTheme, dark; the watch app's WatchTheme).
/// Used only when the face shows complications in full colour; a face in
/// one tint keeps drawing them in that tint, as before.
private enum ComplicationPalette {
    static let accent    = Color(red: 0x1D / 255, green: 0xB8 / 255, blue: 0x7A / 255)
    static let blue      = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)
    static let orange    = Color(red: 0xFB / 255, green: 0x92 / 255, blue: 0x3C / 255)
    static let secondary = Color(red: 0x8A / 255, green: 0x96 / 255, blue: 0x93 / 255)
}

struct DiPoWatchWidgetEntryView: View {
    var entry: WatchEntryData
    @Environment(\.widgetFamily) private var family
    /// Full colour on a multicolour face; accented or vibrant on a face with
    /// one tint, where the system recolours everything and only opacity and
    /// `widgetAccentable` carry hierarchy.
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var fullColor: Bool { renderingMode == .fullColor }
    private var over: Bool { entry.snapshot?.over ?? false }

    private var amount: String {
        guard let s = entry.snapshot else { return "DiPo" }
        return s.hidden ? "••••" : s.amount
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.snapshot?.leftShare ?? 0) {
                Text("DiPo")
            } currentValueLabel: {
                if let s = entry.snapshot, !s.hidden {
                    Text("\(Int((s.leftShare * 100).rounded()))%")
                } else {
                    Image(systemName: "creditcard")
                }
            }
            .gaugeStyle(.accessoryCircularCapacity)
            // Green for what is left, orange past income, as in the app.
            .tint(fullColor ? (over ? ComplicationPalette.orange : ComplicationPalette.accent) : nil)
            .widgetAccentable()
        case .accessoryInline:
            if let s = entry.snapshot {
                Text([s.labels.title + " " + amount, s.payday].compactMap { $0 }.joined(separator: " · "))
            } else {
                Text("DiPo")
            }
        default:
            VStack(alignment: .leading, spacing: 2) {
                // DiPo's green names the complication; past income the title
                // stays ink and the figure turns orange, so green never sits
                // over bad news.
                Text(entry.snapshot?.labels.title ?? "DiPo")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(fullColor && !over ? ComplicationPalette.accent : Color.primary)
                    .widgetAccentable()
                Text(amount)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(fullColor && over ? ComplicationPalette.orange : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let s = entry.snapshot {
                    // Home's period line: living costs in ink (orange past
                    // income), money put away and debt paid in blue, the
                    // rest empty.
                    let track = fullColor ? ComplicationPalette.secondary.opacity(0.3) : Color.primary.opacity(0.25)
                    let living = fullColor ? (over ? ComplicationPalette.orange : Color.white) : Color.primary
                    let putAway = fullColor ? ComplicationPalette.blue : Color.primary.opacity(0.6)
                    GeometryReader { g in
                        let l = min(max(s.living, 0), 1)
                        let p = min(max(s.putAway, 0), 1 - l)
                        ZStack(alignment: .leading) {
                            Capsule().fill(track)
                            HStack(spacing: 0) {
                                Rectangle().fill(living).frame(width: g.size.width * l)
                                Rectangle().fill(putAway).frame(width: g.size.width * p)
                            }
                            .frame(width: g.size.width, alignment: .leading)
                            .clipShape(Capsule())
                            .widgetAccentable()
                        }
                    }
                    .frame(height: 5)
                    if let payday = s.payday {
                        Text(payday)
                            .font(.system(size: 11))
                            .foregroundStyle(fullColor ? AnyShapeStyle(ComplicationPalette.secondary)
                                                       : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct DiPoWatchWidget: Widget {
    /// Stable kind: never change it after shipping.
    let kind: String = "DiPoWatchWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            DiPoWatchWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("DiPo")
        .description(WatchSnapshot.stored()?.labels.title ?? "DiPo")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

#Preview(as: .accessoryRectangular) {
    DiPoWatchWidget()
} timeline: {
    WatchEntryData(date: .now, snapshot: nil)
}
