import SwiftUI

// MARK: - A card, pulled out of the pocket
//
// Tapping a card in the pocket used to open a sheet. Now the card itself comes
// out: it lifts a little from its slot, then rises to the top of the screen
// and comes to the front, while the other cards of that pocket close up behind
// it until only two of their edges show. The card's panel (what can be done
// with it, and its latest entries) slides up underneath. Pulling the panel
// down, or Done, spreads the cards back into the pocket with a little bounce,
// and the card slides into its slot.
//
// The cards that move are copies drawn over the Wallet page, at the frames the
// pocket's cards had (`WalletGeometry`), while the pocket's own are hidden. At
// rest the two are in the same place, so the hand-over doesn't show.
//
// Every position here is a straight line between where a card sits in the
// pocket and where it sits in the deck, so the springs alone shape the motion:
// the cards travel different distances on the same spring, which is what makes
// them close up like an accordion.
//
// The motion is the user's own doing (a tap, a pull), which is when AppMotion
// says to move. With Reduce Motion on, the same change happens as a short fade
// of the positions, with no lift and no bounce, and the pocket doesn't stretch.

/// Where the pocket's cards and its face are on the Wallet page, written as
/// they are laid out. A plain class on purpose: it is read when a card is
/// opened, and writing it must not redraw the page on every scroll.
final class WalletGeometry {
    /// The Wallet page's coordinate space, which the deck is drawn in.
    static let space = "walletScreen"
    var cards: [UUID: CGRect] = [:]
    var faces: [WalletPocketKind: CGRect] = [:]
}

/// The pocket a card was pulled from, as it was at that moment.
struct WalletDeck: Identifiable {
    let kind: WalletPocketKind
    let cards: [BankCard]
    let selected: BankCard
    let frames: [UUID: CGRect]
    let face: CGRect?

    var id: UUID { selected.id }
}

/// The deck's arithmetic, apart from the views so the tests can read it.
enum WalletDeckLayout {
    /// How much of each card behind the front one shows above it.
    static let edge: CGFloat = 9
    /// How many cards behind show an edge.
    static let edges = 2
    /// How much smaller each card behind is, so the deck reads as a stack.
    static let shrink: CGFloat = 0.035
    /// How far a tapped card lifts from its slot before it comes out.
    static let lift: CGFloat = 24
    /// The bar over the deck: the pocket's name and Done.
    static let barHeight: CGFloat = 44
    /// The front card's top, under the bar with Done.
    static let top: CGFloat = 52 + edge * CGFloat(edges)
    /// The gap between the front card and its panel.
    static let panelGap: CGFloat = 20
    /// The most a pull stretches the pocket.
    static let maxStretch: CGFloat = 140

    /// Where a card goes in the deck: its top, its scale, and its layer.
    /// The tapped card is in front; the others keep their pocket order behind
    /// it, the last two showing an edge each, the rest hidden behind those.
    static func spot(of index: Int, selected: Int, count: Int) -> (y: CGFloat, scale: CGFloat, z: Double) {
        guard index != selected else { return (top, 1, 100) }
        let others = (0..<count).filter { $0 != selected }
        let j = others.firstIndex(of: index) ?? 0
        let k = min(edges, others.count - j)
        return (top - edge * CGFloat(k), 1 - shrink * CGFloat(k), Double(index))
    }

    /// How far a pull past the top of the Wallet page stretches the pocket.
    /// The scroll view already makes the pull heavier the further it goes.
    static func stretch(fromPull pull: CGFloat) -> CGFloat {
        min(maxStretch, max(0, pull) * 0.8)
    }

    /// How much further down a stretched pocket moves card `index` of `count`:
    /// the first stays, the last moves the whole stretch, the rest between.
    static func stretchOffset(of index: Int, count: Int, stretch: CGFloat) -> CGFloat {
        guard count > 1 else { return 0 }
        return stretch * CGFloat(index) / CGFloat(count - 1)
    }

    /// Opening: AppMotion.move, the app's spring for something moving into place.
    static let open = AppMotion.move
    /// Closing: the same spring with less damping, so the cards run a little
    /// past their slots and settle — the bounce in the reference.
    static let close = Animation.spring(response: 0.46, dampingFraction: 0.62)
}

