import SwiftUI

// MARK: - Monthly report (PDF)
//
// Statistics → Share → PDF: the period on screen as a document someone keeps
// or hands to a partner or an accountant. Page one is the money in and out,
// the cash book that adds up to the balance, and where living costs went;
// page two, when the person keeps them in, the largest expenses, debts and
// goals, and what they have at the end.
//
// Every figure is the one Statistics shows for the same period: the cash book
// is `StatisticsView.cashBook` line for line (credit-card purchases included,
// added back as "on the card"), the categories are `livingCategories`, net
// worth is Home's (NetWorth.parts). Unlike the shared image, this carries the
// balance, so the sheet says so before it is made.
//
// Made on the phone, written to a temporary file, and handed to the share
// sheet; nothing is sent anywhere until the person shares it. Transaction
// notes are never in it, and names only in the largest-expenses list, which
// can be left out.

struct MonthlyReport {
    enum Tone: Equatable { case ink, income, blue }

    struct BookLine: Equatable {
        let op: String
        let label: String
        var caption: String? = nil
        let amount: Double
        var tone: Tone = .ink
        var total = false
    }

    struct Category: Equatable {
        let label: String
        let hex: String
        let amount: Double
        let share: Double
    }

    struct Expense: Equatable {
        let date: Date
        let name: String
        let category: TxCategory
        let amount: Double
    }

    struct Debt: Equatable {
        let name: String
        let left: Double
        let total: Double
    }

    struct Goal: Equatable {
        let name: String
        let saved: Double
        let target: Double
    }

    /// What the person chose to keep in.
    struct Options: Equatable {
        var largest = true
        var debtsAndGoals = true
        /// Off by default: the report is often shared.
        var worth = false
    }

    /// Statistics' subtitle: "1–30 Nov 2026", "25 Okt – 24 Nov 2026".
    let range: String
    /// The cards the figures cover, as Statistics names them.
    let cards: String?
    let currency: String
    let income: Double
    /// Living costs, debt paid and money put away.
    let moneyOut: Double
    let book: [BookLine]
    let categories: [Category]
    let largest: [Expense]
    /// How many expenses `largest` was taken from.
    let expenseCount: Int
    var debts: [Debt] = []
    var goals: [Goal] = []
    var worth: NetWorthParts? = nil
    var worthCurrency: String = "IDR"
    var made: Date = .now

    var difference: Double { income - moneyOut }

    static let largestShown = 8
    static let categoriesShown = 8

    // MARK: Building

    /// The report for Statistics' period. `book` is Statistics' cash book;
    /// without one (no card to read a balance from) the page has no cash book.
    static func make(range: String, cards: String?, currency: String,
                     book: PeriodCashBook?, startDay: String, endLabel: String,
                     categories: [(category: TxCategory, amount: Double)],
                     transactions: [TxRecord], convert: (TxRecord) -> Double,
                     made: Date = .now) -> MonthlyReport {
        let categorised = categories.reduce(0.0) { $0 + $1.amount }
        let income = book?.income ?? StatisticsView.income(transactions, convert: convert)
        let living = book?.living ?? categorised
        let moneyOut = living + (book?.debtPaid ?? 0) + (book?.invested ?? 0)

        // Spending rows, largest first: what was bought, not money moved,
        // debt paid down or put away.
        let spending = transactions
            .filter { $0.txSubtype == .normal && $0.amount < 0
                && $0.category != .debtPayment && $0.category != .investment }
            .map { (tx: $0, amount: abs(convert($0))) }
            .sorted { $0.amount != $1.amount ? $0.amount > $1.amount : $0.tx.date < $1.tx.date }
        let largest = spending.prefix(largestShown).map {
            Expense(date: $0.tx.date, name: $0.tx.name, category: $0.tx.category, amount: $0.amount)
        }

        return MonthlyReport(range: range, cards: cards, currency: currency,
                             income: income, moneyOut: moneyOut,
                             book: book.map { lines($0, startDay: startDay, endLabel: endLabel) } ?? [],
                             categories: rows(categories), largest: largest,
                             expenseCount: spending.count, made: made)
    }

