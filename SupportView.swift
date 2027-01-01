import SwiftUI
import PhotosUI
import FirebaseFirestore

// MARK: - Support Category

enum SupportCategory: String, CaseIterable {
    // rawValue MUST stay English — it's persisted to Firestore as the
    // ticket's `category` field. Changing it would break filtering on existing
    // documents and cause raw-value -> enum decoding to fail for old tickets.
    // Use `displayLabel` for any UI text instead.
    case bug     = "Bug Report"
    case feature = "Feature Request"
    case billing = "Billing"
    case other   = "Other"

    /// Localized label for UI. Reads from LanguageManager so the chip / ticket
    /// card / meta header all reflect the user's selected language without
    /// touching the Firestore-bound rawValue.
    var displayLabel: String {
        switch self {
        case .bug:     return loc("support.bug")
        case .feature: return loc("support.feature")
        case .billing: return loc("support.billing")
        case .other:   return loc("support.other")
        }
    }

    var icon: String {
        switch self {
        case .bug:     return "ant.fill"
        case .feature: return "lightbulb.fill"
        case .billing: return "creditcard.fill"
        case .other:   return "ellipsis.bubble.fill"
        }
    }

    var color: Color {
        switch self {
        case .bug:     return AppTheme.red
        case .feature: return AppTheme.blue
        case .billing: return AppTheme.orange
        case .other:   return AppTheme.textSecondary
        }
    }
}

// MARK: - Ticket Status Config

private struct TicketStatusConfig {
    let label: String
    let color: Color
    let icon:  String
    let step:  Int      // 0=open 1=answered 2=closed

    static func from(_ status: String) -> TicketStatusConfig {
        // status string comes from Firestore (always English) — we keep the
        // switch on raw English values but localize the label for display.
        switch status {
        case "answered": return .init(label: loc("support.answered"), color: AppTheme.accent,       icon: "checkmark.circle.fill", step: 1)
        case "closed":   return .init(label: loc("support.closed"),   color: AppTheme.textSecondary, icon: "xmark.circle.fill",     step: 2)
        default:         return .init(label: loc("support.open"),     color: AppTheme.orange,  icon: "clock.fill",            step: 0)
        }
    }
}

// MARK: - Contact Admin Sheet

