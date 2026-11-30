import Foundation

/// An iOS version, ordered numerically rather than lexically.
///
/// String comparison gets this wrong in exactly the cases that matter:
/// "18.7.1" < "18.7.10" is true lexically but reversed numerically, and
/// "9.3.5" > "18.0" lexically while being eleven years older.
public struct iOSVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Parses "27", "18.7" and "27.2.1". Trailing components default to 0;
    /// anything that is not a dotted run of integers is rejected.
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 3 else { return nil }

        var numbers: [Int] = []
        for part in parts {
            // Int("01") succeeds, Int("1a") does not, Int("") does not.
            guard let number = Int(part), number >= 0 else { return nil }
            numbers.append(number)
        }
        guard let major = numbers.first else { return nil }
        self.init(major,
                  numbers.count > 1 ? numbers[1] : 0,
                  numbers.count > 2 ? numbers[2] : 0)
    }

    public static func < (lhs: iOSVersion, rhs: iOSVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    /// Drops a trailing zero patch, so 26.0.0 prints as "26.0" and 27.2.1 stays
    /// "27.2.1". A version read from the device always keeps its real shape.
    public var description: String {
        patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)"
    }
}
