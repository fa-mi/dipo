import SwiftUI

// The shortcuts on the tab bar's + sheet, above the form.
//
// Home's row of quick actions and its More sheet left (ADR-024, ADR-027)
// because the + in the bar was to hold them, but the + held only Scan.
// Fahmi, 8 Dec: "kalau scan doang kurang menunya tampilkan semuanya". So the
// + now shows every one of them: Scan and all of More's rows. Scan fills this
// form; the others close the sheet and open their place.

/// One shortcut on the + sheet.
enum PlusShortcut: String, CaseIterable, Identifiable {
    case scan, emoney, wallet, debts, recap, search

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .scan:   return "doc.text.viewfinder"
        case .emoney: return "wave.3.right"
        case .wallet: return "wallet.bifold"
        case .debts:  return "creditcard"
        case .recap:  return "calendar"
        case .search: return "magnifyingglass"
        }
    }

    var title: String {
        switch self {
        case .scan:   return loc("plus.scan")
        case .emoney: return loc("plus.emoney")
        case .wallet: return loc("plus.wallet")
        case .debts:  return loc("oblig.nav")
        case .recap:  return loc("recap.title")
        case .search: return loc("plus.search")
        }
    }

    /// What this phone and wallet can use. A scan needs a card to save to;
    /// reading e-money needs a phone with NFC.
    static func shown(hasCards: Bool, canReadEMoney: Bool) -> [PlusShortcut] {
        allCases.filter { item in
            switch item {
            case .scan:   return hasCards
            case .emoney: return canReadEMoney
            default:      return true
            }
        }
    }

    /// Scan fills the form it sits on. Every other shortcut goes somewhere
    /// else, so the sheet closes first.
    var leavesTheForm: Bool { self != .scan }
}

/// Three to a row, icon over its name. Ink, not green: the sheet's one green
/// action is its Save button. Royal's crown marks Scan when it is locked.
/// Fahmi kept this layout over ChatGPT's 8 Dec redraw (ADR-031).
struct PlusShortcutGrid: View {
    let items: [PlusShortcut]
    var scanLocked: Bool
    var onPick: (PlusShortcut) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(items) { item in
                Button {
                    HapticManager.shared.tap()
                    onPick(item)
                } label: {
                    tile(item)
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
    }

    private func tile(_ item: PlusShortcut) -> some View {
        VStack(spacing: 6) {
            Image(systemName: item.icon)
                .font(.system(.title3, weight: .light))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(height: 24)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(item.title)
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                if item == .scan && scanLocked {
                    Image(systemName: "crown.fill")
                        .font(.system(.caption2, weight: .bold)).imageScale(.small)
                        .foregroundStyle(PremiumPlan.royal.color)
                        .accessibilityLabel(loc("premium.plan.royal"))
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 76)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Where a shortcut that leaves the form lands. MainTabView carries this, as
/// it owns the + sheet: the sheet closes, then the place opens.
struct PlusShortcutRoutes: ViewModifier {
    let vm: AppViewModel
    @State private var showSearch = false
    @State private var showEMoney = false
    @State private var emoneyCard: BankCard?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .requestOpenPlusShortcut)) { note in
                guard let raw = note.object as? String, let item = PlusShortcut(rawValue: raw) else { return }
                open(item)
            }
            .sheet(isPresented: $showSearch) {
                SearchView(vm: vm)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(AppTheme.bg)
                    .preferredColorScheme(appColorScheme())
            }
            .sheet(isPresented: $showEMoney) {
                // Nil reads any card and asks which wallet card it is.
                EMoneySheet(target: emoneyCard)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(AppTheme.bg)
                    .preferredColorScheme(appColorScheme())
            }
    }

    private func open(_ item: PlusShortcut) {
        switch item {
        case .scan:
            break   // handled on the form itself
        case .emoney:
            emoneyCard = vm.cards.first { EMoneyIssuer.of($0) != nil }
            showEMoney = true
        case .wallet:
            vm.openWallet()
        case .debts:
            vm.open(PlanRoute.obligations)
        case .recap:
            NotificationCenter.default.post(name: .requestOpenMonthlyRecap, object: nil)
        case .search:
            showSearch = true
        }
    }
}
