import SwiftUI
import SwiftData

// MARK: - The e-money sheet
//
// Opened from the wallet ("Tap an e-money card") or from a saved e-money
// card ("Read card"). It starts a scan straight away and shows what came
// back:
//
// • a card the wallet doesn't have yet: its balance and history, and "Save
//   to Wallet", which makes it a wallet card opening at that balance;
// • a card the wallet has: the balance on the card against DiPo's, the
//   payments on the card DiPo has no record of, ticked when they add up to
//   the gap, logged in one tap; or "Just match the balance" when the card
//   keeps no history;
// • a card nobody recognised: what to try, and a report of what it answered.

struct EMoneySheet: View {
    /// The wallet card being read; nil when opened from the wallet itself.
    var target: BankCard? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \BankCard.sortOrder) private var cards: [BankCard]

    @State private var scanner = EMoneyScanner()
    @State private var phase: Phase = .idle
    @State private var readAt = Date.now
    /// The wallet card this read is about, once known.
    @State private var chosen: BankCard?
    /// The person said this is a card the wallet doesn't have.
    @State private var asNew = false
    @State private var picked: Set<Int> = []
    @State private var category: TxCategory = .transport
    @State private var copied = false
    @State private var startedOnce = false

    enum Phase {
        case idle, scanning
        case failed(String)
        case unrecognised(report: String)
        case read(EMoneyRead, tag: String)
    }

    private var currency: String { "IDR" }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .containerRelativeFrame(.horizontal)
            }
            .background(AppTheme.bg)
            .navigationTitle(loc("emoney.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.bg, for: .navigationBar)
            .doneToolbar { dismiss() }
            .safeAreaInset(edge: .bottom) { buttons }
        }
        .onAppear {
            guard !startedOnce else { return }
            startedOnce = true
            if EMoneyScanner.isAvailable { scan() }
        }
    }

    // MARK: Scanning

    private func scan() {
        phase = .scanning
        copied = false
        scanner.scan { outcome in
            withAnimation(AppMotion.move) {
                switch outcome {
                case .read(let read, let tag):
                    HapticManager.shared.success()
                    readAt = .now
                    HomeMissions.noteEMoneyRead()   // Home's mission is done for today
                    asNew = false
                    chosen = initialCard(for: read)
                    picked = chosen.map { startingPicks(read, $0) } ?? []
                    phase = .read(read, tag: tag)
                case .unrecognised(let log, let tag):
                    HapticManager.shared.warning()
                    phase = .unrecognised(report: EMoneyWallet.report(nil, log: log, tag: tag))
                case .cancelled:
                    phase = .idle
                case .failed(let words):
                    phase = .failed(words)
                }
            }
        }
    }

    /// The wallet card a read is about: the one the sheet was opened from,
    /// or the only saved card it could be.
    private func initialCard(for read: EMoneyRead) -> BankCard? {
        if let target, EMoneyIssuer.of(target) == read.issuer { return target }
        let options = EMoneyWallet.candidates(for: read, in: cards)
        return options.count == 1 ? options[0] : nil
    }

    private func startingPicks(_ read: EMoneyRead, _ card: BankCard) -> Set<Int> {
        guard let balance = read.balance else { return [] }
        let open = EMoneyWallet.unlogged(read.history, in: card.transactions)
        return EMoneyWallet.preselected(open, difference: balance - card.computedBalance())
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle, .scanning:
            prompt(nil)
        case .failed(let words):
            prompt(words)
        case .unrecognised(let report):
            unrecognised(report)
        case .read(let read, let tag):
            if let card = chosen, !asNew {
                known(read, card, tag: tag)
            } else if asksWhich(read) {
                which(read)
            } else {
                fresh(read, tag: tag)
            }
        }
    }

    /// Several saved cards could be this one, and nothing says which.
    private func asksWhich(_ read: EMoneyRead) -> Bool {
        chosen == nil && !asNew && target == nil && EMoneyWallet.candidates(for: read, in: cards).count > 1
    }

    /// Before a card is read, and after a scan that read nothing.
    private func prompt(_ problem: String?) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(AppTheme.cardDark).frame(width: 132, height: 132)
                Image(systemName: "wave.3.right.circle.fill")
                    .font(.system(size: 58))
                    .foregroundStyle(AppTheme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: isScanning)
            }
            .padding(.top, 28)
            .accessibilityHidden(true)
            Text(loc("emoney.idle_title"))
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .multilineTextAlignment(.center)
            Text(loc("emoney.idle_body"))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle.fill")
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(AppTheme.orange)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
            }
            if !EMoneyScanner.isAvailable {
                note(loc("emoney.unavailable"))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(loc("emoney.supported"))
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(EMoneyIssuer.allCases.map(\.name).joined(separator: " · "))
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(loc("emoney.read_only"))
                    .font(.system(.footnote))
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.top, 4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }

    private var isScanning: Bool { if case .scanning = phase { return true } else { return false } }

    private func unrecognised(_ report: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("emoney.unknown_title"))
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.top, 20)
            Text(loc("emoney.unknown_body"))
                .font(.system(.subheadline))
                .foregroundStyle(AppTheme.textSecondary)
            reportButton(report)
        }
    }

    /// Several saved cards of the same kind and no number to tell them apart.
    private func which(_ read: EMoneyRead) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            face(read)
            Text(loc("emoney.which"))
                .font(.system(.headline))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.top, 12)
            ForEach(EMoneyWallet.candidates(for: read, in: cards)) { card in
                Button {
                    HapticManager.shared.tap()
                    withAnimation(AppMotion.move) {
                        chosen = card
                        picked = startingPicks(read, card)
                    }
                } label: {
                    HStack {
                        Text(card.holderName)
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Text(CurrencyManager.shared.formatted(card.computedBalance(), currency: card.resolvedCurrency))
                            .foregroundStyle(AppTheme.textSecondary)
                            .monospacedDigit()
                    }
                    .font(.system(.subheadline, weight: .medium))
                    .padding(14)
                    .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            Button {
                HapticManager.shared.tap()
                withAnimation(AppMotion.move) { asNew = true }
            } label: {
                Text(loc("emoney.which_new"))
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.vertical, 8)
            }
        }
    }

    // MARK: A card the wallet doesn't have

    private func fresh(_ read: EMoneyRead, tag: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            face(read)
            if read.balance == nil {
                note(loc(read.locked ? "emoney.locked" : "emoney.balance_unknown"))
                reportButton(EMoneyWallet.report(read, log: read.log, tag: tag))
            }
            history(read)
        }
    }

    private func face(_ read: EMoneyRead) -> some View {
        let g = read.issuer.gradient
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: g.start), Color(hex: g.end)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(read.issuer.name)
                        .font(.system(.headline, weight: .bold))
                    Spacer()
                    Image(systemName: "wave.3.right")
                        .font(.system(.body, weight: .semibold))
                        .opacity(0.8)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 12)
                if let number = read.number {
                    Text(EMoneyWallet.masked(number))
                        .font(.system(.callout, design: .monospaced, weight: .medium))
                        .opacity(0.9)
                        .padding(.bottom, 8)
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(read.balance.map { CurrencyManager.shared.formatted($0, currency: currency) } ?? "—")
                        .font(.system(.title, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Spacer()
                    Text(String(format: loc("emoney.read_at"), timeText(readAt)))
                        .font(.system(.caption))
                        .opacity(0.8)
                }
            }
            .padding(18)
            .foregroundStyle(.white)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        .accessibilityElement(children: .combine)
    }

    private func history(_ read: EMoneyRead) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(loc("emoney.history"))
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            if read.history.isEmpty {
                note(loc("emoney.history_none"))
            } else {
                VStack(spacing: 0) {
                    ForEach(read.history) { e in
                        if e.id > 0 { Rectangle().fill(AppTheme.cardMid).frame(height: 1) }
                        entryRow(e, issuer: read.issuer)
                    }
                }
                .padding(.horizontal, 14)
                .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
            }
        }
    }

    private func entryRow(_ e: EMoneyEntry, issuer: EMoneyIssuer, tick: Bool? = nil) -> some View {
        HStack(spacing: 12) {
            if let tick {
                Image(systemName: tick ? "checkmark.square.fill" : "square")
                    .font(.system(.title3))
                    .foregroundStyle(tick ? AppTheme.accent : AppTheme.textSecondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(e.place ?? loc(e.kind == .payment ? "emoney.payment" : "emoney.top_up"))
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Text(dayText(e.date))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer()
            Text((e.kind == .payment ? "−" : "+") + CurrencyManager.shared.formatted(e.amount, currency: currency))
                .font(.system(.subheadline, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(e.kind == .payment ? AppTheme.textPrimary : AppTheme.accent)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    // MARK: A card the wallet has

    private func known(_ read: EMoneyRead, _ card: BankCard, tag: String) -> some View {
        let inDiPo = card.computedBalance()
        let open = EMoneyWallet.unlogged(read.history, in: card.transactions)
        return VStack(alignment: .leading, spacing: 14) {
            if let balance = read.balance {
                compare(onCard: balance, inDiPo: inDiPo)
                if abs(balance - inDiPo) < 0.5 {
                    note(loc("emoney.matched"))
                } else if !open.isEmpty {
                    unloggedList(open, issuer: read.issuer, gap: balance - inDiPo)
                } else {
                    note(loc(balance < inDiPo ? "emoney.no_history_spent" : "emoney.no_history_added"))
                }
            } else {
                face(read)
                note(loc(read.locked ? "emoney.locked" : "emoney.balance_unknown"))
                reportButton(EMoneyWallet.report(read, log: read.log, tag: tag))
            }
            if target == nil {
                Button {
                    HapticManager.shared.tap()
                    withAnimation(AppMotion.move) { asNew = true; chosen = nil }
                } label: {
                    Text(loc("emoney.not_this_card"))
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .padding(.top, 6)
    }

    private func compare(onCard: Double, inDiPo: Double) -> some View {
        let gap = onCard - inDiPo
        return VStack(alignment: .leading, spacing: 10) {
            Text(loc("wallet.balance"))
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            HStack(spacing: 8) {
                figure(loc("emoney.on_card"), onCard, AppTheme.textPrimary)
                figure(loc("emoney.in_dipo"), inDiPo, AppTheme.textPrimary)
                if abs(gap) >= 0.5 {
                    figure(loc(gap < 0 ? "emoney.spent" : "emoney.added"), abs(gap),
                           gap < 0 ? AppTheme.red : AppTheme.accent)
                }
            }
        }
    }

    private func figure(_ label: String, _ amount: Double, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(.caption))
                .foregroundStyle(AppTheme.textSecondary)
            Text(CurrencyManager.shared.formatted(amount, currency: currency))
                .font(.system(.subheadline, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
    }

    private func unloggedList(_ open: [EMoneyEntry], issuer: EMoneyIssuer, gap: Double) -> some View {
        let sum = open.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.amount }
        return VStack(alignment: .leading, spacing: 8) {
            Text(loc("emoney.unlogged"))
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text(loc("emoney.unlogged_sub"))
                .font(.system(.footnote))
                .foregroundStyle(AppTheme.textSecondary)
            VStack(spacing: 0) {
                ForEach(Array(open.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Rectangle().fill(AppTheme.cardMid).frame(height: 1) }
                    Button {
                        HapticManager.shared.tap()
                        if picked.contains(e.id) { picked.remove(e.id) } else { picked.insert(e.id) }
                    } label: {
                        entryRow(e, issuer: issuer, tick: picked.contains(e.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked.contains(e.id) ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
            HStack {
                Text(loc("emoney.log_as"))
                    .font(.system(.subheadline))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Menu {
                    Picker(loc("emoney.log_as"), selection: $category) {
                        ForEach(TxCategory.spendingChoices, id: \.self) { c in
                            Label(c.displayLabel, systemImage: c.icon).tag(c)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: category.icon)
                        Text(category.displayLabel)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(AppTheme.cardMid, in: Capsule())
                }
            }
            .padding(.top, 4)
            if !picked.isEmpty, abs(sum + gap) < 0.5 {
                note(String(format: loc("emoney.sum_matches"), CurrencyManager.shared.formatted(sum, currency: currency)))
            }
        }
    }

    // MARK: Buttons

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 10) {
            switch phase {
            case .idle, .failed, .unrecognised:
                if EMoneyScanner.isAvailable {
                    primary(loc("emoney.scan_button")) { scan() }
                }
            case .scanning:
                EmptyView()
            case .read(let read, _):
                readButtons(read)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(AppTheme.bg)
    }

    @ViewBuilder
    private func readButtons(_ read: EMoneyRead) -> some View {
        if asksWhich(read) {
            EmptyView()
        } else if let card = chosen, !asNew, let balance = read.balance {
            let gap = balance - card.computedBalance()
            let open = EMoneyWallet.unlogged(read.history, in: card.transactions).filter { picked.contains($0.id) }
            if abs(gap) < 0.5 {
                primary(loc("common.done")) { dismiss() }
            } else {
                if !open.isEmpty {
                    primary(String(format: loc(open.count == 1 ? "emoney.log_one" : "emoney.log_many"), open.count)) {
                        logPayments(open, issuer: read.issuer, on: card, balance: balance)
                    }
                } else if gap < 0 {
                    primary(String(format: loc("emoney.log_gap"),
                                   CurrencyManager.shared.formatted(-gap, currency: currency))) {
                        logGap(-gap, issuer: read.issuer, on: card, balance: balance)
                    }
                }
                secondary(loc("emoney.match")) { match(card, to: balance) }
            }
            secondary(loc("emoney.scan_again")) { scan() }
        } else if chosen == nil || asNew, read.balance != nil {
            primary(loc("emoney.save")) { save(read) }
            secondary(loc("common.done")) { dismiss() }
        } else if read.locked {
            // Another tap reads the same lock.
            primary(loc("common.done")) { dismiss() }
        } else {
            primary(loc("emoney.scan_again")) { scan() }
        }
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.shared.tap()
            action()
        } label: {
            Text(title)
                .font(.system(.body, weight: .semibold))
                .foregroundStyle(AppTheme.onVividFill)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(AppTheme.accentFill, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func secondary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.shared.tap()
            action()
        } label: {
            Text(title)
                .font(.system(.body, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(AppTheme.cardDark, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func reportButton(_ report: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                UIPasteboard.general.string = report
                HapticManager.shared.success()
                copied = true
            } label: {
                Label(loc(copied ? "emoney.report_copied" : "emoney.copy_report"),
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(AppTheme.cardMid, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
            Text(loc("emoney.report_note"))
                .font(.system(.caption))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote))
            .foregroundStyle(AppTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
    }

    // MARK: Writing it down

    private func save(_ read: EMoneyRead) {
        let card = EMoneyWallet.newCard(from: read, sortOrder: (cards.map(\.sortOrder).max() ?? -1) + 1)
        context.insert(card)
        try? context.save()
        HapticManager.shared.success()
        dismiss()
    }

    private func logPayments(_ entries: [EMoneyEntry], issuer: EMoneyIssuer, on card: BankCard, balance: Double) {
        for e in entries {
            card.transactions.append(EMoneyWallet.transaction(for: e, issuer: issuer,
                                                              category: category, currency: card.resolvedCurrency))
        }
        try? context.save()
        HapticManager.shared.success()
        picked = []
        if abs(balance - card.computedBalance()) < 0.5 { dismiss() }
    }

    private func logGap(_ amount: Double, issuer: EMoneyIssuer, on card: BankCard, balance: Double) {
        card.transactions.append(EMoneyWallet.difference(amount, issuer: issuer, category: category,
                                                         currency: card.resolvedCurrency))
        try? context.save()
        HapticManager.shared.success()
        dismiss()
    }

    /// The match the wallet's own button does: the opening balance moves, no
    /// transaction is written.
    private func match(_ card: BankCard, to balance: Double) {
        card.balance = MatchBalance.seed(current: card.balance, computed: card.computedBalance(), bankBalance: balance)
        try? context.save()
        HapticManager.shared.success()
        dismiss()
    }

    // MARK: Words for times

    private func timeText(_ d: Date) -> String {
        d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(LanguageManager.shared.currentLocale))
    }

    private func dayText(_ d: Date) -> String {
        d.formatted(Date.FormatStyle().day().month(.abbreviated).hour().minute()
            .locale(LanguageManager.shared.currentLocale))
    }
}

extension TxCategory {
    /// What a payment off an e-money card can be: the spending categories,
    /// travel and transport first, where a card like this is mostly used.
    static let spendingChoices: [TxCategory] = [.transport, .travel, .food, .shopping, .bills, .health, .other]
}
