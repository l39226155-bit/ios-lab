import Foundation
import XCTest
@testable import JailbreakCore

final class PairingTests: XCTestCase {
    private let legacyUDID = String(repeating: "0a1b2c3d4e", count: 4)      // 40 hex, A11 and older
    private let modernUDID = "00008110-001A2C3E0AF8801E"                    // A12 and newer

    private func plist(
        udid: String,
        hostID: String = "8B4C0F2A-1D3E-4F50-A6B7-C8D9E0F1A2B3",
        omitting: Set<String> = [],
        binary: Bool = false
    ) -> Data {
        var dictionary: [String: Any] = [
            "UDID": udid,
            "HostID": hostID,
            "HostCertificate": Data([0x01, 0x02]),
            "HostPrivateKey": Data([0x03, 0x04]),
            "RootCertificate": Data([0x05, 0x06]),
            "RootPrivateKey": Data([0x07, 0x08]),
            "DeviceCertificate": Data([0x09, 0x0a]),
            "EscrowBag": Data([0x0b, 0x0c]),
            "SystemBUID": "B7A0F2C1-0000-4000-8000-000000000001",
            "WiFiMACAddress": "aa:bb:cc:dd:ee:ff",
        ]
        for key in omitting {
            dictionary.removeValue(forKey: key)
        }
        let format: PropertyListSerialization.PropertyListFormat = binary ? .binary : .xml
        return try! PropertyListSerialization.data(fromPropertyList: dictionary, format: format, options: 0)
    }

    func testLegacyRecordParses() throws {
        let record = try PairingRecord.parse(data: plist(udid: legacyUDID)).get()
        XCTAssertEqual(record.udid, legacyUDID)
        XCTAssertEqual(record.hostID, "8B4C0F2A-1D3E-4F50-A6B7-C8D9E0F1A2B3")
        XCTAssertEqual(record.keys.count, 10)
        XCTAssertTrue(record.summary.contains(legacyUDID))
    }

    func testModernUDIDParses() throws {
        let record = try PairingRecord.parse(data: plist(udid: modernUDID)).get()
        XCTAssertEqual(record.udid, modernUDID)
    }

    func testBinaryRecordParses() throws {
        let record = try PairingRecord.parse(data: plist(udid: modernUDID, binary: true)).get()
        XCTAssertEqual(record.udid, modernUDID)
    }

    func testOptionalKeysAreNotRequired() throws {
        let data = plist(udid: modernUDID, omitting: ["SystemBUID", "WiFiMACAddress"])
        let record = try PairingRecord.parse(data: data).get()
        XCTAssertEqual(record.keys.count, 8)
        XCTAssertEqual(record.keys, PairingRecord.requiredKeys.sorted())
    }

    func testMissingKeysAreNamed() {
        let data = plist(udid: modernUDID, omitting: ["EscrowBag", "RootPrivateKey"])
        XCTAssertEqual(PairingRecord.parse(data: data),
                       .failure(.missingKeys(["EscrowBag", "RootPrivateKey"])))
    }

    func testMalformedUDIDIsRejected() {
        XCTAssertEqual(PairingRecord.parse(data: plist(udid: "nicht-hex")),
                       .failure(.malformedUDID("nicht-hex")))
        // 39 hex digits: one short, must not pass as a legacy UDID.
        XCTAssertEqual(PairingRecord.parse(data: plist(udid: String(repeating: "a", count: 39))),
                       .failure(.malformedUDID(String(repeating: "a", count: 39))))
    }

    func testHostIDMustNotBeBlank() {
        XCTAssertEqual(PairingRecord.parse(data: plist(udid: modernUDID, hostID: "")),
                       .failure(.malformedHostID("")))
        XCTAssertEqual(PairingRecord.parse(data: plist(udid: modernUDID, hostID: "zwei wörter")),
                       .failure(.malformedHostID("zwei wörter")))
    }

    func testNonPlistAndEmptyInput() {
        XCTAssertEqual(PairingRecord.parse(text: ""), .failure(.empty))
        XCTAssertEqual(PairingRecord.parse(text: "hallo welt"), .failure(.notAPropertyList))
        XCTAssertEqual(PairingRecord.parse(data: Data()), .failure(.empty))
    }

    func testBase64WrappedRecordParses() throws {
        let base64 = plist(udid: modernUDID).base64EncodedString()
        let record = try PairingRecord.parse(text: "\n  \(base64)\n").get()
        XCTAssertEqual(record.udid, modernUDID)
    }

    func testXMLTextWithSurroundingWhitespaceParses() throws {
        let xml = String(decoding: plist(udid: legacyUDID), as: UTF8.self)
        let record = try PairingRecord.parse(text: "\n\n\(xml)\n\n").get()
        XCTAssertEqual(record.udid, legacyUDID)
    }

    func testUDIDShapes() {
        XCTAssertTrue(PairingRecord.isValidUDID(legacyUDID))
        XCTAssertTrue(PairingRecord.isValidUDID(modernUDID))
        XCTAssertFalse(PairingRecord.isValidUDID(""))
        XCTAssertFalse(PairingRecord.isValidUDID(modernUDID.lowercased().replacingOccurrences(of: "-", with: "")))
        XCTAssertFalse(PairingRecord.isValidUDID("00008110-001A2C3E0AF8801"))
        XCTAssertFalse(PairingRecord.isValidUDID(String(repeating: "g", count: 40)))
    }

    func testStateTitlesAndBusyFlag() {
        XCTAssertEqual(PairingState.idle.title, "Bereit")
        XCTAssertFalse(PairingState.idle.isBusy)
        XCTAssertTrue(PairingState.awaitingHost.isBusy)
        XCTAssertEqual(PairingState.rejected(.empty).title, "Datei abgelehnt")
    }

    func testHostRequirementNamesTheSocket() {
        let blocked = PairingMode.hostRequirement(using: FakeFileSystem([]))
        XCTAssertTrue(blocked.contains(PairingMode.socketPath), blocked)
        XCTAssertTrue(blocked.contains("ohne Host"), blocked)

        let present = PairingMode.hostRequirement(using: FakeFileSystem([PairingMode.socketPath]))
        XCTAssertTrue(present.contains("nicht verbindbar"), present)
        XCTAssertEqual(PairingMode.steps.count, 4)
    }
}
