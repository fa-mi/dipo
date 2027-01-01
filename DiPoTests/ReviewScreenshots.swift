import XCTest
import SwiftUI
import SwiftData
@testable import DiPo

/// Pictures of the Catat Transaksi form for a pull request's review: Free and
/// Royal, light and dark — the form empty and with a detected category, the
/// date sheet and the toast after a save —
/// drawn by the app's own views in the simulator over a demo account. Asked
/// for on PR #282 ("screenshot Simulator untuk Free dan Royal, Light dan Dark,
/// serta date sheet"), where an HTML replica had been the only check.
///
/// Not a test of behaviour: it runs only when `DIPO_SCREENSHOTS_DIR` is set,
/// which `.github/workflows/screenshots.yml` does with `suite: review`; that
/// run pushes the pictures to the `review-screenshots` branch. Everywhere else
/// it skips. Nothing here is anyone's real data.
@MainActor
final class ReviewScreenshots: XCTestCase {

    private var outDir: URL!

    override func setUpWithError() throws {
        guard let dir = ProcessInfo.processInfo.environment["DIPO_SCREENSHOTS_DIR"], !dir.isEmpty else {
            throw XCTSkip("Screenshots are drawn only by .github/workflows/screenshots.yml")
        }
        outDir = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    }

    func testCatatTransaksi() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian

