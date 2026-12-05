import Foundation
import XCTest
@testable import JailbreakCore

final class ZipTests: XCTestCase {
    private let plist = makeInfoPlist()

    func testReadsEntriesFromTheCentralDirectory() throws {
        let data = makeStoredZip([
            ("Payload/Demo.app/Info.plist", plist),
            ("Payload/Demo.app/Demo", Data([0xcf, 0xfa, 0xed, 0xfe])),
        ])
        let archive = try ZipArchive(data: data)

        XCTAssertEqual(archive.entries.count, 2)
        XCTAssertEqual(archive.entries.map(\.path),
                       ["Payload/Demo.app/Info.plist", "Payload/Demo.app/Demo"])
        XCTAssertEqual(archive.entries[0].compressionMethod, 0)
        XCTAssertEqual(archive.entries[0].uncompressedSize, plist.count)
        XCTAssertEqual(archive.entries[1].uncompressedSize, 4)
    }

    func testReadsStoredEntryContents() throws {
        let archive = try ZipArchive(data: makeStoredZip([("Payload/Demo.app/Info.plist", plist)]))
        let entry = try XCTUnwrap(archive.entry(at: "Payload/Demo.app/Info.plist"))

        let contents = try archive.read(entry).get()
        XCTAssertEqual(contents, plist)
    }

    /// Offsets in the central directory are relative to the file, and the name
    /// and extra fields in the local header have to be skipped to reach the data.
    func testOffsetsSurviveAPrecedingEntry() throws {
        let first = Data(repeating: 0x41, count: 1000)
        let archive = try ZipArchive(data: makeStoredZip([
            ("Payload/Demo.app/Filler.bin", first),
            ("Payload/Demo.app/Info.plist", plist),
        ]))
        let entry = try XCTUnwrap(archive.entry(at: "Payload/Demo.app/Info.plist"))

        XCTAssertGreaterThan(entry.localHeaderOffset, 1000)
        XCTAssertEqual(try archive.read(entry).get(), plist)
    }

    /// Deflate is delegated; without an inflater the reader must say so rather
    /// than return the compressed bytes as if they were the file.
    func testDeflateWithoutInflaterIsReported() throws {
        let archive = try ZipArchive(data: makeStoredZip([("a.txt", Data("hello".utf8))]))
        let entry = ZipEntry(
            path: "a.txt",
            compressionMethod: 8,
            compressedSize: 5,
            uncompressedSize: 5,
            localHeaderOffset: archive.entries[0].localHeaderOffset
        )
        XCTAssertEqual(archive.read(entry), .failure(.unsupportedCompression(8)))
    }

    func testNonZipIsRejected() {
        XCTAssertThrowsError(try ZipArchive(data: Data("das ist kein zip, wirklich nicht".utf8))) {
            XCTAssertEqual($0 as? ZipProblem, .notAZIP)
        }
        XCTAssertThrowsError(try ZipArchive(data: Data())) {
            XCTAssertEqual($0 as? ZipProblem, .notAZIP)
        }
    }

    /// A truncated archive must fail loudly; silently returning the entries it
    /// happens to find would make a broken download look like a valid app.
    func testTruncatedArchiveIsRejected() throws {
        let full = makeStoredZip([("Payload/Demo.app/Info.plist", plist)])
        let cut = full.prefix(full.count - 30)
        XCTAssertThrowsError(try ZipArchive(data: Data(cut)))
    }

    func testMissingEntryLooksUpToNil() throws {
        let archive = try ZipArchive(data: makeStoredZip([("a.txt", Data("x".utf8))]))
        XCTAssertNil(archive.entry(at: "b.txt"))
    }
}
