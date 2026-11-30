import XCTest
import SwiftData
import PDFKit
@testable import DiPo

/// The monthly report PDF (DiPo/MonthlyReport.swift): Statistics' own figures
/// for the period, laid out on A4, with only what the person kept in.
/// Fictional figures.
@MainActor
final class MonthlyReportTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    override func tearDownWithError() throws { container = nil }

    private func day(_ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12))!
    }

    private func row(_ name: String, _ amount: Double, _ d: Int, _ cat: TxCategory = .food,
                     subtype: TxSubtype = .normal, notes: String = "") -> TxRecord {
        let t = TxRecord(name: name, date: day(d), amount: amount,
                         type: amount < 0 ? "tx.type.purchase" : "tx.type.income", icon: "X",
                         iconBgHex: cat.iconBg, category: cat, currency: "IDR", notes: notes, subtype: subtype)
        context.insert(t)
        return t
    }

    private let identity: (TxRecord) -> Double = { $0.amount }

    private var book: PeriodCashBook {
        PeriodCashBook(start: 1_000_000, income: 5_000_000,
                       otherIn: [NonFlowMovements.Row(label: "Dari keluarga", amount: 500_000, count: 1)],
                       spent: 3_000_000, debtPaid: 400_000, invested: 300_000, onCard: 200_000,
                       otherOut: [NonFlowMovements.Row(label: "Tarik tunai", amount: 100_000, count: 1)],
                       ownMoves: -50_000)
    }

    private func report(_ txs: [TxRecord] = [], categories: [(category: TxCategory, amount: Double)] = []) -> MonthlyReport {
        MonthlyReport.make(range: "1–30 Nov 2026", cards: "Kas ••1111 (utama)", currency: "IDR",
                           book: book, startDay: "1 Nov", endLabel: "Saldo akhir periode",
                           categories: categories, transactions: txs, convert: identity)
    }

    // MARK: The cash book

    /// Added up with their signs, the lines give the last one: the same
    /// balance Statistics ends its cash book on.
    func testTheCashBookAddsUpToItsLastLine() {
        let lines = report().book
        XCTAssertEqual(lines.first?.op, "")
        XCTAssertEqual(lines.last?.op, "=")
        XCTAssertTrue(lines.last?.total ?? false)
        var running = 0.0
        for line in lines.dropLast() {
            switch line.op {
            case "+": running += line.amount
            case "−": running -= line.amount
            default:  running = line.amount
            }
        }
        XCTAssertEqual(running, book.end, accuracy: 0.5)
        XCTAssertEqual(lines.last?.amount ?? .nan, book.end, accuracy: 0.5)
        // Living costs, debt paid and money put away each on a line, as on screen.
        XCTAssertTrue(lines.contains { $0.amount == book.living && $0.op == "−" })
        XCTAssertTrue(lines.contains { $0.amount == 400_000 && $0.tone == .blue })
        XCTAssertTrue(lines.contains { $0.amount == 300_000 && $0.tone == .blue })
        XCTAssertTrue(lines.contains { $0.amount == 200_000 && $0.op == "+" }, "bought on the card, added back")
    }

    func testTheFiguresAreTheBooks() {
        let r = report()
        XCTAssertEqual(r.income, 5_000_000, accuracy: 0.5)
        XCTAssertEqual(r.moneyOut, book.living + 400_000 + 300_000, accuracy: 0.5)
        XCTAssertEqual(r.difference, r.income - r.moneyOut, accuracy: 0.5)
    }

    // MARK: Largest expenses

    func testLargestExpensesAreSpendingOnly() {
        var txs: [TxRecord] = (1...10).map { row("Belanja \($0)", -Double($0) * 10_000, $0) }
        txs += [
            row("Pindah ke tabungan", -9_000_000, 2, .other, subtype: .transfer),
            row("Bayar cicilan", -8_000_000, 3, .debtPayment),
            row("Beli reksadana", -7_000_000, 4, .investment),
            row("Refund", 5_000_000, 5, .shopping, subtype: .refund),
            row("Gaji", 6_000_000, 1, .salary),
        ]
        let r = report(txs)
        XCTAssertEqual(r.largest.count, MonthlyReport.largestShown)
        XCTAssertEqual(r.expenseCount, 10)
        XCTAssertEqual(r.largest.map(\.amount), [100_000, 90_000, 80_000, 70_000, 60_000, 50_000, 40_000, 30_000])
        XCTAssertFalse(r.largest.contains { ["Pindah ke tabungan", "Bayar cicilan", "Beli reksadana", "Refund", "Gaji"].contains($0.name) })
    }

    /// A transaction's note never reaches the document.
    func testNotesStayOut() {
        let r = report([row("Makan siang", -50_000, 3, notes: "catatan rahasia")])
        XCTAssertEqual(r.largest.first?.name, "Makan siang")
        XCTAssertFalse(String(describing: r).contains("catatan rahasia"))
    }

    // MARK: Categories

    func testCategoriesFoldPastEight() {
        let cats: [TxCategory] = [.food, .shopping, .bills, .transport, .health, .commitment, .travel, .other, .gift, .bonus]
        let input = cats.enumerated().map { (category: $0.element, amount: Double(100 - $0.offset) * 1_000) }
        let rows = MonthlyReport.rows(input)
        XCTAssertEqual(rows.count, MonthlyReport.categoriesShown)
        XCTAssertEqual(rows.first?.label, TxCategory.food.displayLabel)
        let total = input.reduce(0) { $0 + $1.amount }
        XCTAssertEqual(rows.reduce(0) { $0 + $1.amount }, total, accuracy: 0.5, "the folded line keeps the total")
        XCTAssertEqual(rows.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-9)
        XCTAssertTrue(MonthlyReport.rows([]).isEmpty)
    }

    // MARK: Pages

    func testPagesFollowWhatIsKeptIn() {
        var r = report([row("Belanja", -40_000, 2)])
        XCTAssertEqual(r.pageCount(.init()), 2, "largest expenses on page two")
        let none = MonthlyReport.Options(largest: false, debtsAndGoals: false, worth: false)
        XCTAssertEqual(r.pageCount(none), 1)
        XCTAssertEqual(r.pageCount(.init(largest: false, debtsAndGoals: false, worth: true)), 1,
                       "no net worth to show yet")
        r.worth = NetWorthParts(balance: 1_000_000)
        XCTAssertEqual(r.pageCount(.init(largest: false, debtsAndGoals: false, worth: true)), 2)
        r.goals = [.init(name: "Liburan", saved: 1, target: 2)]
        XCTAssertEqual(r.pageCount(.init(largest: false, debtsAndGoals: true, worth: false)), 2)
    }

    func testWritesAnA4PDFWithItsPages() throws {
        let r = report([row("Belanja", -40_000, 2)],
                       categories: [(category: .food, amount: 2_000_000), (category: .bills, amount: 1_000_000)])
        let dir = FileManager.default.temporaryDirectory
        let two = dir.appendingPathComponent("report-two.pdf")
        XCTAssertTrue(MonthlyReportPDF.write(r, options: .init(), to: two))
        let doc2 = try XCTUnwrap(PDFDocument(url: two))
        XCTAssertEqual(doc2.pageCount, 2)
        let bounds = try XCTUnwrap(doc2.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(bounds.width, MonthlyReportPage.size.width, accuracy: 0.5)
        XCTAssertEqual(bounds.height, MonthlyReportPage.size.height, accuracy: 0.5)

        let one = dir.appendingPathComponent("report-one.pdf")
        XCTAssertTrue(MonthlyReportPDF.write(r, options: .init(largest: false, debtsAndGoals: false, worth: false),
                                             to: one))
        XCTAssertEqual(PDFDocument(url: one)?.pageCount, 1)
    }

    func testAFileNameFromTheRange() {
        let name = MonthlyReportPDF.fileName("1–30 Nov 2026")
        XCTAssertTrue(name.hasSuffix("_1_30_Nov_2026.pdf"), name)
        XCTAssertFalse(name.contains(" "))
    }

    // MARK: Wiring and words

    /// Statistics hands the sheet its own cash book and categories.
    func testStatisticsGivesItsOwnFigures() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let page = try String(contentsOf: root.appendingPathComponent("DiPo/StatisticsView+MainPage.swift"), encoding: .utf8)
        XCTAssertTrue(page.contains("MonthlyReport.make(range: periodSubtitle"))
        XCTAssertTrue(page.contains("book: cashBook"))
        XCTAssertTrue(page.contains("categories: livingCategories"))
        let sheet = try String(contentsOf: root.appendingPathComponent("DiPo/StatsExport.swift"), encoding: .utf8)
        XCTAssertTrue(sheet.contains("MonthlyReportPDF.write(fullReport"))
        XCTAssertTrue(try String(contentsOf: root.appendingPathComponent("StatisticsView.swift"), encoding: .utf8)
            .contains("pdfReport: monthlyReport"))
    }

    func testTheWordsInBothLanguages() {
        let keys = ["report.tab_image", "report.tab_pdf", "report.pdf_hint", "report.make", "report.local_note",
                    "report.opt_largest", "report.opt_largest_note", "report.opt_debts", "report.opt_worth",
                    "report.opt_worth_note", "report.file_prefix", "report.title", "report.made", "report.footer",
                    "report.page", "report.money_in", "report.money_out", "report.money_out_note",
                    "report.difference", "report.difference_note", "report.book", "report.book_note",
                    "report.categories", "report.col_category", "report.col_amount", "report.col_share",
                    "report.col_date", "report.col_for", "report.largest", "report.largest_count",
                    "report.debts", "report.debt_left", "report.debt_paid_pct", "report.goals", "report.goal_of",
                    "report.worth", "report.worth_note", "report.worth_parts", "report.worth_estimate"]
        for lang in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(lang) {
                for key in keys { XCTAssertNotEqual(loc(key), key, "\(lang) \(key)") }
                XCTAssertTrue(loc("report.title").contains("%@"))
                XCTAssertTrue(loc("report.worth_parts").contains("%4$@"))
            }
        }
    }
}
