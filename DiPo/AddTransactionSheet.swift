import SwiftUI
import SwiftData

// Moved out of UtilityViews.swift, unchanged.

// MARK: - Add Transaction Sheet (updated with IDR/USD)

struct AddTransactionSheet: View {
    let vm: AppViewModel
    var preselectedCategory: TxCategory? = nil
    /// Pre-select a specific card (e.g. "Log a purchase" from a credit card).
    var preselectedCardID: UUID? = nil
    /// Lock the card to `preselectedCardID` so it can't be swiped away. Set by the
    /// credit-card "Log a purchase" entry: that flow exists to record a spend on
    /// THAT card, so letting the user swipe to another card silently logs the
    /// purchase somewhere else. Off for the generic add-transaction entry, where
    /// preselect is only a starting point the user is free to change.
    var lockToPreselectedCard: Bool = false
    /// A name to open with, for a caller that already knows it. It goes
    /// through the name field's own detection, as if typed. The review
    /// screenshots use it to show a detected category.
    var initialName: String? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var activeDebts: [DebtRecord]
    @Query(sort: \SalarySchedule.createdAt) private var salarySchedules: [SalarySchedule]
    @Query private var cardBudgetConfigs: [CardBudgetConfig]
    /// Whole history, used to learn how THIS user categorises merchants.
    @Query private var allTransactions: [TxRecord]
    @Query private var allInstallments: [CardInstallment]
    @Query private var recurringPlans: [RecurringExpense]
    /// What the user marked as on purpose this period, which turns the
    /// over-limit warning from an alarm into a note.
    @Query private var cycleIntents: [CycleIntent]

    @State private var txType: AddTxType = .expense
    @State private var name: String = ""
    /// The words of the user's past names, read once when the sheet opens:
    /// what a slip in the name field is checked against first.
    @State private var nameVocabulary: [String: FuzzyName.Known] = [:]
    @State private var amountText: String = ""
    @State private var currency: String = CurrencyManager.shared.preferredCurrency
    @State private var selectedCategory: TxCategory = .shopping
    @State private var selectedDate: Date = .now
    @State private var selectedCardIndex: Int = 0
    @State private var selectedDebtID: UUID? = nil
    @State private var notes: String = ""
    @State private var showError = false
    @State private var saveInPreferred = false
    @State private var showBudgetAlert = false
    @State private var pendingBudgetAlert: BudgetAlert? = nil
    /// The group is over on purpose this period: same figures, calm tone.
    @State private var budgetAlertPlanned = false
    @State private var showCreditLimitAlert = false
    @State private var creditOverConfirmed = false
    // The plain "record this?" confirm, shown on the path with no budget or
    // credit warning (those sheets already confirm). ADR for the write-confirm
    // feature: Fahmi asked for it in chat, 2026-12-10.
    @State private var showSaveConfirm = false
    @State private var showConversionPaywall = false
    /// The searchable category picker (ChatGPT's final design, handoff §1.2).
    @State private var showCategorySheet = false
    /// The card and date pickers behind the Kartu and Tanggal rows.
    @State private var showDateSheet = false
    /// True once the user picks a category themselves (a tile or the search
    /// sheet). From then on a name edit no longer moves the choice: the
    /// detected one is offered under the tiles instead of taken silently.
    @State private var categoryPickedByHand = false
    /// Which text field has the keyboard; tapping a row anywhere focuses it.
    @FocusState private var focus: TxFocus?
    enum TxFocus: Hashable { case amount, name, notes }
    /// The mockup's 42pt figure, scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 42
    /// Guards the write so one Save cannot be committed twice, and drives the
    /// Save button's loading state (handoff §4).
    @State private var isSaving = false
    /// Non-nil once the write returned: presents the success modal built from
    /// the saved record (handoff §1.5, §4). Returning Home or adding another
    /// clears it.
    @State private var savedSummary: SavedTxSummary? = nil
    // Subtype is intentionally NOT a field on the create form — assigning
    // refund/transfer to a brand-new tx without a parent is rare and
    // confusing. Instead, the user creates a normal tx, then taps it in
    // the list to access "Mark as Refund/Transfer" actions where the
    // intent is clear (this existing tx came back / this is a movement).
    // See TransactionDetailSheet's subtypeActions section.
    /// Observe PremiumManager so the currency menu, scan-receipt entry, and
    /// effectiveCurrency/effectiveAmount logic re-render when the user
    /// upgrades/downgrades while this sheet is open. Without this, finishing
    /// a purchase in the paywall presented from inside the sheet leaves the
    /// menu stuck in its locked state — user has to dismiss and re-open.
    @State private var pm = PremiumManager.shared

    private var preferredCurrency: String { CurrencyManager.shared.preferredCurrency }

    /// The brand colour for the form's filled actions: green for Free, gold for
    /// Royal (ADR-034), the same `BrandTint` Home and the tab bar read (ADR-008).
    /// Read from `pm`, so an upgrade made from this sheet's paywall turns the
    /// buttons gold without reopening it.
    private var brand: BrandTint { BrandTint(isRoyal: pm.plan == .royal) }

    /// Mata uang dari kartu yang sedang dipilih — ini yang jadi acuan konversi,
    /// bukan preferredCurrency global. Bug lama pakai preferredCurrency sehingga
    /// konversi salah ketika kartu punya currency berbeda dari setting user.
    private var selectedCardCurrency: String {
        guard !vm.cards.isEmpty else { return preferredCurrency }
        let card = vm.cards[min(selectedCardIndex, vm.cards.count - 1)]
        return card.currency.isEmpty ? preferredCurrency : card.currency
    }

