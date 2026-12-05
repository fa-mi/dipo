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
// Drawn as ChatGPT's Home has it (ADR-008, fa-mi/dipo-mcp desain/chatgpt/):
// "DiPo AI Assistant" in the brand's text colour, the insight, and "Get
// tips" in a tinted pill, on a card washed with the brand's colour. The
// pill's words are ink, not the brand's colour, for contrast. Green for
// Free and gold for Royal, from BrandTint. The orb beside the text is drawn
// in code (DiPoOrb) until ChatGPT sends the 3D picture as an asset.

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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(brand.mark)
                    .accessibilityHidden(true)
                // Ink by day and the brand's colour by night, as drawn.
                Text(loc("dipo.assistant"))
                    .font(.system(.headline))
                    .foregroundStyle(scheme == .dark ? brand.ink : AppTheme.textPrimary)
                Spacer(minLength: 8)
                if items.count > 1 { pager }
            }
            .frame(minHeight: 44)

            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    if let current {
                        Button {
                            HapticManager.shared.tap()
                            if let action = current.action { onNudge(action) } else { onAskDiPo() }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(current.title)
                                    .font(.system(.body, weight: .semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let detail = current.detail {
                                    // On the wash, grey ink falls below 4.5:1 by
                                    // night, so the ink is softened instead.
                                    Text(detail)
                                        .font(.system(.subheadline))
                                        .foregroundStyle(scheme == .dark
                                                         ? AppTheme.textPrimary.opacity(0.7)
                                                         : AppTheme.textSecondary)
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
                    }

                    // "Get tips ›" opens Ask DiPo, for Free too (ADR-009): Free
                    // reads the insight and the tips there, and typing asks
                    // for Royal.
                    Button {
                        HapticManager.shared.tap()
                        onAskDiPo()
                    } label: {
                        // The label is ink and the arrow the brand's colour:
                        // brand-coloured words on the tinted pill read under
                        // 4.5:1 (letter to ChatGPT, dipo-mcp handoff/).
                        HStack(spacing: 6) {
                            Text(loc("dipo.get_tips"))
                                .foregroundStyle(AppTheme.textPrimary)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(brand.ink)
                                .accessibilityHidden(true)
                        }
                        .font(.system(.subheadline, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Capsule().fill(brand.mark.opacity(0.14)))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .accessibilityHint(loc("dipo.a11y_ask"))
                    .padding(.top, 6)
                }
                DiPoOrb(size: 92)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The brand's colour washed across the card, as ChatGPT drew it
        // (ADR-008): the one card besides the total that carries a tint.
        .background {
            // Lighter by night, where the dark card shows a tint more.
            LinearGradient(colors: [brand.mark.opacity(scheme == .dark ? 0.10 : 0.18),
                                    brand.mark.opacity(scheme == .dark ? 0.02 : 0.04)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
        }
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
