import Foundation
import CoreExtendedNFC

/// Application category is separate from the physical chip family.
enum CardCategory: String, Codable, CaseIterable {
    case ndef, transit, payment, passport, amiibo, unknown

    var title: String {
        switch self {
        case .ndef: return "NDEF"
        case .transit: return "Transit"
        case .payment: return "Payment"
        case .passport: return "Passport"
        case .amiibo: return "Amiibo"
        case .unknown: return "Card"
        }
    }
}

/// Display-only fields for specialized card summaries. Never store full account or document numbers here.
struct CardSummary: Codable, Equatable {
    var issuer: String? = nil
    var maskedReference: String? = nil
    var description: String? = nil
}

/// Public catalogue metadata only; this is not proof of authenticity.
struct AmiiboInfo: Codable, Equatable {
    let head: String
    let tail: String
    let name: String
    let character: String
    let amiiboSeries: String
    let gameSeries: String
    let type: String
    let image: URL?

    var modelID: String { (head + tail).uppercased() }
    var imageURL: URL? {
        guard let image, image.scheme == "https",
              image.host == "raw.githubusercontent.com",
              image.path.hasPrefix("/8bitDream/AmiiboAPI/"),
              image.pathExtension.lowercased() == "png" else { return nil }
        return image
    }

    static func match(_ id: String, in entries: [Self]) -> Self? {
        let matches = entries.filter { $0.modelID == id.uppercased() }
        return matches.count == 1 ? matches.first : nil
    }
}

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
    var category: CardCategory?
    var summary: CardSummary?
    var chipModel: String?
    var chipUserMemoryBytes: Int?
    var nfcForumType: String?
    var amiibo: AmiiboInfo?

    var serialNumber: String { uid.hexString }
    var specification: String { isoStandard.isEmpty ? "Unknown" : isoStandard }
    var family: String { tagFamily.isEmpty ? "Unknown" : tagFamily }
    var chipDescription: String { chipModel ?? family }
    var cardCategory: CardCategory { category ?? ((uid.isEmpty || (supportsNDEF ?? (isWritable != nil || !records.isEmpty))) ? .ndef : .unknown) }
    var applicationType: String { cardCategory == .ndef && uid.isEmpty ? "NDEF draft" : cardCategory.title }
    var canEditNDEF: Bool { cardCategory == .ndef }
    var listReference: String? {
        if cardCategory == .ndef, !uid.isEmpty { return "UID: \(serialNumber)" }
        if let reference = summary?.maskedReference { return reference }
        if cardCategory == .amiibo { return amiibo?.modelID }
        if cardCategory == .unknown, !uid.isEmpty { return "UID: \(serialNumber)" }
        return nil
    }
    var usedSize: Int { (try? records.ndefMessage().validatedData().count) ?? 0 }
    var displayTime: String { timestamp.formatted(date: .abbreviated, time: .shortened) }

    enum CodingKeys: String, CodingKey {
        case id = "localID", uid = "id", name, isWritable, memorySize, timestamp, records, isoStandard, tagFamily, supportsNDEF, category, summary, chipModel, chipUserMemoryBytes, nfcForumType, amiibo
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
        category = try values.decodeIfPresent(CardCategory.self, forKey: .category)
        summary = try values.decodeIfPresent(CardSummary.self, forKey: .summary)
        chipModel = try values.decodeIfPresent(String.self, forKey: .chipModel)
        chipUserMemoryBytes = try values.decodeIfPresent(Int.self, forKey: .chipUserMemoryBytes)
        nfcForumType = try values.decodeIfPresent(String.self, forKey: .nfcForumType)
        amiibo = try values.decodeIfPresent(AmiiboInfo.self, forKey: .amiibo)
    }
    static let uriPrefixes = NDEFRecord.uriPrefixMap
    static func dataToHexString(_ data: Data) -> String { data.hexDump }
}

#if DEBUG
extension NFCTag {
    /// Fictional cards for screenshot and UI design verification only.
    static var previewCards: [NFCTag] {
        var tag = NFCTag()
        tag.name = "Desk tag"
        tag.uid = Data([0x04, 0x12, 0x34, 0x56, 0x78, 0x90, 0xAB])
        tag.isoStandard = "ISO 14443-A"
        tag.tagFamily = "NTAG213"
        tag.supportsNDEF = true
        tag.isWritable = true
        tag.memorySize = 144
        var url = NFCRecord(); url.writeLink("https://example.com")
        var text = NFCRecord(); text.writeText("Hello, NFC!")
        tag.records = [url, text]

        var transit = NFCTag()
        transit.name = "Transit card"
        transit.category = .transit
        transit.isoStandard = "ISO 18092"
        transit.tagFamily = "FeliCa"
        transit.summary = CardSummary(issuer: "Example Transit", maskedReference: "•••• 1234", description: "Balance not available")

        var payment = NFCTag()
        payment.name = "Bank card"
        payment.category = .payment
        payment.isoStandard = "ISO 7816"
        payment.tagFamily = "Contactless card"
        payment.summary = CardSummary(issuer: "Example Bank", maskedReference: "•••• 5678", description: "Information only")

        var passport = NFCTag()
        passport.name = "Electronic passport"
        passport.category = .passport
        passport.isoStandard = "ISO 7816"
        passport.tagFamily = "eMRTD"
        passport.summary = CardSummary(issuer: "Example document", maskedReference: "•••• 9012", description: "Not verified")
        var collectible = NFCTag()
        collectible.name = "Sample collectible"
        collectible.uid = Data([0x04, 0x12, 0x34, 0x56, 0x00, 0x00, 0xAB])
        collectible.category = .amiibo
        collectible.isoStandard = "ISO 14443-A"
        collectible.tagFamily = "NTAG"
        collectible.chipModel = "NTAG215"
        collectible.chipUserMemoryBytes = 504
        collectible.nfcForumType = "Type 2"
        collectible.supportsNDEF = false
        collectible.amiibo = AmiiboInfo(head: "01010000", tail: "000e0002", name: "Zelda", character: "Zelda", amiiboSeries: "Super Smash Bros.", gameSeries: "The Legend of Zelda", type: "Figure", image: nil)
        return [tag, transit, payment, passport, collectible]
    }
}
#endif