/// Reads how far a scroll view is pulled down past its top. Scroll geometry
/// is iOS 18's; on an older iOS nothing is read and the pocket doesn't
/// stretch, which it does without. The app targets iOS 26, but the iOS 17
/// probe in CI keeps older phones possible.
struct WalletPullReader: ViewModifier {
    var onPull: (CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                max(0, -(geo.contentOffset.y + geo.contentInsets.top))
            } action: { _, pull in
                onPull(pull)
            }
        } else {
            content
        }
    }
}

// MARK: - The deck over the Wallet page

struct WalletDeckOverlay: View {
    let deck: WalletDeck
    /// Where the open/close motion is, each 0 or 1 and animated by the page.
    let progress: CGFloat
    let lift: CGFloat
    let panel: CGFloat
    let backdrop: CGFloat
    let face: CGFloat
    /// The tapped card is drawn over the others while it is out.
    let front: Bool
    @Binding var panelDrag: CGFloat
    var onClose: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        GeometryReader { geo in
            let selectedIndex = deck.cards.firstIndex { $0.id == deck.selected.id } ?? 0
            let home = deck.frames[deck.selected.id] ?? .zero
            let panelTop = WalletDeckLayout.top + home.height + WalletDeckLayout.panelGap
            let panelHidden = geo.size.height - panelTop + 60

            ZStack(alignment: .topLeading) {
                // Catches every touch while the deck is up, so nothing reaches
                // the page underneath, and fades the page out.
                Color.black.opacity(0.001).ignoresSafeArea()
                AppTheme.bg.opacity(backdrop).ignoresSafeArea()

                ForEach(Array(deck.cards.enumerated()), id: \.element.id) { i, card in
                    let isSelected = i == selectedIndex
                    let from = frame(of: card, index: i, selectedIndex: selectedIndex, home: home)
                    let spot = WalletDeckLayout.spot(of: i, selected: selectedIndex, count: deck.cards.count)
                    // The tapped card is aimed a lift lower and raised by the
                    // lift on its own, so it can rise from its slot first.
                    let raise: CGFloat = isSelected ? WalletDeckLayout.lift : 0
                    let y: CGFloat = from.minY + (spot.y + raise - from.minY) * progress
                    let scale: CGFloat = 1 + (spot.scale - 1) * progress
                    WalletDeckCard(card: card, face: isSelected ? face : 0)
                        .frame(width: from.width, height: from.height)
                        .scaleEffect(scale, anchor: .top)
                        .offset(x: from.minX, y: y - raise * lift)
                        .zIndex(isSelected && front ? 100 : Double(i))
                        .accessibilityHidden(!isSelected)
                }

                // The pocket's face, over the cards still in it, as on the
                // page: it sinks away as the cards come out.
                if let f = deck.face {
                    WalletPocketFace(totals: WalletPocket.totals(of: deck.cards,
                                                                 preferred: CurrencyManager.shared.preferredCurrency))
                        .frame(width: f.width)
                        .offset(x: f.minX, y: f.minY + 220 * backdrop)
                        .opacity(1 - backdrop)
                        .zIndex(50)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                WalletDeckBar(title: deck.kind.title, onClose: onClose)
                    .frame(width: home.width > 0 ? home.width : geo.size.width - 44,
                           height: WalletDeckLayout.barHeight)
                    .offset(x: home.width > 0 ? home.minX : 22)
                    .opacity(backdrop)
                    .zIndex(110)

                WalletCardPanel(card: deck.selected, onEdit: onEdit, onDelete: onDelete,
                                drag: $panelDrag, onClose: onClose)
                    .frame(width: geo.size.width, height: max(0, geo.size.height - panelTop))
                    .offset(y: panelTop + (1 - panel) * panelHidden + panelDrag)
                    .zIndex(120)
            }
        }
        .accessibilityAction(.escape) { onClose() }
    }

    /// Where a card was in the pocket. One the page hadn't measured yet is
    /// put a strip away from the tapped card, where the pocket lays it out.
    private func frame(of card: BankCard, index: Int, selectedIndex: Int, home: CGRect) -> CGRect {
        if let f = deck.frames[card.id] { return f }
        return home.offsetBy(dx: 0, dy: CGFloat(index - selectedIndex) * 64)
    }
}

