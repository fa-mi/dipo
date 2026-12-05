import SwiftUI
import SwiftData

// The header at the top of Home, and the card carousel under the total row.

struct HomeHeader: View {
    let vm: AppViewModel
    @Binding var showNotifications: Bool
    /// Days in a row accounted for (HomeStreak.swift); a flame and the
    /// figure beside the bell from the first day.
    var streak: Int = 0
    /// Today is logged, or the user said nothing was spent. Until then the
    /// flame is grey, as a streak app's is: the one nudge the page needs.
    var todayDone = true
    /// Opens the streak's week and today's missions (TodaySheet).
    var onStreak: () -> Void = {}
    private var notifMgr: NotificationManager { NotificationManager.shared }

    @State private var name: String = ""
    /// Decoded once and held, not on every body pass.
    @State private var avatar: UIImage? = nil

    /// "Good morning" to "Good night", by the hour.
    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 4..<11:  return loc("home.greeting_morning")
        case 11..<15: return loc("home.greeting_afternoon")
        case 15..<19: return loc("home.greeting_evening")
        default:      return loc("home.greeting_night")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // ChatGPT's header (ADR-008): the logo and "DiPo", the bell. The
            // flame keeps the streak on the page, and the photo opens
            // Profile, which has no tab of its own. Search is on the list.
            HStack(spacing: 2) {
                DiPoWordmark()
                Spacer(minLength: 8)
                if streak > 0 { streakButton }
                Button { HapticManager.shared.tap(); showNotifications = true } label: {
                    Image(systemName: "bell")
                        .font(.system(.title3))
                        .foregroundStyle(AppTheme.textPrimary)
                        // Rings once when a new notification lands.
                        .symbolEffect(.bounce, value: notifMgr.unreadCount)
                        .overlay(alignment: .topTrailing) {
                            if notifMgr.unreadCount > 0 {
                                Circle().fill(AppTheme.red).frame(width: 8, height: 8).offset(x: 2, y: -1)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(loc("a11y.notifications"))
                .accessibilityValue(notifMgr.unreadCount > 0
                                    ? String(format: loc("a11y.unread_count"), notifMgr.unreadCount) : "")
                profileButton
            }

            HStack(alignment: .bottom, spacing: 12) {
                // The name opens Profile too, where it is changed.
                Button {
                    HapticManager.shared.tap()
                    vm.openProfile()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(greeting + ",")
                            .font(.system(.body))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(name + " \u{1F44B}")
                            .font(.system(.title, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                Spacer(minLength: 8)
                HomeTierPill()
                    .padding(.bottom, 4)
            }
        }
        .onAppear(perform: loadIdentity)
        // Every tab stays mounted, so `onAppear` fires once per launch. Editing
        // the name or the photo over on Profile has to say so explicitly, or
        // Home would keep the old ones until the next launch.
        .onReceive(NotificationCenter.default.publisher(for: .profilePhotoDidChange)) { _ in
            loadIdentity()
        }
    }

    /// The photo, or the name's first letter, at the header's end: the way
    /// into Profile.
    private var profileButton: some View {
        Button {
            HapticManager.shared.tap()
            vm.openProfile()
        } label: {
            ZStack {
                Circle().fill(AppTheme.cardMid)
                if let avatar {
                    Image(uiImage: avatar)
                        .resizable()
                        .scaledToFill()
                        .clipShape(Circle())
                } else {
                    Text(verbatim: String(name.prefix(1)).uppercased())
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                }
            }
            .frame(width: 34, height: 34)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(loc("tab.profile"))
    }

    /// The flame and the days in a row; opens today's sheet.
    private var streakButton: some View {
        Button { HapticManager.shared.tap(); onStreak() } label: {
            HStack(spacing: 4) {
                Text(verbatim: "🔥")
                    .font(.system(.subheadline))
                    .grayscale(todayDone ? 0 : 1)
                    .opacity(todayDone ? 1 : 0.6)
                Text(verbatim: "\(streak)")
                    .font(.system(.subheadline, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .layoutPriority(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: loc("streak.a11y"), StreakWeek.length(streak)))
        .accessibilityHint(loc("streak.a11y_open"))
        .accessibilityAddTraits(.isButton)
    }

    private func loadIdentity() {
        name = Keychain.load(key: "user_name") ?? "User"
        avatar = UserDefaults.standard.data(forKey: "profile_photo").flatMap(UIImage.init(data:))
    }
}

// MARK: - Card Carousel

struct CardCarousel: View {
    @Bindable var vm: AppViewModel
    /// The eye on the total row: every card face behind dots.
    var hideAll = false
    var onShowAll: () -> Void = {}

    var body: some View {
        VStack(spacing: 2) {
            TabView(selection: Binding(
                get: { vm.selectedCardIndex },
                set: { vm.selectCard($0) }
            )) {
                ForEach(Array(vm.cards.enumerated()), id: \.element.id) { index, card in
                    BankCardView(card: card, hideAll: hideAll, onShowAll: onShowAll)
                        .padding(.horizontal, 22)
                        .padding(.top, 4)
                        .padding(.bottom, 30)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 216)

            HStack(spacing: 5) {
                ForEach(0..<max(vm.cards.count, 1), id: \.self) { i in
                    Capsule()
                        // Ink, not green: green is kept for the one action.
                        .fill(i == vm.selectedCardIndex ? AppTheme.textPrimary : AppTheme.textSecondary.opacity(0.35))
                        .frame(width: i == vm.selectedCardIndex ? 22 : 6, height: 6)
                        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: vm.selectedCardIndex)
                }
            }
        }
    }
}

// MARK: - Bank Card View

struct BankCardView: View {
    @Bindable var card: BankCard
    /// Home's eye on the total row hides every card at once. The card's own
    /// eye then shows them again, rather than toggling a per-card switch
    /// whose effect the Home-wide one would cover.
    var hideAll = false
    var onShowAll: () -> Void = {}
    @State private var isPressed = false
    /// Drives the balance count-up. Starts at 0 and animates to the real
    /// balance on appear; re-counts smoothly whenever the balance changes.
    @State private var animatedBalance: Double = 0

    private var cardCurrency: String {
        card.currency.isEmpty ? CurrencyManager.shared.preferredCurrency : card.currency
    }

    /// Lifetime total (seed + every tx). Kept around because the negative-
    /// balance warning logic on Home reads from the underlying card
    /// computation — that warning is about overall solvency, not periodic
    /// flow, so it should stay cumulative.
    private var lifetimeBalance: Double {
        let liveBalance = card.transactions.reduce(0.0) { sum, tx in
            sum + CurrencyManager.shared.convert(tx.amount, from: tx.currency, to: cardCurrency)
        }
        return card.balance + liveBalance
    }

    /// The number actually shown on the card face. Shows the card's TOTAL
    /// balance (seed + every transaction, converted to the card currency) so
    /// it matches the Cards tab exactly and can legitimately go negative —
    /// a month-scoped figure hid overspending by resetting to 0 each month.
    /// The Statistics tab remains month-scoped for period analysis.
    // Credit cards show what's OWED, not a cash balance.
    private var totalBalance: Double { card.isCreditCard ? card.owedBalance() : lifetimeBalance }
    private var network: CardNetwork { CardNetwork.detect(from: card.cardNumber) }

    private var formattedBalance: String {
        let abs = Swift.abs(totalBalance)
        return (totalBalance < 0 ? "-" : "") + CurrencyManager.shared.formatted(abs, currency: cardCurrency)
    }

    private var masked: Bool { card.isHidden || hideAll }

    private var gradient: LinearGradient {
        LinearGradient(colors: [Color(hex: card.gradientStart), Color(hex: card.gradientEnd)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The face: the card's own gradient, flat, like the cards in the
    /// wallet. The light it used to carry — a glow at the top right, shade
    /// at the bottom left, a sheen, a rim and a coloured glow under the card —
    /// was decoration on the thing that shows real money.
    private var face: some View {
        RoundedRectangle(cornerRadius: AppRadius.xl).fill(gradient)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            face

            // Mockup order, and the right order: the balance is the reason
            // anyone looks at this card, so it sits at the top where the eye
            // lands. Identity (whose card, which number, when it expires) is
            // what you check second, so it moves to the bottom.
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    HStack(spacing: 8) {
                        Text(card.isCreditCard ? loc("cc.owed") : loc("home.balance_total"))
                            .font(.system(.caption2, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                        Button {
                            HapticManager.shared.tap()
                            if hideAll { onShowAll() } else { card.isHidden.toggle() }
                        } label: {
                            Image(systemName: masked ? "eye.slash" : "eye")
                                .font(.system(.caption, weight: .medium))
                                .foregroundStyle(.white.opacity(0.7))
                        }
.accessibilityLabel(loc(masked ? "a11y.show_balance" : "a11y.hide_balance"))
                        .buttonStyle(ScaleButtonStyle())
                    }
                    Spacer()
                    if card.isDigitalWallet, let wp = WalletProvider(rawValue: card.walletProvider) {
                        HStack(spacing: 4) {
                            Image(systemName: wp.icon)
                                .font(.system(.caption, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                            Text(loc("cards.digital_wallet"))
                                .font(.system(.caption2, weight: .medium))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    } else if EMoneyIssuer.of(card) != nil {
                        // An e-money card's number isn't a payment-network number:
                        // Mandiri's 6032… would otherwise read as GPN.
                        Image(systemName: "wave.3.right")
                            .font(.system(.callout))
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        CardNetworkLogo(network: network)
                    }
                }

                // Hidden → static dots. Visible → CountUpText that rolls the
                // number up on appear and re-counts whenever it changes.
                Group {
                    if masked {
                        Text("••••••")
                    } else {
                        CountUpText(value: animatedBalance, currency: cardCurrency)
                    }
                }
                .font(.system(.title, weight: .bold))
                .foregroundStyle(totalBalance < 0 && !masked ? AppTheme.red : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 8)
                .onAppear {
                    withAnimation(.easeOut(duration: 0.9)) { animatedBalance = totalBalance }
                }
                .onChange(of: totalBalance) { _, newValue in
                    withAnimation(.easeOut(duration: 0.55)) { animatedBalance = newValue }
                }

                if totalBalance < 0 && !masked {
                    Text(loc("home.negative"))
                        .font(.system(.caption2, weight: .semibold))
                        .foregroundStyle(AppTheme.red.opacity(0.9))
                        .padding(.top, 2)
                }

                Spacer(minLength: 8)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.holderName)
                            .font(.system(.caption, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                        // Currency joins the number. On a single-currency
                        // wallet it is redundant; the moment a second currency
                        // exists it is the difference between two cards whose
                        // digits look alike.
                        Text("\(cardCurrency) · \(card.isDigitalWallet ? card.displayPhone : card.displayNumber)")
                            .font(.system(.caption2))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 10)
                    if !card.isDigitalWallet {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(loc("cards.expires"))
                                .font(.system(.caption2)).foregroundStyle(.white.opacity(0.6))
                            Text(card.expireDate)
                                .font(.system(.footnote, weight: .semibold)).foregroundStyle(.white)
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(height: 182)
        .scaleEffect(isPressed ? 0.97 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isPressed)
        .onLongPressGesture(minimumDuration: .infinity, pressing: { p in
            isPressed = p
            if p { HapticManager.shared.tap() }
        }, perform: {})
    }
}
