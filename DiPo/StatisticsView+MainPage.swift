import SwiftUI
import SwiftData

// Part of StatisticsView, moved out of StatisticsView.swift unchanged. The main page: headline, where it went, worth knowing.

extension StatisticsView {
    // MARK: Main page

    var mainPage: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                Group {
                    // Room for two phone columns (the Duo opened and turned):
                    // how much and am I fine on the left, what is worth
                    // knowing and where it went on the right.
                    if pageColumns == 2 {
                        HStack(alignment: .top, spacing: AppLayout.columnGap) {
                            VStack(alignment: .leading, spacing: 16) {
                                header
                                overviewSummary
                                overviewStatus
                            }
                            .frame(maxWidth: AppLayout.phoneContentMaxWidth)
                            VStack(alignment: .leading, spacing: 16) {
                                royalInsight
                                overviewCategories
                                monthlySummaryRow
                                detailLink
                            }
                            .frame(maxWidth: AppLayout.phoneContentMaxWidth)
                        }
                        .padding(.bottom, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            header
                            overviewSummary
                            overviewStatus
                            royalInsight
                            overviewCategories
                            monthlySummaryRow
                            detailLink
                            Spacer(minLength: 110)
                        }
                        // Centred and capped, like Home (AppLayout).
                        .frame(maxWidth: AppLayout.phoneContentMaxWidth - 2 * AppLayout.pageMargin)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.horizontal)
            }
        }
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("stats.title"))
                        .font(.system(.title, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(periodSubtitle)
                        .font(.system(.footnote))
                        .foregroundStyle(AppTheme.textSecondary)
                    // Said once, where the screen names itself: the figures
                    // below include the cards the main card pays bills from.
                    if let bills = billCardsLabel {
                        Text(String(format: loc("stats.with_bill_cards"), bills))
                            .font(.system(.caption))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Button {
                    HapticManager.shared.tap()
                    showExportSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(AppTheme.cardDark, in: Circle())
                }
                .accessibilityLabel(loc("a11y.export"))
                .buttonStyle(ScaleButtonStyle())
            }

            // The period is context, not content: one quiet chip.
            Menu {
                ForEach(availablePeriods, id: \.self) { period in
                    Button {
                        HapticManager.shared.tap()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                            selectedPeriod = period
                            if period == .custom { showCustomPicker = true }
                        }
                    } label: {
                        if selectedPeriod == period {
                            Label(period.title, systemImage: "checkmark")
                        } else {
                            Text(period.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(selectedPeriod.title)
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(.caption2, weight: .semibold)).imageScale(.small)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(AppTheme.cardDark, in: Capsule())
            }
        }
    }

    func signedMoney(_ v: Double) -> String {
        (v < -0.5 ? "−" : "") + money(abs(v))
    }

    func dayMonth(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = LanguageManager.shared.currentLocale
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return f.string(from: d)
    }

    /// For a running pay cycle: the next payday, and the balance it should
    /// find — today's less the spending still to come at the current pace.
    /// Money in or out that is not income or spending can't be foreseen and
    /// isn't guessed at.
    func paydayOutlook(_ book: PeriodCashBook) -> (payday: Date, end: Double)? {
        guard periodRunsToToday, let projected = projectedSpend, let p = periodProgress,
              let payday = Calendar.current.date(byAdding: .day, value: p.total,
                                                 to: Calendar.current.startOfDay(for: effectiveRange.start))
        else { return nil }
        return (payday, book.endAtPayday(projected: projected))
    }

    /// Money in that isn't income but the person added to this period's
    /// budget (ExtraFunds).
    var periodExtraFunds: Double {
        ExtraFunds.total(in: filteredCashTx, from: .distantPast, currency: displayCurrency)
    }

    /// What living costs are measured against: income, plus that.
    var livingFunds: Double { filteredIncome + periodExtraFunds }

    // MARK: The period as a cash book
    //
    // Always open: where the card stood when the period began, what came in
    // and went out, and where it stands now. See PeriodCashBook.

    /// Nil without a card to read a balance from.
    var cashBook: PeriodCashBook? {
        guard let start = periodStartBalance else { return nil }
        var book = PeriodCashBook.build(filteredCashTx, start: start, convert: convertedAmount,
                                        movedFrom: OwnMoves.arrivals(into: scopeCards, cards: appVM.cards),
                                        cardSpending: filteredCardTx)
        book.extraFunds = periodExtraFunds
        return book
    }

    /// The period as a PDF (DiPo/MonthlyReport.swift): this screen's cash
    /// book, categories and rows, so the document says what the screen says.
    var monthlyReport: MonthlyReport {
        MonthlyReport.make(range: periodSubtitle, cards: scopeCardsLine, currency: displayCurrency,
                           book: cashBook, startDay: dayMonth(effectiveRange.start),
                           endLabel: periodRunsToToday ? ScopeBalance.todayLabel(cards: scopeCards.count)
                                                       : loc("stats.recon_end"),
                           categories: livingCategories,
                           transactions: filteredTx, convert: convertedAmount)
    }

    /// The window runs to today, so its last line is today's balance.
    var periodRunsToToday: Bool {
        Calendar.current.isDateInToday(effectiveRange.end) || effectiveRange.end > Date()
    }

    /// Up to two named rows a side; the rest folded into "and N more".
    func bookRows(_ rows: [NonFlowMovements.Row]) -> [(label: String, amount: Double)] {
        PeriodCashBook.shownRows(rows)
    }

    /// The cash book's lines, from the opening balance to the balance they
    /// add up to. In Full analysis, under the overview (ADR-025).
    func cashBookLines(_ book: PeriodCashBook) -> some View {
        let startDay = dayMonth(effectiveRange.start)
        return VStack(alignment: .leading, spacing: 6) {
            bookLine(String(format: loc("stats.book_start"), startDay), book.start, op: "")
            bookLine(loc("stats.recon_income"), book.income, op: "+")
            ForEach(Array(bookRows(book.otherIn).enumerated()), id: \.offset) { _, row in
                bookLine(row.label, row.amount, op: "+", caption: loc("stats.book_not_income"),
                         tint: AppTheme.accent)
            }
            bookLine(loc("stats.book_living"), book.living, op: "−")
            // Bought on a credit card: in the spending above, but on the
            // card's bill rather than out of this balance.
            if book.onCard >= 0.5 {
                bookLine(loc("stats.book_on_card"), book.onCard, op: "+",
                         caption: loc("stats.book_on_card_note"))
            }
            if book.debtPaid >= 0.5 {
                bookLine(loc("stats.book_debt"), book.debtPaid, op: "−",
                         caption: loc("stats.book_debt_note"), tint: AppTheme.blue)
            }
            if book.invested >= 0.5 {
                bookLine(loc("stats.book_invest"), book.invested, op: "−", tint: AppTheme.blue)
            }
            ForEach(Array(bookRows(book.otherOut).enumerated()), id: \.offset) { _, row in
                bookLine(row.label, row.amount, op: "−", caption: loc("stats.book_not_spending"))
            }
            if abs(book.ownMoves) >= 0.5 {
                ownMovesLine(book)
            }
            Rectangle().fill(AppTheme.cardMid).frame(height: 1).padding(.vertical, 2)
            // With the bill cards in it, each card's part, to set beside Home.
            bookLine(periodRunsToToday ? ScopeBalance.todayLabel(cards: scopeCards.count) : loc("stats.recon_end"),
                     book.end, op: "=", caption: periodRunsToToday ? scopeBalanceSplit : nil, total: true)

            if let line = coverLine(book) {
                Label(line, systemImage: "calendar.badge.clock")
                    .font(.system(.caption2))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }

            // A debit account can't start below zero; a negative opening is
            // money in that was never logged. Say so, and offer the fix.
            if book.start < -0.5, let card = selectedCard, !card.isCreditCard {
                VStack(alignment: .leading, spacing: 6) {
                    Label(String(format: loc("stats.book_neg_start"), startDay), systemImage: "info.circle")
                        .font(.system(.caption2))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        HapticManager.shared.tap()
                        matchBalanceCard = card
                    } label: {
                        HStack(spacing: 3) {
                            Text(loc("stats.match_cta"))
                            Image(systemName: "chevron.right").imageScale(.small)
                        }
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(BrandTint.current.chosenInk)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
        }
    }

    /// The moves between own cards, one line per other card. See OwnMoves.
    var ownMoveLines: [OwnMoves.Line] {
        OwnMoves.lines(filteredCashTx, scope: scopeCards, cards: appVM.cards, convert: convertedAmount)
    }

    /// "Between your own accounts", which opens into where the money came
    /// from and went — and what had come into the other card just before.
    @ViewBuilder
    func ownMovesLine(_ book: PeriodCashBook) -> some View {
        let lines = ownMoveLines
        if lines.isEmpty {
            bookLine(loc("stats.book_own_moves"), abs(book.ownMoves), op: book.ownMoves < 0 ? "−" : "+")
        } else {
            Button {
                HapticManager.shared.tap()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showOwnMoves.toggle() }
            } label: {
                bookLine(loc("stats.book_own_moves"), abs(book.ownMoves), op: book.ownMoves < 0 ? "−" : "+",
                         chevron: showOwnMoves)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(loc(showOwnMoves ? "stats.own_hide" : "stats.own_show"))

            if showOwnMoves {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(String(format: loc(line.incoming ? "stats.own_from" : "stats.own_to"), line.label))
                                    .font(.system(.caption2))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text((line.incoming ? "+" : "−") + money(line.amount))
                                    .font(.system(.caption2, weight: .semibold))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .monospacedDigit()
                            }
                            ForEach(line.sources) { src in
                                Text(String(format: loc("stats.own_source"), src.name, money(src.amount),
                                            dayMonth(src.date)))
                                    .font(.system(.caption2))
                                    .foregroundStyle(AppTheme.accent)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.leading, 20)
                .transition(.opacity)
            }
        }
    }

    /// When income ran out, and what paid after that — in the order it
    /// happened. Nil while income covered everything.
    func coverLine(_ book: PeriodCashBook) -> String? {
        book.coverSentence(money: money, day: dayMonth)
    }

    /// One line of the book. `value` is a magnitude; `op` carries its direction,
    /// except the opening balance, which can itself be below zero. `chevron`
    /// marks a line that opens: false closed, true open.
    func bookLine(_ label: String, _ value: Double, op: String, caption: String? = nil,
                  total: Bool = false, tint: Color? = nil, chevron: Bool? = nil) -> some View {
        let figure = (value < -0.5 ? "−" : "") + money(abs(value))
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(op)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 12, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(label)
                        .font(.system(.caption, weight: total ? .semibold : .regular))
                        .foregroundStyle(total ? AppTheme.textPrimary : AppTheme.textSecondary)
                        .lineLimit(2)
                    if let open = chevron {
                        Image(systemName: "chevron.down")
                            .font(.system(.caption2, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                }
                if let caption {
                    Text(caption)
                        .font(.system(.caption2))
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.85))
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 8)
            Text(figure)
                .font(.system(.caption, weight: total ? .bold : .semibold))
                .foregroundStyle(tint ?? (total ? AppTheme.textPrimary : AppTheme.textSecondary))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    var metricDivider: some View {
        Rectangle().fill(AppTheme.cardMid.opacity(0.7)).frame(width: 1, height: 32)
    }

    // MARK: 1 · How much went out, and am I fine

    /// One sentence on where this is heading, for a period still running —
    /// for living costs, the figure held against income above. Debt paid and
    /// money put away so far are taken out of the projection, or a card
    /// payment would read as a pace of overspending.
    func paceLine(_ book: PeriodCashBook?) -> (ok: Bool, text: String)? {
        PeriodCashBook.paceSentence(projected: projectedSpend, book: book, livingFunds: livingFunds,
                                    money: money)
    }

    // MARK: 4 · The working, one tap away

    var detailLink: some View {
        Button {
            HapticManager.shared.tap()
            appVM.statsPath.append(.analysis)
        } label: {
            PlanRowLabel(icon: "doc.text.magnifyingglass", tint: AppTheme.blue,
                         title: loc("stats.detail_link"),
                         status: loc("stats.detail_link_sub"),
                         lockedPlan: nil)
                .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

extension View {
    /// A panel on the hero's field: a tinted fill and a hairline that
    /// catches the light, as the web's frosted boxes. The shared report
    /// draws its panels the same way.
    func heroPanel(_ fill: Color, edge: Double = 0.06) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: AppRadius.md))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(Color.white.opacity(edge), lineWidth: 1))
    }
}