// MARK: - The bar over the deck

/// The pocket's name and Done, over the cards and lined up with their edges.
/// Done was a bare word floating in the corner: it is a pill now, like the
/// buttons iOS puts in a bar, and it keeps the green the app's other Done
/// buttons have. The name says which pocket is open while its face is away.
struct WalletDeckBar: View {
    let title: String
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(.headline))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button {
                HapticManager.shared.tap()
                onClose()
            } label: {
                Text(loc("common.done"))
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(BrandTint.current.chosenInk)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(AppTheme.cardMid, in: Capsule())
                    // The pill is 34 high; the tap reaches the bar's 44.
                    .frame(height: WalletDeckLayout.barHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ScaleButtonStyle())
        }
    }
}

// MARK: - A card in the deck

/// A card as the pocket shows it (its name and figure on the top strip) and
/// as it shows once out (the figure large at its foot), crossfading by `face`.
struct WalletDeckCard: View {
    let card: BankCard
    let face: CGFloat

    @State private var sb = SmartBudgetManager.shared

    private var network: CardNetwork { CardNetwork.detect(from: card.cardNumber) }

    var body: some View {
        let isMain = WalletCardFace.isMain(card, sb)
        ZStack(alignment: .topLeading) {
            WalletCardFace.gradient(for: card)
            WalletCardFace.header(card, isMain: isMain, figures: true)
                .padding(.horizontal, 15).padding(.top, 13)
                .opacity(1 - face)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    WalletCardFace.header(card, isMain: isMain, figures: false)
                    if EMoneyIssuer.of(card) != nil {
                        Image(systemName: "wave.3.right")
                            .font(.system(.callout))
                            .foregroundStyle(.white.opacity(0.7))
                    } else if !card.isDigitalWallet && network != .unknown {
                        CardNetworkLogo(network: network)
                            .scaleEffect(0.9, anchor: .topTrailing)
                            .accessibilityLabel(network.name)
                    }
                }
                Spacer(minLength: 8)
                Text(WalletCardFace.amountLabel(card))
                    .font(.system(.footnote))
                    .foregroundStyle(.white.opacity(0.78))
                Text(WalletCardFace.amount(card))
                    .font(.system(.title, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.top, 1)
                if card.isCreditCard && card.creditLimit > 0 && !card.isHidden { limitBar.padding(.top, 10) }
            }
            .padding(.horizontal, 15).padding(.top, 13).padding(.bottom, 15)
            .opacity(face)
        }
        .clipShape(WalletCardFace.shape)
        .shadow(color: .black.opacity(0.25), radius: 4, y: -1)
        .accessibilityElement(children: .combine)
    }

    /// How much of the limit is used: the figure a credit card's bill means
    /// nothing without. Past 70% it turns red, the instalment simulator's rule.
    private var limitBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(card.creditUtilization > 0.7 ? AppTheme.red : .white)
                        .frame(width: g.size.width * card.creditUtilization)
                }
            }
            .frame(height: 6)
            Text(String(format: loc("wallet.limit_share"),
                        Int((card.creditUtilization * 100).rounded()),
                        CurrencyManager.shared.formatted(card.creditLimit, currency: card.resolvedCurrency)))
                .font(.system(.caption))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

// MARK: - The card's panel

/// What can be done with the card, and its latest entries, on a panel under
/// the deck. Its handle drags it down, which puts the card back.
struct WalletCardPanel: View {
    @Bindable var card: BankCard
    var onEdit: () -> Void
    var onDelete: () -> Void
    @Binding var drag: CGFloat
    var onClose: () -> Void

    @State private var sb = SmartBudgetManager.shared
    @State private var showMatchBalance = false
    @State private var showEMoney = false

    /// Entries on the panel.
    static let entries = 5
    /// How far the panel is pulled before letting go closes it.
    static let closeDistance: CGFloat = 90

    private var isMain: Bool { WalletCardFace.isMain(card, sb) }

