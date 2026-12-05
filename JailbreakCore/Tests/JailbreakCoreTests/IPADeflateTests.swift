#if canImport(Compression)
import Foundation
import XCTest
@testable import JailbreakCore

/// The path a real .ipa takes: Info.plist is deflate-compressed, so the reader
/// has to hand the entry to a decompressor. Every other archive test uses
/// stored entries, which never reaches that code - this one compresses with the
/// same libcompression the app uses and reads it back through IPA.read.
///
/// Compiled out where Compression does not exist (Linux), so the suite stays
/// runnable there; on the macOS runner it always executes.
final class IPADeflateTests: XCTestCase {
    func testRawDeflateRoundTrips() throws {
        let plist = makeInfoPlist(bundleIdentifier: "com.example.roundtrip", name: "Roundtrip")
        let deflated = try XCTUnwrap(Inflate.deflate(plist))

        XCTAssertLessThan(deflated.count, plist.count, "deflate must actually compress an XML plist")
        XCTAssertEqual(Inflate.rawDeflate(deflated, expectedSize: plist.count), plist)
    }

    func testCompressedInfoPlistIsReadThroughTheRealInflater() throws {
        let plist = makeInfoPlist(bundleIdentifier: "com.example.deflated", name: "Deflated")
        let deflated = try XCTUnwrap(Inflate.deflate(plist))

        let zip = try ZipArchive(data: makeZip([
            ZipFixture(
                path: "Payload/Deflated.app/Info.plist",
                method: 8,
                compressed: deflated,
                uncompressedSize: plist.count
            ),
        ]))
        let entry = try XCTUnwrap(zip.entry(at: "Payload/Deflated.app/Info.plist"))
        XCTAssertEqual(entry.compressionMethod, 8)
        XCTAssertEqual(entry.compressedSize, deflated.count)
        XCTAssertEqual(entry.uncompressedSize, plist.count)

        // Without an inflater the entry is refused rather than returned raw.
        XCTAssertEqual(
            IPA.read(zip, bytes: deflated.count) { _, _ in nil },
            .failure(.unsupportedCompression(8))
        )

        let metadata = try IPA.read(zip, bytes: deflated.count) { compressed, size in
            Inflate.rawDeflate(compressed, expectedSize: size)
        }.get()

        XCTAssertEqual(metadata.name, "Deflated")
        XCTAssertEqual(metadata.bundleIdentifier, "com.example.deflated")
        XCTAssertEqual(metadata.version, "1.2.3")
        XCTAssertEqual(metadata.build, "42")
        XCTAssertEqual(metadata.plistPath, "Payload/Deflated.app/Info.plist")
    }

    /// A wrong expected size must fail, not return a truncated plist that the
    /// property list parser might still accept.
    func testShortOutputIsRejected() throws {
        let plist = makeInfoPlist()
        let deflated = try XCTUnwrap(Inflate.deflate(plist))

        XCTAssertNil(Inflate.rawDeflate(deflated, expectedSize: plist.count - 10))
        XCTAssertEqual(Inflate.rawDeflate(Data(), expectedSize: 0), Data())
        XCTAssertNil(Inflate.rawDeflate(deflated, expectedSize: -1))
    }
}
#endif
