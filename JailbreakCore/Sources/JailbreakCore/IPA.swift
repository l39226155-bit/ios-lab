import Foundation

/// What an .ipa actually says about itself. Read from the bundle's Info.plist,
/// never inferred from the file name.
public struct IPAMetadata: Equatable, Sendable {
    public let name: String
    public let bundleIdentifier: String
    public let version: String
    public let build: String
    public let bytes: Int
    public let plistPath: String

    public init(
        name: String,
        bundleIdentifier: String,
        version: String,
        build: String,
        bytes: Int,
        plistPath: String
    ) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.build = build
        self.bytes = bytes
        self.plistPath = plistPath
    }

    public var summary: String {
        "\(name) \(version) (\(bundleIdentifier))"
    }
}

public enum IPAProblem: Error, Equatable, Sendable, CustomStringConvertible {
    case notAZIP
    case noPayloadApp
    case noInfoPlist
    case unreadableInfoPlist
    case unsupportedCompression(UInt16)
    case missingKey(String)
    case invalidBundleIdentifier(String)

    public var description: String {
        switch self {
        case .notAZIP:
            return "Die Datei ist kein gültiges IPA-Archiv."
        case .noPayloadApp:
            return "Im Archiv fehlt Payload/<App>.app."
        case .noInfoPlist:
            return "Im Bundle fehlt die Info.plist."
        case .unreadableInfoPlist:
            return "Die Info.plist konnte nicht gelesen werden."
        case .unsupportedCompression(let method):
            return "Kompressionsverfahren \(method) wird nicht unterstützt."
        case .missingKey(let key):
            return "In der Info.plist fehlt \(key)."
        case .invalidBundleIdentifier(let value):
            return "\"\(value)\" ist kein gültiger Bundle Identifier."
        }
    }
}

public enum IPA {
    /// `Payload/Name.app/Info.plist` - exactly three components. A nested
    /// helper app (`Payload/Main.app/PlugIns/Helper.app/Info.plist`) must not
    /// win, so anything deeper is ignored.
    public static func payloadPlistPath(in entries: [ZipEntry]) -> String? {
        let candidates = entries
            .map(\.path)
            .filter { path in
                let parts = path.split(separator: "/")
                return parts.count == 3
                    && String(parts[0]) == "Payload"
                    && String(parts[1]).hasSuffix(".app")
                    && String(parts[2]) == "Info.plist"
            }
            .sorted()
        return candidates.first
    }

    /// `Payload/Name.app/embedded.mobileprovision` - the signing profile, when
    /// the .ipa has one. Same three-component rule as the Info.plist, so a
    /// helper app's profile cannot be picked instead.
    public static func provisioningPath(in entries: [ZipEntry]) -> String? {
        let candidates = entries
            .map(\.path)
            .filter { path in
                let parts = path.split(separator: "/")
                return parts.count == 3
                    && String(parts[0]) == "Payload"
                    && String(parts[1]).hasSuffix(".app")
                    && String(parts[2]) == "embedded.mobileprovision"
            }
            .sorted()
        return candidates.first
    }

    /// nil for an unsigned .ipa, which is the honest answer and not a date.
    public static func signature(
        _ archive: ZipArchive,
        inflate: (Data, Int) -> Data? = { _, _ in nil }
    ) -> ProvisioningProfile? {
        guard let path = provisioningPath(in: archive.entries),
              let entry = archive.entry(at: path),
              case .success(let data) = archive.read(entry, inflate: inflate) else {
            return nil
        }
        return Provisioning.profile(from: data)
    }

    public static func appName(fromPlistPath path: String) -> String {
        let folder = path.split(separator: "/").dropLast().last.map(String.init) ?? ""
        return folder.hasSuffix(".app") ? String(folder.dropLast(4)) : folder
    }

    public static func metadata(
        infoPlist: Data,
        bytes: Int,
        path: String
    ) -> Result<IPAMetadata, IPAProblem> {
        guard let object = try? PropertyListSerialization.propertyList(
            from: infoPlist, options: [], format: nil
        ),
        let dictionary = object as? [String: Any] else {
            return .failure(.unreadableInfoPlist)
        }
        guard let bundleIdentifier = dictionary["CFBundleIdentifier"] as? String else {
            return .failure(.missingKey("CFBundleIdentifier"))
        }
        guard isValidBundleIdentifier(bundleIdentifier) else {
            return .failure(.invalidBundleIdentifier(bundleIdentifier))
        }
        let name = (dictionary["CFBundleDisplayName"] as? String)
            ?? (dictionary["CFBundleName"] as? String)
            ?? appName(fromPlistPath: path)

        return .success(
            IPAMetadata(
                name: name,
                bundleIdentifier: bundleIdentifier,
                version: (dictionary["CFBundleShortVersionString"] as? String) ?? "—",
                build: (dictionary["CFBundleVersion"] as? String) ?? "—",
                bytes: bytes,
                plistPath: path
            )
        )
    }

    /// Reverse-DNS shape: at least one dot, non-empty labels, letters, digits,
    /// hyphen and dot only.
    public static func isValidBundleIdentifier(_ text: String) -> Bool {
        guard text.contains("."),
              !text.hasPrefix("."), !text.hasSuffix("."),
              !text.contains("..") else { return false }
        return text.allSatisfy { character in
            character.isLetter && character.isASCII
                || character.isNumber && character.isASCII
                || character == "." || character == "-"
        }
    }

    public static func read(
        _ archive: ZipArchive,
        bytes: Int,
        inflate: (Data, Int) -> Data?
    ) -> Result<IPAMetadata, IPAProblem> {
        let hasApp = archive.entries.contains(where: { entry in
            let parts = entry.path.split(separator: "/")
            return parts.count >= 2 && String(parts[0]) == "Payload"
        })
        guard hasApp else { return .failure(.noPayloadApp) }
        guard let path = payloadPlistPath(in: archive.entries) else {
            return .failure(.noInfoPlist)
        }
        guard let entry = archive.entry(at: path) else { return .failure(.noInfoPlist) }

        switch archive.read(entry, inflate: inflate) {
        case .success(let data):
            return metadata(infoPlist: data, bytes: bytes, path: path)
        case .failure(let problem):
            if case .unsupportedCompression(let method) = problem {
                return .failure(.unsupportedCompression(method))
            }
            return .failure(.unreadableInfoPlist)
        }
    }
}