    /// Statistics' cash book, line by line, in the order `cashBookLines`
    /// draws it. Added up with their signs, the lines give the last one.
    static func lines(_ book: PeriodCashBook, startDay: String, endLabel: String) -> [BookLine] {
        var out: [BookLine] = [
            BookLine(op: "", label: String(format: loc("stats.book_start"), startDay), amount: book.start),
            BookLine(op: "+", label: loc("stats.recon_income"), amount: book.income, tone: .income),
        ]
        for row in PeriodCashBook.shownRows(book.otherIn) {
            out.append(BookLine(op: "+", label: row.label, caption: loc("stats.book_not_income"),
                                amount: row.amount, tone: .income))
        }
        out.append(BookLine(op: "−", label: loc("stats.book_living"), amount: book.living))
        if book.onCard >= 0.5 {
            out.append(BookLine(op: "+", label: loc("stats.book_on_card"), caption: loc("stats.book_on_card_note"),
                                amount: book.onCard))
        }
        if book.debtPaid >= 0.5 {
            out.append(BookLine(op: "−", label: loc("stats.book_debt"), caption: loc("stats.book_debt_note"),
                                amount: book.debtPaid, tone: .blue))
        }
        if book.invested >= 0.5 {
            out.append(BookLine(op: "−", label: loc("stats.book_invest"), amount: book.invested, tone: .blue))
        }
        for row in PeriodCashBook.shownRows(book.otherOut) {
            out.append(BookLine(op: "−", label: row.label, caption: loc("stats.book_not_spending"),
                                amount: row.amount))
        }
        if abs(book.ownMoves) >= 0.5 {
            out.append(BookLine(op: book.ownMoves < 0 ? "−" : "+", label: loc("stats.book_own_moves"),
                                amount: abs(book.ownMoves)))
        }
        out.append(BookLine(op: "=", label: endLabel, amount: book.end, total: true))
        return out
    }

    /// The largest categories with their share of living costs; past the
    /// eighth, the rest on one line, so the page never runs over.
    static func rows(_ categories: [(category: TxCategory, amount: Double)]) -> [Category] {
        let total = categories.reduce(0.0) { $0 + $1.amount }
        guard total > 0 else { return [] }
        let sorted = categories.sorted { $0.amount > $1.amount }
        let shown = sorted.count > categoriesShown ? Array(sorted.prefix(categoriesShown - 1)) : sorted
        var out = shown.map {
            Category(label: $0.category.displayLabel, hex: $0.category.iconBg,
                     amount: $0.amount, share: $0.amount / total)
        }
        if sorted.count > categoriesShown {
            let rest = sorted.dropFirst(categoriesShown - 1)
            let amount = rest.reduce(0.0) { $0 + $1.amount }
            out.append(Category(label: String(format: loc("stats.nonflow.more"), rest.count),
                                hex: TxCategory.other.iconBg, amount: amount, share: amount / total))
        }
        return out
    }

    /// Debts still owed, largest first, in `currency`.
    @MainActor
    static func debts(_ debts: [DebtRecord], currency: String) -> [Debt] {
        let cm = CurrencyManager.shared
        return debts.filter { $0.isActive && $0.currentBalance >= 0.5 }
            .map { Debt(name: $0.name, left: cm.convert($0.currentBalance, from: $0.currency, to: currency),
                        total: cm.convert($0.totalAmount, from: $0.currency, to: currency)) }
            .sorted { $0.left > $1.left }
    }

    /// Goals not yet reached, with cash and investments together as the
    /// goal's own screen shows them.
    @MainActor
    static func goals(_ goals: [SavingsGoal], currency: String) -> [Goal] {
        let cm = CurrencyManager.shared
        return goals.filter { !$0.isCompleted }
            .map { Goal(name: "\($0.emoji) \($0.name)".trimmingCharacters(in: .whitespaces),
                        saved: cm.convert($0.currentValue, from: $0.currency, to: currency),
                        target: cm.convert($0.targetAmount, from: $0.currency, to: currency)) }
    }

    // MARK: Pages

