#if canImport(Compression)
import Compression
import Foundation

/// Raw deflate, the stream a ZIP entry stores for method 8.
///
/// Apple's libcompression uses the headerless form here, which is exactly what
/// ZIP writes, so no zlib wrapper is involved. Guarded by `canImport` because
/// the package also has to build where Compression does not exist - the Linux
/// test run compiles this file to nothing and exercises stored entries instead.
public enum Inflate {
    public static func rawDeflate(_ data: Data, expectedSize: Int) -> Data? {
        guard expectedSize >= 0 else { return nil }
        guard expectedSize > 0 else { return Data() }

        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { destination -> Int in
            guard let target = destination.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return data.withUnsafeBytes { source -> Int in
                guard let input = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    target, expectedSize, input, data.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        guard written == expectedSize else { return nil }
        return output
    }

    /// The other direction, used by the tests to build an archive whose entry is
    /// really compressed. Not public: nothing at runtime needs to deflate.
    static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        // Deflate can expand incompressible input slightly; leave headroom so
        // the encoder never reports a too-small buffer.
        let capacity = data.count + 64 + data.count / 8
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { destination -> Int in
            guard let target = destination.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return data.withUnsafeBytes { source -> Int in
                guard let input = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(
                    target, capacity, input, data.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        guard written > 0 else { return nil }
        return Data(output.prefix(written))
    }
}
#endif
