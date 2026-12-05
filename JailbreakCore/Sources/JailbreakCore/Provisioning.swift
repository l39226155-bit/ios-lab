import Foundation

/// The parts of an `embedded.mobileprovision` that decide how long an app keeps
/// running and whether this device is allowed to install it at all.
public struct ProvisioningProfile: Equatable, Sendable {
    public let expirationDate: Date
    public let name: String?
    public let teamName: String?
    public let uuid: String?
    public let teamIdentifier: String?
    /// nil when the key is absent, which for a development profile is different
    /// from an empty list.
    public let provisionedDevices: [String]?
    /// Present in enterprise profiles: every device may install, no UDID list.
    public let provisionsAllDevices: Bool
    public let applicationIdentifier: String?

    public init(
        expirationDate: Date,
        name: String? = nil,
        teamName: String? = nil,
        uuid: String? = nil,
        teamIdentifier: String? = nil,
        provisionedDevices: [String]? = nil,
        provisionsAllDevices: Bool = false,
        applicationIdentifier: String? = nil
    ) {
        self.expirationDate = expirationDate
        self.name = name
        self.teamName = teamName
        self.uuid = uuid
        self.teamIdentifier = teamIdentifier
        self.provisionedDevices = provisionedDevices
        self.provisionsAllDevices = provisionsAllDevices
        self.applicationIdentifier = applicationIdentifier
    }
}

public enum Provisioning {
    /// A profile is a PKCS#7/CMS envelope, but its payload sits inside the
    /// envelope verbatim, so the XML between the first `<?xml` and the last
    /// `</plist>` is a complete property list. The DER bytes around it are the
    /// signature and certificates, which nothing here needs to verify.
    ///
    /// Data without those markers is handed back unchanged: that covers an
    /// already-extracted plist and a binary plist, and the parser rejects
    /// anything else.
    public static func plistSlice(in data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        guard let open = data.range(of: Data("<?xml".utf8))?.lowerBound,
              let close = data.range(of: Data("</plist>".utf8), options: .backwards)?.upperBound,
              open < close else {
            return data
        }
        return data.subdata(in: open..<close)
    }

    public static func profile(from data: Data) -> ProvisioningProfile? {
        guard let slice = plistSlice(in: data),
              let object = try? PropertyListSerialization.propertyList(
                  from: slice, options: [], format: nil
              ),
              let dictionary = object as? [String: Any],
              let expiration = dictionary["ExpirationDate"] as? Date else {
            return nil
        }
        let entitlements = dictionary["Entitlements"] as? [String: Any]
        return ProvisioningProfile(
            expirationDate: expiration,
            name: dictionary["Name"] as? String,
            teamName: dictionary["TeamName"] as? String,
            uuid: dictionary["UUID"] as? String,
            teamIdentifier: (dictionary["TeamIdentifier"] as? [String])?.first,
            provisionedDevices: dictionary["ProvisionedDevices"] as? [String],
            provisionsAllDevices: (dictionary["ProvisionsAllDevices"] as? Bool) ?? false,
            applicationIdentifier: entitlements?["application-identifier"] as? String
        )
    }
}
