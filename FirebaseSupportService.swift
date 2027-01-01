import SwiftUI
import FirebaseFirestore
import FirebaseMessaging
import FirebaseAuth

// MARK: - Models

struct SupportTicket: Identifiable, Codable {
    let id: String
    let userId: String
    let userName: String?
    let userEmail: String?
    let userPlan: String
    let category: String
    let subject: String
    let message: String
    // Screenshots. Tickets filed before the media subcollection carry them
    // inline here; newer ones leave this empty and store them under
    // support_tickets/{id}/media, loaded only when the ticket is opened
    // (fetchMedia) — see submitTicket for why.
    let mediaBase64: [String]
    /// How many screenshots the ticket has, wherever they are stored.
    let mediaCount: Int
    var status: String           // "open" | "answered" | "closed"
    var hasUnreadReply: Bool
    let createdAt: Date
    var updatedAt: Date
}

struct SupportReply: Identifiable, Codable {
    let id: String
    let message: String
    let isAdmin: Bool
    let createdAt: Date
    var isReadByUser: Bool
}

// MARK: - Firebase Support Service
//
// Firestore schema:
//   support_tickets/{ticketId}
//     userId, userName, userEmail, userPlan, category, subject, message,
//     mediaCount: Int,         ← screenshots, stored in media/ below
//     mediaBase64: [String],   ← older tickets only: the screenshots inline
//     status: "open"|"answered"|"closed",
//     hasUnreadReply: Bool, createdAt, updatedAt
//
//   support_tickets/{ticketId}/media/{index}
//     data: String (base64 JPEG), index: Int
//
//   support_tickets/{ticketId}/replies/{replyId}
//     message: String, isAdmin: Bool, createdAt, isReadByUser: Bool
//
// Image budget: 3 images × 600px wide × quality 0.3 ≈ 50–120KB each ≈ ~360KB total.
// Well within Firestore's 1MB document limit.
//
// Admin workflow (Firebase Console → Firestore → support_tickets → [ticket doc]):
//   → replies subcollection → Add document:
//     { message: "Your reply", isAdmin: true, isReadByUser: false, createdAt: <serverTimestamp> }
//   → Also update parent doc: { status: "answered", hasUnreadReply: true }

@Observable
final class FirebaseSupportService {
    static let shared = FirebaseSupportService()
    private init() {}

    // ✅ Regular let — FirebaseApp.configure() is called first in DiPoApp.init()
    // before any view renders and before this singleton is first accessed.
    private let db = Firestore.firestore()

    var tickets: [SupportTicket] = []
    var isLoading = false
    var fetchError: String?      // ← shown in UI so user can see what went wrong

    // MARK: - Maintenance Mode (admin-controlled global gate)
    //
    // Mirrors a single Firestore doc `app_config/maintenance`:
    //   { enabled: Bool, title: String, message: String }
    // When `enabled` is true the app shows a full-screen blocking page instead
    // of the main UI (DiPo/CoverWindow.swift). A real-time listener flips it the moment
    // the admin toggles it — no app restart needed.
    var isUnderMaintenance = false
    var maintenanceTitle   = ""
    var maintenanceMessage = ""
    private var maintenanceListener: ListenerRegistration?

