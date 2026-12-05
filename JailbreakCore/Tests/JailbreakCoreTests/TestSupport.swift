import Foundation
import JailbreakCore

/// A filesystem that can be pointed at any imaginary device, shared by every
/// test that needs one instead of copied per file.
struct FakeFileSystem: FileSystemProbe {
    let existing: Set<String>

    init(_ existing: [String]) {
        self.existing = Set(existing)
    }

    func exists(atPath path: String) -> Bool {
        existing.contains(path)
    }
}

extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
        append(UInt8((value >> 16) & 0xff))
        append(UInt8((value >> 24) & 0xff))
    }
}

/// Builds a real ZIP with stored (uncompressed) entries: local headers, central
/// directory and end-of-central-directory, all little-endian. Stored entries
/// mean the reader can be exercised without zlib, on any platform.
func makeStoredZip(_ files: [(String, Data)]) -> Data {
    var archive = Data()
    var directory = Data()

    for file in files {
        let name = Data(file.0.utf8)
        let offset = UInt32(archive.count)

        archive.appendLE(UInt32(0x0403_4b50))   // local header
        archive.appendLE(UInt16(20))           // version needed
        archive.appendLE(UInt16(0))            // flags
        archive.appendLE(UInt16(0))            // method: stored
        archive.appendLE(UInt16(0))            // time
        archive.appendLE(UInt16(0))            // date
        archive.appendLE(UInt32(0))            // crc32 (the reader ignores it)
        archive.appendLE(UInt32(file.1.count))
        archive.appendLE(UInt32(file.1.count))
        archive.appendLE(UInt16(name.count))
        archive.appendLE(UInt16(0))
        archive.append(name)
        archive.append(file.1)

        directory.appendLE(UInt32(0x0201_4b50)) // central header
        directory.appendLE(UInt16(20))          // version made by
        directory.appendLE(UInt16(20))          // version needed
        directory.appendLE(UInt16(0))           // flags
        directory.appendLE(UInt16(0))           // method
        directory.appendLE(UInt16(0))           // time
        directory.appendLE(UInt16(0))           // date
        directory.appendLE(UInt32(0))           // crc32
        directory.appendLE(UInt32(file.1.count))
        directory.appendLE(UInt32(file.1.count))
        directory.appendLE(UInt16(name.count))
        directory.appendLE(UInt16(0))           // extra
        directory.appendLE(UInt16(0))           // comment
        directory.appendLE(UInt16(0))           // disk
        directory.appendLE(UInt16(0))           // internal attrs
        directory.appendLE(UInt32(0))           // external attrs
        directory.appendLE(offset)
        directory.append(name)
    }

    let directoryOffset = UInt32(archive.count)
    archive.append(directory)

    archive.appendLE(UInt32(0x0605_4b50))       // end of central directory
    archive.appendLE(UInt16(0))
    archive.appendLE(UInt16(0))
    archive.appendLE(UInt16(files.count))
    archive.appendLE(UInt16(files.count))
    archive.appendLE(UInt32(directory.count))
    archive.appendLE(directoryOffset)
    archive.appendLE(UInt16(0))
    return archive
}

/// An Info.plist as an app bundle really carries it.
func makeInfoPlist(
    bundleIdentifier: String = "com.example.demo",
    name: String? = "Demo",
    version: String = "1.2.3",
    build: String = "42"
) -> Data {
    var dictionary: [String: Any] = [
        "CFBundleIdentifier": bundleIdentifier,
        "CFBundleShortVersionString": version,
        "CFBundleVersion": build,
    ]
    if let name {
        dictionary["CFBundleDisplayName"] = name
    }
    return try! PropertyListSerialization.data(
        fromPropertyList: dictionary, format: .xml, options: 0
    )
}