    /// Bug 2 fix: bandingkan dengan kartu yang dipilih, bukan preferredCurrency.
    /// Sebelumnya: currency != preferredCurrency
    /// Sesudah:    currency != selectedCardCurrency
    /// Efek: panel "Konversi Cerdas" muncul kapanpun mata uang transaksi ≠ kartu.
    private var isForeignCurrency: Bool { currency != selectedCardCurrency }

    /// Bug 1+2 fix: konversi ke mata uang kartu, bukan preferredCurrency.
    private var convertedAmount: Double {
        CurrencyManager.shared.convert(amount, from: currency, to: selectedCardCurrency)
    }

    /// Bug 1 fix: ketika mata uang transaksi berbeda dari kartu, SELALU konversi.
    /// saveInPreferred dipakai hanya ketika currencies sama (sebagai opsional).
    ///
    /// Premium gate (defense-in-depth): if the user lacks Smart Conversion
    /// access, we never trigger the converter at the save layer — even if
    /// `currency` drifted away from `selectedCardCurrency` during a race
    /// between init and onAppear, or via some future code path. The menu
    /// itself is also gated (it shows the paywall instead), so in practice
    /// these branches never differ. This guard is the last line of defense.
    private var effectiveCurrency: String {
        if !PremiumManager.shared.canAccess(.smartConversion) {
            return selectedCardCurrency
        }
        return isForeignCurrency ? selectedCardCurrency : (saveInPreferred ? selectedCardCurrency : currency)
    }
    private var effectiveAmount: Double {
        if !PremiumManager.shared.canAccess(.smartConversion) {
            // Free users have currency forced to card currency above; the
            // typed amount is therefore already in the right unit and needs
            // no conversion.
            return amount
        }
        return isForeignCurrency ? convertedAmount : (saveInPreferred ? convertedAmount : amount)
    }

    /// Bug 3 fix: jumlahkan semua transaksi dengan konversi mata uang yang benar.
    /// Sebelumnya: card.transactions.reduce(0) { $0 + $1.amount } — tidak konversi!
    ///   Kartu IDR dengan tx +5.000.000 IDR dan +1.000 USD → salah jadi 5.001.000.
    /// Sesudah: tiap tx dikonversi ke mata uang kartu sebelum dijumlahkan,
    ///   sama persis dengan liveTransactionBalance() di BankCardHelpers.
    /// A credit card cannot receive income. Money arriving on one is a bill
    /// payment or a refund, which have their own flows — and logging it as
    /// Income here would count toward reported income (StatisticsView sums
    /// `amount > 0`), inflating what the user appears to earn.
    private var selectedIsCredit: Bool { selectedCardOrNil?.isCreditCard == true }

    private var selectedCardOrNil: BankCard? {
        guard !vm.cards.isEmpty else { return nil }
        return vm.cards[min(selectedCardIndex, vm.cards.count - 1)]
    }

    private var selectedCardBalance: Double {
        guard !vm.cards.isEmpty else { return 0 }
        let card = vm.cards[min(selectedCardIndex, vm.cards.count - 1)]
        let cardCur = card.currency.isEmpty ? preferredCurrency : card.currency
        let txBalance = card.transactions.reduce(0.0) { sum, tx in
            sum + CurrencyManager.shared.convert(tx.amount, from: tx.currency, to: cardCur)
        }
        return card.balance + txBalance
    }

    /// Bug 3 fix: bandingkan dalam mata uang kartu secara konsisten.
    /// Sebelumnya: selectedCardBalance (salah) - effectiveAmount (kadang IDR, kadang USD)
    /// Sesudah:    selalu konversi ke selectedCardCurrency sebelum dibandingkan.
    private var wouldGoNegative: Bool {
        guard txType == .expense, amount > 0 else { return false }
        // A credit card holds no cash, so `balance` is meaningless for it —
        // spending room is limit minus what is owed. Blocking here compared
        // the purchase against a leftover cash figure and refused perfectly
        // affordable purchases on a card with millions of rupiah of credit
        // still free. The real ceiling is enforced in `saveTransaction()`,
        // which warns and still lets the user proceed the way an issuer does.
        if let card = selectedCardOrNil, card.isCreditCard { return false }
        let amountInCardCurrency: Double
        if saveInPreferred {
            // sudah dikonversi ke selectedCardCurrency
            amountInCardCurrency = convertedAmount
        } else {
            // konversi amount ke selectedCardCurrency untuk perbandingan
            amountInCardCurrency = CurrencyManager.shared.convert(
                amount, from: currency, to: selectedCardCurrency
            )
        }
        return selectedCardBalance - amountInCardCurrency < 0
    }
    private var availableCategories: [TxCategory] {
        switch txType {
        // `.debtPayment` belongs here. Without it, someone paying off a credit
        // card by hand had no honest option and reached for "Other" — which is
        // how a Rp 1.000.000 debt repayment ended up inside this user's daily
        // spending pattern, month after month. The two menu flows (Debt Tracker
        // and the CC bill screen) always categorised it correctly; the manual
        // path was the one with no right answer.
        case .expense: return [.shopping, .food, .travel, .bills, .transport,
                               .health, .commitment, .investment, .debtPayment, .other]
        case .income:  return [.salary, .freelance, .business, .investment, .bonus, .gift, .incomeOther]
        }
    }