    func hasSecondPage(_ options: Options) -> Bool {
        (options.largest && !largest.isEmpty)
            || (options.debtsAndGoals && (!debts.isEmpty || !goals.isEmpty))
            || (options.worth && worth != nil)
    }

    func pageCount(_ options: Options) -> Int { hasSecondPage(options) ? 2 : 1 }
}

// MARK: - A page

/// One A4 page of the report, in the app's light colours: paper, ink, green
/// for money in, red for money out, blue for debt paid and money put away,
/// a category's own hue on its dot and bar only.
struct MonthlyReportPage: View {
    let report: MonthlyReport
    let options: MonthlyReport.Options
    let page: Int
    let pages: Int

    /// A4 in points.
    static let size = CGSize(width: 595, height: 842)

    private func money(_ v: Double, _ currency: String? = nil) -> String {
        CurrencyManager.shared.formatted(v, currency: currency ?? report.currency)
    }

    private static func dayMonth(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = LanguageManager.shared.currentLocale
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return f.string(from: d)
    }

    private var made: String {
        let f = DateFormatter()
        f.locale = LanguageManager.shared.currentLocale
        f.setLocalizedDateFormatFromTemplate("d MMM yyyy HH:mm")
        return f.string(from: report.made)
    }

    private let ink = AppTheme.textPrimary
    private let ink2 = AppTheme.textSecondary
    private let rule = AppTheme.cardMid

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if page == 1 { first } else { second }
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 44)
        .padding(.top, 40)
        .padding(.bottom, 34)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(ink)
    }

    // MARK: Header and footer

    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                HStack(spacing: 7) {
                    // DiPo in the plan's version (ADR-061).
                    Image(PlanArt.name("DiPoCoverIcon", royal: PremiumManager.shared.plan == .royal))
                        .resizable()
                        .frame(width: 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 22 * 0.2237, style: .continuous))
                    Text("DiPo").font(.system(size: 13, weight: .bold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if page == 1 {
                        if let cards = report.cards {
                            Text(cards).font(.system(size: 8.5, weight: .semibold))
                        }
                        Text(String(format: loc("report.made"), made)).font(.system(size: 8)).foregroundStyle(ink2)
                    } else {
                        Text(String(format: loc("report.title"), report.range))
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                }
                .multilineTextAlignment(.trailing)
            }
            .padding(.bottom, 13)
            Rectangle().fill(rule).frame(height: 0.75)
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(rule).frame(height: 0.75)
            HStack {
                Text(loc("report.footer"))
                Spacer()
                Text(String(format: loc("report.page"), page, pages))
            }
            .font(.system(size: 7.5))
            .foregroundStyle(ink2)
            .padding(.top, 10)
        }
    }

    // MARK: Page one

    private var first: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(format: loc("report.title"), report.range))
                .font(.system(size: 22, weight: .bold))
                .padding(.top, 20)
            HStack(spacing: 0) {
                figure(loc("report.money_in"), money(report.income), AppTheme.accent, nil)
                Rectangle().fill(rule).frame(width: 0.75)
                figure(loc("report.money_out"), money(report.moneyOut), AppTheme.red, loc("report.money_out_note"))
                Rectangle().fill(rule).frame(width: 0.75)
                figure(loc("report.difference"),
                       (report.difference < -0.5 ? "−" : "+") + money(abs(report.difference)), ink,
                       loc("report.difference_note"))
            }
            .fixedSize(horizontal: false, vertical: true)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(rule, lineWidth: 0.75))
            .padding(.top, 16)
            .padding(.bottom, 22)

            if !report.book.isEmpty {
                sectionTitle(loc("report.book"), loc("report.book_note"))
                VStack(spacing: 0) {
                    ForEach(Array(report.book.enumerated()), id: \.offset) { i, line in
                        bookLine(line, first: i == 0)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .background(AppTheme.bg, in: RoundedRectangle(cornerRadius: 9))
                .padding(.bottom, 20)
            }

            if !report.categories.isEmpty {
                sectionTitle(loc("report.categories"), money(report.categories.reduce(0) { $0 + $1.amount }))
                tableHead([loc("report.col_category"), loc("report.col_amount"), loc("report.col_share")])
                let largest = report.categories.map(\.share).max() ?? 1
                ForEach(Array(report.categories.enumerated()), id: \.offset) { _, c in
                    HStack(spacing: 0) {
                        Circle().fill(Color(hex: c.hex)).frame(width: 7, height: 7).padding(.trailing, 6)
                        Text(c.label).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(money(c.amount)).monospacedDigit().frame(width: 110, alignment: .trailing)
                        HStack(spacing: 6) {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(rule)
                                    Capsule().fill(Color(hex: c.hex))
                                        .frame(width: max(g.size.width * c.share / max(largest, 0.0001), 2))
                                }
                            }
                            .frame(width: 84, height: 4.5)
                            Text("\(Int((c.share * 100).rounded()))%").monospacedDigit()
                                .frame(width: 28, alignment: .trailing)
                        }
                        .frame(width: 130, alignment: .trailing)
                    }
                    .font(.system(size: 9.5))
                    .padding(.vertical, 5.5)
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.75) }
                }
            }
        }
    }

    private func figure(_ label: String, _ value: String, _ tint: Color, _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 8.5)).foregroundStyle(ink2)
            Text(value).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let note {
                Text(note).font(.system(size: 7.5)).foregroundStyle(ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private func sectionTitle(_ title: String, _ note: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 11, weight: .bold))
            Spacer()
            if let note { Text(note).font(.system(size: 8)).foregroundStyle(ink2) }
        }
        .padding(.bottom, 7)
    }

    private func bookLine(_ line: MonthlyReport.BookLine, first: Bool) -> some View {
        let tint: Color = {
            switch line.tone {
            case .ink: return ink
            case .income: return AppTheme.accent
            case .blue: return AppTheme.blue
            }
        }()
        return VStack(spacing: 0) {
            if !first {
                Rectangle().fill(line.total ? ink : rule).frame(height: line.total ? 1.5 : 0.75)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(line.op).font(.system(size: 10, weight: .semibold)).foregroundStyle(ink2)
                    .frame(width: 12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.label).font(.system(size: line.total ? 11 : 10))
                    if let caption = line.caption {
                        Text(caption).font(.system(size: 7.5)).foregroundStyle(ink2)
                    }
                }
                Spacer(minLength: 8)
                Text((line.op.isEmpty && line.amount < -0.5 ? "−" : "") + money(abs(line.amount)))
                    .font(.system(size: line.total ? 13 : 10, weight: line.total ? .bold : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(line.total ? ink : tint)
            }
            .padding(.vertical, line.total ? 8 : 6)
        }
    }

    private func tableHead(_ titles: [String]) -> some View {
        HStack(spacing: 0) {
            Text(titles[0])
            Spacer()
            if titles.count > 2 {
                Text(titles[1]).frame(width: 110, alignment: .trailing)
                Text(titles[2]).frame(width: 130, alignment: .trailing)
            } else if titles.count > 1 {
                Text(titles[1])
            }
        }
        .font(.system(size: 8, weight: .semibold))
        .foregroundStyle(ink2)
        .padding(.bottom, 5)
        .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.75) }
    }

    // MARK: Page two

    private var second: some View {
        VStack(alignment: .leading, spacing: 22) {
            if options.largest && !report.largest.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle(loc("report.largest"),
                                 String(format: loc("report.largest_count"), report.largest.count, report.expenseCount))
                    HStack(spacing: 0) {
                        Text(loc("report.col_date")).frame(width: 52, alignment: .leading)
                        Text(loc("report.col_for"))
                        Spacer()
                        Text(loc("report.col_category")).frame(width: 150, alignment: .leading)
                        Text(loc("report.col_amount")).frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(ink2)
                    .padding(.bottom, 5)
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.75) }
                    ForEach(Array(report.largest.enumerated()), id: \.offset) { _, e in
                        HStack(spacing: 0) {
                            Text(Self.dayMonth(e.date)).frame(width: 52, alignment: .leading)
                            Text(e.name).lineLimit(1)
                            Spacer(minLength: 8)
                            HStack(spacing: 6) {
                                Circle().fill(Color(hex: e.category.iconBg)).frame(width: 7, height: 7)
                                Text(e.category.displayLabel).lineLimit(1)
                            }
                            .frame(width: 150, alignment: .leading)
                            Text(money(e.amount)).monospacedDigit().frame(width: 96, alignment: .trailing)
                        }
                        .font(.system(size: 9.5))
                        .padding(.vertical, 5.5)
                        .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 0.75) }
                    }
                }
                .padding(.top, 20)
            }

            if options.debtsAndGoals && (!report.debts.isEmpty || !report.goals.isEmpty) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 0) {
                        if !report.debts.isEmpty {
                            sectionTitle(loc("report.debts"), nil)
                            ForEach(Array(report.debts.prefix(5).enumerated()), id: \.offset) { _, d in
                                let paid = d.total > 0 ? max(min(1 - d.left / d.total, 1), 0) : 0
                                progress(d.name, String(format: loc("report.debt_left"), money(d.left)), paid, ink,
                                         String(format: loc("report.debt_paid_pct"), Int((paid * 100).rounded())))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 0) {
                        if !report.goals.isEmpty {
                            sectionTitle(loc("report.goals"), nil)
                            ForEach(Array(report.goals.prefix(5).enumerated()), id: \.offset) { _, g in
                                let share = g.target > 0 ? max(min(g.saved / g.target, 1), 0) : 0
                                progress(g.name, String(format: loc("report.goal_of"), money(g.saved), money(g.target)),
                                         share, AppTheme.accent, "\(Int((share * 100).rounded()))%")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(.top, options.largest && !report.largest.isEmpty ? 0 : 20)
            }

            if options.worth, let w = report.worth {
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle(loc("report.worth"), loc("report.worth_note"))
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text((w.total < -0.5 ? "−" : "") + money(abs(w.total), report.worthCurrency))
                                .font(.system(size: 15, weight: .bold)).monospacedDigit()
                                .foregroundStyle(w.total < -0.5 ? AppTheme.red : ink)
                            Text(String(format: loc("report.worth_parts"),
                                        money(w.balance + w.goals + w.receivables, report.worthCurrency),
                                        money(w.investments, report.worthCurrency),
                                        money(w.assets, report.worthCurrency),
                                        money(w.liabilities, report.worthCurrency)))
                                .font(.system(size: 8)).foregroundStyle(ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        Text(loc("report.worth_estimate"))
                            .font(.system(size: 7.5)).foregroundStyle(ink2)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 170, alignment: .trailing)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .background(AppTheme.bg, in: RoundedRectangle(cornerRadius: 9))
                }
            }
        }
    }

    private func progress(_ name: String, _ figure: String, _ share: Double, _ tint: Color,
                          _ foot: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 6)
                Text(figure).font(.system(size: 9)).monospacedDigit().lineLimit(1)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(rule)
                    Capsule().fill(tint).frame(width: max(g.size.width * share, share > 0 ? 3 : 0))
                }
            }
            .frame(height: 4.5)
            Text(foot).font(.system(size: 7.5)).foregroundStyle(ink2)
        }
        .padding(.bottom, 11)
    }
}

// MARK: - Writing the file

enum MonthlyReportPDF {

    /// Writes the report to `url`, one A4 page per page. False when the file
    /// could not be opened for writing.
    @MainActor
    @discardableResult
    static func write(_ report: MonthlyReport, options: MonthlyReport.Options, to url: URL) -> Bool {
        var box = CGRect(origin: .zero, size: MonthlyReportPage.size)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return false }
        let count = report.pageCount(options)
        for page in 1...count {
            let view = MonthlyReportPage(report: report, options: options, page: page, pages: count)
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.proposedSize = ProposedViewSize(MonthlyReportPage.size)
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return true
    }

    /// "DiPo_Laporan_1-30_Nov_2026.pdf": letters and digits from the range.
    static func fileName(_ range: String) -> String {
        let cleaned = range.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        let squeezed = cleaned.split(separator: "_").joined(separator: "_")
        return "\(loc("report.file_prefix"))_\(squeezed.isEmpty ? "DiPo" : squeezed).pdf"
    }
}
