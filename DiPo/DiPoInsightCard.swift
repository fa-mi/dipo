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
// A card like the rest of Home: no border, wash or glow (HomeMinimalTests).
// The link is ink, not green: emerald on white is 2.56:1, too faint for a
// line of text, until a darker text green is approved.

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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(AppTheme.cardMid, in: Circle())
                    .accessibilityHidden(true)
                Text(verbatim: "DiPo")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer(minLength: 8)
                if items.count > 1 { pager }
            }

            if let current {
                Button {
                    HapticManager.shared.tap()
                    if let action = current.action { onNudge(action) } else { onAskDiPo() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(current.title)
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let detail = current.detail {
                            Text(detail)
                                .font(.system(.footnote))
                                .foregroundStyle(AppTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .id(current.id)
                    .transition(.opacity)
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityHint(current.action == nil ? loc("dipo.a11y_ask") : loc("dipo.a11y_open"))
                .padding(.top, 10)
            }

            Button {
                HapticManager.shared.tap()
                onAskDiPo()
            } label: {
                HStack(spacing: 4) {
                    Text(loc("dipo.ask"))
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityHint(loc("dipo.a11y_ask"))
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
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
