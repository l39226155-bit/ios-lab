import Foundation

/// Why an install would be refused, decided before iOS is asked, so the app
/// never claims an install it cannot do.
public enum InstallVerdict: Equatable, Sendable {
    case ready
    /// No provisioning profile in the .ipa.
    case unsigned
    case expired
    /// The profile has no `application-identifier`, so nothing ties it to a
    /// bundle at all.
    case profileIncomplete
    /// A profile for another app, or a wildcard that does not cover this one.
    case profileMismatch(appIdentifier: String, bundleIdentifier: String)
    /// The profile contradicts itself: the identifier's team is not the
    /// `TeamIdentifier` Apple wrote next to it.
    case teamMismatch(applicationTeam: String, profileTeam: String)
    /// A profile with neither a device list nor ProvisionsAllDevices - the
    /// App Store distribution shape, which cannot be installed this way.
    case noDeviceList
    case deviceNotRegistered(udid: String, registered: Int)

    public var isReady: Bool { self == .ready }

    public var description: String {
        switch self {
        case .ready:
            return "Profil gehört zu dieser App, Gerät steht drin, Signatur gilt. iOS kann das annehmen."
        case .unsigned:
            return "Die IPA hat kein Signaturprofil. Ohne Profil lehnt iOS die Installation grundsätzlich ab."
        case .expired:
            return "Das Signaturprofil ist abgelaufen."
        case .profileIncomplete:
            return "Im Profil fehlt application-identifier. Damit ist nicht belegt, dass es zu dieser App gehört."
        case .profileMismatch(let appIdentifier, let bundleIdentifier):
            return "Das Profil gilt für \(appIdentifier), die IPA ist \(bundleIdentifier). iOS lehnt das ab."
        case .teamMismatch(let applicationTeam, let profileTeam):
            return "Das Profil widerspricht sich: application-identifier nennt Team \(applicationTeam), TeamIdentifier nennt \(profileTeam)."
        case .noDeviceList:
            return "Das Profil nennt keine Geräte. Dieser Weg braucht ein Entwicklerprofil mit der UDID dieses Geräts."
        case .deviceNotRegistered(_, let registered):
            return "Diese UDID steht nicht in den \(registered) Geräten des Profils. iOS bricht ab, bevor irgendetwas installiert wird."
        }
    }
}

public enum Install {
    /// Two shapes exist: 40 hex digits for older devices and 8+16 for A12 and
    /// later (`00008030-001A2C3D4E5F6071`). A pairing file or a copy-paste can
    /// carry lowercase or dashes, so both are accepted and normalised.
    public static func normalizeUDID(_ text: String) -> String? {
        let stripped = text.filter { !$0.isWhitespace && $0 != "-" }
        guard stripped.count == 24 || stripped.count == 40,
              stripped.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        return stripped.uppercased()
    }

    /// `application-identifier` is `<TEAMID>.<bundle id>`. Team IDs never contain
    /// a dot, so the first dot is the separator even though the bundle part has
    /// several.
    public static func splitAppIdentifier(_ text: String) -> (team: String, bundle: String)? {
        guard let dot = text.firstIndex(of: ".") else { return nil }
        let head = String(text[..<dot])
        let tail = String(text[text.index(after: dot)...])
        guard !head.isEmpty, !tail.isEmpty else { return nil }
        return (head, tail)
    }

    /// The bundle part of a profile identifier may be a wildcard: `dev.local.*`
    /// covers `dev.local.lab`, and a lone `*` covers everything.
    public static func covers(covered: String, bundleIdentifier: String) -> Bool {
        if covered == bundleIdentifier { return true }
        if covered == "*" { return true }
        guard covered.hasSuffix(".*") else { return false }
        let prefix = String(covered.dropLast(2))
        return !prefix.isEmpty && bundleIdentifier.hasPrefix(prefix + ".")
    }

    public static func verdict(
        profile: ProvisioningProfile?,
        bundleIdentifier: String,
        udid: String?,
        now: Date
    ) -> InstallVerdict {
        guard let profile else { return .unsigned }
        guard profile.expirationDate > now else { return .expired }

        guard let appIdentifier = profile.applicationIdentifier,
              let parts = splitAppIdentifier(appIdentifier) else {
            return .profileIncomplete
        }
        if let profileTeam = profile.teamIdentifier,
           !profileTeam.isEmpty,
           profileTeam != parts.team {
            return .teamMismatch(applicationTeam: parts.team, profileTeam: profileTeam)
        }
        guard covers(covered: parts.bundle, bundleIdentifier: bundleIdentifier) else {
            return .profileMismatch(
                appIdentifier: appIdentifier, bundleIdentifier: bundleIdentifier
            )
        }

        if profile.provisionsAllDevices { return .ready }
        guard let devices = profile.provisionedDevices, !devices.isEmpty else {
            return .noDeviceList
        }
        let registered = Set(devices.compactMap(normalizeUDID))
        guard let udid, let normalized = normalizeUDID(udid) else {
            return .deviceNotRegistered(udid: udid ?? "", registered: registered.count)
        }
        guard registered.contains(normalized) else {
            return .deviceNotRegistered(udid: normalized, registered: registered.count)
        }
        return .ready
    }
}

/// The `manifest.plist` that `itms-services://?action=download-manifest` fetches.
/// This is the whole OTA contract: an item, one `software-package` asset, and
/// the bundle identity iOS checks against the .ipa.
public enum OTAManifest {
    public static func make(
        ipaURL: URL,
        bundleIdentifier: String,
        version: String,
        title: String
    ) -> Data? {
        let dictionary: [String: Any] = [
            "items": [
                [
                    "assets": [
                        ["kind": "software-package", "url": ipaURL.absoluteString],
                    ],
                    "metadata": [
                        "bundle-identifier": bundleIdentifier,
                        "bundle-version": version,
                        "kind": "software",
                        "title": title,
                    ],
                ],
            ],
        ]
        return try? PropertyListSerialization.data(
            fromPropertyList: dictionary, format: .xml, options: 0
        )
    }
}
