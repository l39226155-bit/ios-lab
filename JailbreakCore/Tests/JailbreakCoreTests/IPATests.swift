import Foundation
import XCTest
@testable import JailbreakCore

final class IPATests: XCTestCase {
    private func archive(_ files: [(path: String, contents: Data)]) throws -> ZipArchive {
        try ZipArchive(data: makeStoredZip(files))
    }

    func testReadsMetadataFromARealIPAStructure() throws {
        let zip = try archive([
            ("Payload/Demo.app/Info.plist", makeInfoPlist()),
            ("Payload/Demo.app/Demo", Data(repeating: 0, count: 64)),
        ])

        let metadata = try IPA.read(zip, bytes: 4096) { _, _ in nil }.get()

        XCTAssertEqual(metadata.name, "Demo")
        XCTAssertEqual(metadata.bundleIdentifier, "com.example.demo")
        XCTAssertEqual(metadata.version, "1.2.3")
        XCTAssertEqual(metadata.build, "42")
        XCTAssertEqual(metadata.bytes, 4096)
        XCTAssertEqual(metadata.plistPath, "Payload/Demo.app/Info.plist")
        XCTAssertEqual(metadata.summary, "Demo 1.2.3 (com.example.demo)")
    }

    /// A watch app or extension lives deeper. Its plist must never be taken for
    /// the main bundle's.
    func testNestedBundlePlistLoses() {
        let entries = [
            ZipEntry(path: "Payload/Main.app/PlugIns/Helper.app/Info.plist",
                     compressionMethod: 0, compressedSize: 0, uncompressedSize: 0,
                     localHeaderOffset: 0),
            ZipEntry(path: "Payload/Main.app/Info.plist",
                     compressionMethod: 0, compressedSize: 0, uncompressedSize: 0,
                     localHeaderOffset: 0),
        ]
        XCTAssertEqual(IPA.payloadPlistPath(in: entries), "Payload/Main.app/Info.plist")
    }

    func testNameFallsBackToTheBundleFolder() throws {
        let zip = try archive([
            ("Payload/OhneNamen.app/Info.plist",
             makeInfoPlist(bundleIdentifier: "de.beispiel.ohne", name: nil)),
        ])
        let metadata = try IPA.read(zip, bytes: 1) { _, _ in nil }.get()
        XCTAssertEqual(metadata.name, "OhneNamen")
    }

    func testMissingPayloadIsReported() {
        let archive = try! ZipArchive(data: makeStoredZip([("readme.txt", Data("x".utf8))]))
        XCTAssertEqual(IPA.read(archive, bytes: 1) { _, _ in nil }, .failure(.noPayloadApp))
    }

    func testMissingInfoPlistIsReported() throws {
        let zip = try archive([("Payload/Demo.app/Demo", Data([0, 1]))])
        XCTAssertEqual(IPA.read(zip, bytes: 1) { _, _ in nil }, .failure(.noInfoPlist))
    }

    func testUnreadableInfoPlistIsReported() throws {
        let zip = try archive([("Payload/Demo.app/Info.plist", Data("kein plist".utf8))])
        XCTAssertEqual(IPA.read(zip, bytes: 1) { _, _ in nil }, .failure(.unreadableInfoPlist))
    }

    func testMissingBundleIdentifierIsReported() {
        let plist = try! PropertyListSerialization.data(
            fromPropertyList: ["CFBundleName": "X"], format: .xml, options: 0
        )
        XCTAssertEqual(
            IPA.metadata(infoPlist: plist, bytes: 1, path: "Payload/X.app/Info.plist"),
            .failure(.missingKey("CFBundleIdentifier"))
        )
    }

    func testBundleIdentifierShapes() {
        XCTAssertTrue(IPA.isValidBundleIdentifier("com.example.app"))
        XCTAssertTrue(IPA.isValidBundleIdentifier("de.local.jailbreaklab"))
        XCTAssertTrue(IPA.isValidBundleIdentifier("com.example.my-app2"))
        XCTAssertFalse(IPA.isValidBundleIdentifier("ohnePunkt"))
        XCTAssertFalse(IPA.isValidBundleIdentifier(".leading.dot"))
        XCTAssertFalse(IPA.isValidBundleIdentifier("trailing.dot."))
        XCTAssertFalse(IPA.isValidBundleIdentifier("doppel..punkt"))
        XCTAssertFalse(IPA.isValidBundleIdentifier("with space.app"))
        XCTAssertFalse(IPA.isValidBundleIdentifier("umlaut.äpfel"))
    }

    func testVersionAndBuildFallBackToDash() {
        let plist = try! PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.example.min"], format: .xml, options: 0
        )
        let metadata = try! IPA.metadata(infoPlist: plist, bytes: 0, path: "Payload/Min.app/Info.plist").get()
        XCTAssertEqual(metadata.version, "—")
        XCTAssertEqual(metadata.build, "—")
    }
}