struct ContactAdminSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showNewTicket  = false
    @State private var selectedTicket: SupportTicket?
    /// Tickets are found by the Firebase account, so it has to be one that
    /// carries the person's Apple/Google login: confirmed once, here, before
    /// anything is listed or sent. Otherwise the uid could be a fresh one
    /// from a reinstall, and the rules could never keep others' tickets out.
    @State private var bound = AccountReconnect.isBound
    @State private var confirming = false
    @State private var confirmProblem: String?
    private let svc = FirebaseSupportService.shared

    private var loggedIn: Bool { UserSession.shared.isLoggedIn }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.bg.ignoresSafeArea()
                Group {
                    if !loggedIn || !bound { confirmGate }
                    else if svc.isLoading { loadingView }
                    else { ticketList }
                }
            }
            .navigationTitle(loc("support.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("common.close")) { HapticManager.shared.tap(); dismiss() }
                        .foregroundStyle(AppTheme.textSecondary)
                }
                if loggedIn && bound {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            HapticManager.shared.tap()
                            showNewTicket = true
                        } label: {
                            Text(loc("support.new"))
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(BrandTint.current.chosenInk)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(BrandTint.current.mark.opacity(0.12), in: Capsule())
                        }
                    }
                }
            }
        }
        .task { if bound { await svc.fetchTickets() } }
        .sheet(isPresented: $showNewTicket) {
            NavigationStack { NewTicketForm { showNewTicket = false } }
                .onDisappear { Task { await svc.fetchTickets() } }
        }
        .sheet(item: $selectedTicket) { ticket in
            TicketThreadView(ticket: ticket)
                .onDisappear { Task { await svc.fetchTickets() } }
        }
        .trackScreen(.support)
    }

    // MARK: - Confirm it's you

    /// Before any ticket is listed or sent: sign in (in Profile), or confirm
    /// the Apple ID or Google account once. One green action; the email
    /// address is the way through when confirming can't work.
    private var confirmGate: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(AppTheme.cardMid).frame(width: 72, height: 72)
                    Image(systemName: loggedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                        .font(.system(.title))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(loc(loggedIn ? "support.connect_title" : "support.login_title"))
                        .font(.system(.title3, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(loc(loggedIn ? "support.connect_body" : "support.login_required"))
                        .font(.system(.subheadline))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineSpacing(3)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                if loggedIn {
                    confirmButton
                    if let confirmProblem {
                        Label(loc(confirmProblem), systemImage: "exclamationmark.circle.fill")
                            .font(.system(.caption, weight: .medium))
                            .foregroundStyle(AppTheme.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let mail = URL(string: "mailto:support@dipo.info") {
                    Link(destination: mail) {
                        Text(loc("support.connect_email"))
                            .font(.system(.footnote))
                            .underline()
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 56)
            .containerRelativeFrame(.horizontal)
        }
    }

    private var confirmButton: some View {
        let google = UserSession.shared.provider == .google
        return Button(action: confirm) {
            HStack(spacing: 8) {
                if confirming {
                    ProgressView().tint(AppTheme.onVividFill)
                } else {
                    Image(systemName: google ? "g.circle.fill" : "apple.logo")
                        .font(.system(.subheadline, weight: .bold))
                }
                Text(loc(confirming ? "analysis.confirming"
                         : (google ? "analysis.confirm_google" : "analysis.confirm_apple")))
                    .font(.system(.subheadline, weight: .bold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .brandFilled(in: RoundedRectangle(cornerRadius: AppRadius.md))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(confirming)
        .padding(.top, 6)
    }

    private func confirm() {
        HapticManager.shared.tap()
        confirmProblem = nil
        confirming = true
        Task {
            let outcome = await AccountReconnect.bind()
            confirming = false
            switch outcome {
            case .bound:
                bound = true
                await svc.fetchTickets()
                return
            case .cancelled:
                return
            case .otherAccount:  confirmProblem = "analysis.err.other_account"
            case .heldElsewhere: confirmProblem = "support.err.held_elsewhere"
            case .failed:        confirmProblem = "analysis.err.confirm_failed"
            }
            HapticManager.shared.warning()
        }
    }

    // MARK: - Ticket List

    private var ticketList: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if svc.tickets.isEmpty {
                    emptyState
                } else {
                    // Summary header
                    summaryHeader
                        .padding(.horizontal, 22)

                    // Ticket cards
                    ForEach(svc.tickets) { ticket in
                        ticketCard(ticket)
                            .padding(.horizontal, 22)
                            .onTapGesture { HapticManager.shared.tap(); selectedTicket = ticket }
                    }
                }

                Spacer(minLength: 60)
            }
            .padding(.top, 14)
            .containerRelativeFrame(.horizontal)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 40)

            // Error state — shown when fetch fails (e.g. Firestore permission denied)
            if let err = svc.fetchError {
                VStack(spacing: 16) {
                    ZStack {
                        Circle().fill(AppTheme.red.opacity(0.08)).frame(width: 72, height: 72)
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(.title)).foregroundStyle(AppTheme.red.opacity(0.7))
                    }
                    VStack(spacing: 6) {
                        Text(loc("support.load_error"))
                            .font(.system(.body, weight: .bold)).foregroundStyle(AppTheme.textPrimary)
                        Text(err)
                            .font(.system(.caption, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    Button {
                        HapticManager.shared.tap()
                        Task { await svc.fetchTickets() }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.clockwise").font(.system(.subheadline))
                            Text(loc("common.retry")).font(.system(.subheadline, weight: .semibold))
                        }
                        .foregroundStyle(BrandTint.current.chosenInk)
                        .padding(.horizontal, 24).padding(.vertical, 10)
                        .background(BrandTint.current.mark.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle())
                }
            } else {
                // Normal empty state — no error, just no tickets yet
                ZStack {
                    Circle().fill(AppTheme.accent.opacity(0.08)).frame(width: 90, height: 90)
                    Image(systemName: "headphones.circle.fill")
                        .font(.system(size: 44)).foregroundStyle(AppTheme.accent.opacity(0.6))
                }
                VStack(spacing: 8) {
                    Text(loc("support.no_tickets"))
                        .font(.system(.body, weight: .bold)).foregroundStyle(AppTheme.textPrimary)
                    Text(loc("support.no_tickets_sub"))
                        .font(.system(.subheadline)).foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center).lineSpacing(3)
                        .padding(.horizontal, 32)
                }
            }

            Spacer(minLength: 20)
        }
    }

    private var summaryHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(AppTheme.accent.opacity(0.12)).frame(width: 44, height: 44)
                Image(systemName: "headphones.circle.fill")
                    .font(.system(.title2)).foregroundStyle(AppTheme.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(loc("support.your_tickets"))
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(AppTheme.textPrimary)
                Text(String(format: loc("support.tickets_summary"),
                            svc.tickets.count,
                            svc.tickets.filter { $0.status == "open" }.count))
                    .font(.system(.caption)).foregroundStyle(AppTheme.textSecondary)
            }
            Spacer()
            // Unread indicator
            let unreadCount = svc.tickets.filter { $0.hasUnreadReply }.count
            if unreadCount > 0 {
                Text(String(format: loc("support.unread_count"), unreadCount))
                    .font(.system(.caption2, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.12), in: Capsule())
            }
        }
        .padding(14)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(AppTheme.accent.opacity(0.15), lineWidth: 1))
    }

    @ViewBuilder
    private func ticketCard(_ ticket: SupportTicket) -> some View {
        let cat    = SupportCategory(rawValue: ticket.category) ?? .other
        let status = TicketStatusConfig.from(ticket.status)
        let bg: Color     = ticket.hasUnreadReply ? AppTheme.accent.opacity(0.05) : AppTheme.cardDark
        let border: Color = ticket.hasUnreadReply ? AppTheme.accent.opacity(0.3)  : AppTheme.cardMid

        VStack(spacing: 0) {
            // Top row
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(cat.color.opacity(0.15)).frame(width: 42, height: 42)
                    Image(systemName: cat.icon).font(.system(.body)).foregroundStyle(cat.color)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(ticket.subject)
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if ticket.hasUnreadReply {
                            HStack(spacing: 4) {
                                Circle().fill(AppTheme.accent).frame(width: 6, height: 6)
                                Text(loc("support.new_reply"))
                                    .font(.system(.caption2, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Text(cat.displayLabel)
                            .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                        Text("·")
                            .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                        // `.formatted` reads the SYSTEM locale, so a phone set to
                        // English printed English dates inside an app the user
                        // had set to Indonesian. Five other screens already go
                        // through DateFormatterCache, which follows the app.
                        Text(DateFormatterCache.styles(date: .medium, time: .none)
                                .string(from: ticket.updatedAt))
                            .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                        if ticket.mediaCount > 0 {
                            Image(systemName: "photo.fill")
                                .font(.system(.caption2)).imageScale(.small).foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.system(.caption2, weight: .medium)).foregroundStyle(AppTheme.textSecondary.opacity(0.5))
            }
            .padding(14)

            // Status progress bar
            Divider().background(AppTheme.cardMid).padding(.horizontal, 14)
            ticketProgressBar(status: status)
                .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .background(bg, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(border, lineWidth: 1))
    }

    @ViewBuilder
    private func ticketProgressBar(status: TicketStatusConfig) -> some View {
        // Three dots for the three states a ticket can be in. It had four, and
        // "In review" and "Answered" both lit at step >= 1 — so they never
        // differed, and a ticket being read looked exactly like one already
        // answered. There is no data behind a fourth state, and inventing one is
        // how a progress bar starts lying about where your ticket is.
        let steps: [(label: String, icon: String, active: Bool)] = [
            (loc("support.submitted_step"), "tray.fill",            status.step >= 0),
            (loc("support.answered"),       "checkmark.circle.fill", status.step >= 1),
            (loc("support.closed"),         "archivebox.fill",       status.step >= 2),
        ]

        HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                // Step dot
                VStack(spacing: 3) {
                    ZStack {
                        Circle()
                            .fill(step.active ? AppTheme.accent : AppTheme.cardMid)
                            .frame(width: 18, height: 18)
                        Image(systemName: step.icon)
                            .font(.system(.caption2, weight: .bold)).imageScale(.small)
                            .foregroundStyle(step.active ? AppTheme.onVividFill : AppTheme.textSecondary.opacity(0.5))
                    }
                    Text(step.label)
                        // Was 8pt: below anything legible, and a fixed size
                        // ignores Dynamic Type entirely. Three steps leave room
                        // for a real text style.
                        .font(.system(.caption2, weight: step.active ? .semibold : .regular))
                        .foregroundStyle(step.active ? AppTheme.accent : AppTheme.textSecondary.opacity(0.5))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                // Connector line (not after last)
                if i < steps.count - 1 {
                    Rectangle()
                        .fill(steps[i + 1].active ? AppTheme.accent : AppTheme.cardMid)
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView().tint(AppTheme.accent)
            Text(loc("support.loading")).font(.system(.footnote)).foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - New Ticket Form

struct NewTicketForm: View {
    var onDone: () -> Void

    @State private var subject         = ""
    @State private var message         = ""
    @State private var category: SupportCategory = .bug
    @State private var pickerItems:    [PhotosPickerItem] = []
    @State private var selectedImages: [UIImage]          = []
    @State private var isSubmitting    = false
    @State private var submitted       = false
    @State private var errorMsg:       String?

    private var canSend: Bool {
        !subject.isEmpty && !message.isEmpty && !isSubmitting
    }

    var body: some View {
        ZStack {
            AppTheme.bg.ignoresSafeArea()
            if submitted { sentView } else { formView }
        }
        .navigationTitle(loc("support.new_ticket"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.bg, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(loc("common.cancel")) { HapticManager.shared.tap(); onDone() }
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
    }

    private var formView: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                formHeader
                formCategoryPicker
                formSubjectField
                formMessageField
                if category == .bug { formMediaPicker }
                if let err = errorMsg {
                    InlineBanner(tone: .error, message: err)
                        .padding(.horizontal, 22)
                }
                formSendButton
                Spacer(minLength: 40)
            }
            .padding(.top, 8)
            .containerRelativeFrame(.horizontal)
        }
    }

    // MARK: Form helpers

    private var formHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "headphones.circle.fill")
                .font(.system(.largeTitle)).foregroundStyle(AppTheme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(loc("support.help"))
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(AppTheme.textPrimary)
                Text(loc("support.response_time"))
                    .font(.system(.caption)).foregroundStyle(AppTheme.textSecondary)
            }
            Spacer()
        }
        .padding(16)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(AppTheme.accent.opacity(0.2), lineWidth: 1))
        .padding(.horizontal, 22)
    }

    private var formCategoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(SupportCategory.allCases, id: \.rawValue) { cat in categoryChip(cat) }
            }
            .padding(.horizontal, 22)
        }
    }

    @ViewBuilder
    private func categoryChip(_ cat: SupportCategory) -> some View {
        let isSelected = (category == cat)
        // `onVividFill`, not white: it goes near-black in light mode, which is
        // what a label on a saturated fill needs there.
        let fg: Color     = isSelected ? AppTheme.onVividFill : AppTheme.textSecondary
        let bg: Color     = isSelected ? cat.color : AppTheme.cardDark
        let border: Color = isSelected ? Color.clear : AppTheme.cardMid
        Button {
            HapticManager.shared.tap()
            withAnimation { category = cat }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: cat.icon).font(.system(.caption))
                Text(cat.displayLabel).font(.system(.footnote, weight: .medium))
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(bg, in: Capsule())
            .overlay(Capsule().stroke(border, lineWidth: 1))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var formSubjectField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(loc("support.subject"))
                .font(.system(.footnote, weight: .semibold)).foregroundStyle(AppTheme.textSecondary)
            TextField(loc("support.subject_placeholder"), text: $subject)
                .font(.system(.subheadline)).foregroundStyle(AppTheme.textPrimary)
                .padding(14).background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        }
        .padding(.horizontal, 22)
    }

    private var formMessageField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(loc("support.message"))
                .font(.system(.footnote, weight: .semibold)).foregroundStyle(AppTheme.textSecondary)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $message)
                    .font(.system(.subheadline)).foregroundStyle(AppTheme.textPrimary)
                    .frame(minHeight: 120).padding(10)
                    .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
                if message.isEmpty {
                    Text(loc("support.message_placeholder"))
                        .font(.system(.subheadline)).foregroundStyle(AppTheme.textSecondary.opacity(0.5))
                        .padding(18).allowsHitTesting(false)
                }
            }
        }
        .padding(.horizontal, 22)
    }

    private var formMediaPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("support.attach"))
                        .font(.system(.footnote, weight: .semibold)).foregroundStyle(AppTheme.textSecondary)
                    Text(loc("support.attach_sub"))
                        .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary.opacity(0.6))
                }
                Spacer()
                Text("\(selectedImages.count)/3")
                    .font(.system(.caption, weight: .medium)).foregroundStyle(AppTheme.textSecondary)
            }
            mediaThumbnailRow
        }
        .padding(.horizontal, 22)
    }

    private var mediaThumbnailRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(selectedImages.enumerated()), id: \.offset) { i, img in
                    thumbnailItem(image: img, index: i)
                }
                if selectedImages.count < 3 { addPhotoButton }
            }
        }
    }

    @ViewBuilder
    private func thumbnailItem(image img: UIImage, index i: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(uiImage: img).resizable().scaledToFill()
                .frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: AppRadius.sm))
            Button {
                withAnimation(.spring(response: 0.3)) {
                    if selectedImages.indices.contains(i) { selectedImages.remove(at: i) }
                }
            } label: {
                ZStack {
                    Circle().fill(Color.black.opacity(0.55)).frame(width: 22, height: 22)
                    Image(systemName: "xmark").font(.system(.caption2, weight: .bold)).imageScale(.small).foregroundStyle(.white)
                }
            }
