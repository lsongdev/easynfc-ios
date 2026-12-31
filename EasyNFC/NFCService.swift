import Foundation
import CoreExtendedNFC

/// App-facing orchestration only. All NFC sessions and NDEF codecs live in swift-nfc.
@MainActor
final class NFCService {
    static let shared = NFCService()
    private let manager = NFCSessionManager()
    private var busy = false

    private init() {}

    func read() async throws -> NFCTag {
        guard !busy else { throw NFCError.scanInProgress }
        busy = true
        defer { busy = false }
        do {
            let (info, transport) = try await manager.scan(message: "Hold your iPhone near an NFC tag")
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
                    card.records = try await ndef.readNativeNDEF()?.records.map(NFCRecord.init(from:)) ?? []
                }
            }
            if card.supportsNDEF != true { card.category = .unknown }
            try Task.checkCancellation()
            manager.setAlertMessage("Card read successfully")
            manager.invalidate()
            return card
        } catch { throw manager.invalidateAfterFailure(error) }
    }

    func write(records: [NFCRecord]) async throws {
        guard !busy else { throw NFCError.scanInProgress }
        let message = try records.ndefMessage()
        busy = true
        defer { busy = false }
        do {
            let (_, transport) = try await manager.scan(message: "Hold your iPhone near a writable NDEF tag")
            guard let ndef = transport as? any NDEFTagTransporting else { throw NFCError.tagNotSupported }
            try await ndef.writeNativeNDEF(message)
            manager.setAlertMessage("Successfully wrote to tag")
            manager.invalidate()
        } catch { throw manager.invalidateAfterFailure(error) }
    }
}
