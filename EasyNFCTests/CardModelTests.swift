import XCTest
import CoreExtendedNFC
@testable import EasyNFC

final class CardModelTests: XCTestCase {
    func testSessionErrorPresentation() {
        XCTAssertNil(NFCFailure.presentation(for: NFCError.userCanceled, writing: false))
        XCTAssertNil(NFCFailure.presentation(for: CancellationError(), writing: true))
        let error = NFCError.sessionInvalidated("Session invalidated unexpectedly")
        let alert = NFCFailure.presentation(for: error, writing: false)
        XCTAssertEqual(alert?.title, "Scan Interrupted")
        XCTAssertTrue(alert?.message.contains("Session invalidated unexpectedly") == true)
        XCTAssertEqual(NFCFailure.presentation(for: NFCError.sessionTimeout, writing: false)?.title, "NFC Timeout")
        XCTAssertTrue(NFCFailure.presentation(for: error, writing: true)?.message.contains("Check the tag's contents") == true)
    }

    func testDraftIdentityAndPersistence() throws {
        let first = NFCTag(), second = NFCTag()
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertTrue(first.uid.isEmpty)
        XCTAssertTrue(first.canEditNDEF)
        let copy = try JSONDecoder().decode(NFCTag.self, from: JSONEncoder().encode(first))
        XCTAssertEqual(first.id, copy.id)
    }

    func testLegacySavedCard() throws {
        let json = """
        {"id":"AQID","name":"Old tag","isWritable":true,"memorySize":144,"timestamp":0,"records":[],"isoStandard":"ISO 14443-A","tagFamily":"MIFARE Ultralight"}
        """
        let tag = try JSONDecoder().decode(NFCTag.self, from: Data(json.utf8))
        XCTAssertEqual(tag.uid, Data([1, 2, 3]))
        XCTAssertTrue(tag.canEditNDEF)
        XCTAssertEqual(tag.family, "MIFARE Ultralight")
        XCTAssertEqual(tag.serialNumber, "010203")
    }

    func testLegacyRecordAndOpaqueBytes() throws {
        let json = """
        {"id":"503AA89E-F71E-4125-AB5C-B2F727A95B50","format":1,"type":"T","identifier":"","payload":"AmVuSGVsbG8="}
        """
        let record = try JSONDecoder().decode(NFCRecord.self, from: Data(json.utf8))
        XCTAssertEqual(record.displayContent, "Hello")
        // Verify opaque record bytes survive an app save without interpreting the payload.
        var opaque = NFCRecord()
        opaque.format = 5
        opaque.type = ""
        opaque.rawType = Data()
        opaque.payload = Data([0x01, 0x02, 0x03])
        let copy = try JSONDecoder().decode(NFCRecord.self, from: JSONEncoder().encode(opaque))
        XCTAssertEqual(copy.libraryRecord?.payload, opaque.payload)
        XCTAssertEqual(copy.libraryRecord?.type, opaque.rawType)
    }

    func testSpecializedCardCategoryIsIndependentOfUID() throws {
        var card = NFCTag()
        card.category = .payment
        card.summary = CardSummary(issuer: "Example Bank", maskedReference: "•••• 1234")
        XCTAssertFalse(card.canEditNDEF)
        XCTAssertEqual(card.listReference, "•••• 1234")
        let decoded = try JSONDecoder().decode(NFCTag.self, from: JSONEncoder().encode(card))
        XCTAssertEqual(decoded.cardCategory, .payment)
        XCTAssertEqual(decoded.summary, card.summary)
    }

    func testCardWithoutNDEFIsInformationOnly() {
        var tag = NFCTag()
        tag.uid = Data([1, 2, 3])
        tag.supportsNDEF = false
        XCTAssertFalse(tag.canEditNDEF)
        XCTAssertEqual(tag.applicationType, "Card")
    }

    func testRecordRoundTripAndSize() throws {
        var record = NFCRecord()
        record.writeText("Hello 世界", language: "en")
        var tag = NFCTag()
        tag.records = [record]
        XCTAssertGreaterThan(tag.usedSize, record.payload.count)
        let copy = try JSONDecoder().decode(NFCTag.self, from: JSONEncoder().encode(tag))
        XCTAssertEqual(copy.records[0].displayContent, "Hello 世界")
        XCTAssertEqual(copy.usedSize, tag.usedSize)
    }
}
