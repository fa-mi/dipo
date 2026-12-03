import Foundation
#if canImport(CoreNFC)
import CoreNFC
#endif

// MARK: - Holding an e-money card to the phone
//
// CoreNFC's half of the e-money reader (the commands are in EMoneyCard).
// iOS shows its own sheet while it looks for a card; DiPo only words it.
//
// As the card comes near, iOS tries the purse applications listed in
// Info.plist (`com.apple.developer.nfc.readersession.iso7816.select-
// identifiers`, written by release.yml from `EMoneyIssuer.allAIDs`) and hands
// over the card with the one that answered. Brizzi has no such application:
// it arrives as a MIFARE DESFire card and is spoken to in DESFire's commands.
//
// Needs the NFC tag-reading entitlement (DiPo.entitlements) and an iPhone 7
// or later. Elsewhere `isAvailable` is false and the wallet hides the way in.

/// How a scan ended.
enum EMoneyScanOutcome {
    /// The card was read. `tag` says what kind of chip it was, for the report.
    case read(EMoneyRead, tag: String)
    /// A card answered, but as none DiPo knows.
    case unrecognised(log: [String], tag: String)
    /// The person closed the iOS sheet.
    case cancelled
    /// Nothing was read; the words say why.
    case failed(String)
}

final class EMoneyScanner: NSObject {

    static var isAvailable: Bool {
        #if canImport(CoreNFC)
        return NFCTagReaderSession.readingAvailable
        #else
        return false
        #endif
    }

    private var finish: ((EMoneyScanOutcome) -> Void)?

    #if canImport(CoreNFC)
    private var session: NFCTagReaderSession?
    #endif

    /// Opens the iOS sheet and calls `done` once, on the main queue.
    func scan(_ done: @escaping (EMoneyScanOutcome) -> Void) {
        #if canImport(CoreNFC)
        // Typed as optional on purpose: the initialiser is failable in some
        // SDKs and not in others.
        let made: NFCTagReaderSession? = Self.isAvailable
            ? NFCTagReaderSession(pollingOption: .iso14443, delegate: self, queue: .main) : nil
        guard let session = made else {
            done(.failed(loc("emoney.unavailable")))
            return
        }
        finish = done
        session.alertMessage = loc("emoney.scan_alert")
        self.session = session
        session.begin()
        #else
        done(.failed(loc("emoney.unavailable")))
        #endif
    }

    /// Delivers the outcome the first time only: ending the session from
    /// here reports itself as cancelled afterwards, and that must not
    /// replace what was read.
    private func deliver(_ outcome: EMoneyScanOutcome) {
        guard let done = finish else { return }
        finish = nil
        #if canImport(CoreNFC)
        session = nil
        #endif
        done(outcome)
    }
}

#if canImport(CoreNFC)

extension EMoneyScanner: NFCTagReaderSessionDelegate {

    // The session runs on the main queue (`queue: .main` above).

    nonisolated func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    nonisolated func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        MainActor.assumeIsolated {
            let code = (error as? NFCReaderError)?.code
            switch code {
            case .readerSessionInvalidationErrorUserCanceled:
                deliver(.cancelled)
            case .readerSessionInvalidationErrorSessionTimeout:
                deliver(.failed(loc("emoney.scan_timeout")))
            case .readerErrorUnsupportedFeature:
                deliver(.failed(loc("emoney.unavailable")))
            default:
                // A missing entitlement or AID list lands here: worth knowing.
                print("[EMoney] session ended: \(error)")
                CrashReporter.recordSDK(error, at: "emoney.scan")
                deliver(.failed(loc("emoney.scan_failed")))
            }
        }
    }

    nonisolated func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        MainActor.assumeIsolated { detected(tags, in: session) }
    }

    private func detected(_ tags: [NFCTag], in session: NFCTagReaderSession) {
        guard tags.count == 1, let tag = tags.first else {
            session.alertMessage = loc("emoney.scan_many")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { session.restartPolling() }
            return
        }
        Task { @MainActor in
            do {
                try await session.connect(to: tag)
            } catch {
                session.invalidate(errorMessage: loc("emoney.scan_lost"))
                deliver(.failed(loc("emoney.scan_lost")))
                return
            }
            session.alertMessage = loc("emoney.scan_reading")

            let channel: APDUChannel
            let hint: EMoneyIssuer?
            let kind: String
            switch tag {
            case .iso7816(let card):
                channel = ISO7816Channel(tag: card)
                hint = EMoneyIssuer.matching(aid: card.initialSelectedAID)
                kind = "iso7816 \(card.initialSelectedAID)"
            case .miFare(let card):
                channel = MiFareChannel(tag: card)
                hint = card.mifareFamily == .desfire ? .brizzi : nil
                kind = "mifare \(card.mifareFamily.rawValue)"
            default:
                session.invalidate(errorMessage: loc("emoney.scan_unknown"))
                deliver(.unrecognised(log: [], tag: "other"))
                return
            }

            let (read, log) = await EMoneyCardReader.read(channel, first: hint)
            if let read {
                session.alertMessage = loc(read.balance == nil ? "emoney.scan_partial" : "emoney.scan_done")
                session.invalidate()
                deliver(.read(read, tag: kind))
            } else {
                session.invalidate(errorMessage: loc("emoney.scan_unknown"))
                deliver(.unrecognised(log: log, tag: kind))
            }
        }
    }
}

/// ISO 7816 cards: Mandiri e-money, Flazz, TapCash, JakCard.
private struct ISO7816Channel: APDUChannel {
    let tag: NFCISO7816Tag

    func send(_ apdu: APDU) async throws -> APDUResponse {
        let (data, sw1, sw2) = try await tag.sendCommand(apdu: apdu.coreNFC)
        return APDUResponse(data: [UInt8](data), sw1: sw1, sw2: sw2)
    }
}

/// MIFARE cards, DESFire among them: Brizzi.
private struct MiFareChannel: APDUChannel {
    let tag: NFCMiFareTag

    func send(_ apdu: APDU) async throws -> APDUResponse {
        let (data, sw1, sw2) = try await tag.sendMiFareISO7816Command(apdu.coreNFC)
        return APDUResponse(data: [UInt8](data), sw1: sw1, sw2: sw2)
    }
}

private extension APDU {
    /// CoreNFC counts an Le of 00 as 256, and -1 as none.
    var coreNFC: NFCISO7816APDU {
        NFCISO7816APDU(instructionClass: cla, instructionCode: ins, p1Parameter: p1, p2Parameter: p2,
                       data: Data(data), expectedResponseLength: le == 0 ? 256 : le)
    }
}

#endif
