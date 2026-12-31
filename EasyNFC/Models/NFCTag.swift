import Foundation
import CoreExtendedNFC

/// A saved card or NDEF draft. Local identity is separate from the scanned UID.
struct NFCTag: Identifiable, Codable {
    var id = UUID()
    var uid = Data()
    var name = ""
    var isWritable: Bool?
    var memorySize = 0
    var timestamp = Date()
    var records: [NFCRecord] = []
    var isoStandard = ""
    var tagFamily = ""
    var supportsNDEF: Bool?

    var serialNumber: String { uid.hexString }
    var specification: String { isoStandard.isEmpty ? "Unknown" : isoStandard }
    var family: String { tagFamily.isEmpty ? "Unknown" : tagFamily }
    var applicationType: String {
        if uid.isEmpty { return "NDEF draft" }
        if canEditNDEF { return "NDEF" }
        return "Card"
    }
    var canEditNDEF: Bool { uid.isEmpty || (supportsNDEF ?? (isWritable != nil || !records.isEmpty)) }
    var usedSize: Int { (try? records.ndefMessage().validatedData().count) ?? 0 }
    var displayTime: String { timestamp.formatted(date: .abbreviated, time: .shortened) }

    enum CodingKeys: String, CodingKey {
        case id = "localID", uid = "id", name, isWritable, memorySize, timestamp, records, isoStandard, tagFamily, supportsNDEF
    }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        uid = try values.decodeIfPresent(Data.self, forKey: .uid) ?? Data()
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        isWritable = try values.decodeIfPresent(Bool.self, forKey: .isWritable)
        memorySize = try values.decodeIfPresent(Int.self, forKey: .memorySize) ?? 0
        timestamp = try values.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
        records = try values.decodeIfPresent([NFCRecord].self, forKey: .records) ?? []
        isoStandard = try values.decodeIfPresent(String.self, forKey: .isoStandard) ?? ""
        tagFamily = try values.decodeIfPresent(String.self, forKey: .tagFamily) ?? ""
        supportsNDEF = try values.decodeIfPresent(Bool.self, forKey: .supportsNDEF)
    }
    static let uriPrefixes = NDEFRecord.uriPrefixMap
    static func dataToHexString(_ data: Data) -> String { data.hexDump }
}
