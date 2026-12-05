import Foundation

/// One file inside a ZIP, taken from the central directory.
public struct ZipEntry: Equatable, Sendable {
    public let path: String
    public let compressionMethod: UInt16
    public let compressedSize: Int
    public let uncompressedSize: Int
    public let localHeaderOffset: Int

    public init(
        path: String,
        compressionMethod: UInt16,
        compressedSize: Int,
        uncompressedSize: Int,
        localHeaderOffset: Int
    ) {
        self.path = path
        self.compressionMethod = compressionMethod
        self.compressedSize = compressedSize
        self.uncompressedSize = uncompressedSize
        self.localHeaderOffset = localHeaderOffset
    }
}

public enum ZipProblem: Error, Equatable, Sendable, CustomStringConvertible {
    case notAZIP
    case truncated
    case unsupportedCompression(UInt16)

    public var description: String {
        switch self {
        case .notAZIP:
            return "Die Datei ist kein ZIP-Archiv (kein End-of-Central-Directory gefunden)."
        case .truncated:
            return "Das Archiv ist abgeschnitten oder beschädigt."
        case .unsupportedCompression(let method):
            return "Kompressionsverfahren \(method) wird nicht unterstützt."
        }
    }
}

/// A read-only ZIP reader built on the central directory.
///
/// No dependency: the entry table is plain little-endian parsing, and the
/// deflate step is passed in. That keeps this package free of a compression
/// library, lets it run on Linux, and lets the app decide how to inflate.
/// ZIP64 archives (>4 GB or >65535 entries) are rejected rather than guessed.
public struct ZipArchive: Sendable {
    private static let endOfCentralDirectory: UInt32 = 0x0605_4b50
    private static let centralHeader: UInt32 = 0x0201_4b50
    private static let localHeader: UInt32 = 0x0403_4b50

    public let entries: [ZipEntry]
    private let data: Data

    public init(data: Data) throws {
        self.data = data
        self.entries = try ZipArchive.readCentralDirectory(in: data)
    }

    public func entry(at path: String) -> ZipEntry? {
        entries.first { $0.path == path }
    }

    /// Method 0 is returned as stored; method 8 is handed to `inflate`, which
    /// receives the raw deflate bytes and the expected output size.
    public func read(
        _ entry: ZipEntry,
        inflate: (Data, Int) -> Data? = { _, _ in nil }
    ) -> Result<Data, ZipProblem> {
        guard ZipArchive.u32(data, entry.localHeaderOffset) == ZipArchive.localHeader,
              let nameLength = ZipArchive.u16(data, entry.localHeaderOffset + 26),
              let extraLength = ZipArchive.u16(data, entry.localHeaderOffset + 28) else {
            return .failure(.truncated)
        }
        let start = entry.localHeaderOffset + 30 + nameLength + extraLength
        guard let raw = ZipArchive.slice(data, start, entry.compressedSize) else {
            return .failure(.truncated)
        }
        switch entry.compressionMethod {
        case 0:
            return .success(raw)
        case 8:
            guard let expanded = inflate(raw, entry.uncompressedSize) else {
                return .failure(.unsupportedCompression(8))
            }
            return .success(expanded)
        default:
            return .failure(.unsupportedCompression(entry.compressionMethod))
        }
    }

    // MARK: - Parsing

    private static func readCentralDirectory(in data: Data) throws -> [ZipEntry] {
        guard let end = findEndOfCentralDirectory(in: data) else { throw ZipProblem.notAZIP }
        guard let count = u16(data, end + 10),
              let directorySize = u32(data, end + 12).map({ Int($0) }),
              let directoryOffset = u32(data, end + 16).map({ Int($0) }) else {
            throw ZipProblem.truncated
        }
        // ZIP64 marks these fields with 0xFFFF/0xFFFFFFFF; nothing here reads
        // the ZIP64 records, so such an archive is refused instead of misread.
        guard count != 0xFFFF, directoryOffset != 0xFFFF_FFFF else {
            throw ZipProblem.truncated
        }

        var entries: [ZipEntry] = []
        entries.reserveCapacity(count)
        var cursor = directoryOffset
        let limit = directoryOffset + directorySize

        for _ in 0..<count {
            guard cursor + 46 <= limit, u32(data, cursor) == centralHeader,
                  let method = u16(data, cursor + 10),
                  let compressed = u32(data, cursor + 20),
                  let uncompressed = u32(data, cursor + 24),
                  let nameLength = u16(data, cursor + 28),
                  let extraLength = u16(data, cursor + 30),
                  let commentLength = u16(data, cursor + 32),
                  let localOffset = u32(data, cursor + 42),
                  let nameData = slice(data, cursor + 46, nameLength),
                  let name = String(data: nameData, encoding: .utf8) else {
                throw ZipProblem.truncated
            }
            entries.append(
                ZipEntry(
                    path: name,
                    compressionMethod: UInt16(clamping: method),
                    compressedSize: Int(compressed),
                    uncompressedSize: Int(uncompressed),
                    localHeaderOffset: Int(localOffset)
                )
            )
            cursor += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        let lowest = max(0, data.count - 22 - 65_535)
        var offset = data.count - 22
        while offset >= lowest {
            if u32(data, offset) == endOfCentralDirectory { return offset }
            offset -= 1
        }
        return nil
    }

    // MARK: - Byte helpers (offsets are relative to the start of `data`)

    private static func slice(_ data: Data, _ offset: Int, _ length: Int) -> Data? {
        guard offset >= 0, length >= 0, offset + length <= data.count else { return nil }
        let start = data.startIndex + offset
        return data.subdata(in: start..<(start + length))
    }

    private static func u16(_ data: Data, _ offset: Int) -> Int? {
        guard let bytes = slice(data, offset, 2) else { return nil }
        return Int(bytes[bytes.startIndex]) | Int(bytes[bytes.startIndex + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32? {
        guard let bytes = slice(data, offset, 4) else { return nil }
        let b = bytes.startIndex
        return UInt32(bytes[b])
            | UInt32(bytes[b + 1]) << 8
            | UInt32(bytes[b + 2]) << 16
            | UInt32(bytes[b + 3]) << 24
    }
}
