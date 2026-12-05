import Foundation

/// Why a pairing file was rejected. Each case names the next thing to look at,
/// so a rejection is checkable instead of just "ungültig".
public enum PairingProblem: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case notAPropertyList
    case notADictionary
    case missingKeys([String])
    case malformedUDID(String)
    case malformedHostID(String)

    public var description: String {
        switch self {
        case .empty:
            return "Die Eingabe ist leer."
        case .notAPropertyList:
            return "Keine Property List - weder XML noch binär noch Base64 davon."
        case .notADictionary:
            return "Die Property List ist ein Wörterbuch, aber mit falschem Wurzeltyp."
        case .missingKeys(let keys):
            return "Pflichtschlüssel fehlen: \(keys.joined(separator: ", "))."
        case .malformedUDID(let value):
            return "UDID \"\(value)\" hat keine gültige Form (40 Hex oder 8-16 Hex)."
        case .malformedHostID(let value):
            return "HostID \"\(value)\" ist leer oder enthält Leerraum."
        }
    }
}

/// A lockdownd pairing record - the file SideStore/AltServer work with.
///
/// The app can read and check one; it cannot create one, because that needs a
/// session on `/var/run/usbmuxd`, which the sandbox does not grant.
public struct PairingRecord: Equatable, Sendable {
    /// Without these a record cannot sign an installation request.
    public static let requiredKeys = [
        "DeviceCertificate",
        "EscrowBag",
        "HostCertificate",
        "HostID",
        "HostPrivateKey",
        "RootCertificate",
        "RootPrivateKey",
        "UDID",
    ]

    /// Present in most records, absent in some; never a reason to reject.
    public static let optionalKeys = ["SystemBUID", "WiFiMACAddress"]

    public let udid: String
    public let hostID: String
    /// Every key the record actually carries, sorted.
    public let keys: [String]

    public var summary: String {
        "Pairing-Datei gültig: \(keys.count) Schlüssel, UDID \(udid)"
    }

    /// 40 hex digits for A11 and older, `00008110-001A2C3E0AF8801E` for newer.
    public static func isValidUDID(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        switch parts.count {
        case 1:
            return parts[0].count == 40 && parts[0].allSatisfy(\.isHexDigit)
        case 2:
            return parts[0].count == 8 && parts[1].count == 16
                && parts[0].allSatisfy(\.isHexDigit)
                && parts[1].allSatisfy(\.isHexDigit)
        default:
            return false
        }
    }

    public static func parse(data: Data) -> Result<PairingRecord, PairingProblem> {
        guard !data.isEmpty else { return .failure(.empty) }
        guard let object = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil
        ) else {
            return .failure(.notAPropertyList)
        }
        guard let dictionary = object as? [String: Any] else {
            return .failure(.notADictionary)
        }

        let present = Set(dictionary.keys)
        let missing = requiredKeys.filter { !present.contains($0) }
        guard missing.isEmpty else { return .failure(.missingKeys(missing)) }

        let udid = dictionary["UDID"] as? String ?? ""
        guard isValidUDID(udid) else { return .failure(.malformedUDID(udid)) }

        let hostID = dictionary["HostID"] as? String ?? ""
        guard !hostID.isEmpty,
              !hostID.contains(where: \.isWhitespace) else {
            return .failure(.malformedHostID(hostID))
        }

        return .success(
            PairingRecord(udid: udid, hostID: hostID, keys: present.sorted())
        )
    }

    /// Accepts raw XML, a binary plist pasted as Base64, or either with
    /// surrounding whitespace. The Base64 attempt only runs when the raw bytes
    /// are not a property list, so a real file is never refused because its
    /// text happens to look like Base64.
    public static func parse(text: String) -> Result<PairingRecord, PairingProblem> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }

        switch parse(data: Data(trimmed.utf8)) {
        case .success(let record):
            return .success(record)
        case .failure(let problem):
            guard problem == .notAPropertyList,
                  let decoded = Data(
                    base64Encoded: trimmed, options: .ignoreUnknownCharacters
                  ) else {
                return .failure(problem)
            }
            return parse(data: decoded)
        }
    }
}

/// What the pairing screen is doing right now.
public enum PairingState: Equatable, Sendable {
    case idle
    case awaitingHost
    case imported(PairingRecord)
    case rejected(PairingProblem)

    public var title: String {
        switch self {
        case .idle:       return "Bereit"
        case .awaitingHost: return "Warte auf Host"
        case .imported:   return "Datei geprüft"
        case .rejected:   return "Datei abgelehnt"
        }
    }

    public var isBusy: Bool { self == .awaitingHost }
}

public enum PairingMode {
    /// The socket lockdownd listens on. Inside the app sandbox it is a path
    /// that exists and cannot be connected to.
    public static let socketPath = "/var/run/usbmuxd"

    public static let steps: [String] = [
        "Host starten: JitterbugPair (Windows/macOS) oder AltServer, iPhone per Kabel anschließen, entsperren und \"Vertrauen\" bestätigen.",
        "Der Host schreibt <UDID>.mobiledevicepairing - eine Property List mit Zertifikaten und EscrowBag.",
        "Datei hier ablegen oder ihren Inhalt einfügen. Diese App prüft sie, sie erzeugt keine.",
        "Ein Pairing selbst aufzubauen verlangt eine Sitzung auf \(socketPath); im Sandbox nicht verbindbar.",
    ]

    public static func hostRequirement(using probe: FileSystemProbe = RealFileSystem()) -> String {
        if probe.exists(atPath: socketPath) {
            return "\(socketPath) existiert, ist aus dem Sandbox aber nicht verbindbar."
        }
        return "\(socketPath) fehlt - ohne Host ist kein Pairing möglich."
    }
}