    enum AddTxType: String, CaseIterable {
        case expense
        case income
        
        var title: String {
                switch self {
                case .expense: return loc("tx.expense")
                case .income:  return loc("tx.income")
                }
            }

        /// Up for money going out, down for money coming in: the arrows
        /// TransactionDetailSheet and Home already use.
        var icon: String { self == .expense ? "arrow.up.circle.fill" : "arrow.down.circle.fill" }
    }

    var amount: Double { NumberInput.amount(amountText) }
    var isValid: Bool  { !name.trimmingCharacters(in: .whitespaces).isEmpty && amount > 0 }

    var convertedPreview: String {
        guard amount > 0, currency != CurrencyManager.shared.preferredCurrency else { return "" }
        let pref = CurrencyManager.shared.preferredCurrency
        let conv = CurrencyManager.shared.convert(amount, from: currency, to: pref)
        return String(format: loc("tx.converted_in"),
                      CurrencyManager.shared.formatted(conv, currency: pref), pref)
    }

    // MARK: - Form sections
    //
    // `body` used to be one ~560-line expression, and Swift's type checker had
    // started refusing it outright ("unable to type-check this expression in
    // reasonable time") whenever anything else was added. Naming each section
    // fixes that, and it means the order of the form — what the user meets
    // first, second, third — is readable in ten lines instead of six hundred.

    // The + sheet no longer carries add-on shortcuts (Scan, e-money, Wallet,
    // Debts, Recap, Search). ChatGPT's final "Catat Transaksi" design strips
    // the screen down to the transaction form alone (handoff 2026-12-10 §3).
    // Those features keep their own entry points — Debts on the Plan tab, Recap
    // from Statistics, Search on Home, e-money on a wallet card — and Wallet now
    // sits in Profile. Scan stays reachable by Back Tap, the share extension and
    // Siri. See PlusShortcuts.swift removal in this change.