        let container = try Self.demoAccount()
        let vm = AppViewModel()
        vm.cards = try container.mainContext.fetch(
            FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)]))

        for royal in [false, true] {
            PremiumManager.shared.plan = royal ? .royal : .free
            // Royal counts only once signed in (PremiumManager.canAccess), so
            // the Royal pictures sign the demo user in: the currency shows its
            // chevron, as a paying user sees it, not Free's padlock.
            UserSession.shared.userID = royal ? "review-screenshots" : nil
            let tint = BrandTint(isRoyal: royal)
            let plan = royal ? "royal" : "free"
            for scheme in [ColorScheme.light, .dark] {
                let mode = scheme == .dark ? "dark" : "light"
                try shoot(AddTransactionSheet(vm: vm), "catat-\(plan)-\(mode)", scheme, container)
                // A name DiPo knows, so the detected tile wears its sparkle
                // and the line under the tiles says why.
                try shoot(AddTransactionSheet(vm: vm, initialName: "Warung makan"),
                          "deteksi-\(plan)-\(mode)", scheme, container)
                try shoot(Self.dateSheet(tint), "tanggal-\(plan)-\(mode)", scheme, container)
                try shoot(Self.success(), "sukses-\(plan)-\(mode)", scheme, container)
            }
        }
    }

    /// Pengeluaran Bulanan that buys an investment (Fahmi, 2026-12-14: a
    /// monthly saving into Pegadaian gold that never showed as grams), as
    /// ChatGPT designed it and the final mockup drew it (dipo-mcp PR #41).
    /// Royal, signed in, light and dark, the five states the mockup has: not
    /// linked, gold, a deposit, a holding with no price, and no amount yet;
    /// then the sheet that picks the holding, over the form. Made-up holdings.
    func testPengeluaranBulananBeliEmas() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        let buyKey = "gold.pegadaianBuyPerGram"
        let savedBuy = UserDefaults.standard.object(forKey: buyKey)
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
            if let savedBuy { UserDefaults.standard.set(savedBuy, forKey: buyKey) }
            else { UserDefaults.standard.removeObject(forKey: buyKey) }
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian
        PremiumManager.shared.plan = .royal
        UserSession.shared.userID = "review-screenshots"
        GoldPricing.rememberSavingsBuyPrice(2_080_000)

        let container = try Self.demoAccount()
        let context = container.mainContext
        let gold = InvestmentHolding(type: .gold, name: "Tabungan Emas", symbol: GoldFeed.symbol,
                                     currency: "IDR", lastPrice: 2_000_000, prevClose: 2_000_000, sortOrder: 0)
        let deposit = InvestmentHolding(type: .deposit, name: "Deposito BRI", currency: "IDR", sortOrder: 1)
        let fund = InvestmentHolding(type: .mutualFund, name: "Reksa Dana Pasar Uang", currency: "IDR",
                                     lastPrice: 0, sortOrder: 2)
        for h in [gold, deposit, fund] { context.insert(h) }
        try context.save()
        let card = try XCTUnwrap(context.fetch(FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)])).first)

        func form(_ label: String, _ amount: Double, buying holding: InvestmentHolding?) -> RecurringExpenseViewModel {
            let vm = RecurringExpenseViewModel()
            vm.formLabel = label
            vm.formAmount = amount > 0 ? NumberInput.text(amount) : ""
            vm.formDay = 5
            vm.formCardID = card.id
            vm.formCurrency = "IDR"
            vm.buy(holding?.id)
            return vm
        }
        let states: [(String, RecurringExpenseViewModel)] = [
            ("tidak-ditautkan", form("Kos", 900_000, buying: nil)),
            ("emas", form("Nabung emas", 250_000, buying: gold)),
            ("deposito", form("Setoran deposito", 250_000, buying: deposit)),
            ("belum-ada-harga", form("Reksa dana bulanan", 250_000, buying: fund)),
            ("jumlah-kosong", form("Nabung emas", 0, buying: gold)),
        ]

        for scheme in [ColorScheme.light, .dark] {
            let mode = scheme == .dark ? "dark" : "light"
            PremiumManager.shared.plan = .royal
            for (name, vm) in states {
                try shoot(RecurringFormSheet(vm: vm, context: context),
                          "bulanan-\(name)-royal-\(mode)", scheme, container)
            }
            let picking = form("Nabung emas", 250_000, buying: gold)
            try shoot(RecurringFormSheet(vm: picking, context: context)
                        .sheet(isPresented: .constant(true)) {
                            RecurringBuySheet(holdings: [gold, deposit, fund],
                                              selection: .constant(gold.id),
                                              tint: BrandTint(isRoyal: true))
                                .presentationDragIndicator(.visible)
                                .presentationCornerRadius(24)
                                .presentationBackground(AppTheme.cardDark)
                        },
                      "bulanan-pilih-aset-royal-\(mode)", scheme, container)

            // Royal has ended (still signed in, now Free): the plan keeps
            // buying gold, but its link shows Royal's padlock and can't be
            // changed (Fahmi, 2026-12-21).
            PremiumManager.shared.plan = .free
            try shoot(RecurringFormSheet(vm: form("Nabung emas", 250_000, buying: gold), context: context),
                      "bulanan-emas-free-terkunci-\(mode)", scheme, container)
        }
    }

    /// The whole Pengeluaran Bulanan form, top to Simpan, with ChatGPT's words
    /// and colours (dipo-mcp PR #41, 2026-12-21): Royal changing a plan that
    /// buys gold (gold day and Simpan, neutral calendar and dots), and Free
    /// adding a bill (green). Made-up figures.
    func testPengeluaranBulananFormPenuh() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        let buyKey = "gold.pegadaianBuyPerGram"
        let savedBuy = UserDefaults.standard.object(forKey: buyKey)
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
            if let savedBuy { UserDefaults.standard.set(savedBuy, forKey: buyKey) }
            else { UserDefaults.standard.removeObject(forKey: buyKey) }
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian
        UserSession.shared.userID = "review-screenshots"
        GoldPricing.rememberSavingsBuyPrice(2_080_000)

        let container = try Self.demoAccount()
        let context = container.mainContext
        let gold = InvestmentHolding(type: .gold, name: "Tabungan Emas", symbol: GoldFeed.symbol,
                                     currency: "IDR", lastPrice: 2_000_000, prevClose: 2_000_000, sortOrder: 0)
        context.insert(gold)
        let cards = try context.fetch(FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)]))
        let card = try XCTUnwrap(cards.first)
        let plan = RecurringExpense(label: "Nabung emas", amount: 250_000, dayOfMonth: 5,
                                    category: .investment, currency: "IDR", cardID: card.id)
        plan.holdingID = gold.id
        context.insert(plan)
        try context.save()

        for scheme in [ColorScheme.light, .dark] {
            let mode = scheme == .dark ? "dark" : "light"
            PremiumManager.shared.plan = .royal
            let editing = RecurringExpenseViewModel()
            editing.loadForEdit(plan, cards: cards)
            try shoot(RecurringFormSheet(vm: editing, context: context),
                      "bulanan-ubah-penuh-royal-\(mode)", scheme, container, height: 1900)

            PremiumManager.shared.plan = .free
            let adding = RecurringExpenseViewModel()
            adding.formLabel = "Kos"
            adding.formAmount = NumberInput.text(900_000)
            adding.formDay = 25
            adding.formCardID = card.id
            adding.formCurrency = "IDR"
            try shoot(RecurringFormSheet(vm: adding, context: context),
                      "bulanan-baru-penuh-free-\(mode)", scheme, container, height: 1900)
        }
    }

    /// Gold's words with no brand in them (Fahmi, 2026-12-22: "iya remove
    /// pegadaian"): Tabungan Emas with its note, and jewellery with its note
    /// and its estimate line. Made-up gold; the feed may fill today's price.
    func testEmasTanpaMerek() throws {
        let savedLanguage = LanguageManager.shared.current
        defer { LanguageManager.shared.current = savedLanguage }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian

        let container = try Self.demoAccount()
        let context = container.mainContext
        func gold(_ name: String, _ source: GoldSource) -> InvestmentHolding {
            let h = InvestmentHolding(type: .gold, name: name, currency: "IDR",
                                      lastPrice: 1_600_000, prevClose: 1_600_000)
            context.insert(h)
            h.setGoldSource(source)
            h.priceUpdatedAt = .now
            h.lots.append(InvestmentLot(kind: .buy, date: .now.addingTimeInterval(-30 * 86_400),
                                        units: 2, pricePerUnit: 1_500_000, fee: 0))
            return h
        }
        let savings = gold("Tabungan Emas", .savings)
        let ring = gold("Cincin", .jewelry(purity: 75))
        try context.save()

        for (h, name) in [(savings, "emas-tabungan"), (ring, "emas-perhiasan")] {
            try shoot(HoldingDetailView(holding: h), "\(name)-light", .light, container, height: 2400)
        }
    }

    /// Gold added before the Pegadaian feed (3 Oct 2026), still priced by
    /// hand, its price weeks old: the detail asks once whether to follow
    /// Pegadaian's price (2026-12-21). Free, light and dark, made-up figures.
    func testEmasLamaManual() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            LanguageManager.shared.current = savedLanguage
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian
        PremiumManager.shared.plan = .free

        let container = try Self.demoAccount()
        let context = container.mainContext
        let gold = InvestmentHolding(type: .gold, name: "Tabungan Emas", currency: "IDR",
                                     lastPrice: 1_600_000, prevClose: 1_600_000)
        gold.priceUpdatedAt = Calendar.current.date(byAdding: .day, value: -40, to: .now)
        context.insert(gold)
        gold.lots.append(InvestmentLot(kind: .buy, date: .now.addingTimeInterval(-60 * 86_400),
                                       units: 0.15, pricePerUnit: 1_500_000, fee: 0))
        try context.save()
        XCTAssertTrue(gold.goldPriceIsStaleByHand())

        for scheme in [ColorScheme.light, .dark] {
            try shoot(HoldingDetailView(holding: gold), "emas-lama-manual-free-\(scheme == .dark ? "dark" : "light")",
                      scheme, container)
        }
    }

    /// A savings goal kept in shares, once Royal has ended: the investments
    /// still count, and "Ubah investasi" wears Royal's gold padlock (the
    /// rule Fahmi set for a Pengeluaran Bulanan's link, ADR-052). Royal for
    /// comparison. A made-up goal and made-up shares.
    func testTujuanInvestasiTerkunci() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian
        UserSession.shared.userID = "review-screenshots"

        let container = try Self.demoAccount()
        let context = container.mainContext
        let goal = SavingsGoal(name: "Liburan", emoji: "✈️", targetAmount: 30_000_000, savedAmount: 0,
                               targetDate: nil, monthlyContribution: 1_000_000)
        context.insert(goal)
        let shares = InvestmentHolding(type: .stock, name: "Saham Contoh", symbol: "TLKM", currency: "IDR",
                                       lastPrice: 3_000, prevClose: 3_000)
        context.insert(shares)
        shares.lots.append(InvestmentLot(kind: .buy, units: 2_000, pricePerUnit: 2_800))
        goal.holdings.append(shares)
        try context.save()

        for (plan, scheme) in [(PremiumPlan.free, ColorScheme.light), (.free, .dark), (.royal, .dark)] {
            PremiumManager.shared.plan = plan
            try shoot(NavigationStack { GoalDetailView(goal: goal, monthlyIncome: 8_000_000) },
                      "tujuan-investasi-\(plan == .royal ? "royal" : "free-terkunci")-\(scheme == .dark ? "dark" : "light")",
                      scheme, container, height: 2000)
        }
    }

    /// Profil and Pengaturan as ChatGPT drew them (ADR-046), and the plans
    /// page, with Royal gold and Free green (ADR-045): Free signed out and
    /// signed in, and Royal, light and dark. A made-up account; nothing here
    /// is anyone's real data. The test host has no saved name, so the page
    /// says "User".
    func testProfilRoyalEmas() throws {
        let session = UserSession.shared
        let savedPlan = PremiumManager.shared.plan
        let saved = (session.userID, session.displayName, session.email, session.provider)
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            (session.userID, session.displayName, session.email, session.provider) = saved
            LanguageManager.shared.current = savedLanguage
        }
        LanguageManager.shared.current = .indonesian
        let container = try Self.demoAccount()

        func signIn(_ on: Bool) {
            session.userID = on ? "review-screenshots" : nil
            session.displayName = on ? "Rina Demo" : nil
            session.email = on ? "rina@example.com" : nil
            session.provider = on ? .apple : nil
        }
        let cases: [(name: String, plan: PremiumPlan, signedIn: Bool)] = [
            ("profil-free-keluar", .free, false),
            ("profil-free-masuk", .free, true),
            ("profil-royal", .royal, true),
        ]
        for c in cases {
            PremiumManager.shared.plan = c.plan
            signIn(c.signedIn)
            for scheme in [ColorScheme.light, .dark] {
                let mode = scheme == .dark ? "dark" : "light"
                // MainTabView sets the plan's tint (BrandTint) for every tab.
                try shoot(NavigationStack { ProfileView(authVM: AuthViewModel()) }
                            .environment(\.brandTint, BrandTint(isRoyal: c.plan == .royal)),
                          "\(c.name)-\(mode)", scheme, container)
            }
        }
        // Settings, behind the gear (ADR-046).
        for (plan, scheme) in [(PremiumPlan.free, ColorScheme.dark), (.free, .light),
                               (.royal, .dark), (.royal, .light)] {
            PremiumManager.shared.plan = plan
            signIn(true)
            // Pushed, as the gear opens it, so the bar has its back chevron.
            try shoot(NavigationStack {
                          AppTheme.bg.navigationDestination(isPresented: .constant(true)) {
                              SettingsView(authVM: AuthViewModel(), signIn: ProfileSignInFlow())
                          }
                      }
                      .environment(\.brandTint, BrandTint(isRoyal: plan == .royal)),
                      "pengaturan-\(plan.rawValue)-\(scheme == .dark ? "dark" : "light")", scheme, container)
        }
        for (plan, scheme) in [(PremiumPlan.free, ColorScheme.light), (.royal, .dark)] {
            PremiumManager.shared.plan = plan
            signIn(true)
            try shoot(PaywallView(), "paket-\(plan.rawValue)-\(scheme == .dark ? "dark" : "light")",
                      scheme, container)
        }
    }

    /// The flame's sheet while today is still open: its flame grey like the
    /// header's, and the line saying why (Fahmi chose that after build 221).
    /// One lit, to compare. A made-up week: Monday and Tuesday logged, today
    /// Wednesday.
    func testApiAbuAbu() throws {
        let savedLanguage = LanguageManager.shared.current
        defer { LanguageManager.shared.current = savedLanguage }
        LanguageManager.shared.current = .indonesian
        let container = try Self.demoAccount()

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        let wednesday = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9)))
        let before = [1, 2].compactMap { cal.date(byAdding: .day, value: -$0, to: wednesday) }
        var logged = Set(before.map { DailyCheckIn.key($0, calendar: cal) })
        let open = HomeDays(streak: 2, today: .unknown,
                            week: StreakWeek.days(now: wednesday, logged: logged, answered: [], calendar: cal))
        logged.insert(DailyCheckIn.key(wednesday, calendar: cal))
        let lit = HomeDays(streak: 3, today: .logged,
                           week: StreakWeek.days(now: wednesday, logged: logged, answered: [], calendar: cal))

        for (name, days, royal, scheme) in [("api-abu-free-dark", open, false, ColorScheme.dark),
                                            ("api-abu-royal-light", open, true, .light),
                                            ("api-menyala-free-light", lit, false, .light)] {
            try shoot(Self.todaySheet(days, BrandTint(isRoyal: royal)), name, scheme, container)
        }
    }

    // MARK: Scenes

    /// Royal's gold on every screen (Fahmi, ADR-058): what to press and what
    /// is chosen is gold, and green that means money or "done" stays green.
    /// Free light beside Royal light and dark, so the change shows and Free's
    /// sameness does too. A made-up goal, shares and accounts.
    func testRoyalEmasDiSemuaLayar() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian

        let container = try Self.demoAccount()
        let context = container.mainContext
        let cards = try context.fetch(FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)]))
        let goal = SavingsGoal(name: "Motor baru", emoji: "🛵", targetAmount: 18_000_000, savedAmount: 4_500_000,
                               targetDate: nil, monthlyContribution: 750_000)
        context.insert(goal)
        let shares = InvestmentHolding(type: .stock, name: "Saham Contoh", symbol: "TLKM", currency: "IDR",
                                     lastPrice: 3_000, prevClose: 3_000)
        context.insert(shares)
        try context.save()

        let screens: [(String, AnyView, CGFloat?)] = [
            ("tujuan", AnyView(NavigationStack { GoalDetailView(goal: goal, monthlyIncome: 8_000_000) }), 1800),
            ("tujuan-baru", AnyView(GoalFormSheet(editGoal: nil)), 1900),
            ("gaji", AnyView(SalaryFormSheet(vm: SalaryViewModel(), context: context)), 1900),
            ("piutang", AnyView(ReceivableFormSheet(vm: ReceivableViewModel(), cards: cards, context: context)), 1700),
            ("utang", AnyView(DebtFormSheet(vm: DebtViewModel())), 1900),
            ("utang-kosong", AnyView(ZStack { AppTheme.bg.ignoresSafeArea(); DebtEmptyState(vm: DebtViewModel()) }), nil),
            ("investasi-beli", AnyView(AddLotSheet(holding: shares, initialKind: .buy)), 1700),
            ("bahasa", AnyView(NavigationStack { LanguageSettingsPage() }), nil),
            ("tahan", AnyView(HoldFormSheet(editing: nil)), 1700),
            ("tahan-kosong", AnyView(ZStack { AppTheme.bg.ignoresSafeArea(); HoldIntroCard(onAdd: {}).padding(20) }), nil),
            ("smart-budget", AnyView(NavigationStack { SmartBudgetSettingsSheet() }), 1900),
            ("cocokkan-saldo", AnyView(MatchBalanceSheet(card: cards[0])), nil),
            ("minat", AnyView(NavigationStack { DiPoInterestsView() }), 1700),
        ]
        for (plan, scheme) in [(PremiumPlan.free, ColorScheme.light), (.royal, .light), (.royal, .dark)] {
            PremiumManager.shared.plan = plan
            // Royal counts only once signed in (PremiumManager.canAccess).
            UserSession.shared.userID = plan == .royal ? "review-screenshots" : nil
            let tag = "\(plan == .royal ? "royal" : "free")-\(scheme == .dark ? "dark" : "light")"
            for (name, view, height) in screens {
                try shoot(view, "emas-\(name)-\(tag)", scheme, container, height: height)
            }
        }
    }

    /// The screens Fahmi sent on 2027-01-01 where Royal still showed green
    /// for what to press: Utang & Piutang (both tabs, the credit card with
    /// "Lihat semua"), and search with its "Semua" pill and its sort button.
    /// Made-up figures only.
    func testRoyalEmasSisa() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian

        let container = try Self.demoAccount()
        let context = container.mainContext
        var cards = try context.fetch(FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)]))
        func tx(_ name: String, _ amount: Double, daysAgo: Double, _ cat: TxCategory,
                _ sub: TxSubtype = .normal) -> TxRecord {
            TxRecord(name: name, date: Date().addingTimeInterval(-daysAgo * 86_400), amount: amount,
                     type: "tx.type.purchase", icon: "QR", iconBgHex: cat.iconBg, category: cat,
                     currency: "IDR", subtype: sub)
        }
        let credit = BankCard(holderName: "Kartu Kredit Contoh", cardNumber: "0123456789017788", balance: 0,
                              expireDate: "05/30", gradientStart: "#3B2F6B", gradientEnd: "#5B4BA0",
                              sortOrder: 2, currency: "IDR")
        credit.isCreditCard = true
        credit.creditLimit = 15_000_000
        context.insert(credit)
        for t in [tx("Toko Elektronik", -3_250_000, daysAgo: 3, .shopping),
                  tx("Tiket kereta", -1_125_000, daysAgo: 6, .travel),
                  tx("Belanja bulanan", -875_000, daysAgo: 9, .food),
                  tx("Pembayaran kartu", 1_000_000, daysAgo: 12, .other, .transfer)] {
            credit.transactions.append(t)
        }
        for t in [tx("QRIS", -23_500, daysAgo: 0.1, .other), tx("QRIS", -7_250, daysAgo: 0.3, .other),
                  tx("Warung makan", -31_000, daysAgo: 1, .food), tx("QRIS", -41_000, daysAgo: 2, .other)] {
            cards[0].transactions.append(t)
        }
        let lent = Receivable(personName: "Sari", amount: 3_000_000, currency: "IDR")
        let done = Receivable(personName: "Budi", amount: 750_000, currency: "IDR")
        done.isSettled = true
        context.insert(lent)
        context.insert(done)
        let back = tx("Sari bayar", 1_350_000, daysAgo: 4, .incomeOther)
        back.linkedReceivableID = lent.id.uuidString
        cards[0].transactions.append(back)
        try context.save()
        cards = try context.fetch(FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)]))
        let vm = AppViewModel()
        vm.cards = cards

        let screens: [(String, AnyView, CGFloat?)] = [
            ("utang-kartu", AnyView(NavigationStack { DebtView() }), 1900),
            ("piutang-daftar", AnyView(NavigationStack { ReceivablesView() }), nil),
            ("cari", AnyView(SearchView(vm: vm)), nil),
        ]
        for (plan, scheme) in [(PremiumPlan.free, ColorScheme.light), (.royal, .light), (.royal, .dark)] {
            PremiumManager.shared.plan = plan
            UserSession.shared.userID = plan == .royal ? "review-screenshots" : nil
            let tag = "\(plan == .royal ? "royal" : "free")-\(scheme == .dark ? "dark" : "light")"
            for (name, view, height) in screens {
                try shoot(view, "sisa-\(name)-\(tag)", scheme, container, height: height)
            }
        }
    }

    /// The flame's sheet presented as Home presents it, without missions.
    private static func todaySheet(_ days: HomeDays, _ tint: BrandTint) -> some View {
        AppTheme.bg.ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                TodaySheet(days: days, missions: [], onOpen: { _ in })
                    .environment(\.brandTint, tint)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(AppTheme.bg)
            }
    }

    /// "Pilih Tanggal" presented as the form presents it.
    private static func dateSheet(_ tint: BrandTint) -> some View {
        AppTheme.bg.ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                TxDateSheet(date: .constant(Date()), tint: tint)
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
                    .presentationBackground(AppTheme.cardDark)
            }
    }

    /// The toast after a save, with a made-up figure, as the app's overlay
    /// draws it. It goes by itself after 2.4 s, so it is raised a second into
    /// the 3 s the picture waits, and is still up when it is taken.
    private static func success() -> some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            ActionFeedbackOverlay()
        }
        .task {
            try? await Task.sleep(for: .seconds(1))
            ActionFeedbackCenter.shared.transactionSaved(
                amount: -45_000, currency: "IDR", category: .food, cardLabel: "BRI ·· 3345")
        }
    }

    /// The lock, the app-switcher cover and the maintenance page over an open
    /// sheet (Catat Transaksi, demo account), as the app switcher and whoever
    /// holds the phone see the screen. "sebelum" draws the old arrangement, each an
    /// overlay on the screen under the sheet; "sesudah" the window of their
    /// own above it (DiPo/CoverWindow.swift).
    func testKunciMenutupSheet() throws {
        let savedPlan = PremiumManager.shared.plan
        let savedUser = UserSession.shared.userID
        let savedLanguage = LanguageManager.shared.current
        defer {
            PremiumManager.shared.plan = savedPlan
            UserSession.shared.userID = savedUser
            LanguageManager.shared.current = savedLanguage
        }
        CurrencyManager.shared.preferredCurrency = "IDR"
        LanguageManager.shared.current = .indonesian
        PremiumManager.shared.plan = .free
        UserSession.shared.userID = nil

        let container = try Self.demoAccount()
        let vm = AppViewModel()
        vm.cards = try container.mainContext.fetch(
            FetchDescriptor<BankCard>(sortBy: [SortDescriptor(\.sortOrder)]))

        for scheme in [ColorScheme.light, .dark] {
            let mode = scheme == .dark ? "dark" : "light"
            for cover in [Cover.lock, .privacy, .maintenance] {
                let name = switch cover {
                case .lock: "kunci"
                case .maintenance: "pemeliharaan"
                default: "penutup"
                }
                try shootOverSheet(vm, cover, inWindow: false, "\(name)-sebelum-\(mode)", scheme, container)
                try shootOverSheet(vm, cover, inWindow: true, "\(name)-sesudah-\(mode)", scheme, container)
            }
        }
    }

    /// Catat Transaksi open as a sheet, with the lock, the cover or the
    /// maintenance page either under it as an overlay (the old way) or in
    /// CoverWindow above it.
    /// Every window is drawn, bottom to top.
    private func shootOverSheet(_ vm: AppViewModel, _ cover: Cover, inWindow: Bool, _ name: String,
                                _ scheme: ColorScheme, _ container: ModelContainer) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let size = scene.screen.bounds.size
        let auth = AuthViewModel()
        auth.authState = cover == .lock ? .biometric : .authenticated
        let overlay = inWindow ? nil : cover
        let screen = AppTheme.bg.ignoresSafeArea()
            .overlay {
                switch overlay {
                case .lock?: BiometricGateView(authVM: auth)
                case .privacy?: PrivacyCover()
                case .maintenance?: MaintenanceView(title: "", message: "")
                default: EmptyView()
                }
            }
            .sheet(isPresented: .constant(true)) { AddTransactionSheet(vm: vm) }
        let host = UIHostingController(rootView: screen
            .modelContainer(container)
            .preferredColorScheme(scheme)
            .environment(\.locale, Locale(identifier: "id_ID")))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        let covers = CoverWindow(scene: scene)
        defer {
            covers.window?.isHidden = true
            host.dismiss(animated: false)
            window.isHidden = true
        }
        RunLoop.main.run(until: Date().addingTimeInterval(3))
        if inWindow {
            // Locked in the app, the app leaving the foreground, or the admin
            // closing the app while it's in use.
            covers.update(authVM: auth, sceneActive: cover != .privacy,
                          maintenance: cover == .maintenance ? MaintenanceNotice() : nil)
            covers.window?.overrideUserInterfaceStyle = window.overrideUserInterfaceStyle
            RunLoop.main.run(until: Date().addingTimeInterval(2))
            XCTAssertEqual(covers.model.cover, cover)
        }
        window.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let bounds = CGRect(origin: .zero, size: size)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: bounds, afterScreenUpdates: true)
            if let top = covers.window, !top.isHidden {
                top.drawHierarchy(in: bounds, afterScreenUpdates: true)
            }
        }
        let url = outDir.appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: url)
        print("[screenshots] wrote \(url.lastPathComponent) \(Int(size.width))x\(Int(size.height))")
    }

    // MARK: Drawing

    /// The view full screen in the app's own window scene (so the safe areas
    /// are a real iPhone's), after its appear work and any sheet have settled.
    /// The window is drawn, not the view, so a presented sheet is in the
    /// picture.
    /// `height` makes the window taller than the screen, to show a whole form
    /// at once.
    private func shoot<V: View>(_ view: V, _ name: String, _ scheme: ColorScheme,
                                _ container: ModelContainer, height: CGFloat? = nil) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        var size = scene.screen.bounds.size
        if let height { size.height = height }
        let host = UIHostingController(rootView: view
            .modelContainer(container)
            .preferredColorScheme(scheme)
            .environment(\.locale, Locale(identifier: "id_ID")))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
        }

        RunLoop.main.run(until: Date().addingTimeInterval(3))
        window.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        let url = outDir.appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: url)
        print("[screenshots] wrote \(url.lastPathComponent) \(Int(size.width))x\(Int(size.height))")
    }

    // MARK: The demo account

    /// Two bank accounts and nothing else: enough for the card faces to swipe.
    private static func demoAccount() throws -> ModelContainer {
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema,
                                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = container.mainContext
        let bri = BankCard(holderName: "BRI", cardNumber: "0123456789013345", balance: 2_870_000,
                           expireDate: "11/29", gradientStart: "#0A3D91", gradientEnd: "#1565C0",
                           sortOrder: 0, currency: "IDR")
        let bca = BankCard(holderName: "BCA", cardNumber: "0123456789011234", balance: 1_380_000,
                           expireDate: "08/28", gradientStart: "#0B4F9C", gradientEnd: "#2A7FD4",
                           sortOrder: 1, currency: "IDR")
        context.insert(bri)
        context.insert(bca)
        MainCard.set(bri)
        try context.save()
        return container
    }
}
