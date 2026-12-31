import Foundation
import CoreExtendedNFC
import OSLog

/// App-facing orchestration only. All NFC sessions and NDEF codecs live in swift-nfc.
@MainActor
final class NFCService {
    static let shared = NFCService()
    private let manager = NFCSessionManager()
    private var busy = false
    private var amiiboCatalog: [AmiiboInfo]?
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
            var publicModelID: String?
            // Only the detected Type 2 family is eligible for the optional product probe.
            if transport is MiFareTransport, info.type == .mifareUltralight {
                phase = "identifying-type2-chip"
                card.nfcForumType = "Type 2"
                if let version = try await optionalMetadata({ try await CoreExtendedNFC.getUltralightVersion(transport: transport) }),
                   let chip = Type2Chip(version: version) {
                    card.chipModel = chip.type.description
                    card.tagFamily = chip.type.family.description
                    card.chipUserMemoryBytes = chip.userBytes
                    // For non-NDEF NTAG215 only, read the public collectible model
                    // identifier, not a memory dump or application/save-game data.
                    // No authentication and no write operations.
                    if chip.type == .ntag215, card.supportsNDEF == false {
                        phase = "reading-public-model-identifier"
                        if let id = try await optionalMetadata({ try await CoreExtendedNFC.fastReadUltralightPages(
                            from: 21, to: 22, transport: transport
                        ) }), id.count == 8 {
                            publicModelID = id.hexString
                        }
                    }
                }
            }
            try Task.checkCancellation()
            manager.setAlertMessage("Card read successfully")
            manager.invalidate()
            logger.notice("NFC read finished")
            // Finish the RF session before doing any catalogue work. Download only
            // the public catalogue and match locally; never transmit UID/tag bytes.
            if let publicModelID, let entry = await lookupAmiibo(publicModelID) {
                card.category = .amiibo
                card.amiibo = entry
                card.name = entry.name
            }
            return card
        } catch {
            let failure = manager.invalidateAfterFailure(error)
            if let alert = NFCFailure.presentation(for: failure, writing: false) {
                logger.notice("NFC read failed: phase=\(phase, privacy: .public) category=\(alert.title, privacy: .public)")
            }
            throw failure
        }
    }

    private func optionalMetadata<T>(_ read: () async throws -> T) async throws -> T? {
        do { return try await read() }
        catch NFCError.invalidResponse(_) { return nil }
        catch NFCError.unsupportedOperation(_) { return nil }
        catch NFCError.tagNotSupported { return nil }
        // CoreNFC reports NAK/unsupported optional commands as connection loss.
        // The main card read has already completed; retain that information.
        catch NFCError.tagConnectionLost { return nil }
        catch NFCError.tagLocked { return nil }
    }

    private func lookupAmiibo(_ id: String) async -> AmiiboInfo? {
        if let amiiboCatalog { return AmiiboInfo.match(id, in: amiiboCatalog) }
        do {
            let url = URL(string: "https://amiiboapi.org/api/amiibo/")!
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            struct CatalogResponse: Decodable { let amiibo: [AmiiboInfo] }
            let catalog = try JSONDecoder().decode(CatalogResponse.self, from: data).amiibo
            amiiboCatalog = catalog
            return AmiiboInfo.match(id, in: catalog)
        } catch {
            logger.notice("Public Amiibo catalogue unavailable")
            return nil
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

/// Nominal user memory for confirmed, recognised Type 2 products.
/// Not free space, NDEF payload capacity, or a write permission.
struct Type2Chip {
    let type: CardType
    let userBytes: Int

    init?(version: UltralightVersionResponse) {
        guard version.header == 0, version.vendorID == 4,
              version.majorVersion == 1, version.protocolType == 3 else { return nil }
        switch version.cardType {
        case .ntag210, .mifareUltralightEV1_MF0UL11: userBytes = 48
        case .ntag212, .mifareUltralightEV1_MF0UL21: userBytes = 128
        case .ntag213: userBytes = 144
        case .ntag215: userBytes = 504
        case .ntag216: userBytes = 888
        default: return nil
        }
        type = version.cardType
    }
}
