import Foundation
import CoreExtendedNFC
import OSLog

/// App-facing orchestration only. All NFC sessions and NDEF codecs live in swift-nfc.
@MainActor
final class NFCService {
    static let shared = NFCService()
    private let manager = NFCSessionManager()
    private var busy = false
    private let logger = Logger(subsystem: "me.lsong.easynfc", category: "NFCSession")

    private init() {}

    func read() async throws -> NFCTag {
        guard !busy else { throw NFCError.scanInProgress }
        busy = true
        defer { busy = false }
        var phase = "waiting-for-tag"
        logger.notice("NFC read started")
        do {
            let (info, transport) = try await manager.scan(message: "Hold your iPhone near an NFC tag")
            phase = "identifying-tag"
            var card = NFCTag()
            card.uid = info.uid
            // Report only the detected technology; do not infer the card's purpose from the UID.
            switch transport {
            case is MiFareTransport:
                card.isoStandard = "ISO 14443-A"
                card.tagFamily = info.type.family == .mifareClassic ? "MIFARE (unconfirmed)" : info.type.description
            case is ISO7816Transport:
                card.isoStandard = "ISO 7816"
                card.tagFamily = "ISO 7816 card"
            case is ISO15693Transport:
                card.isoStandard = "ISO 15693"
                card.tagFamily = info.type.description
            case is FeliCaTransport:
                card.isoStandard = "ISO 18092"
                card.tagFamily = info.type.description
            default: break
            }
            if let ndef = transport as? any NDEFTagTransporting {
                phase = "checking-ndef-status"
                let status: NDEFTagStatus
                do { status = try await ndef.queryNDEFStatus() }
                catch NFCError.unsupportedOperation(_) { status = .unsupported }
                catch NFCError.tagNotSupported { status = .unsupported }
                switch status {
                case .unsupported: card.supportsNDEF = false
                    card.category = .unknown
                case let .readOnly(capacity):
                    card.supportsNDEF = true; card.isWritable = false; card.memorySize = capacity
                case let .readWrite(capacity):
                    card.supportsNDEF = true; card.isWritable = true; card.memorySize = capacity
                }
                if card.supportsNDEF == true {
                    phase = "reading-ndef"
                    card.records = try await ndef.readNativeNDEF()?.records.map(NFCRecord.init(from:)) ?? []
                }
            }
            if card.supportsNDEF != true { card.category = .unknown }
            try Task.checkCancellation()
            manager.setAlertMessage("Card read successfully")
            manager.invalidate()
            logger.notice("NFC read finished")
            return card
        } catch {
            let failure = manager.invalidateAfterFailure(error)
            if let alert = NFCFailure.presentation(for: failure, writing: false) {
                logger.notice("NFC read failed: phase=\(phase, privacy: .public) category=\(alert.title, privacy: .public)")
            }
            throw failure
        }
    }

    func write(records: [NFCRecord]) async throws {
        guard !busy else { throw NFCError.scanInProgress }
        let message = try records.ndefMessage()
        busy = true
        defer { busy = false }
        var phase = "waiting-for-tag"
        logger.notice("NFC write started")
        do {
            let (_, transport) = try await manager.scan(message: "Hold your iPhone near a writable NDEF tag")
            guard let ndef = transport as? any NDEFTagTransporting else { throw NFCError.tagNotSupported }
            phase = "writing-ndef"
            try await ndef.writeNativeNDEF(message)
            manager.setAlertMessage("Successfully wrote to tag")
            manager.invalidate()
            logger.notice("NFC write finished")
        } catch {
            let failure = manager.invalidateAfterFailure(error)
            if let alert = NFCFailure.presentation(for: failure, writing: true) {
                logger.notice("NFC write failed: phase=\(phase, privacy: .public) category=\(alert.title, privacy: .public)")
            }
            throw failure
        }
    }
}

/// Present the real error category without guessing the kind of an undetected card.
struct NFCFailure: Equatable {
    let title: String
    let message: String

    static func presentation(for error: Error, writing: Bool) -> NFCFailure? {
        guard !error.isNFCCancellation else { return nil }
        let interrupted = writing ? "Write Interrupted" : "Scan Interrupted"
        let retryHint = writing ? "Check the tag's contents before retrying." : "Try again with a compatible NFC tag, held near the top of your iPhone."
        switch error as? NFCError {
        case .sessionInvalidated?:
            return .init(title: interrupted, message: "The NFC session ended unexpectedly. \(retryHint)\n\n\(error.localizedDescription)")
        case .sessionTimeout?:
            return .init(title: "NFC Timeout", message: "The NFC session timed out. \(retryHint)")
        case .tagConnectionLost?:
            return .init(title: "Connection Lost", message: "The connection to the tag was lost. \(writing ? retryHint : "Hold the tag still and try again.")")
        case .systemBusy?, .scanInProgress?:
            return .init(title: "NFC Busy", message: "Another NFC scan is currently active. Try again when it finishes.")
        case .nfcNotAvailable?:
            return .init(title: "NFC Unavailable", message: "NFC is not available on this device right now.")
        case .tagNotSupported?, .tagNotNDEFFormatted?:
            return .init(title: "Tag Not Supported", message: error.localizedDescription)
        case .tagLocked?:
            return .init(title: "Tag Is Read-Only", message: error.localizedDescription)
        case .ndefCapacityExceeded?:
            return .init(title: "Not Enough Space", message: error.localizedDescription)
        default:
            return .init(title: "NFC Error", message: error.localizedDescription)
        }
    }
}