    var body: some View {
        VStack(spacing: 0) {
            handle
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    actions
                    page.padding(.top, 18)
                }
                .padding(.horizontal, 22)
                // Clear of the floating tab bar.
                .padding(.bottom, 120)
                .containerRelativeFrame(.horizontal)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(AppTheme.cardDark)
                .shadow(color: .black.opacity(0.3), radius: 18, y: -6)
                .ignoresSafeArea(edges: .bottom)
        }
        .sheet(isPresented: $showMatchBalance) {
            MatchBalanceSheet(card: card)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
        .sheet(isPresented: $showEMoney) {
            EMoneySheet(target: card)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.bg)
                .preferredColorScheme(appColorScheme())
        }
    }

    /// The grip, and the strip around it that drags the panel down.
    private var handle: some View {
        Capsule()
            .fill(AppTheme.textSecondary.opacity(0.4))
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.top, 10).padding(.bottom, 16)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { drag = max(0, $0.translation.height) }
                    .onEnded { value in
                        if value.translation.height > Self.closeDistance
                            || value.predictedEndTranslation.height > Self.closeDistance * 2.5 {
                            onClose()
                        } else {
                            withAnimation(AppMotion.move) { drag = 0 }
                        }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(loc("a11y.close"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onClose() }
    }

    // MARK: What can be done with it

    private var actions: some View {
        HStack(alignment: .top, spacing: 0) {
            // The star and the match are a cash account's: a credit card's
            // figure is a bill, not a balance to read off a bank app.
            if !card.isCreditCard {
                if isMain {
                    // A status, not a button: there is nothing left to decide.
                    actionLabel("star.fill", loc("main.badge"), tint: BrandTint.current.chosenInk)
                        .accessibilityLabel(loc("main.is_main"))
                } else {
                    Button {
                        HapticManager.shared.success()
                        withAnimation(AppMotion.move) { MainCard.set(card) }
                    } label: {
                        actionLabel("star", loc("wallet.act_main"))
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .accessibilityLabel(loc("main.make_main"))
                }
                Button {
                    HapticManager.shared.tap()
                    showMatchBalance = true
                } label: {
                    actionLabel("equal.circle", loc("wallet.act_match"))
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel(loc("match.title"))
            }
            // An e-money card is read off the card itself, by holding it to
            // the phone: its balance and what was paid with it.
            if EMoneyIssuer.of(card) != nil, EMoneyScanner.isAvailable {
                Button {
                    HapticManager.shared.tap()
                    showEMoney = true
                } label: {
                    actionLabel("wave.3.right", loc("emoney.act_read"))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            Button {
                HapticManager.shared.tap()
                onEdit()
            } label: {
                actionLabel("pencil", loc("common.edit"))
            }
            .buttonStyle(ScaleButtonStyle())
            Button {
                HapticManager.shared.warning()
                onDelete()
            } label: {
                actionLabel("trash", loc("common.delete"), tint: AppTheme.red, label: AppTheme.red)
            }
            .buttonStyle(ScaleButtonStyle())
        }
    }

    /// A glyph in a neutral circle over its name: the row is the card's
    /// toolbar, and only the main card's star carries colour.
    private func actionLabel(_ icon: String, _ title: String, tint: Color = AppTheme.textPrimary,
                             label: Color = AppTheme.textSecondary) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(.body, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 46, height: 46)
                .background(AppTheme.cardMid, in: Circle())
            Text(title)
                .font(.system(.caption))
                .foregroundStyle(label)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    // MARK: The page

    private var page: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(loc("wallet.recent"))
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            if card.isHidden {
                note(loc("wallet.recent_hidden"))
            } else {
                let rows = WalletCard.latest(card.transactions, limit: Self.entries)
                if rows.isEmpty {
                    note(loc("wallet.no_recent"))
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, tx in
                            if i > 0 { Rectangle().fill(AppTheme.cardMid).frame(height: 1) }
                            entry(tx)
                        }
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote))
            .foregroundStyle(AppTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
    }

    /// One line of the page: what, when, and how much in or out.
    private func entry(_ tx: TxRecord) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tx.name)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Text(WalletCard.dayLabel(tx.date))
                    .font(.system(.caption))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(WalletCard.amountText(tx, cardCurrency: card.resolvedCurrency))
                .font(.system(.subheadline, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tx.amount >= 0 ? AppTheme.green : AppTheme.textPrimary)
                .lineLimit(1).fixedSize()
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}