    /// Attach the real-time maintenance listener. Safe to call repeatedly. Reads
    /// a single app-wide config doc; requires a Firebase Auth session (anonymous
    /// is established at launch), same as the other listeners here.
    func startListeningForMaintenance() {
        // The rules refuse the read without a sign-in. At the first launch
        // RootView gets here before the anonymous one lands; AppDelegate calls
        // again once it has.
        guard Auth.auth().currentUser != nil else { return }
        maintenanceListener?.remove()
        maintenanceListener = db.collection("app_config").document("maintenance")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                // A read that fails opens the app, as before: it must not shut
                // everyone out. Firestore ends the listener, so maintenance
                // can't reach this phone until the next launch: worth knowing.
                if let error {
                    CrashReporter.recordSDK(error, at: "maintenance.listen")
                    print("[DiPo] maintenance listener error: \(error.localizedDescription)")
                }
                let data = snapshot?.data()
                let enabled = (data?["enabled"] as? Bool) ?? false
                let title   = (data?["title"]   as? String) ?? ""
                let message = (data?["message"] as? String) ?? ""
                Task { @MainActor in
                    withAnimation(.easeInOut(duration: 0.3)) {
                        self.isUnderMaintenance = enabled
                    }
                    self.maintenanceTitle   = title
                    self.maintenanceMessage = message
                }
            }
    }

    // MARK: - Submit Ticket

    func submitTicket(
        category: String,
        subject: String,
        message: String,
        images: [UIImage]
    ) async throws -> String {
        let ticketId = UUID().uuidString
        // Support requires login. The UI gates this at the entry point
        // (Profile → Contact Support prompts sign-in when logged out), but we
        // also enforce it here so a ticket is never created without an
        // authenticated user — that guarantees an account the reply can route
        // to, and (via Firebase) an email address for confirmations.
        guard let userId = UserSession.shared.userID else {
            throw NSError(domain: "DiPo", code: 401, userInfo: [
                NSLocalizedDescriptionKey: loc("support.login_required")
            ])
        }

        // Firestore rules require request.auth != null. A user whose Apple/
        // Google Firebase sign-in didn't persist (e.g. right after a
        // logout→login, where the anonymous launch-fallback hasn't re-run)
        // would otherwise hit "Missing or insufficient permissions". Guarantee
        // a Firebase session before writing.
        if Auth.auth().currentUser == nil {
            _ = try? await Auth.auth().signInAnonymously()
        }

        // Encode images to Base64 inline — no Storage bucket needed.
        // Each image is resized to max 600px wide then JPEG-compressed at 0.3
        // to stay well under Firestore's 1MB document size limit.
        var mediaBase64: [String] = []
        for img in images {
            if let encoded = encodeImageForFirestore(img) {
                mediaBase64.append(encoded)
            }
        }

        // Warn if images were provided but ALL failed to encode (corrupt data, etc.)
        if !images.isEmpty && mediaBase64.isEmpty {
            throw NSError(domain: "DiPo", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Screenshots couldn't be processed. Try again or send without attachments."
            ])
        }

        // The document's shape lives in ticketData, shared with the tests.
        let data = Self.ticketData(
            userId: userId,
            uid: Auth.auth().currentUser?.uid ?? "",
            plan: PremiumManager.shared.plan.label,
            category: category, subject: subject, message: message,
            mediaCount: mediaBase64.count,
            name: resolvedName, email: resolvedEmail,
            fcmToken: UserDefaults.standard.string(forKey: "dipo_fcm_token"))

        // The screenshots go in their own documents, not inline. Inline, every
        // screenshot rode along whenever the ticket list loaded — up to ~0.7 MB
        // a ticket, on every visit to Support and every push-token refresh —
        // for a list that only shows whether a ticket has any. Now they are
        // downloaded once, when that ticket is opened. The ticket goes first:
        // the rules for media/ check the parent ticket's owner.
        let ticketRef = db.collection("support_tickets").document(ticketId)
        do {
            try await ticketRef.setData(data)
        } catch {
            CrashReporter.recordSDK(error, at: "support.create")
            print("[DiPo] ticket not created: \(error.localizedDescription)")
            throw error
        }
        for (index, encoded) in mediaBase64.enumerated() {
            do {
                try await ticketRef.collection("media").document(String(index))
                    .setData(["data": encoded, "index": index])
            } catch {
                CrashReporter.recordSDK(error, at: "support.media_upload")
                print("[DiPo] ticket media \(index) upload failed: \(error.localizedDescription)")
            }
        }

        // Fire-and-forget: ask the worker to email (1) the admin inbox a "new
        // ticket" notification (always) and (2) the user a fixed-text
        // confirmation. The confirmation goes to the email Apple/Google
        // verified for this account, read from the ID token sent with the
        // request, never to the ticket's userEmail (which can be typed in, so
        // it could be anyone's). Without a token there is no confirmation. The
        // worker stamps an idempotency flag so a replay sends nothing more.
        Task.detached { await Self.sendTicketCreatedEmail(ticketId: ticketId) }

        return ticketId
    }

    /// Ask the worker to send the "ticket received" confirmation email.
    /// Best-effort: any failure is logged and swallowed — it must never
    /// surface as a ticket-submission error.
    nonisolated static func sendTicketCreatedEmail(ticketId: String) async {
        let urlStr = "https://dipo-receipt-scanner.fahmi-aquinas.workers.dev/api/send-email"
        guard let url = URL(string: urlStr) else { return }
        let locale = await MainActor.run { LanguageManager.shared.current.rawValue }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The ID token proves which account filed the ticket and carries its
        // verified email, the only address the confirmation may go to.
        for (field, value) in await WorkerAuth.headers() {
            req.setValue(value, forHTTPHeaderField: field)
        }
        let payload: [String: Any] = [
            "kind": "ticket_created",
            "ticketId": ticketId,
            "locale": locale,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        do {
            _ = try await URLSession.shared.data(for: req)
        } catch {
            CrashReporter.recordSDK(error, at: "support.created_email")
            print("[DiPo] ticket_created email failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Update FCM token on all open tickets when token refreshes

    /// `changed` is false on the usual launch, when FCM hands back the same
    /// token as before. Copying it onto every ticket then meant downloading
    /// all of them — old tickets with their inline screenshots — and writing
    /// each one, on every app open, to change nothing. The admin panel reads
    /// device_tokens first now, so the tickets only need the new token when
    /// there is one.
    func updateFCMToken(_ token: String, changed: Bool) async {
        let userId = UserSession.shared.userID ?? "anonymous"
        guard userId != "anonymous" else { return }
        // The per-user registry is one small write, and also carries the
        // plan, language and email the admin panel targets by.
        guard changed else {
            await registerDeviceToken(token)
            return
        }
        // The person's tickets, found the way the Support screen finds them.
        if AccountReconnect.isBound, let uid = Auth.auth().currentUser?.uid {
            do {
                let snap = try await Self.ticketsQuery(in: db, uid: uid).getDocuments()
                for doc in snap.documents {
                    try? await doc.reference.updateData(["fcmToken": token])
                }
            } catch {
                CrashReporter.recordSDK(error, at: "push.token_on_tickets")
                print("[DiPo] updateFCMToken error: \(error)")
            }
        }
        // Also keep the per-user device-token registry fresh.
        await registerDeviceToken(token)
    }

    // MARK: - Device Token Registry (admin push targeting)
    //
    // Firestore schema:
    //   device_tokens/{userId}
    //     fcmToken:  String   ← FCM registration token (admin pushes to this)
    //     userName:  String?
    //     plan:      String   ← "free" | "royal" (rawValue, for segmenting)
    //     locale:    String   ← "en" | "id" (so admin can localize copy)
    //     platform:  "ios"
    //     updatedAt: serverTimestamp
    //
    // The admin website looks a user up here (or queries the whole
    // collection for a broadcast) and sends an FCM push to `fcmToken`.
    //
    // Unlike `updateFCMToken` (which only touches tickets the user filed),
    // this registers EVERY signed-in user — so admins can reach users who
    // never contacted support.

    /// Detach this device's push token from an account at sign-out.
    ///
    /// Without this the token stays under `device_tokens/{userId}` forever: sign
    /// out, hand the phone to someone else who signs in, and the previous
    /// account's pushes still land on this device (the new account registers the
    /// same token under its own id — both docs then point here). Must run BEFORE
    /// Auth.signOut(), while the write is still authenticated.
    func unregisterDeviceToken(userId: String) async {
        do {
            try await db.collection("device_tokens").document(userId).updateData([
                "fcmToken":  FieldValue.delete(),
                "updatedAt": FieldValue.serverTimestamp(),
            ])
            print("[DiPo] device_tokens/\(userId) token detached ✓")
        } catch {
            CrashReporter.recordSDK(error, at: "push.unregister")
            print("[DiPo] unregisterDeviceToken error: \(error)")
        }
    }

    /// Best display name for this account: live session value, else the Firebase
    /// user. Returns nil when we genuinely have nothing — callers must OMIT the
    /// key rather than write null (see the warning on `registerDeviceToken`).
    var resolvedName: String? {
        let local = (UserSession.shared.displayName ?? "").trimmingCharacters(in: .whitespaces)
        if !local.isEmpty { return local }
        let auth = (Auth.auth().currentUser?.displayName ?? "").trimmingCharacters(in: .whitespaces)
        return auth.isEmpty ? nil : auth
    }

    /// Same idea for the email address.
    var resolvedEmail: String? {
        let local = (UserSession.shared.email ?? "").trimmingCharacters(in: .whitespaces)
        if !local.isEmpty { return local }
        let auth = (Auth.auth().currentUser?.email ?? "").trimmingCharacters(in: .whitespaces)
        return auth.isEmpty ? nil : auth
    }

    /// Write/refresh this device's push token under `device_tokens/{userId}`.
    /// No-op for anonymous (not-signed-in) users — an anon doc can't be
    /// targeted anyway.
    ///
    /// ⚠️ Never write `x as Any` here. This is a merge:true write that runs on
    /// EVERY launch, and a nil optional serialises to NULL — which merge happily
    /// writes. That silently wiped `userName`/`email` off the doc on each launch,
    /// breaking admin-panel broadcast emails for anyone whose session values
    /// hadn't loaded. Omit the key instead; merge then preserves what's there.
    func registerDeviceToken(_ token: String) async {
        guard let userId = UserSession.shared.userID else {
            print("[DiPo] registerDeviceToken skipped — not signed in")
            return
        }
        var data: [String: Any] = [
            // Field name MUST be `fcmToken` — the admin panel reads exactly
            // that key. Renaming it silently breaks admin push targeting.
            "fcmToken":  token,
            // The document id is the SOCIAL id (Apple/Google subject), which
            // nothing in a request can be checked against — so today any
            // signed-in user who learns another account's social id can
            // overwrite its push token. Writing the Firebase uid is what makes
            // ownership provable; the rule that enforces it can only be turned
            // on once enough installs are writing this field, or older builds
            // lose the ability to register at all.
            "uid":       Auth.auth().currentUser?.uid ?? "",
            "plan":      PremiumManager.shared.plan.rawValue,   // "free" | "royal"
            "locale":    LanguageManager.shared.current.rawValue,
            "platform":  "ios",
            "updatedAt": FieldValue.serverTimestamp(),
        ]
        if let name = resolvedName { data["userName"] = name }
        // Email enables the admin panel to send broadcast emails. Stored here
        // (in addition to on each ticket) so broadcasts — which target
        // device_tokens, not tickets — can reach users by email.
        if let mail = resolvedEmail { data["email"] = mail }
        do {
            // merge:true — keeps the doc if it exists, just refreshes fields.
            try await db.collection("device_tokens")
                .document(userId)
                .setData(data, merge: true)
            print("[DiPo] device_tokens/\(userId) registered ✓")
        } catch {
            CrashReporter.recordSDK(error, at: "push.register")
            print("[DiPo] registerDeviceToken error: \(error)")
        }
    }

    /// The email the user typed in Profile, on their `device_tokens` doc for
    /// the admin panel's broadcast emails. Written on its own so it doesn't
    /// wait for a push token, which `registerDeviceToken` needs.
    func saveEmailForBroadcasts(_ email: String) async {
        guard let userId = UserSession.shared.userID, ContactEmail.isValid(email) else { return }
        do {
            try await db.collection("device_tokens").document(userId).setData([
                "email": email,
                "uid": Auth.auth().currentUser?.uid ?? "",
                "updatedAt": FieldValue.serverTimestamp(),
            ], merge: true)
        } catch {
            CrashReporter.recordSDK(error, at: "push.token_email")
            print("[DiPo] device_tokens email save failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Unity Savings — user registry (F0)
    //
    // Foundation for collaborative "Tabungan Bersama" goals: so another user
    // can invite you by DiPo ID, your account must be discoverable. We register:
    //   users/{firebaseUid}  → { dipoID, socialUserID, displayName, plan, ... }
    //   dipoIndex/{dipoID}   → { uid: firebaseUid, socialUserID, ... }
    //
    // Keyed by the Firebase Auth uid so Firestore security rules
    // (request.auth.uid == uid) can enforce ownership. `socialUserID` is kept as
    // a field because push targeting still uses device_tokens/{socialUserID}.
    // `dipoIndex` is the reverse lookup that turns a typed DiPo ID into an
    // account during the invite flow.

    /// Register/refresh this user's public profile + DiPo-ID index. Safe to call
    /// repeatedly (merge). No-op until both a social identity and a Firebase Auth
    /// session exist — it retries on the next launch/login otherwise.
    func registerUserProfile() async {
        guard let socialID = UserSession.shared.userID,
              let dipoID   = UserSession.shared.dipoID else { return }
        guard let uid = Auth.auth().currentUser?.uid else {
            // Firebase sign-in hasn't settled yet — retried on next launch.
            print("[DiPo] registerUserProfile skipped — no Firebase uid yet")
            return
        }
        var profile: [String: Any] = [
            "dipoID":       dipoID,
            "socialUserID": socialID,
            "plan":         PremiumManager.shared.plan.rawValue,   // "free" | "royal"
            "platform":     "ios",
            "updatedAt":    FieldValue.serverTimestamp(),
        ]

        // Only write displayName when we actually have one.
        //
        // This used to be `"displayName": UserSession.shared.displayName as Any`,
        // which serialises to NULL whenever the session name is missing (Apple
        // hands the name over only on the first authorization). merge:true does
        // NOT skip explicit nulls — it writes them — so every launch wiped the
        // profile's name back to null, including names fixed by hand.
        let localName = (UserSession.shared.displayName ?? "").trimmingCharacters(in: .whitespaces)
        let authName  = (Auth.auth().currentUser?.displayName ?? "").trimmingCharacters(in: .whitespaces)
        let resolved  = localName.isEmpty ? authName : localName
        if !resolved.isEmpty { profile["displayName"] = resolved }

        do {
            try await db.collection("users").document(uid).setData(profile, merge: true)
            try await db.collection("dipoIndex").document(dipoID).setData([
                "uid":          uid,
                "socialUserID": socialID,
                "updatedAt":    FieldValue.serverTimestamp(),
            ], merge: true)

            // No name on this device? Adopt whatever the profile already holds
            // (including a value set by hand in the console) so invites and
            // member rows stop falling back to "Someone"/"Member".
            if resolved.isEmpty,
               let snap = try? await db.collection("users").document(uid).getDocument(),
               let serverName = (snap.data()?["displayName"] as? String)?.trimmingCharacters(in: .whitespaces),
               !serverName.isEmpty {
                await MainActor.run { UserSession.shared.adoptDisplayName(serverName) }
            }
            print("[DiPo] users/\(uid) + dipoIndex/\(dipoID) registered ✓ (name='\(resolved.isEmpty ? "—" : resolved)')")
        } catch {
            CrashReporter.recordSDK(error, at: "profile.register")
            print("[DiPo] registerUserProfile error: \(error)")
        }
    }

    /// Actively fetch the current FCM token from Firebase Messaging and
    /// register it. Prefer this over trusting the UserDefaults cache —
    /// `Messaging.token()` returns the live token (or triggers generation
    /// if APNs is ready), so a returning user who logged in before the
    /// token-refresh callback fired still gets registered.
    ///
    /// Call on login AND on app launch (for already-signed-in users — the
    /// userID `.onChange` doesn't fire when the value is restored from
    /// Keychain at launch, so launch needs its own explicit call).
    func registerCurrentDeviceToken() async {
        guard UserSession.shared.userID != nil else { return }
        // F0: piggy-back the Unity Savings user registry on the same triggers
        // (login + launch) so it stays in sync without new call sites.
        await registerUserProfile()
        do {
            let token = try await Messaging.messaging().token()
            UserDefaults.standard.set(token, forKey: "dipo_fcm_token")
            await registerDeviceToken(token)
        } catch {
            // APNs not ready yet (capability missing, simulator, or token
            // still in flight). Fall back to whatever is cached; the
            // token-refresh callback will register later when it arrives.
            CrashReporter.recordSDK(error, at: "push.fcm_token")
            print("[DiPo] Messaging.token() failed: \(error)")
            if let cached = UserDefaults.standard.string(forKey: "dipo_fcm_token") {
                await registerDeviceToken(cached)
            }
        }
    }

    // MARK: - Image Encoder (Firestore-safe)

    /// Resizes to max 600px wide, then progressively reduces JPEG quality
    /// until the encoded size is under 180KB — ensuring the full ticket
    /// document stays well within Firestore's 1MB limit for up to 3 images.
    private func encodeImageForFirestore(_ image: UIImage) -> String? {
        let maxWidth: CGFloat = 600
        let scale    = image.size.width > maxWidth ? maxWidth / image.size.width : 1.0
        let newSize  = CGSize(width: image.size.width * scale,
                              height: image.size.height * scale)

        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized  = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }

        // Progressive compression — start at 0.5, step down until under 180KB.
        // Covers large iPhone screenshots (typically 800KB+ raw) without silent failure.
        let qualities: [CGFloat] = [0.5, 0.35, 0.2, 0.1]
        let maxBytes = 180_000

        for quality in qualities {
            guard let data = resized.jpegData(compressionQuality: quality) else { continue }
            if data.count < maxBytes {
                print("[DiPo] Image encoded at quality \(quality): \(data.count) bytes")
                return data.base64EncodedString()
            }
        }

        // Last resort: resize down further to 300px and compress hard
        let tinySize  = CGSize(width: min(newSize.width, 300),
                               height: min(newSize.height, 300 * newSize.height / newSize.width))
        let tinyRenderer = UIGraphicsImageRenderer(size: tinySize)
        let tiny = tinyRenderer.image { _ in resized.draw(in: CGRect(origin: .zero, size: tinySize)) }
        guard let data = tiny.jpegData(compressionQuality: 0.1),
              data.count < maxBytes else {
            print("[DiPo] Image could not be compressed to fit Firestore limit, skipping")
            return nil
        }
        print("[DiPo] Image encoded at fallback tiny: \(data.count) bytes")
        return data.base64EncodedString()
    }

    // MARK: - Fetch Tickets for current user

    func fetchTickets() async {
        // Tickets are found by the Firebase account (uid), so the rules can
        // keep everyone else's out of reach. Only an account that carries the
        // person's Apple/Google login has a uid that is reliably theirs; the
        // Support screen asks to confirm it first (ContactAdminSheet).
        guard AccountReconnect.isBound, let socialID = UserSession.shared.userID,
              let uid = Auth.auth().currentUser?.uid else {
            await MainActor.run { tickets = []; isLoading = false }
            return
        }
        await MainActor.run { isLoading = true; fetchError = nil }
        await claimTickets(uid: uid, socialID: socialID)
        do {
            // Sorted client-side: see ticketsQuery.
            let snap = try await Self.ticketsQuery(in: db, uid: uid).getDocuments()
            let decoded = snap.documents
                .compactMap { decodeTicket($0) }
                .sorted { $0.updatedAt > $1.updatedAt }   // newest first, client-side
            await MainActor.run { tickets = decoded }
        } catch {
            await MainActor.run {
                fetchError = Self.fetchErrorMessage(error)
                CrashReporter.recordSDK(error, at: "support.fetch")
                print("[DiPo Support] fetchTickets failed: \(error)")
            }
        }
        await MainActor.run { isLoading = false }
    }

    // MARK: - Tickets follow their owner to this account

    static let claimURL = URL(string: "https://dipo-receipt-scanner.fahmi-aquinas.workers.dev/api/support/claim-tickets")!
    private static let claimedKey = "support_tickets_claimed_uid"

    /// What is remembered once a claim worked: this Firebase account and
    /// whose tickets it took (by DiPo ID, not the raw Apple/Google id). Once
    /// per pair is enough, since every new ticket is written with the uid.
    static func claimMark(uid: String, socialID: String) -> String {
        "\(uid):\(UserSession.dipoID(from: socialID))"
    }

    static func needsClaim(remembered: String?, uid: String, socialID: String) -> Bool {
        remembered != claimMark(uid: uid, socialID: socialID)
    }

    static func claimBody(socialID: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["socialUserID": socialID])
    }

    /// Tickets are filed under the Apple/Google id (`userId`) and the uid of
    /// the session that filed them. A reinstall brings a new uid, and tickets
    /// from before the app wrote one have none, so they are moved to this
    /// account before listing by uid. The Worker does it on the proof in the
    /// ID token (dipo-backend support.js). If it can't be reached, the app
    /// does the same itself while the rules still let a session list by
    /// `userId`; once they don't, that step finds nothing and does no harm.
    func claimTickets(uid: String, socialID: String, force: Bool = false) async {
        let defaults = UserDefaults.standard
        guard force || Self.needsClaim(remembered: defaults.string(forKey: Self.claimedKey),
                                       uid: uid, socialID: socialID) else { return }
        var claimed = await claimViaWorker(socialID: socialID)
        if !claimed { claimed = await claimDirectly(uid: uid, socialID: socialID) }
        if claimed {
            defaults.set(Self.claimMark(uid: uid, socialID: socialID), forKey: Self.claimedKey)
        }
    }

    private func claimViaWorker(socialID: String) async -> Bool {
        var req = URLRequest(url: Self.claimURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in await WorkerAuth.headers() { req.setValue(value, forHTTPHeaderField: field) }
        req.httpBody = Self.claimBody(socialID: socialID)
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 200 { print("[DiPo Support] claim-tickets answered \(status)") }
            return status == 200
        } catch {
            CrashReporter.recordSDK(error, at: "support.claim")
            print("[DiPo Support] claim-tickets failed: \(error.localizedDescription)")
            return false
        }
    }

    private func claimDirectly(uid: String, socialID: String) async -> Bool {
        do {
            let snap = try await db.collection("support_tickets")
                .whereField("userId", isEqualTo: socialID)
                .getDocuments()
            for doc in snap.documents where (doc.data()["uid"] as? String) != uid {
                try await doc.reference.updateData(["uid": uid])
            }
            return true
        } catch {
            return false
        }
    }

    /// What the Support screen says when tickets can't be fetched. Never the
    /// raw error: Firestore's text is English and technical ("Failed to get
    /// document because the client is offline."), and on a patchy signal
    /// being offline is by far the likeliest cause, so that case gets its own
    /// reassuring line.
    static func fetchErrorMessage(_ error: Error) -> String {
        UserFacingError.connectivity(error) != nil
            ? loc("support.load_error_offline")
            : UserFacingError.message(error)
    }

    // MARK: - Fetch Replies for a ticket

    // MARK: - User sends a reply to an existing ticket

    func submitUserReply(ticketId: String, message: String) async throws {
        let batch = db.batch()

        // Add reply document
        let replyRef = db.collection("support_tickets")
            .document(ticketId)
            .collection("replies")
            .document()
        batch.setData([
            "message":      message,
            "isAdmin":      false,
            "isReadByUser": true,
            "createdAt":    FieldValue.serverTimestamp()
        ], forDocument: replyRef)

        // Reopen ticket so admin sees a new message
        let ticketRef = db.collection("support_tickets").document(ticketId)
        batch.updateData([
            "status":         "open",
            "hasUnreadReply": false,
            "updatedAt":      FieldValue.serverTimestamp()
        ], forDocument: ticketRef)

        do {
            try await batch.commit()
        } catch {
            CrashReporter.recordSDK(error, at: "support.reply")
            print("[DiPo] reply not sent: \(error.localizedDescription)")
            throw error
        }

        // Refresh local list so ticket shows "Open" again
        await fetchTickets()
    }

    /// A ticket's screenshots, in the order they were attached. Old tickets
    /// carry them inline and need no fetch. They never change once written,
    /// so the local cache is tried first and the network only when it misses.
    func fetchMedia(for ticket: SupportTicket) async -> [String] {
        if !ticket.mediaBase64.isEmpty || ticket.mediaCount == 0 { return ticket.mediaBase64 }
        let ref = db.collection("support_tickets").document(ticket.id).collection("media")
        let decode: (QuerySnapshot) -> [String] = { snap in
            snap.documents
                .sorted { ($0.data()["index"] as? Int ?? 0) < ($1.data()["index"] as? Int ?? 0) }
                .compactMap { $0.data()["data"] as? String }
        }
        if let cached = try? await ref.getDocuments(source: .cache),
           cached.documents.count >= ticket.mediaCount {
            return decode(cached)
        }
        guard let snap = try? await ref.getDocuments() else { return [] }
        return decode(snap)
    }

    func fetchReplies(ticketId: String) async throws -> [SupportReply] {
        let snap = try await db.collection("support_tickets")
            .document(ticketId)
            .collection("replies")
            .order(by: "createdAt", descending: false)
            .getDocuments()
        return snap.documents.compactMap { decodeReply($0) }
    }

    // MARK: - Mark admin replies as read

    func markRepliesRead(ticketId: String) async {
        do {
            let snap = try await db.collection("support_tickets")
                .document(ticketId)
                .collection("replies")
                .whereField("isAdmin",      isEqualTo: true)
                .whereField("isReadByUser", isEqualTo: false)
                .getDocuments()

            let batch = db.batch()
            for doc in snap.documents {
                batch.updateData(["isReadByUser": true], forDocument: doc.reference)
            }
            try await batch.commit()

            try await db.collection("support_tickets")
                .document(ticketId)
                .updateData(["hasUnreadReply": false])

            await fetchTickets()
        } catch {
            // Left unread, the reply keeps its badge and its push count.
            CrashReporter.recordSDK(error, at: "support.mark_read")
            print("[Support] markRepliesRead error: \(error)")
        }
    }

    // Ticket-reply notifications are no longer driven by a `support_tickets`
    // listener here. The admin panel writes each reply to
    // `user_notifications/{userId}/items` (picked up by
    // startListeningForAdminNotifications → the bell) AND fires an FCM push
    // (the lock-screen banner). Running a second listener that posted its own
    // push + bell entry double-delivered every reply, so it was removed.

    func stopListening() {
        adminNotifListener?.remove()
        adminNotifListener = nil
    }

    // MARK: - Admin Broadcast Listener (guaranteed in-app delivery)
    //
    // Firestore schema (what the app reads):
    //   user_notifications/{userId}/items/{autoId}
    //     title         String
    //     body          String   (also accepts "message")
    //     icon          String?  SF Symbol, default "megaphone.fill"
    //     iconColorHex  String?  default "#A78BFA"
    //     createdAt     Timestamp  (also accepts "sentAt"/"timestamp"/"date",
    //                               and number/string forms)
    //
    // Why this exists alongside FCM: an FCM push is fire-and-forget — swipe
    // the banner and it's gone, never reaching the bell. Firestore docs
    // PERSIST. This listener attaches on every app open; its initial
    // snapshot replays every doc, so anything the admin wrote while the
    // app was closed lands in the bell the moment the user opens the app.
    //
    // De-dup: a per-user Set of already-consumed doc IDs in UserDefaults.
    // A doc is delivered once, then its ID is remembered. The set is pruned
    // to only IDs that still exist so it can't grow unbounded. A 7-day
    // recency cutoff keeps a fresh install from replaying ancient
    // broadcasts (older docs are marked consumed silently).
    //
    // The field handling is deliberately lenient — the admin web panel is a
    // separate codebase, so we accept the common field-name variants rather
    // than silently dropping a notification on a key typo.

    private var adminNotifListener: ListenerRegistration?

    func startListeningForAdminNotifications() {
        guard let userId = UserSession.shared.userID else { return }
        adminNotifListener?.remove()

        let consumedKey = "admin_notif_consumed_\(userId)"

        adminNotifListener = db.collection("user_notifications")
            .document(userId)
            .collection("items")
            .addSnapshotListener { snapshot, error in
                if let error {
                    CrashReporter.recordSDK(error, at: "notifications.listen")
                    print("[DiPo] admin notif listener error: \(error.localizedDescription)")
                    return
                }
                guard let docs = snapshot?.documents else { return }
                print("[DiPo] admin notif listener: \(docs.count) doc(s) in user_notifications/\(userId)/items")

                var consumed = Set(UserDefaults.standard.stringArray(forKey: consumedKey) ?? [])
                let cutoff  = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? .distantPast
                let liveIDs = Set(docs.map(\.documentID))

                // Oldest-first so the bell ends up chronological.
                let items = docs.map { doc -> (id: String, date: Date, data: [String: Any]) in
                    let data = doc.data()
                    return (doc.documentID, Self.extractDate(from: data) ?? Date(), data)
                }.sorted { $0.date < $1.date }

                // Separate deliverable notifications from silent skips.
                // Silent skips (too old, no content) can be consumed immediately.
                // Real notifications: consumed is saved INSIDE the Task, AFTER post()
                // runs — this prevents the bug where consumed is persisted to UserDefaults
                // before the Task executes and the app is terminated, permanently losing
                // the notification (consumed but never shown).
                var toPost: [(id: String, icon: String, hex: String, title: String, body: String, imageUrl: String?, linkUrl: String?, kind: String?)] = []
                var silentConsumed: Set<String> = []

                for item in items {
                    guard !consumed.contains(item.id) else { continue }

                    guard item.date >= cutoff else {
                        silentConsumed.insert(item.id)
                        continue
                    }

                    let title = (item.data["title"] as? String) ?? ""
                    let body  = (item.data["body"] as? String)
                             ?? (item.data["message"] as? String) ?? ""
                    guard !title.isEmpty || !body.isEmpty else {
                        print("[DiPo] admin notif \(item.id) skipped — no title/body")
                        silentConsumed.insert(item.id)
                        continue
                    }
                    let icon     = (item.data["icon"] as? String) ?? "megaphone.fill"
                    let hex      = (item.data["iconColorHex"] as? String) ?? "#A78BFA"
                    // Lenient field names — admin panel is a separate codebase.
                    let imageUrl = (item.data["imageUrl"] as? String)
                                ?? (item.data["image"] as? String)
                                ?? (item.data["imageURL"] as? String)
                    let linkUrl  = (item.data["linkUrl"] as? String)
                                ?? (item.data["link"] as? String)
                                ?? (item.data["url"] as? String)
                    // Category — lets the app render some notifications
                    // distinctly (e.g. "ticket_reply" shows concisely).
                    let kind     = (item.data["type"] as? String)
                                ?? (item.data["kind"] as? String)
                    // Bilingual: the admin panel sends a fixed-language title
                    // for support replies ("DiPo Support membalas"). Override
                    // it with a string localized to the user's CURRENT app
                    // language so EN users don't see Indonesian (and vice
                    // versa). The body stays the agent's actual reply text.
                    let displayTitle = (kind == "ticket_reply")
                        ? loc("notif.support_replied_push")
                        : title
                    print("[DiPo] admin notif queued → bell: \(displayTitle)")
                    toPost.append((item.id, icon, hex, displayTitle, body, imageUrl, linkUrl, kind))
                }

                // Persist silent-consumed IDs immediately (no async work needed).
                consumed.formUnion(silentConsumed)
                consumed.formIntersection(liveIDs)
                UserDefaults.standard.set(Array(consumed), forKey: consumedKey)

                guard !toPost.isEmpty else { return }

                // Post notifications and save their consumed IDs AFTER post() runs.
                //
                // pushToDevice:false on purpose. For admin broadcasts, the
                // Cloudflare Worker already fires an FCM push (which iOS
                // shows as a banner via willPresent). If we ALSO let
                // post() fire its own local push, the user sees the same
                // notification banner twice — once from FCM, once from
                // the local fallback. The Firestore listener's job here
                // is to guarantee the BELL entry; the banner is owned by
                // the FCM path.
                Task { @MainActor in
                    for entry in toPost {
                        NotificationManager.shared.post(AppNotificationItem(
                            icon: entry.icon, iconColorHex: entry.hex,
                            title: entry.title.isEmpty ? entry.body : entry.title,
                            body:  entry.title.isEmpty ? "" : entry.body,
                            time: loc("notif.time.now"), isUrgent: true,
                            imageUrl: entry.imageUrl, linkUrl: entry.linkUrl,
                            kind: entry.kind
                        ), pushToDevice: false)
                    }
                    // Save consumed only now — guarantees no notification is permanently
                    // lost due to app termination between enqueue and execution.
                    var saved = Set(UserDefaults.standard.stringArray(forKey: consumedKey) ?? [])
                    saved.formUnion(toPost.map(\.id))
                    saved.formIntersection(liveIDs)
                    UserDefaults.standard.set(Array(saved), forKey: consumedKey)
                }
            }
    }

    /// Best-effort timestamp extraction. The admin panel might write the
    /// time under any of several keys and in any of several encodings —
    /// accept them all rather than drop the notification.
    private static func extractDate(from data: [String: Any]) -> Date? {
        for key in ["createdAt", "sentAt", "timestamp", "date", "time"] {
            if let ts = data[key] as? Timestamp { return ts.dateValue() }
            if let d  = data[key] as? Date      { return d }
            // Epoch number — seconds vs milliseconds auto-detected.
            if let n  = data[key] as? Double {
                return Date(timeIntervalSince1970: n > 1_000_000_000_000 ? n / 1000 : n)
            }
            if let n  = data[key] as? Int {
                let d = Double(n)
                return Date(timeIntervalSince1970: d > 1_000_000_000_000 ? d / 1000 : d)
            }
            // ISO-8601 string.
            if let s = data[key] as? String, let d = ISO8601DateFormatter().date(from: s) {
                return d
            }
        }
        return nil
    }

    // MARK: - Per-ticket live listener (used by TicketThreadView)
    // Watches both replies subcollection AND the parent ticket doc for status changes.
    // Calls onReplyAdded when new replies arrive, onStatusChanged when admin updates status.

    private var ticketDocListener: ListenerRegistration?
    private var ticketRepliesListener: ListenerRegistration?

    func listenToTicket(
        ticketId: String,
        onReplyAdded: @escaping ([SupportReply]) -> Void,
        onStatusChanged: @escaping (String) -> Void
    ) async {
        // Remove any previous per-ticket listeners
        ticketDocListener?.remove()
        ticketRepliesListener?.remove()

        // Listen to parent doc for status changes
        ticketDocListener = db.collection("support_tickets")
            .document(ticketId)
            .addSnapshotListener { [weak self] snap, error in
                if let error {
                    CrashReporter.recordSDK(error, at: "support.listen_ticket")
                    print("[DiPo] ticket listener error: \(error.localizedDescription)")
                }
                guard let self, let data = snap?.data() else { return }
                let newStatus = data["status"] as? String ?? "open"
                let subject   = data["subject"] as? String ?? "Your ticket"

                // Only fire notification if status actually changed
                if let old = tickets.first(where: { $0.id == ticketId }),
                   old.status != newStatus {
                    Task { @MainActor in
                        NotificationManager.shared.postTicketStatusChanged(
                            subject:   subject,
                            newStatus: newStatus
                        )
                    }
                }
                onStatusChanged(newStatus)
            }

        // Listen to replies subcollection
        ticketRepliesListener = db.collection("support_tickets")
            .document(ticketId)
            .collection("replies")
            .order(by: "createdAt", descending: false)
            .addSnapshotListener { snap, error in
                if let error {
                    CrashReporter.recordSDK(error, at: "support.listen_replies")
                    print("[DiPo] replies listener error: \(error.localizedDescription)")
                }
                guard let docs = snap?.documents else { return }
                let replies = docs.compactMap { d -> SupportReply? in
                    let data = d.data()
                    return SupportReply(
                        id:           d.documentID,
                        message:      data["message"]      as? String ?? "",
                        isAdmin:      data["isAdmin"]      as? Bool   ?? false,
                        createdAt:    (data["createdAt"] as? Timestamp)?.dateValue() ?? Date(),
                        isReadByUser: data["isReadByUser"] as? Bool   ?? false
                    )
                }
                onReplyAdded(replies)
            }
    }

    func stopTicketListener() {
        ticketDocListener?.remove()
        ticketRepliesListener?.remove()
        ticketDocListener     = nil
        ticketRepliesListener = nil
    }

    // MARK: - Decoders

    private func decodeTicket(_ doc: QueryDocumentSnapshot) -> SupportTicket? {
        Self.decodeTicket(id: doc.documentID, data: doc.data())
    }

    // MARK: - The ticket on the wire
    //
    // What a ticket looks like in Firestore, written and read in one place.
    // The Support screen, the push-token refresh and FirebaseEmulatorTests
    // all go through these, so the test round-trips exactly what the app
    // sends and reads.

    /// A new ticket's document. Same rule as registerDeviceToken: resolve, and
    /// omit rather than write null. A null userEmail means the worker has no
    /// one to send the ticket confirmation to, and the admin panel shows a
    /// nameless ticket.
    static func ticketData(userId: String, uid: String, plan: String,
                           category: String, subject: String, message: String,
                           mediaCount: Int, name: String?, email: String?,
                           fcmToken: String?) -> [String: Any] {
        var data: [String: Any] = [
            "userId":         userId,
            // Same reason as `registerDeviceToken`: the ticket is keyed by a
            // social id, so read/update/delete cannot be pinned to its owner
            // until the uid is on the document.
            "uid":            uid,
            "userPlan":       plan,
            "category":       category,
            "subject":        subject,
            "message":        message,
            "mediaCount":     mediaCount,
            "status":         "open",
            "hasUnreadReply": false,
            "createdAt":      FieldValue.serverTimestamp(),
            "updatedAt":      FieldValue.serverTimestamp()
        ]
        if let name { data["userName"] = name }
        if let email { data["userEmail"] = email }
        // FCM token so the admin panel can push device notifications.
        if let fcmToken, !fcmToken.isEmpty { data["fcmToken"] = fcmToken }
        return data
    }

    /// The person's own tickets: those carrying their Firebase uid. No
    /// .order(by:) — with the filter it would need a composite index; callers
    /// sort client-side.
    static func ticketsQuery(in db: Firestore, uid: String) -> Query {
        db.collection("support_tickets").whereField("uid", isEqualTo: uid)
    }

    static func decodeTicket(id: String, data d: [String: Any]) -> SupportTicket {
        SupportTicket(
            id:             id,
            userId:         d["userId"]         as? String ?? "",
            userName:       d["userName"]        as? String,
            userEmail:      d["userEmail"]       as? String,
            userPlan:       d["userPlan"]        as? String ?? "Free",
            category:       d["category"]        as? String ?? "",
            subject:        d["subject"]         as? String ?? "",
            message:        d["message"]         as? String ?? "",
            mediaBase64:    d["mediaBase64"]     as? [String] ?? [],
            mediaCount:     d["mediaCount"] as? Int ?? (d["mediaBase64"] as? [String])?.count ?? 0,
            status:         d["status"]          as? String ?? "open",
            hasUnreadReply: d["hasUnreadReply"]  as? Bool ?? false,
            createdAt:      (d["createdAt"] as? Timestamp)?.dateValue() ?? Date(),
            updatedAt:      (d["updatedAt"] as? Timestamp)?.dateValue() ?? Date()
        )
    }

    private func decodeReply(_ doc: QueryDocumentSnapshot) -> SupportReply? {
        let d = doc.data()
        return SupportReply(
            id:           doc.documentID,
            message:      d["message"]      as? String ?? "",
            isAdmin:      d["isAdmin"]      as? Bool   ?? false,
            createdAt:    (d["createdAt"] as? Timestamp)?.dateValue() ?? Date(),
            isReadByUser: d["isReadByUser"] as? Bool   ?? false
        )
    }
}

// MARK: - Helper: Identifiable String (for sheet binding)

struct IdentifiableString: Identifiable {
    let id    = UUID()
    let value: String
}
