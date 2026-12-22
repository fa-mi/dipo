import SwiftUI
import SwiftData

// MARK: - Holding detail

/// The one sheet the detail screen presents, routed through a single binding so
/// stacked .sheet modifiers can't clobber one another.
private enum DetailSheet: Identifiable {
    case addLot(InvestmentLotKind)
    case editLot(InvestmentLot)
    case price
    var id: String {
        switch self {
        case .addLot(let k):    return "add-\(k.rawValue)"
        case .editLot(let l):   return "edit-\(l.id.uuidString)"
        case .price:            return "price"
        }
    }
}

/// What a delete confirmation targets. Drives the centered modal.
private enum DeleteTarget: Identifiable {
    case lot(InvestmentLot)
    case holding
    var id: String {
        switch self {
        case .lot(let l): return "lot-\(l.id.uuidString)"
        case .holding:    return "holding"
        }
    }
    var title: String { loc(self.isLot ? "invest.delete_lot" : "invest.delete_holding") }
    var message: String { loc(self.isLot ? "invest.delete_lot_msg" : "invest.delete_holding_msg") }
    var confirmLabel: String { title }
    private var isLot: Bool { if case .lot = self { return true }; return false }
}

struct HoldingDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var holding: InvestmentHolding

    @State private var sheet: DetailSheet? = nil
    @State private var pendingDelete: DeleteTarget? = nil
    /// The gold picker's "Other" row, open while the user is choosing it.
    @State private var goldIsOther = false
    /// "Keep it by hand", answered on the feed nudge just now; an earlier
    /// answer is kept in GoldPricing.
    @State private var feedNudgeDismissed = false

    private var s: HoldingStats { holding.stats() }
    private var cur: String { holding.currency }

    var body: some View {
        FeatureStack { pushed in
            ZStack {
                AppTheme.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        header.padding(.top, 20)
                        heroCard
                        if goldFiguresLookWrong { goldCheckBanner }
                        if showsGoldFeedNudge { goldFeedNudge }
                        if let meant = slippedAvgCost { priceSlipBanner(meant) }
                        if holding.priceHistory.count >= 2 { priceChartCard }
                        detailRows
                        if holding.type == .gold, cur.uppercased() == "IDR" { goldFeedCard }
                        actionRow
                        lotsSection
                        Spacer(minLength: 100)
                    }
                    .padding(.horizontal, 22)
                    .containerRelativeFrame(.horizontal)
                }
            }
            .featureBar(pushed: pushed)
            // One sheet, enum-driven. Stacking several .sheet modifiers on one
            // view is a known SwiftUI footgun (later ones may silently fail to
            // present) — routing all of them through a single binding is reliable.
            .sheet(item: $sheet) { which in
                switch which {
                case .addLot(let kind):
                    AddLotSheet(holding: holding, initialKind: kind)
                        .presentationDetents([.large]).presentationDragIndicator(.visible)
                        .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
                case .editLot(let lot):
                    EditLotSheet(holding: holding, lot: lot)
                        .presentationDetents([.large]).presentationDragIndicator(.visible)
                        .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
                case .price:
                    UpdatePriceSheet(holding: holding)
                        .presentationDetents([.medium]).presentationDragIndicator(.visible)
                        .presentationBackground(AppTheme.bg).preferredColorScheme(appColorScheme())
                }
            }
            // Delete confirmation is a CENTERED modal, not a bottom sheet — no
            // leftover space above the home indicator, and it reads as a decision.
            .overlay {
                if let target = pendingDelete {
                    CenterConfirmModal(
                        title: target.title,
                        message: target.message,
                        confirmLabel: target.confirmLabel,
                        onConfirm: {
                            withAnimation(.easeOut(duration: 0.2)) { pendingDelete = nil }
                            switch target {
                            case .lot(let lot): deleteLot(lot)
                            case .holding:      deleteHolding()
                            }
                        },
                        onCancel: { withAnimation(.easeOut(duration: 0.2)) { pendingDelete = nil } }
                    )
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: holding.type.icon)
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(holding.type.color)
                .frame(width: 46, height: 46)
                .background(holding.type.color.opacity(0.15), in: RoundedRectangle(cornerRadius: AppRadius.md))
            VStack(alignment: .leading, spacing: 3) {
                Text(holding.name).font(.system(.title3, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(holding.type.displayName)
                    Text("·")
                    Text(cadenceLabel)
                }
                .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
            }
            Spacer(minLength: 8)
            Menu {
                Button(role: .destructive) {
                    withAnimation(.easeOut(duration: 0.2)) { pendingDelete = .holding }
                } label: {
                    Label(loc("invest.delete_holding"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(.body, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary).frame(width: 40, height: 40)
                    .background(AppTheme.cardDark, in: Circle())
            }
            .accessibilityLabel(loc("a11y.more_actions"))
        }
    }

    private var cadenceLabel: String {
        if holding.pricedByHandNotFeed { return loc("invest.cadence.by_hand") }
        switch holding.type.cadence {
        case .live:  return loc("invest.cadence.live")
        case .daily: return loc("invest.cadence.daily")
        case .monthly: return loc("invest.cadence.monthly")
        case .fixed: return loc("invest.cadence.fixed")
        }
    }

    private var heroCard: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text(loc("invest.market_value")).font(.system(.caption, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(investMoney(s.marketValue, cur)).font(.system(.largeTitle, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .contentTransition(.numericText()).minimumScaleFactor(0.6).lineLimit(1)
                // A gold balance is read with its weight beside it, the way
                // BRImo and Pegadaian show it: "Rp308.426 (0,1308 gram)".
                if holding.type == .gold, s.unitsHeld > 0 {
                    Text("(\(investUnits(s.unitsHeld)) \(loc("invest.unit.gram_long")))")
                        .font(.system(.subheadline, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            HStack(spacing: 8) {
                // Labelled, because two bare chips side by side don't say which
                // figure is which: one is the gain against your average buy, the
                // other is today's move against the previous close.
                plChip(loc("invest.pl_short") + " " + investSigned(s.unrealizedPL, cur)
                       + " (" + investPct(s.unrealizedPct) + ")",
                       investPLColor(s.unrealizedPL), trend: investTrend(s.unrealizedPL))
                if investTrend(s.todayChange) != 0 {
                    plChip(loc("invest.today") + " " + investSigned(s.todayChange, cur),
                           investPLColor(s.todayChange), trend: investTrend(s.todayChange))
                }
            }
        }
        .frame(maxWidth: .infinity).padding(18)
        .background {
            let tint = investPLColor(s.unrealizedPL)
            RoundedRectangle(cornerRadius: AppRadius.lg).fill(AppTheme.cardDark)
                .overlay { LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04), .clear],
                                          startPoint: .topTrailing, endPoint: .bottomLeading) }
                .overlay(RoundedRectangle(cornerRadius: AppRadius.lg).stroke(tint.opacity(0.18), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        }
    }

    /// Gold recorded with totals where per-gram prices belong — the mistake the
    /// forms now catch, but holdings saved before that still carry it.
    private var goldFiguresLookWrong: Bool {
        guard holding.type == .gold else { return false }
        return InvestmentInput.goldPriceLooksWrong(perGram: s.avgCost, currency: cur)
            || InvestmentInput.goldPriceLooksWrong(perGram: holding.lastPrice, currency: cur)
    }

    /// The per-gram price the current price works out to if it was really
    /// the balance's total — what the one-tap repair would set.
    private var repairedLastPrice: Double? {
        InvestmentInput.repairedGoldPrice(holding.lastPrice, grams: s.unitsHeld, currency: cur)
    }

    /// Whether the repair has anything to change: a purchase or the current
    /// price that only makes sense as a total.
    private var goldRepairable: Bool {
        guard holding.type == .gold else { return false }
        if repairedLastPrice != nil { return true }
        return holding.lots.contains {
            ($0.kind == .buy || $0.kind == .sell)
                && InvestmentInput.repairedGoldPrice($0.pricePerUnit, grams: $0.units, currency: cur) != nil
        }
    }

    private var goldCheckBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(.caption))
            VStack(alignment: .leading, spacing: 8) {
                Text(loc(goldRepairable ? "invest.gold_check_fixable" : "invest.gold_check"))
                    .font(.system(.caption, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                if goldRepairable {
                    Button {
                        HapticManager.shared.success()
                        withAnimation(.spring(response: 0.35)) { repairGoldTotals() }
                    } label: {
                        Text(repairedLastPrice.map {
                                 String(format: loc("invest.gold_fix_to"), investMoney($0, cur))
                             } ?? loc("invest.gold_fix"))
                            .font(.system(.caption, weight: .bold))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(AppTheme.amber.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(AppTheme.amber)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    /// Gold still priced by hand, with a price a week or more old: ask once
    /// whether it should follow Pegadaian's daily price, as new gold does.
    private var showsGoldFeedNudge: Bool {
        guard !feedNudgeDismissed, holding.goldPriceIsStaleByHand(), s.unitsHeld > 0 else { return false }
        return !GoldPricing.feedNudgeDismissed(holding.id)
    }

    private var goldFeedNudgeText: String {
        guard let t = holding.priceUpdatedAt else { return loc("invest.gold_feed_nudge") }
        return String(format: loc("invest.gold_feed_nudge_dated"),
                      t.formatted(.dateTime.day().month(.abbreviated).locale(LanguageManager.shared.currentLocale)))
    }

    /// Colour by role (60/30/10): amber marks "needs attention" on the icon
    /// only; the words are ink on the card; the one action is green, its
    /// label `accentText` on a 12% green capsule (4.62:1 light, 4.81:1
    /// dark). Amber words on an amber panel came to 3.13:1 in light mode.
    private var goldFeedNudge: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.amber)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(goldFeedNudgeText)
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
                HStack(spacing: 4) {
                    Button(action: followPegadaian) {
                        Text(loc("invest.gold_feed_nudge_follow"))
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(AppTheme.accentText)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(AppTheme.accent.opacity(0.12), in: Capsule())
                            // The capsule stays small; the tap area is 44
                            // points tall.
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button(action: keepGoldByHand) {
                        Text(loc("invest.gold_feed_nudge_keep"))
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.horizontal, 10).padding(.vertical, 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    /// Follow Tabungan Emas Pegadaian, the source new gold starts on, and
    /// fetch its price now. Offline, the choice still stands: the next
    /// refresh brings the price.
    private func followPegadaian() {
        HapticManager.shared.tap()
        withAnimation(.spring(response: 0.35)) { holding.setGoldSource(.savings) }
        try? context.save()
        Task {
            let r = await PriceService.refresh([holding], context: context)
            if r.checked > 0 {
                HapticManager.shared.success()
                ActionFeedbackCenter.shared.show(
                    icon: "checkmark.circle.fill", tint: AppTheme.accent,
                    title: loc("invest.gold_feed_followed"),
                    detail: String(format: loc("invest.gold_feed_followed_price"),
                                   investMoney(holding.lastPrice, cur) + " /" + holding.type.unitLabel))
            } else {
                ActionFeedbackCenter.shared.show(
                    icon: "clock.arrow.circlepath", tint: AppTheme.textSecondary,
                    title: loc("invest.gold_feed_followed"),
                    detail: loc("invest.gold_feed_followed_later"))
            }
        }
    }

    private func keepGoldByHand() {
        HapticManager.shared.tap()
        GoldPricing.dismissFeedNudge(holding.id)
        withAnimation(.spring(response: 0.35)) { feedNudgeDismissed = true }
    }

    private func plChip(_ text: String, _ tint: Color, trend: Int) -> some View {
        HStack(spacing: 4) {
            if let arrow = investArrow(trend) {
                Image(systemName: arrow).font(.system(.caption2, weight: .bold))
            }
            Text(text).font(.system(.caption, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(tint).padding(.horizontal, 10).padding(.vertical, 5)
        .background(tint.opacity(0.15), in: Capsule())
    }

    private var priceChartCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Amount-based holdings have no unit price to chart — the line is
            // the value of each rupiah put in, which reads as "Value".
            Text(loc(holding.type.isAmountBased ? "invest.value_chart" : "invest.price_chart"))
                .font(.system(.caption, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
            MiniSparkline(values: holding.priceHistory, trend: investTrend(s.unrealizedPL)).frame(height: 70)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    @ViewBuilder
    private var detailRows: some View {
        if holding.type.isAmountBased { amountRows } else { unitRows }
    }

    /// Pension funds, bonds and deposits are kept as rupiah, one "unit" per
    /// rupiah — so average and current price always read Rp 1 and volume
    /// repeats what was put in. Show what such a balance is actually about:
    /// what went in, what it's worth, and the return.
    private var amountRows: some View {
        let isPension = holding.type == .pension
        let gain = s.marketValue - s.costBasis
        return VStack(spacing: 0) {
            detailRow(loc(isPension ? "invest.field.contributed" : "invest.field.amount"),
                      investMoney(s.costBasis, cur))
            rowDivider
            detailRow(loc("invest.field.current_total"), investMoney(s.marketValue, cur))
            if !holding.type.priceIsFixed, abs(gain) >= 0.5 {
                rowDivider
                detailRow(loc("invest.pl_short"),
                          investSigned(gain, cur) + " (" + investPct(s.costBasis > 0 ? gain / s.costBasis : 0) + ")",
                          tint: investPLColor(gain))
            }
            if let t = holding.priceUpdatedAt {
                rowDivider
                detailRow(loc("invest.last_updated"),
                          t.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(LanguageManager.shared.currentLocale)))
            }
        }
        .padding(.vertical, 4)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private var unitRows: some View {
        let isGold = holding.type == .gold
        // Gold prices carry their unit, as a gold app prints them.
        let perGram = isGold ? " /" + holding.type.unitLabel : ""
        let priceNow = holding.type.priceIsFixed ? investMoney(1, cur)
            : (holding.lastPrice > 0 ? investMoney(holding.lastPrice, cur) + perGram : "—")
        return VStack(spacing: 0) {
            detailRow(loc("invest.avg_cost"), s.avgCost > 0 ? investMoney(s.avgCost, cur) + perGram : "—")
            if !holding.type.priceIsFixed {
                rowDivider
                detailRow(loc(isGold ? "invest.gold_sell_price" : "invest.current_price"), priceNow)
            }
            // BRImo/Tring and Pegadaian quote per 0,01 gram; the same figure
            // here is the one to compare against.
            if isGold, holding.lastPrice > 0 {
                rowDivider
                detailRow(loc("invest.gold_per_hundredth"), investMoney(holding.lastPrice / 100, cur))
            }
            // Which way the price itself moved since the update before —
            // what a gold app's price chart is read for.
            if !holding.type.priceIsFixed, holding.prevClose > 0, holding.lastPrice > 0,
               investTrend(holding.lastPrice - holding.prevClose) != 0 {
                let move = holding.lastPrice - holding.prevClose
                rowDivider
                detailRow(loc("invest.price_move"),
                          investSigned(move, cur) + perGram + " (" + investPct(move / holding.prevClose) + ")",
                          tint: investPLColor(move))
            }
            rowDivider
            detailRow(loc("invest.volume"), "\(investUnits(s.unitsHeld)) \(holding.type.unitLabel)")
            // A lot is 100 shares on the IDX; US shares trade singly (and in fractions).
            if holding.type == .stock && StockMarket.of(currency: cur) == .idx {
                rowDivider
                detailRow(loc("invest.lot"), "\(investUnits((s.unitsHeld / 100).rounded(.down))) Lot")
            }
            rowDivider
            detailRow(loc("invest.invested"), investMoney(s.costBasis, cur))
            // Proof the refresh ran even when the price itself didn't move.
            if let t = holding.priceUpdatedAt {
                rowDivider
                detailRow(loc("invest.last_updated"),
                          t.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(LanguageManager.shared.currentLocale)))
            }
        }
        .padding(.vertical, 4)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private func detailRow(_ label: String, _ value: String, tint: Color? = nil) -> some View {
        HStack {
            Text(label).font(.system(.subheadline)).foregroundStyle(AppTheme.textSecondary)
            Spacer(minLength: 8)
            Text(value).font(.system(.subheadline, weight: .bold)).foregroundStyle(tint ?? AppTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var rowDivider: some View {
        Rectangle().fill(AppTheme.cardMid.opacity(0.6)).frame(height: 1).padding(.leading, 16)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            actionButton(loc("invest.buy_more"), "plus", AppTheme.accent) { sheet = .addLot(.buy) }
            if s.unitsHeld > 0 {
                actionButton(loc("invest.sell"), "arrow.up.right", AppTheme.blue) { sheet = .addLot(.sell) }
            }
            if !holding.type.priceIsFixed {
                actionButton(loc("invest.update_price_short"), "arrow.triangle.2.circlepath", AppTheme.textSecondary) { sheet = .price }
            }
        }
    }

    /// Gold can follow Pegadaian's daily buyback price — the one BRImo (Tring)
    /// values the balance at — instead of being updated by hand.
    /// Which gold it is, whether its price follows that gold's feed, and how
    /// far the buyback price is from what was paid.
    private var goldFeedCard: some View {
        let on = holding.isAutoPriced
        let source = holding.goldSource
        return VStack(alignment: .leading, spacing: 12) {
            GoldSourcePicker(source: Binding(
                get: { holding.goldSource },
                set: { newSource in
                    holding.setGoldSource(newSource)
                    try? context.save()
                    guard newSource != .manual else { return }
                    Task { await PriceService.refresh([holding], context: context) }
                }), isOther: $goldIsOther, idle: AppTheme.bg)

            if source != .manual {
                Divider().overlay(AppTheme.cardMid)
                Toggle(isOn: Binding(
                    get: { holding.isAutoPriced },
                    set: { newValue in
                        HapticManager.shared.tap()
                        holding.setGoldFeed(newValue)
                        try? context.save()
                        guard newValue else { return }
                        Task { await PriceService.refresh([holding], context: context) }
                    })) {
                    Text(loc("invest.gold_feed_title"))
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .tint(AppTheme.accent)
                Text(on ? String(format: loc("invest.gold_feed_on_src"), source.displayName)
                        : loc("invest.gold_feed_off"))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if on, GoldPricing.isEstimate(source) {
                    Label(loc(goldEstimateKey(source)), systemImage: "info.circle")
                        .font(.system(.caption2))
                        .foregroundStyle(AppTheme.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let line = breakEvenLine {
                Divider().overlay(AppTheme.cardMid)
                Text(line.text)
                    .font(.system(.caption, weight: .medium))
                    .foregroundStyle(line.ahead ? AppTheme.accent : AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private func goldEstimateKey(_ source: GoldSource) -> String {
        if case .jewelry = source { return "gold.estimate_jewelry" }
        return "gold.estimate_bar"
    }

    /// Gold is bought above the price it sells back at, so a new holding
    /// starts behind. Say by how much, in the price the user can watch.
    private var breakEvenLine: (text: String, ahead: Bool)? {
        let avg = s.avgCost, buyback = holding.lastPrice
        guard s.unitsHeld > 0, avg > 0, buyback > 0 else { return nil }
        let rise = GoldPricing.riseToBreakEven(avgCost: avg, buyback: buyback)
        if rise > 0.001 {
            return (String(format: loc("gold.breakeven_behind"), investPctAbs(rise),
                           investMoney(buyback, cur), investMoney(avg, cur)), false)
        }
        return (String(format: loc("gold.breakeven_ahead"), investMoney(buyback, cur),
                       investMoney(avg, cur)), true)
    }

    /// Purchases recorded with a decimal in the wrong place — "22306" for
    /// $223.06 — make the cost, and so the return, wrong by the same factor.
    /// Only judged against a price that came from a feed: a hand-typed
    /// current price could carry the same slip.
    private func slippedLotPrice(_ lot: InvestmentLot) -> Double? {
        guard lot.kind == .buy || lot.kind == .sell else { return nil }
        return InvestmentInput.priceSlip(lot.pricePerUnit, reference: holding.lastPrice)
    }

    /// The average buy price the purchases would give once repaired, or nil
    /// when nothing needs it.
    private var slippedAvgCost: Double? {
        guard holding.type != .gold, !holding.type.isAmountBased,
              holding.isAutoPriced, holding.lastPrice > 0,
              holding.lots.contains(where: { slippedLotPrice($0) != nil }) else { return nil }
        let facts = holding.lots.map { lot -> LotFact in
            var f = lot.fact
            if let p = slippedLotPrice(lot) { f = LotFact(date: f.date, kind: f.kind, units: f.units,
                                                            pricePerUnit: p, fee: f.fee, cashAmount: f.cashAmount) }
            return f
        }
        let fixed = PortfolioEngine.stats(lots: facts, lastPrice: holding.lastPrice)
        return fixed.avgCost > 0 ? fixed.avgCost : nil
    }

    private func priceSlipBanner(_ meant: Double) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(.caption))
            VStack(alignment: .leading, spacing: 8) {
                Text(String(format: loc("invest.slip_banner"),
                            investMoney(s.avgCost, cur), investMoney(holding.lastPrice, cur)))
                    .font(.system(.caption, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    HapticManager.shared.success()
                    withAnimation(.spring(response: 0.35)) { repairSlippedPrices() }
                } label: {
                    Text(String(format: loc("invest.slip_banner_fix"), investMoney(meant, cur)))
                        .font(.system(.caption, weight: .bold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(AppTheme.amber.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(AppTheme.amber)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    private func repairSlippedPrices() {
        for lot in holding.lots {
            if let p = slippedLotPrice(lot) { lot.pricePerUnit = p }
        }
        try? context.save()
    }

    /// Turn totals recorded as per-gram prices back into prices per gram:
    /// each purchase over its own grams, the current price (and the one before
    /// it, and the chart) over the grams held. Anything that division doesn't
    /// make plausible is left as it was — see `repairedGoldPrice`.
    private func repairGoldTotals() {
        for lot in holding.lots where lot.kind == .buy || lot.kind == .sell {
            if let p = InvestmentInput.repairedGoldPrice(lot.pricePerUnit, grams: lot.units, currency: cur) {
                lot.pricePerUnit = p
            }
        }
        let grams = holding.stats().unitsHeld
        func fixed(_ v: Double) -> Double {
            InvestmentInput.repairedGoldPrice(v, grams: grams, currency: cur) ?? v
        }
        holding.lastPrice = fixed(holding.lastPrice)
        holding.prevClose = fixed(holding.prevClose)
        holding.priceHistory = holding.priceHistory.map(fixed)
        try? context.save()
    }

    private func deleteLot(_ lot: InvestmentLot) {
        InvestmentCash.reverse(lot.linkedCardTxID, context: context)
        context.delete(lot); try? context.save()
        HapticManager.shared.success()
    }

    private func deleteHolding() {
        for lot in holding.lots { InvestmentCash.reverse(lot.linkedCardTxID, context: context) }
        context.delete(holding); try? context.save()
        HapticManager.shared.success(); dismiss()
    }

    private func actionButton(_ title: String, _ icon: String, _ tint: Color, _ action: @escaping () -> Void) -> some View {
        Button { HapticManager.shared.tap(); action() } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(.caption, weight: .bold))
                Text(title).font(.system(.caption, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.95)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: AppRadius.md))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    // One card holding the transaction rows — same recipe as Home's list, so the
    // swipe reveals the SAME round red Delete button. Rows share the card's fill,
    // so they slide cleanly under it and the corners stay rounded (no clip needed).
    // Hairline dividers separate the header and each row so the list reads as one.
    private var lotsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(loc("invest.lots")).font(.system(.body, weight: .bold)).foregroundStyle(AppTheme.textPrimary)
                .padding(.bottom, 12)
            if holding.lots.isEmpty {
                Text(loc("invest.empty_lots")).font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary).frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
                let sorted = holding.lots.sorted { $0.date > $1.date }
                ForEach(Array(sorted.enumerated()), id: \.element.id) { i, lot in
                    lotDivider   // line under the header, and between rows
                    // Tap to edit, swipe left for the round Delete (then confirm).
                    SwipeToDeleteRow(
                        onTap: { HapticManager.shared.tap(); sheet = .editLot(lot) },
                        onDelete: { withAnimation(.easeOut(duration: 0.2)) { pendingDelete = .lot(lot) } }
                    ) {
                        LotRow(lot: lot, holding: holding)
                    }
                    .contextMenu {
                        Button { sheet = .editLot(lot) } label: {
                            Label(loc("invest.edit_lot"), systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            withAnimation(.easeOut(duration: 0.2)) { pendingDelete = .lot(lot) }
                        } label: {
                            Label(loc("invest.delete_lot"), systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    private var lotDivider: some View {
        Rectangle().fill(AppTheme.cardMid.opacity(0.6)).frame(height: 1)
    }
}

private struct LotRow: View {
    let lot: InvestmentLot
    let holding: InvestmentHolding

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(.caption, weight: .bold)).foregroundStyle(tint)
                .frame(width: 30, height: 30).background(tint.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(kindLabel).font(.system(.subheadline, weight: .semibold)).foregroundStyle(AppTheme.textPrimary)
                Text(subtitle).font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
            }
            Spacer(minLength: 8)
            Text(amountText).font(.system(.subheadline, weight: .bold)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
            // Signals the row is tappable (opens Edit).
            Image(systemName: "chevron.right").font(.system(.caption2, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary.opacity(0.5))
        }
        // Vertical only — the enclosing card supplies the horizontal inset, so a
        // swipe slides the row cleanly under the card edge (same as Home's list).
        .padding(.vertical, 12)
        // The swipe action (44pt circle + its "Delete" caption) is taller than the
        // text; without this floor it grew the row and spilled over the dividers.
        .frame(minHeight: 76)
    }

    private var tint: Color {
        switch lot.kind {
        case .buy:      return AppTheme.textPrimary
        case .sell:     return AppTheme.blue
        case .dividend, .coupon: return AppTheme.accent
        case .fee:      return AppTheme.red
        }
    }
    private var icon: String {
        switch lot.kind {
        case .buy: return "plus"
        case .sell: return "arrow.up.right"
        case .dividend, .coupon: return "arrow.down.left"
        case .fee: return "minus"
        }
    }
    private var kindLabel: String { loc("invest.kind.\(lot.kindRaw)") }
    private var subtitle: String {
        let d = lot.date.formatted(.dateTime.day().month(.abbreviated).year().locale(LanguageManager.shared.currentLocale))
        if lot.kind.isCash { return d }
        return "\(investUnits(lot.units)) \(holding.type.unitLabel) · \(investMoney(lot.pricePerUnit, holding.currency))"
    }
    private var amountText: String {
        if lot.kind.isCash { return investMoney(lot.cashAmount, holding.currency) }
        let gross = lot.units * lot.pricePerUnit
        return investMoney(gross, holding.currency)
    }
}

// MARK: - Centered confirm modal
//
// A decision that sits in the middle of the screen instead of a bottom sheet:
// no wasted space above the home indicator, and a dimmed backdrop that reads as
// "stop and choose". Tap the backdrop or Cancel to back out.

private struct CenterConfirmModal: View {
    let title: String
    let message: String
    let confirmLabel: String
    let onConfirm: () -> Void
    let onCancel: () -> Void
    @State private var shown = false

    var body: some View {
        ZStack {
            Color.black.opacity(shown ? 0.5 : 0).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onCancel() }
            card
                .scaleEffect(shown ? 1 : 0.9)
                .opacity(shown ? 1 : 0)
        }
        .onAppear {
            HapticManager.shared.warning()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { shown = true }
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(AppTheme.red.opacity(0.12)).frame(width: 76, height: 76)
                Circle().stroke(AppTheme.red.opacity(0.25), lineWidth: 1.5).frame(width: 76, height: 76)
                Image(systemName: "trash.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(AppTheme.red)
            }
            .padding(.top, 26)

            VStack(spacing: 8) {
                Text(title).font(.system(.title3, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary).multilineTextAlignment(.center)
                Text(message).font(.system(.subheadline))
                    .foregroundStyle(AppTheme.textSecondary).multilineTextAlignment(.center)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24).padding(.top, 16)

            VStack(spacing: 10) {
                Button { onConfirm() } label: {
                    Text(confirmLabel).font(.system(.body, weight: .bold))
                        .foregroundStyle(AppTheme.onVividFill)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(AppTheme.red, in: RoundedRectangle(cornerRadius: AppRadius.md))
                }
                .buttonStyle(ScaleButtonStyle())
                Button { onCancel() } label: {
                    Text(loc("common.cancel")).font(.system(.body, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(AppTheme.bg, in: RoundedRectangle(cornerRadius: AppRadius.md))
                        .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(AppTheme.cardMid, lineWidth: 1))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 22)
        }
        .frame(maxWidth: 360)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(AppTheme.cardMid.opacity(0.5), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 30, y: 10)
        .padding(.horizontal, 36)
    }
}

// MARK: - Empty state

struct InvestEmptyState: View {
    let onAdd: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 96, height: 96)
                .background(AppTheme.accent.opacity(0.12), in: Circle())
            VStack(spacing: 6) {
                Text(loc("invest.empty_title")).font(.system(.title3, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(loc("invest.empty_sub")).font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { HapticManager.shared.tap(); onAdd() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                    Text(loc("invest.add")).font(.system(.callout, weight: .bold))
                }
                .foregroundStyle(AppTheme.onVividFill)
                .padding(.horizontal, 22).padding(.vertical, 14)
                .background(AppTheme.accent, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .frame(maxWidth: .infinity)
    }
}
