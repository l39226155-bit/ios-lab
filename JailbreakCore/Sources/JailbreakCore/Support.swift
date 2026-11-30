/// An inclusive range of iOS versions that one jailbreak tool covers.
public struct SupportedWindow: Equatable, Hashable, Sendable {
    public let tool: String
    public let from: iOSVersion
    public let to: iOSVersion

    public init(tool: String, from: iOSVersion, to: iOSVersion) {
        self.tool = tool
        self.from = from
        self.to = to
    }

    /// Both ends are inclusive: Dopamine's own table says "15.0 - 18.7.1", so
    /// 15.0 and 18.7.1 themselves are covered.
    public func contains(_ version: iOSVersion) -> Bool {
        version >= from && version <= to
    }

    public var text: String { "\(from) – \(to)" }
}

/// What is known to be jailbreakable, per chip family.
///
/// Source: Dopamine 3.0 (7 August 2026). Its README lists iOS 15.0-18.7.1 for
/// A12/A13 via the fugu15 chain, and 26.0-26.0.1 via Momentarius, both finished
/// with the Titan SPTM bypass. A14 and newer stop at 17.3.1 because there is no
/// bypass for the security feature added in 17.4.
public enum SupportDatabase {
    public static let a12a13: [SupportedWindow] = [
        SupportedWindow(
            tool: "Dopamine 3.0 · fugu15 + Titan",
            from: iOSVersion(15, 0),
            to: iOSVersion(18, 7, 1)
        ),
        SupportedWindow(
            tool: "Dopamine 3.0 · Momentarius + Titan",
            from: iOSVersion(26, 0),
            to: iOSVersion(26, 0, 1)
        ),
    ]

    /// Returns the covering window, or nil when no tool covers the version.
    /// A nil answer is the normal case for current firmware, not an error.
    public static func window(for version: iOSVersion) -> SupportedWindow? {
        a12a13.first { $0.contains(version) }
    }

    public static func isSupported(_ version: iOSVersion) -> Bool {
        window(for: version) != nil
    }

    /// Human-readable reason for a nil window, including what *is* covered so
    /// the answer is checkable rather than just negative.
    public static func reason(for version: iOSVersion) -> String {
        let listed = a12a13.map(\.text).joined(separator: ", ")
        return "Für iOS \(version) auf A13 ist kein Exploit öffentlich bekannt. "
            + "Dopamine deckt \(listed) ab; darüber gibt es nichts."
    }
}