    /// Expense or income as ChatGPT's mockup draws the switch: a quiet track,
    /// the chosen side lifted onto the card surface in ink, an arrow in a
    /// circle before each word — up for money going out, down for money coming
    /// in, as the edit form and Home draw them (PR #282 review). Neither side is
    /// coloured — the word says which kind it is.
    private var typeSection: some View {
        HStack(spacing: 0) {
            ForEach(AddTxType.allCases, id: \.self) { type in
                let blocked = (type == .income && selectedIsCredit)
                let on = txType == type
                Button {
                    HapticManager.shared.select()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { txType = type }
                    if !availableCategories.contains(selectedCategory) {
                        selectedCategory = type == .expense ? .shopping : .salary
                        // A pick made for the other kind says nothing about
                        // this one, so detection may choose again.
                        categoryPickedByHand = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: type.icon)
                            .font(.system(.subheadline, weight: .semibold))
                        Text(type.title)
                            .font(.system(.subheadline, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? brand.onMark
                                     : AppTheme.textSecondary.opacity(blocked ? 0.35 : 1))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    // The chosen kind wears the brand: green for Free, gold
                    // for Royal; the other stays neutral (Fahmi, relayed on
                    // PR #284, 2026-12-13). Royal's gold is the tab bar
                    // +'s metal, not the flat mark, which read muddy beside
                    // it (Fahmi on build 216, 2026-12-14). No glow: a
                    // selection, not an action (ADR-035).
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 11)
                                .fill(brand.actionFill)
                                .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(blocked)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(AppTheme.cardMid, in: RoundedRectangle(cornerRadius: 14))
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: txType)
    }

    /// The amount is the reason this screen exists: centred, the largest type
    /// on it, under a small "Nominal" — the mockup's "Rp 45.000", rupiah
    /// grouped as it is typed. The currency still opens the list for Royal and
    /// the paywall for Free, as the old pill did.
    private var amountSection: some View {
        VStack(spacing: 6) {
            Text(loc("tx.amount_label"))
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                currencyPrefix
                TextField("0", text: amountField)
                    .font(.system(size: amountFontSize, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .keyboardType(AmountGrouping.groups(currency) ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.center)
                    .focused($focus, equals: .amount)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(loc("tx.amount_label"))
            }
            .frame(maxWidth: .infinity)

            // One quiet line under the figure, only when it says something: a
            // cross-currency result, or — for a currency the field can't group
            // as it is typed — the figure echoed back formatted, so a
            // digit-count slip is caught before it is saved.
            if !convertedPreview.isEmpty {
                Text(convertedPreview)
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            } else if !AmountGrouping.groups(currency),
                      let p = AmountInputHelper.preview(amountText, currency: currency) {
                Text(p)
                    .font(.system(.caption, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focus = .amount }
        .overlay(alignment: .bottom) { ListDivider(flush: true) }
    }

    /// The field shows rupiah grouped and holds it bare, so everything that
    /// reads `amountText` — validation, the save — sees plain digits.
    private var amountField: Binding<String> {
        Binding(get: { AmountGrouping.display(amountText, currency: currency) },
                set: { amountText = AmountGrouping.raw($0, currency: currency) })
    }

    /// Shrinks the figure as it grows, so a long one stays on the screen.
    private var amountFontSize: CGFloat {
        let length = AmountGrouping.display(amountText, currency: currency).count
        return length > 13 ? amountSize * 0.62 : length > 9 ? amountSize * 0.8 : amountSize
    }

    @ViewBuilder
    private var currencyPrefix: some View {
        if PremiumManager.shared.canAccess(.smartConversion) {
            Menu {
                ForEach(CurrencyManager.pickerCurrencies(keeping: currency), id: \.code) { c in
                    Button {
                        HapticManager.shared.tap()
                        currency = c.code
                    } label: {
                        Label("\(c.flag) \(c.code) — \(c.name)",
                              systemImage: currency == c.code ? "checkmark" : "")
                    }
                }
            } label: {
                currencyPrefixLabel(locked: false)
            }
        } else {
            Button { HapticManager.shared.tap(); showConversionPaywall = true } label: {
                currencyPrefixLabel(locked: true)
            }
            .buttonStyle(.plain)
        }
    }

    /// "Rp" as large as the figure after it, as the mockup draws "Rp 45.000".
    private func currencyPrefixLabel(locked: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(CurrencyManager.symbol(for: currency))
                .font(.system(size: amountFontSize, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
            // Royal changes the currency here; Free sees the padlock of the
            // feature it would unlock.
            Image(systemName: locked ? "lock.fill" : "chevron.down")
                .font(.system(.caption2, weight: .bold))
                .foregroundStyle(locked ? PremiumPlan.royal.color : AppTheme.textSecondary)
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityLabel(currency)
    }

    private var conversionPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("tx.smart_convert"))
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(String(format: loc("tx.save_in_currency"), selectedCardCurrency))
                        .font(.system(.caption2))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                // Locked ON: a transaction in a currency the card does not hold
                // MUST be converted, or the balance stops meaning anything.
                Text(loc("tx.required"))
                    .font(.system(.caption2, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }

            if saveInPreferred {
                Divider().background(AppTheme.cardMid)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("tx.you_entered"))
                            .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                        Text(CurrencyManager.shared.formatted(amount, currency: currency))
                            .font(.system(.subheadline, weight: .semibold)).foregroundStyle(AppTheme.textSecondary)
                    }
                    Image(systemName: "arrow.right")
                        .font(.system(.caption)).foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("tx.saved_as"))
                            .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                        // Ink: green says money coming in, and this may be going out.
                        Text(CurrencyManager.shared.formatted(convertedAmount, currency: selectedCardCurrency))
                            .font(.system(.subheadline, weight: .bold)).foregroundStyle(AppTheme.textPrimary)
                    }
                    Spacer()
                }
                Text(CurrencyManager.shared.rateLabel)
                    .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: saveInPreferred)
    }

    /// The fields in the order the mockup lists them — Nama, Kategori, Kartu,
    /// Tanggal, Catatan. Name, date and notes are rows; category and card are
    /// shown as themselves, the tiles and card faces DiPo already draws, so
    /// they are chosen by sight rather than behind a row (PR #282 review).
    private var fieldsSection: some View {
        VStack(spacing: 0) {
            nameRow
            ListDivider(flush: true)
            nameHints
            categorySection
            cardSection
            TxPickerRow(label: loc("common.date"), value: TxDateText.row(selectedDate)) {
                showDateSheet = true
            }
            ListDivider(flush: true)
            notesRow
            ListDivider(flush: true)
        }
        .padding(.top, 14)
        .onAppear { nameVocabulary = FuzzyName.vocabulary(of: allTransactions.map(\.name)) }
    }

    private var nameRow: some View {
        TxFieldRow(loc("tx.name_label")) {
            TextField(selectedCategory == .debtPayment ? loc("tx.debt_placeholder")
                                                       : loc("tx.name_row_placeholder"),
                      text: $name)
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.trailing)
                // Takes the row past the label, not half of it beside a spacer.
                .layoutPriority(1)
                .focused($focus, equals: .name)
                .submitLabel(.done)
                .accessibilityLabel(loc("tx.name_label"))
        }
        .onTapGesture { focus = .name }
        .onChange(of: name) { _, newName in
            // The user's own history first, the shipped keyword map
            // second — what this person actually does beats a guess.
            // A category the user chose themselves stays chosen.
            if txType == .expense, !categoryPickedByHand,
               let suggested = CategorySuggestionHint.autoPick(
                    for: newName, transactions: allTransactions,
                    categories: availableCategories) {
                // Without animation: this follows the typing keystroke by
                // keystroke, and a spring on every guess set the tiles and the
                // hint moving under the words the user was still writing.
                selectedCategory = suggested
            }
        }
    }

    /// Under the name, only when there is something to offer: a slip of a
    /// name the user or DiPo knows ("indimaret"). Taking the fix runs the
    /// name's onChange, so the category follows it.
    @ViewBuilder
    private var nameHints: some View {
        if let fix = FuzzyName.corrected(name, history: nameVocabulary) {
            NameFixHint(suggestion: fix) { name = fix }
                .padding(.vertical, 10)
        }
    }

    /// A field shown as itself under its name: the tiles, the card faces.
    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(AppTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    /// What the name points to, for an expense: the tile DiPo marks.
    private var recommendedCategory: TxCategory? {
        guard txType == .expense else { return nil }
        return CategorySuggestionHint.autoPick(for: name, transactions: allTransactions,
                                               categories: availableCategories)
    }

    /// A choice the user makes, as opposed to one detection makes for them.
    private var categoryByHand: Binding<TxCategory> {
        Binding(get: { selectedCategory },
                set: { selectedCategory = $0; categoryPickedByHand = true })
    }

    /// Kategori as the tiles DiPo draws everywhere a category is picked — the
    /// category's icon in its own colour, its name, a ring and a tick when
    /// chosen — swiped sideways, with the search behind the magnifier for the
    /// one not in view. The tile detected from the name carries a sparkle, and
    /// the line under the row says why, or offers it once the user has picked
    /// another.
    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                sectionLabel(loc("common.category"))
                Button {
                    HapticManager.shared.tap()
                    showCategorySheet = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("tx.category_search"))
            }
            // Edge to edge, so the next tile shows at the screen's edge and
            // says the row moves; the first tile still lines up with the rows.
            CategoryTilePicker(categories: availableCategories, selection: categoryByHand,
                               inset: 20, recommended: recommendedCategory,
                               recommendTint: brand.ink)
                .padding(.horizontal, -20)
            if txType == .expense {
                CategorySuggestionHint(name: name, transactions: allTransactions,
                                       categories: availableCategories,
                                       selection: $selectedCategory,
                                       showsWhenApplied: !categoryPickedByHand,
                                       tint: brand.ink)
                    .padding(.top, 4)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) { ListDivider(flush: true) }
    }

