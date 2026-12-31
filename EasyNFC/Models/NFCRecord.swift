import Foundation
import CoreExtendedNFC

/// A locally editable NDEF record. Preserve the legacy JSON keys and raw binary type.
struct NFCRecord: Identifiable, Codable {
    var id = UUID()
    var format: UInt8 = NDEFTypeNameFormat.wellKnown.rawValue
    var type: String = "T"
    var rawType: Data?
    var identifier = Data()
    var payload = Data()

    init() {}

    init(from record: NDEFRecord) {
        format = record.typeNameFormat.rawValue
        type = String(data: record.type, encoding: .utf8) ?? record.type.hexString
        rawType = record.type
        identifier = record.identifier
        payload = record.payload
    }

    var libraryRecord: NDEFRecord? {
        guard let format = NDEFTypeNameFormat(rawValue: format) else { return nil }
        return NDEFRecord(typeNameFormat: format, type: rawType ?? Data(type.utf8), identifier: identifier, payload: payload)
    }

    var displayType: String { libraryRecord?.displayType ?? "Unknown" }
    var displayContent: String {
        guard let record = libraryRecord else { return payload.hexString }
        switch record.parsedPayload {
        case let .text(_, text): return text
        case let .uri(uri): return uri
        default: return record.displayValue
        }
    }
    var displayFormat: String {
        switch NDEFTypeNameFormat(rawValue: format) {
        case .empty: return "Empty"
        case .wellKnown: return "NFC Well Known"
        case .mimeMedia: return "Media"
        case .absoluteURI: return "Absolute URI"
        case .external: return "NFC External"
        case .unknown: return "Unknown"
        case .unchanged: return "Unchanged"
        case .reserved, nil: return "Reserved"
        }
    }
    var isURI: Bool {
        guard let record = libraryRecord, case .uri = record.parsedPayload else { return false }
        return true
    }

    var canEdit: Bool {
        guard let value = libraryRecord else { return false }
        switch value.parsedPayload {
        case .text, .uri: return value.typeNameFormat == .wellKnown
        case .mime: return String(data: payload, encoding: .utf8) != nil
        default: return false
        }
    }

    private mutating func replace(with record: NDEFRecord) {
        format = record.typeNameFormat.rawValue
        type = String(data: record.type, encoding: .utf8) ?? record.type.hexString
        rawType = record.type
        payload = record.payload
    }
    mutating func writeText(_ content: String, language: String = "en") { replace(with: .text(content, languageCode: language)) }
    mutating func writeLink(_ link: String) { replace(with: .uri(link)) }
    mutating func writeMedia(_ content: String) { replace(with: .mime(type: type, data: Data(content.utf8))) }
}

extension Array where Element == NFCRecord {
    func ndefMessage() throws -> NDEFMessage {
        let records = try map { record in
            guard let value = record.libraryRecord else { throw NFCError.invalidParameter("Invalid record format") }
            return value
        }
        let message = NDEFMessage(records: records)
        _ = try message.validatedData()
        return message
    }
}