.accessibilityLabel(loc("a11y.remove_image"))
            .offset(x: 5, y: -5)
        }
    }

    private var addPhotoButton: some View {
        let dashPattern: [CGFloat] = [5]
        return PhotosPicker(selection: $pickerItems, maxSelectionCount: 3 - selectedImages.count, matching: .images) {
            VStack(spacing: 6) {
                Image(systemName: "camera.fill").font(.system(.body)).foregroundStyle(BrandTint.current.chosenInk)
                Text(loc("support.add_photo")).font(.system(.caption2, weight: .medium)).foregroundStyle(BrandTint.current.chosenInk)
            }
            .frame(width: 80, height: 80)
            .background(BrandTint.current.mark.opacity(0.06), in: RoundedRectangle(cornerRadius: AppRadius.sm))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.sm).strokeBorder(BrandTint.current.mark.opacity(0.35),
                style: StrokeStyle(lineWidth: 1.5, dash: dashPattern)))
        }
        .onChange(of: pickerItems) { _, items in loadImages(from: items) }
    }

    private var formSendButton: some View {
        let buttonColor: Color = canSend ? AppTheme.accent : AppTheme.textSecondary.opacity(0.3)
        return Button { Task { await submit() } } label: {
            sendButtonLabel.background(buttonColor, in: RoundedRectangle(cornerRadius: AppRadius.lg))
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!canSend)
        .padding(.horizontal, 22)
    }

    @ViewBuilder
    private var sendButtonLabel: some View {
        HStack(spacing: 10) {
            if isSubmitting { ProgressView().tint(AppTheme.onVividFill).scaleEffect(0.9) }
            else { Image(systemName: "paperplane.fill").font(.system(.callout)) }
            Text(isSubmitting ? loc("support.sending") : loc("support.send")).font(.system(.callout, weight: .bold))
        }
        .foregroundStyle(AppTheme.onVividFill).frame(maxWidth: .infinity).padding(.vertical, 16)
    }

    private var sentView: some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle().fill(AppTheme.accent.opacity(0.12)).frame(width: 90, height: 90)
                Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(AppTheme.accent)
            }
            VStack(spacing: 10) {
                Text(loc("support.submitted")).font(.system(.title2, weight: .bold)).foregroundStyle(AppTheme.textPrimary)
                Text(loc("support.submitted_sub"))
                    .font(.system(.subheadline)).foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
            }
            Button { onDone() } label: {
                Text(loc("common.done")).font(.system(.callout, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .brandFilled(in: RoundedRectangle(cornerRadius: AppRadius.lg))
            }
            .buttonStyle(ScaleButtonStyle()).padding(.horizontal, 32)
            Spacer()
        }
    }

    // MARK: Helpers

    private func loadImages(from items: [PhotosPickerItem]) {
        Task {
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let img  = UIImage(data: data) else { continue }
                await MainActor.run { if selectedImages.count < 3 { selectedImages.append(img) } }
            }
            await MainActor.run { pickerItems = [] }
        }
    }

    private func submit() async {
        guard !subject.isEmpty, !message.isEmpty else { return }
        await MainActor.run { isSubmitting = true; errorMsg = nil }
        do {
            _ = try await FirebaseSupportService.shared.submitTicket(
                category: category.rawValue, subject: subject, message: message, images: selectedImages)
            HapticManager.shared.success()
            // ✅ Notify user their ticket was successfully created
            await MainActor.run {
                NotificationManager.shared.postTicketCreated(subject: subject)
                withAnimation(.spring(response: 0.5)) { submitted = true }
            }
        } catch {
            await MainActor.run {
                errorMsg = String(format: loc("support.send_failed"), UserFacingError.message(error))
                HapticManager.shared.error()
            }
        }
        await MainActor.run { isSubmitting = false }
    }
}