    /// Kartu as the card faces themselves — each card's own colours, name,
    /// last digits and balance — swiped as on Home. Always shown when there is
    /// a card, even just one: "which account does this land on" is worth
    /// answering before saving. A card fixed by the caller (a purchase on that
    /// credit card) shows alone, with a padlock line saying why.
    @ViewBuilder
    private var cardSection: some View {
        if !vm.cards.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel(loc("debt.card"))
                // For a credit card the face states the room left on the
                // limit, not what is owed — at the moment of spending, that is
                // the number that matters.
                CardSwipePicker(cards: vm.cards, selectedIndex: $selectedCardIndex,
                                locked: lockToPreselectedCard, inset: 20) { card in
                    card.isCreditCard
                        ? (loc("cc.available"),
                           CurrencyManager.shared.formatted(card.availableCredit(allInstallments),
                                                            currency: card.resolvedCurrency))
                        : (loc("home.balance_total"), card.formattedBalance)
                }
                .padding(.horizontal, -20)
                if lockToPreselectedCard {
                    Label(loc("tx.card_locked_cc"), systemImage: "lock.fill")
                        .font(.system(.caption2))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 16)
            .overlay(alignment: .bottom) { ListDivider(flush: true) }
        }
    }

    private var notesRow: some View {
        TxFieldRow(loc("tx.notes")) {
            TextField(loc("tx.optional_value"), text: $notes)
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.trailing)
                // Takes the row past the label, not half of it beside a spacer.
                .layoutPriority(1)
                .focused($focus, equals: .notes)
                .submitLabel(.done)
                .accessibilityLabel(loc("tx.notes"))
        }
        .onTapGesture { focus = .notes }
    }

    @ViewBuilder
    private var warningSection: some View {
        let negative = wouldGoNegative && !vm.cards.isEmpty && txType == .expense
        // Guarded as a whole, so nothing adds space when there is nothing to say.
        if selectedIsCredit || vm.cards.isEmpty || negative || showError {
        VStack(spacing: 10) {
            // A disabled control with no explanation reads as a bug. Name the
            // reason, and point at the flow that does handle money arriving on
            // a credit card.
            if selectedIsCredit {
                InlineBanner(tone: .info, message: loc("tx.credit_no_income"))
            }
            if vm.cards.isEmpty {
                InlineBanner(tone: .warning, message: loc("common.add_card_tx"))
            }
            if negative {
                let msg = loc("tx.insufficient") + "\n"
                    + String(format: loc("tx.available_balance"),
                             CurrencyManager.shared.formatted(Swift.abs(selectedCardBalance),
                                                              currency: selectedCardCurrency))
                InlineBanner(tone: .error, message: msg)
            }
            if showError {
                InlineBanner(tone: .error, message: loc("tx.valid_error"))
            }
        }
        .padding(.top, 16)
        }
    }

    /// One action, "Simpan", held at the bottom of the screen above the
    /// keyboard as the mockup draws it. No Cancel beside it: the bar at the
    /// top has one, and a second exit a thumb's width from Save is a mis-tap
    /// waiting to throw away a filled-in form.
    private var submitSection: some View {
        Button { saveTransaction() } label: {
            // Computed once for both fill and label, so a disabled button is
            // never light text on a light fill.
            let canSubmit = isValid && !(wouldGoNegative && txType == .expense)
            Group {
                if isSaving {
                    // Loading while the write runs (handoff §4); the flag also
                    // stops a second tap committing the same entry twice.
                    ProgressView()
                        .tint(brand.onMark)
                } else {
                    Text(loc("common.save"))
                        .font(.system(.callout, weight: .bold))
                        .foregroundStyle(canSubmit ? brand.onMark : AppTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            // The brand colour for either kind — green for Free, gold metal
            // for Royal (ADR-034, ADR-035) — never red, which is kept for
            // deleting. The switch above says which kind it is.
            .brandAction(brand, in: RoundedRectangle(cornerRadius: 15), enabled: canSubmit)
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isValid || vm.cards.isEmpty || (wouldGoNegative && txType == .expense) || isSaving)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(AppTheme.bg)
    }

    var body: some View {
        // Touch pm.plan so SwiftUI's @Observable tracking registers this body
        // as a dependent of PremiumManager.shared. After a successful upgrade
        // the body re-evaluates and the locked currency-menu / scan-receipt
        // entry refresh without needing the user to re-open the sheet.
        let _ = pm.plan
        return NavigationStack {
            ZStack {
                AppTheme.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    // ChatGPT's mockup, top to bottom: the expense/income
                    // switch, the amount, the field rows. Save is held at the
                    // bottom by the inset below, not at the end of the scroll.
                    VStack(spacing: 0) {
                        typeSection
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                        amountSection
                        if amount > 0 && isForeignCurrency {
                            conversionPanel
                                .padding(.top, 14)
                        }
                        fieldsSection
                        warningSection

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, 20)
                    .containerRelativeFrame(.horizontal)
                    // No entrance animation. The sheet already carries the form
                    // up; fading and lifting the content inside it as well made
                    // every label drift into place a beat after the sheet had
                    // landed, which read as the screen glitching, not as polish.
                    // Content arriving is not a change the user caused, and
                    // AppMotion reserves motion for those.
                    // These two were previously attached to the card picker and
                    // so only ran when the user owned more than one card. The
                    // currency rule is not about how many cards exist.
                    .onChange(of: selectedCardIndex) { _, i in
                        guard i < vm.cards.count else { return }
                        let card = vm.cards[i]
                        currency = card.currency.isEmpty
                            ? CurrencyManager.shared.preferredCurrency
                            : card.currency
                        saveInPreferred = false   // a newly picked card matches its own currency
                        // Switching to a credit card while Income is selected
                        // would leave the form on a type its own picker now
                        // refuses to let you select.
                        if card.isCreditCard, txType == .income {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                txType = .expense
                            }
                            if !availableCategories.contains(selectedCategory) {
                                selectedCategory = .shopping
                            }
                        }
                    }
                    .onChange(of: currency) { _, newCur in
                        // Without this a USD amount could be saved onto an IDR
                        // card unconverted, and the balance stops adding up.
                        withAnimation(.spring(response: 0.3)) {
                            saveInPreferred = newCur != selectedCardCurrency
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) { submitSection }

                // The success modal sits over the form, not as a sheet: it only
                // appears after the write returns, and "Tambah Lagi" has to land
                // the user back on the still-open form.
                if let summary = savedSummary {
                    TransactionSuccessModal(
                        summary: summary,
                        tint: brand,
                        onBackHome: { backToHome() },
                        onAddAnother: { resetForAnother() })
                        .zIndex(10)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: savedSummary?.id)
            .navigationTitle(loc("tx.add_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("common.cancel")) { HapticManager.shared.tap(); dismiss() }
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .onAppear {
            CurrencyManager.shared.fetchRate()
            // Start on the card the user was viewing on home, or a specific
            // card if the caller asked for one (e.g. "Log a purchase" on a CC).
            if let id = preselectedCardID, let idx = vm.cards.firstIndex(where: { $0.id == id }) {
                selectedCardIndex = idx
            } else {
                selectedCardIndex = min(vm.selectedCardIndex, max(vm.cards.count - 1, 0))
            }
            // Init currency from that card
            if !vm.cards.isEmpty {
                let card = vm.cards[min(selectedCardIndex, vm.cards.count - 1)]
                let cardCur = card.currency.isEmpty ? CurrencyManager.shared.preferredCurrency : card.currency
                currency = cardCur
            }
            if let pre = preselectedCategory {
                selectedCategory = pre
                if pre == .debtPayment { txType = .expense }
            }
            if let initialName, name.isEmpty { name = initialName }
        }
        .sheet(isPresented: $showConversionPaywall) {
            PaywallView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        // The searchable category picker (handoff §1.2).
        .sheet(isPresented: $showCategorySheet) {
            CategoryPickerSheet(categories: availableCategories, selection: categoryByHand)
                .presentationDetents([.fraction(0.82), .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
                .presentationBackground(AppTheme.cardDark)
                .preferredColorScheme(appColorScheme())
        }
        // "Pilih Tanggal", the same bottom sheet as the category picker. Its
        // height is its content's: TxPickerSheet sets the detent.
        .sheet(isPresented: $showDateSheet) {
            TxDateSheet(date: $selectedDate, tint: brand)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
                .presentationBackground(AppTheme.cardDark)
                .preferredColorScheme(appColorScheme())
        }
        .confirmSheet(isPresented: $showBudgetAlert,
                      icon: budgetAlertPlanned ? "checkmark.seal.fill"
                          : pendingBudgetAlert?.isExceeded == true
                          ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.67percent",
                      tone: budgetAlertPlanned ? .info : .warning,
                      title: budgetAlertTitle,
                      message: budgetAlertMessage,
                      confirmLabel: loc(budgetAlertPlanned ? "common.save" : "tx.add_anyway")) { commitTransaction() }
        .confirmSheet(isPresented: $showCreditLimitAlert,
                      icon: "creditcard.trianglebadge.exclamationmark",
                      tone: .warning,
                      title: loc("cc.over_limit_title"),
                      message: creditOverMessage,
                      confirmLabel: loc("tx.add_anyway")) {
            creditOverConfirmed = true
            saveTransaction()
        }
        .confirmSheet(isPresented: $showSaveConfirm,
                      icon: "checkmark.circle.fill",
                      tone: .confirm,
                      title: loc("confirm.save_tx_title"),
                      message: loc("confirm.save_tx_msg"),
                      confirmLabel: loc("common.save")) { commitTransaction() }
        .trackScreen(.addTransaction)
    }

    private var budgetAlertTitle: String {
        let over = pendingBudgetAlert?.isExceeded == true
        if budgetAlertPlanned && over { return loc("tx.budget_planned_title") }
        return over ? loc("tx.budget_exceed") : loc("tx.approach_limit")
    }

    /// In the main card's currency, which the amounts are in, and saying
    /// what is left once this entry is saved rather than before it.
    private var budgetAlertMessage: String {
        guard let alert = pendingBudgetAlert else { return "" }
        let money = { (v: Double) in
            CurrencyManager.shared.formatted(v.rounded(), currency: alert.currency.isEmpty
                                             ? CurrencyManager.shared.preferredCurrency : alert.currency)
        }
        // With monthly expenses still to come in the figure, the sentence says
        // so: nothing the user typed would explain them.
        let bills = alert.scheduled >= 0.5
        if alert.isExceeded {
            // Marked as planned: the same figures, said without "Save it
            // anyway?" — there is nothing to talk the user out of.
            let key = budgetAlertPlanned
                ? (bills ? "tx.budget_over_planned_msg_bills" : "tx.budget_over_planned_msg")
                : (bills ? "tx.budget_over_msg_bills" : "tx.budget_over_msg")
            return bills
                ? String(format: loc(key), alert.group.label, money(alert.over), money(alert.limit), money(alert.scheduled))
                : String(format: loc(key), alert.group.label, money(alert.over), money(alert.limit))
        }
        let left = bills
            ? String(format: loc("tx.budget_approach_msg_bills"), alert.group.label, money(alert.leftAfter),
                     money(alert.limit), money(alert.scheduled))
            : String(format: loc("tx.budget_approach_msg"), alert.group.label, money(alert.leftAfter), money(alert.limit))
        return budgetAlertPlanned ? left + " " + loc("insight.planned_note") : left
    }

    private var creditOverMessage: String {
        guard vm.cards.indices.contains(selectedCardIndex) else { return "" }
        let card = vm.cards[selectedCardIndex]
        return String(format: loc("cc.over_limit_msg"),
                      CurrencyManager.shared.formatted(card.availableCredit(allInstallments),
                                                       currency: card.resolvedCurrency))
    }

    private func saveTransaction() {
        guard isValid else { HapticManager.shared.error(); withAnimation { showError = true }; return }
        guard !vm.cards.isEmpty else {
            HapticManager.shared.error(); withAnimation { showError = true }; return
        }

        // Credit-limit check — spending on a credit card that would blow past
        // its limit. Warns once; "Add anyway" proceeds (issuers do allow small
        // over-limit spend). Only for expenses on a credit card.
        if txType == .expense, vm.cards.indices.contains(selectedCardIndex) {
            let card = vm.cards[selectedCardIndex]
            if card.isCreditCard, card.creditLimit > 0, !creditOverConfirmed {
                let addInCardCur = CurrencyManager.shared.convert(abs(effectiveAmount), from: effectiveCurrency, to: card.resolvedCurrency)
                // `totalOwed` counts instalment principal; `owedBalance()` does
                // not, so this used to let a purchase through that the card had
                // no room for once running instalments were taken into account.
                if card.totalOwed(allInstallments) + addInCardCur > card.creditLimit {
                    showCreditLimitAlert = true
                    HapticManager.shared.warning()
                    return
                }
            }
        }

        // Smart budget check — only for expenses
        // The budget follows the main card, so only spending on it can push a
        // group past its limit. This used to sum every card against the main
        // card's pay, and the global split rather than the card's own.
        let budgetCard = MainCard.resolve(in: vm.cards)
        // A bill card's spending is the main card's money too, and a purchase
        // on a credit card counts in the budget where it is made.
        if txType == .expense, let main = budgetCard, let picked = selectedCardOrNil,
           picked.id == main.id || MainCard.isBillCard(picked) || picked.isCreditCard {
            // Pay-cycle scoped, the same window the Smart Budget screen uses — a
            // calendar month understates spend before payday, so the warning
            // wouldn't fire even when already over.
            let cycle: (start: Date, end: Date)? = MainCard.payDay(salarySchedules).map {
                StatPeriod.cycle(payDay: $0, salaryDates: StatPeriod.salaryDates(on: main))
            }
            let potTx: [TxRecord] = MainCard.budgetSpendingTransactions(in: vm.cards)
            let cal = Calendar.current
            let from: Date = cycle?.start ?? cal.safeDate(from: cal.dateComponents([.year, .month], from: Date()))
            let to: Date = cycle?.end ?? cal.safeDate(byAdding: .month, value: 1, to: from)
            // The income the Smart Budget screen sizes this budget from, plus
            // money in added to this period's budget, as that screen shows it.
            let income = MainCard.budgetIncome(schedules: salarySchedules, transactions: potTx,
                                               from: from, to: to, currency: main.resolvedCurrency).amount
            let extra: Double = ExtraFunds.total(in: potTx, from: from, to: to, currency: main.resolvedCurrency)
            let amountInMain = CurrencyManager.shared.convert(abs(effectiveAmount), from: effectiveCurrency,
                                                              to: main.resolvedCurrency)
            // Monthly expenses still to come are already out of what the group
            // has left on the Smart Budget screen, so they are here too — less
            // the one this entry may be, paid by hand ahead of its day.
            let scheduled: Double = SmartBudgetManager.shared.group(for: selectedCategory).map { grp in
                let due = ScheduledBills.bills(
                    ScheduledBills.upcoming(plans: recurringPlans, cards: vm.cards,
                                            cardIDs: MainCard.budgetSpendingCardIDs(in: vm.cards),
                                            periodStart: from, periodEnd: to, currency: main.resolvedCurrency),
                    in: grp)
                return ScheduledBills.removingEntry(from: due, amount: amountInMain, name: name,
                                                    category: selectedCategory, currency: main.resolvedCurrency)
                    .reduce(0.0) { $0 + $1.amount }
            } ?? 0
            if let alert = SmartBudgetManager.shared.wouldExceed(
                category: selectedCategory,
                amount: amountInMain,
                currency: main.resolvedCurrency,
                date: selectedDate,
                transactions: potTx,
                income: income + extra,
                periodStart: from, periodEnd: to,
                cardID: main.id.uuidString,
                configs: cardBudgetConfigs,
                scheduled: scheduled
            ) {
                pendingBudgetAlert = alert
                budgetAlertPlanned = CycleIntentSet.running(cycleIntents, periodStart: from)
                    .excusesOverLimit(alert.group)
                showBudgetAlert = true
                if budgetAlertPlanned { HapticManager.shared.tap() } else { HapticManager.shared.warning() }
                return
            }
        }

        // No budget or credit warning to confirm, so ask the plain "record
        // this?" — unless the user already confirmed the credit warning above,
        // in which case this re-entry goes straight through (one sheet, not two).
        if creditOverConfirmed {
            commitTransaction()
        } else {
            HapticManager.shared.tap()
            showSaveConfirm = true
        }
    }

    private func commitTransaction() {
        // One Save cannot commit twice (handoff §4): the flag is cleared only
        // once the write returns and the success modal is up.
        guard !isSaving else { return }
        isSaving = true
        let finalAmount = txType == .expense ? -abs(effectiveAmount) : abs(effectiveAmount)
        // Stable keys stored in DB — never loc() at creation time.
        // TransactionDetailSheet renders via tx.displayType which translates at display time.
        let txType_str  = selectedCategory == .debtPayment ? "tx.type.debt_payment"
                        : txType == .expense ? "tx.type.purchase" : "tx.type.income"

        let record = TxRecord(
            name: name.trimmingCharacters(in: .whitespaces),
            date: selectedDate, amount: finalAmount,
            type: txType_str,
            icon: String(name.prefix(2).uppercased()),
            iconBgHex: selectedCategory.iconBg,
            category: selectedCategory, currency: effectiveCurrency, notes: notes
            // subtype defaults to .normal at the model level — refund/transfer
            // are assigned later via TransactionDetailSheet's "Mark as ..."
            // actions, where the intent (this past tx came back / is a
            // transfer) makes sense in context.
        )
        vm.cards[selectedCardIndex].transactions.append(record)

        // Auto-reduce linked debt balance.
        // Convert the payment amount into the debt's currency before
        // subtracting. Without this, paying a USD-denominated debt with an
        // IDR card would subtract 750_000 (IDR) directly from a $1_000 USD
        // balance — wiping the debt incorrectly. We use effectiveAmount/
        // effectiveCurrency (i.e., what was actually written to the tx
        // record) so the deduction stays consistent with the saved tx.
        if selectedCategory == .debtPayment,
           let debtID = selectedDebtID,
           let debt = activeDebts.first(where: { $0.id == debtID }) {
            let paidInDebtCurrency = CurrencyManager.shared.convert(
                abs(effectiveAmount), from: effectiveCurrency, to: debt.currency
            )
            debt.currentBalance = max(debt.currentBalance - paidInDebtCurrency, 0)
            if debt.currentBalance == 0 {
                debt.isActive = false
                HapticManager.shared.rigidImpact()
            }
        }

        try? context.save()
        HapticManager.shared.success()

        // Confirm the RESULT, not just "saved": the real figure, category and
        // date, read back off the record that was written (handoff §1.5, §4).
        let saved = SavedTxSummary(
            typeLabel: txType.title,
            isExpense: txType == .expense,
            amount: abs(record.amount),
            currency: record.currency,
            category: record.category,
            date: record.date,
            cardLabel: vm.cards[selectedCardIndex].pickerLabel)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            savedSummary = saved
        }
        isSaving = false
    }

    /// "Kembali ke Beranda" (handoff §4): close the form and land on Home's
    /// first screen, whichever tab the + was pressed on. The credit-card flow
    /// in Debts hands this form its own view model, so there the sheet only
    /// closes, back onto the card it was opened from.
    private func backToHome() {
        dismiss()
        vm.homePath = []
        vm.activeTab = .home
    }

    /// "Tambah Lagi": drop the success modal and clear the entry fields, keeping
    /// the transaction type and chosen card so a run of similar entries is quick.
    private func resetForAnother() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            savedSummary = nil
        }
        amountText = ""
        name = ""
        notes = ""
        showError = false
        creditOverConfirmed = false
        selectedCategory = preselectedCategory ?? (txType == .expense ? .shopping : .salary)
        categoryPickedByHand = false
        focus = nil
    }
}
