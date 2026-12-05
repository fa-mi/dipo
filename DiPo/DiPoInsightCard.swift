import SwiftUI

// MARK: - DiPo on Home, without the figure
//
// ADR-003 (fa-mi/dipo-mcp): Home has no picture and no 3D DiPo. He is a
// plain card under the period: one thing worth knowing, and the way into
// Ask DiPo. What he says comes from data the app already has, never made up:
//
//   1. a reminder that can't wait (DiPoNudge: a bill, payday, the evening
//      question, unread notifications, an asset to check);
//   2. what Smart Budget noticed (the insights Home already works out, the
//      first one for Free and all of them for Royal);
//   3. the day's tip, when there is no insight yet;
//   4. with nothing logged at all, an invitation to start.
//
// Drawn as the Royal gold picture has it (ADR-014, fa-mi/dipo-mcp
// desain/chatgpt/): a slim card with the sparkles in the brand's colour,
// "DiPo AI Assistant", one thing DiPo says, and a round arrow into Ask DiPo,
// with an arc in the corner like the page's. Green for Free and gold for
// Royal, from BrandTint.

struct DiPoInsightCard: View {
    /// One thing DiPo says, as the card shows it.
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        var detail: String? = nil
        /// Where a tap goes. Nil opens Ask DiPo.
        var action: DiPoNudge.Action? = nil
    }

    let items: [Item]
    var onAskDiPo: () -> Void
    var onNudge: (DiPoNudge.Action) -> Void

    @State private var page = 0
    private var current: Item? { items.isEmpty ? nil : items[min(page, items.count - 1)] }

    /// What the card says, in order: reminders, then insights (or the tip),
    /// or the invitation when nothing has been logged.
    static func items(nudges: [DiPoNudge], lines: [DiPoLine], hasLogged: Bool) -> [Item] {
        var out = nudges.map { Item(id: $0.id, title: $0.rowTitle, detail: $0.rowDetail, action: $0.action) }
        guard hasLogged else {
            out.append(Item(id: "empty", title: loc("dipo.card_empty_title"), detail: loc("dipo.card_empty")))
            return out
        }
        for line in lines {
            if line.id.hasPrefix("insight-") {
                out.append(Item(id: line.id, title: line.title.isEmpty ? line.text : line.title,
                                detail: line.title.isEmpty ? nil : line.text))
            } else if line.id.hasPrefix("tip-") {
                out.append(Item(id: line.id, title: loc("dipo.card_tip"), detail: line.text))
            }
            // Royal's "more tomorrow" line stays in Ask DiPo: Home says what
            // there is, not what is locked.
        }
        return out
    }

    @Environment(\.brandTint) private var brand
    @ScaledMetric(relativeTo: .title2) private var sparkle: CGFloat = 22

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: sparkle, weight: .semibold))
                .foregroundStyle(brand.mark)
                .frame(width: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(loc("dipo.assistant"))
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textPrimary)
                    if items.count > 1 { pager }
                }
                if let current {
                    Button {
                        HapticManager.shared.tap()
                        if let action = current.action { onNudge(action) } else { onAskDiPo() }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(current.title)
                                .font(.system(.callout))
                                .foregroundStyle(AppTheme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let detail = current.detail {
                                // The whole of it is in Ask DiPo.
                                Text(detail)
                                    .font(.system(.subheadline))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .id(current.id)
                        .transition(.opacity)
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .accessibilityHint(current.action == nil ? loc("dipo.a11y_ask") : loc("dipo.a11y_open"))
                }
            }

            // The round arrow opens Ask DiPo, for Free too (ADR-009): Free
            // reads the insight and the tips there, and typing asks for Royal.
            Button {
                HapticManager.shared.tap()
                onAskDiPo()
            } label: {
                Image(systemName: "arrow.right")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(AppTheme.cardMid, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel(loc("dipo.get_tips"))
            .accessibilityHint(loc("dipo.a11y_ask"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { DiPoCardArc() }
        .homeSurface()
        .onChange(of: items.map(\.id)) { _, _ in page = 0 }
        .animation(.spring(response: 0.35), value: current?.id)
    }

    /// "1/3 ›": the next thing DiPo has to say.
    private var pager: some View {
        Button {
            HapticManager.shared.tap()
            withAnimation(.spring(response: 0.3)) { page = (page + 1) % items.count }
        } label: {
            Text(verbatim: "\(min(page, items.count - 1) + 1)/\(items.count) \u{203A}")
                .font(.system(.caption2, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(AppTheme.cardMid, in: Capsule())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("dipo.next"))
    }
}

/// The light in the card's bottom right corner, as drawn: two gentle arcs
/// sweeping up from the foot to the top right, the light between and past
/// them, fading out before the words. Clipped to the card.
private struct DiPoCardArc: View {
    @Environment(\.brandTint) private var brand
    @Environment(\.colorScheme) private var scheme

    /// Measured from the picture: a circle of radius 696 whose centre sits
    /// 433 pt in from the card's right edge and 636 pt above its foot, so
    /// the arc leaves the foot 150 pt from the right and reaches the top
    /// right corner. The second arc is the same, 34 pt further right.
    static let radius: CGFloat = 696
    static let centreOffset = CGPoint(x: -433, y: -636)
    static let gap: CGFloat = 34

    var body: some View {
        GeometryReader { g in
            let r = Self.radius
            let dark = scheme == .dark
            let outer = CGPoint(x: g.size.width + Self.centreOffset.x, y: g.size.height + Self.centreOffset.y)
            let inner = CGPoint(x: outer.x + Self.gap, y: outer.y)
            ZStack {
                // The light past the outer arc, then a little more past the inner.
                Rectangle()
                    .fill(brand.mark.opacity(dark ? 0.10 : 0.08))
                    .mask { OutsideCircle(centre: outer, radius: r).fill(style: FillStyle(eoFill: true)) }
                Rectangle()
                    .fill(brand.mark.opacity(dark ? 0.08 : 0.06))
                    .mask { OutsideCircle(centre: inner, radius: r).fill(style: FillStyle(eoFill: true)) }
                ForEach([outer, inner], id: \.x) { c in
                    Circle()
                        .stroke(brand.shine.opacity(dark ? 0.45 : 0.35), lineWidth: 1)
                        .frame(width: r * 2, height: r * 2)
                        .position(c)
                }
            }
            // Gone toward the words.
            .mask {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 220)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