// MARK: - Ticket Thread View

struct TicketThreadView: View {
    let ticket: SupportTicket

    @Environment(\.dismiss) private var dismiss
    @State private var replies:          [SupportReply]    = []
    /// Screenshots, loaded when the thread opens (see fetchMedia).
    @State private var media:            [String]          = []
    @State private var isLoading         = true
    @State private var fullscreenBase64: IdentifiableString?
    @State private var liveStatus: String = ""
    @State private var statusChangeAnim  = false
    // ✅ User reply composer
    @State private var replyText         = ""
    @State private var isSending         = false
    @State private var sendError:        String?

    private var currentStatus: String { liveStatus.isEmpty ? ticket.status : liveStatus }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.bg.ignoresSafeArea()
                if isLoading { ProgressView().tint(AppTheme.accent) } else { threadBody }
            }
            .navigationTitle(ticket.subject)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.bg, for: .navigationBar)
            .doneToolbar { dismiss() }
        }
        // Separate from the task below so screenshots don't hold up the replies.
        .task { media = await FirebaseSupportService.shared.fetchMedia(for: ticket) }
        .task {
            liveStatus = ticket.status
            do {
                replies = try await FirebaseSupportService.shared.fetchReplies(ticketId: ticket.id)
            } catch {
                // The live listener below may still bring them.
                CrashReporter.recordSDK(error, at: "support.fetch_replies")
                print("[DiPo] replies not fetched: \(error.localizedDescription)")
            }
            isLoading = false
            await FirebaseSupportService.shared.markRepliesRead(ticketId: ticket.id)
            // Closed before the replies arrived: nothing left to listen for.
            guard !Task.isCancelled else { return }
            // Live updates for new replies AND status changes, until it closes.
            await FirebaseSupportService.shared.listenToTicket(
                ticketId: ticket.id,
                onReplyAdded: { newReplies in replies = newReplies },
                onStatusChanged: { newStatus in
                    withAnimation(.spring(response: 0.5)) {
                        liveStatus       = newStatus
                        statusChangeAnim = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        statusChangeAnim = false
                    }
                }
            )
        }
        // The listeners outlive the view otherwise, and every change to the
        // ticket would still be read, for nobody, until the app quits.
        .onDisappear { FirebaseSupportService.shared.stopTicketListener() }
        .sheet(item: $fullscreenBase64) { item in FullscreenImageView(base64String: item.value) }
    }

    private var threadBody: some View {
        VStack(spacing: 0) {
            // Messages scroll
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    ticketMetaHeader
                    userBubble(text: ticket.message, date: ticket.createdAt,
                               mediaBase64: media,
                               category: SupportCategory(rawValue: ticket.category) ?? .other)
                    ForEach(replies) { reply in
                        if reply.isAdmin { adminBubble(reply) } else { userReplyBubble(reply) }
                    }
                    statusFooter
                    Spacer(minLength: 20)
                }
                .padding(.top, 16)
                .containerRelativeFrame(.horizontal)
            }

            // ✅ Reply composer — always visible unless ticket is closed
            if currentStatus != "closed" {
                replyComposer
            }
        }
    }

    // MARK: - Reply Composer

    private var replyComposer: some View {
        VStack(spacing: 0) {
            Divider().background(AppTheme.cardMid)

            VStack(spacing: 10) {
                if let err = sendError {
                    InlineBanner(tone: .error, message: err)
                        .padding(.horizontal, 16)
                }

                HStack(alignment: .bottom, spacing: 10) {
                    // Text field
                    ZStack(alignment: .topLeading) {
                        if replyText.isEmpty {
                            Text(loc("support.write_reply"))
                                .font(.system(.subheadline))
                                .foregroundStyle(AppTheme.textSecondary.opacity(0.5))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }
                        TextEditor(text: $replyText)
                            .font(.system(.subheadline))
                            .foregroundStyle(AppTheme.textPrimary)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 38, maxHeight: 100)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.lg))
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.lg).stroke(AppTheme.cardMid, lineWidth: 1))

                    // Send button
                    Button {
                        Task { await sendReply() }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      ? AppTheme.cardMid : AppTheme.accent)
                                .frame(width: 36, height: 36)
                            if isSending {
                                ProgressView().tint(.white).scaleEffect(0.7)
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.system(.subheadline, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
.accessibilityLabel(loc("a11y.send"))
                    .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 10)
            .background(AppTheme.cardDark)
        }
    }

    private func sendReply() async {
        let msg = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return }
        await MainActor.run { isSending = true; sendError = nil }
        do {
            try await FirebaseSupportService.shared.submitUserReply(
                ticketId: ticket.id, message: msg)
            HapticManager.shared.success()
            await MainActor.run { replyText = "" }
        } catch {
            await MainActor.run {
                sendError = String(format: loc("support.send_failed"), UserFacingError.message(error))
                HapticManager.shared.error()
            }
        }
        await MainActor.run { isSending = false }
    }

    // MARK: - Ticket meta header with live status + progress

    private var ticketMetaHeader: some View {
        let cat    = SupportCategory(rawValue: ticket.category) ?? .other
        let status = TicketStatusConfig.from(currentStatus)

        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(cat.color.opacity(0.12)).frame(width: 40, height: 40)
                    Image(systemName: cat.icon).font(.system(.callout)).foregroundStyle(cat.color)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(cat.displayLabel)
                            .font(.system(.footnote, weight: .semibold)).foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        // Live status badge — pulses when it just changed
                        HStack(spacing: 4) {
                            Circle().fill(status.color).frame(width: 6, height: 6)
                                .scaleEffect(statusChangeAnim ? 1.5 : 1)
                                .animation(.easeInOut(duration: 0.4).repeatCount(3, autoreverses: true), value: statusChangeAnim)
                            Text(status.label)
                                .font(.system(.caption2, weight: .semibold)).foregroundStyle(status.color)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(status.color.opacity(0.12), in: Capsule())
                        .scaleEffect(statusChangeAnim ? 1.05 : 1)
                        .animation(.spring(response: 0.4), value: statusChangeAnim)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "calendar").font(.system(.caption2)).imageScale(.small)
                        Text(String(format: loc("support.opened"), ticket.createdAt.displayDateShort))
                            .font(.system(.caption2))
                    }
                    .foregroundStyle(AppTheme.textSecondary)
                }
            }

            // Progress track
            progressTrack(step: TicketStatusConfig.from(currentStatus).step)
        }
        .padding(14)
        .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(AppTheme.cardMid, lineWidth: 1))
        .padding(.horizontal, 22)
    }

    @ViewBuilder
    private func progressTrack(step: Int) -> some View {
        let steps: [(icon: String, label: String)] = [
            ("tray.fill",             loc("support.submitted_step")),
            ("checkmark.circle.fill", loc("support.answered")),
            ("archivebox.fill",       loc("support.closed")),
        ]
        // One dot per state: 0 submitted, 1 answered, 2 closed. No arithmetic,
        // because there is nothing to translate any more.
        let activeUpTo = step

        HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                let active = i <= activeUpTo
                let isCurrent = i == activeUpTo
                VStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .fill(active ? AppTheme.accent : AppTheme.cardMid)
                            .frame(width: 22, height: 22)
                        if isCurrent && step < 2 {
                            Circle()
                                .stroke(AppTheme.accent.opacity(0.3), lineWidth: 3)
                                .frame(width: 28, height: 28)
                        }
                        Image(systemName: s.icon)
                            .font(.system(.caption2, weight: .bold)).imageScale(.small)
                            .foregroundStyle(active ? AppTheme.onVividFill : AppTheme.textSecondary.opacity(0.4))
                    }
                    Text(s.label)
                        .font(.system(.caption2, weight: isCurrent ? .bold : .regular))
                        .foregroundStyle(active ? (isCurrent ? AppTheme.accent : AppTheme.textSecondary) : AppTheme.textSecondary.opacity(0.4))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                if i < steps.count - 1 {
                    Rectangle()
                        .fill(i < activeUpTo ? AppTheme.accent : AppTheme.cardMid)
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 16)
                        .animation(.spring(response: 0.6).delay(Double(i) * 0.1), value: activeUpTo)
                }
            }
        }
        .animation(.spring(response: 0.5), value: step)
    }

    // MARK: Status footer message

    private var statusFooter: some View {
        let status = TicketStatusConfig.from(currentStatus)
        let message: String
        let icon: String
        switch currentStatus {
        case "answered":
            message = loc("support.footer.answered")
            icon    = "checkmark.circle"
        case "closed":
            message = loc("support.footer.closed")
            icon    = "archivebox"
        default:
            message = loc("support.footer.open")
            icon    = "clock"
        }
        return HStack(spacing: 8) {
            Image(systemName: icon).font(.system(.caption)).foregroundStyle(status.color)
            Text(message).font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
        }
        .padding(.horizontal, 22)
        .animation(.spring(response: 0.4), value: currentStatus)
    }

    // MARK: Bubbles

    @ViewBuilder
    private func userBubble(text: String, date: Date, mediaBase64: [String], category: SupportCategory) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack {
                Spacer(minLength: 50)
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 6) {
                        Text(loc("support.you")).font(.system(.caption2, weight: .semibold)).foregroundStyle(AppTheme.textSecondary)
                        Text(date.displayDateTimeShort)
                            .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                    }
                    Text(text).font(.system(.subheadline)).foregroundStyle(AppTheme.onVividFill).lineSpacing(4)
                        .padding(14)
                        .background(category.color, in: RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous))
                    if !mediaBase64.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(Array(mediaBase64.enumerated()), id: \.offset) { _, b64 in
                                bubbleThumbnail(base64: b64)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
    }

    @ViewBuilder
    private func bubbleThumbnail(base64: String) -> some View {
        if let data  = Data(base64Encoded: base64),
           let uiImg = UIImage(data: data) {
            Image(uiImage: uiImg).resizable().scaledToFill()
                .frame(width: 80, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.sm))
                .onTapGesture { fullscreenBase64 = IdentifiableString(value: base64) }
        } else {
            RoundedRectangle(cornerRadius: AppRadius.sm).fill(AppTheme.cardMid).frame(width: 80, height: 80)
                .overlay(Image(systemName: "photo.badge.exclamationmark").font(.system(.title2)).foregroundStyle(AppTheme.textSecondary))
        }
    }

    @ViewBuilder
    private func adminBubble(_ reply: SupportReply) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle().fill(AppTheme.accent.opacity(0.15)).frame(width: 36, height: 36)
                Image(systemName: "headphones").font(.system(.subheadline)).foregroundStyle(AppTheme.accent)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(loc("support.staff")).font(.system(.caption2, weight: .semibold)).foregroundStyle(AppTheme.accent)
                    Text(reply.createdAt.displayDateTimeShort)
                        .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                    if !reply.isReadByUser { Circle().fill(AppTheme.accent).frame(width: 6, height: 6) }
                }
                Text(reply.message).font(.system(.subheadline)).foregroundStyle(AppTheme.textPrimary).lineSpacing(4)
                    .padding(14)
                    .background(AppTheme.cardDark, in: RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.md).stroke(AppTheme.accent.opacity(0.2), lineWidth: 1))
            }
            Spacer(minLength: 50)
        }
        .padding(.horizontal, 22)
    }

    @ViewBuilder
    private func userReplyBubble(_ reply: SupportReply) -> some View {
        HStack {
            Spacer(minLength: 50)
            VStack(alignment: .trailing, spacing: 4) {
                Text(DateFormatterCache.styles(date: .medium, time: .short)
                        .string(from: reply.createdAt))
                    .font(.system(.caption2)).foregroundStyle(AppTheme.textSecondary)
                Text(reply.message).font(.system(.subheadline)).foregroundStyle(AppTheme.onVividFill).lineSpacing(4)
                    .padding(14)
                    .background(AppTheme.accentFill, in: RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous))
            }
        }
        .padding(.horizontal, 22)
    }
}

// MARK: - Fullscreen Image View

struct FullscreenImageView: View {
    let base64String: String
    @Environment(\.dismiss) private var dismiss

    private var image: UIImage? {
        guard let data = Data(base64Encoded: base64String) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let img = image {
                Image(uiImage: img).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").font(.system(size: 40)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                ZStack {
                    Circle().fill(Color.white.opacity(0.15)).frame(width: 36, height: 36)
                    Image(systemName: "xmark").font(.system(.footnote, weight: .semibold)).foregroundStyle(.white)
                }
            }
.accessibilityLabel(loc("a11y.close"))
.hitTarget(36)
            .padding(20)
        }
    }
}
