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

/// One file to put in a test archive. `compressed` is already in its stored
/// form, so a fixture can be either method 0 or a real deflate stream.
struct ZipFixture {
    let path: String
    let method: UInt16
    let compressed: Data
    let uncompressedSize: Int
}

/// Builds a real ZIP: local headers, central directory and
/// end-of-central-directory, all little-endian.
func makeZip(_ files: [ZipFixture]) -> Data {
    var archive = Data()
    var directory = Data()

    for file in files {
        let name = Data(file.path.utf8)
        let offset = UInt32(archive.count)

        archive.appendLE(UInt32(0x0403_4b50))   // local header
        archive.appendLE(UInt16(20))           // version needed
        archive.appendLE(UInt16(0))            // flags
        archive.appendLE(file.method)
        archive.appendLE(UInt16(0))            // time
        archive.appendLE(UInt16(0))            // date
        archive.appendLE(UInt32(0))            // crc32 (the reader ignores it)
        archive.appendLE(UInt32(file.compressed.count))
        archive.appendLE(UInt32(file.uncompressedSize))
        archive.appendLE(UInt16(name.count))
        archive.appendLE(UInt16(0))
        archive.append(name)
        archive.append(file.compressed)

        directory.appendLE(UInt32(0x0201_4b50)) // central header
        directory.appendLE(UInt16(20))          // version made by
        directory.appendLE(UInt16(20))          // version needed
        directory.appendLE(UInt16(0))           // flags
        directory.appendLE(file.method)
        directory.appendLE(UInt16(0))           // time
        directory.appendLE(UInt16(0))           // date
        directory.appendLE(UInt32(0))           // crc32
        directory.appendLE(UInt32(file.compressed.count))
        directory.appendLE(UInt32(file.uncompressedSize))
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

/// Convenience: everything stored, which every platform can read without zlib.
func makeStoredZip(_ files: [(String, Data)]) -> Data {
    makeZip(files.map { ZipFixture(path: $0.0, method: 0, compressed: $0.1, uncompressedSize: $0.1.count) })
}

/// A provisioning profile payload. `expiration: nil` leaves the key out, which
/// is what a broken profile looks like.
func makeProvisioningProfile(
    expiration: Date?,
    name: String = "Profil",
    team: String = "Team",
    teamIdentifier: String? = nil,
    appIdentifier: String? = nil,
    devices: [String]? = nil,
    allDevices: Bool = false
) -> Data {
    var dictionary: [String: Any] = ["Name": name, "TeamName": team]
    if let expiration {
        dictionary["ExpirationDate"] = expiration
    }
    if let teamIdentifier {
        dictionary["TeamIdentifier"] = [teamIdentifier]
    }
    if let appIdentifier {
        dictionary["Entitlements"] = ["application-identifier": appIdentifier]
    }
    if let devices {
        dictionary["ProvisionedDevices"] = devices
    }
    if allDevices {
        dictionary["ProvisionsAllDevices"] = true
    }
    return try! PropertyListSerialization.data(
        fromPropertyList: dictionary, format: .xml, options: 0
    )
}

/// Puts a plist inside the PKCS#7/CMS wrapper a real profile has. The bytes
/// around the payload stand in for the DER signature and certificates.
func wrapInCMSEnvelope(
    _ payload: Data,
    prefix: [UInt8] = [0x30, 0x82, 0x1f, 0x2e, 0x06, 0x09, 0x2a, 0x86, 0x48],
    suffix: [UInt8] = [0xa0, 0x82, 0x05, 0x0b, 0x30, 0x82]
) -> Data {
    Data(prefix) + payload + Data(suffix)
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
