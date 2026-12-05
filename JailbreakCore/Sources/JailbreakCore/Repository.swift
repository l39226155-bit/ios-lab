import Foundation

/// One app listed by a repository. Untrusted input: every field is validated
/// before it becomes a URL we would download from.
public struct RepositoryApp: Equatable, Sendable, Identifiable {
    public let name: String
    public let bundleIdentifier: String
    public let version: String
    public let downloadURL: URL
    public let detail: String
    public let sha256: String?
    public let size: Int?

    public init(
        name: String,
        bundleIdentifier: String,
        version: String,
        downloadURL: URL,
        detail: String,
        sha256: String? = nil,
        size: Int? = nil
    ) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.downloadURL = downloadURL
        self.detail = detail
        self.sha256 = sha256
        self.size = size
    }

    public var id: String { "\(bundleIdentifier)@\(version)" }
}

public struct RepositorySource: Equatable, Sendable {
    public let name: String
    public let apps: [RepositoryApp]
}

public enum RepositoryProblem: Error, Equatable, Sendable, CustomStringConvertible {
    case notHTTPS(String)
    case invalidJSON(String)
    case missingField(String)
    case invalidURLEntry(String)
    case empty

    public var description: String {
        switch self {
        case .notHTTPS(let url):
            return "Nur HTTPS: \(url)"
        case .invalidJSON(let reason):
            return "JSON nicht lesbar: \(reason)"
        case .missingField(let field):
            return "Feld fehlt: \(field)"
        case .invalidURLEntry(let value):
            return "Ungültige Download-URL: \(value)"
        case .empty:
            return "Die Quelle enthält keine Apps."
        }
    }
}

public enum Repository {
    /// Adding a source is a network request to an address the user typed, so
    /// http is refused outright rather than "warned about".
    public static func validateSourceURL(_ text: String) -> RepositoryProblem? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              url.host?.isEmpty == false else {
            return .notHTTPS(text)
        }
        return nil
    }

    public static func parse(_ data: Data, sourceURL: URL) -> Result<RepositorySource, RepositoryProblem> {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            return .failure(.invalidJSON("Wurzel ist kein Objekt"))
        }
        guard let name = root["name"] as? String, !name.isEmpty else {
            return .failure(.missingField("name"))
        }
        guard let rawApps = root["apps"] as? [Any] else {
            return .failure(.missingField("apps"))
        }
        guard !rawApps.isEmpty else { return .failure(.empty) }

        var apps: [RepositoryApp] = []
        for (index, item) in rawApps.enumerated() {
            guard let dict = item as? [String: Any] else {
                return .failure(.missingField("apps[\(index)]"))
            }
            guard let appName = dict["name"] as? String, !appName.isEmpty else {
                return .failure(.missingField("apps[\(index)].name"))
            }
            guard let bundleIdentifier = dict["bundleIdentifier"] as? String,
                  IPA.isValidBundleIdentifier(bundleIdentifier) else {
                return .failure(.missingField("apps[\(index)].bundleIdentifier"))
            }
            guard let version = dict["version"] as? String, !version.isEmpty else {
                return .failure(.missingField("apps[\(index)].version"))
            }
            guard let urlText = dict["downloadURL"] as? String,
                  let url = URL(string: urlText),
                  url.scheme?.lowercased() == "https",
                  url.host?.isEmpty == false else {
                return .failure(.invalidURLEntry(dict["downloadURL"] as? String ?? ""))
            }
            apps.append(
                RepositoryApp(
                    name: appName,
                    bundleIdentifier: bundleIdentifier,
                    version: version,
                    downloadURL: url,
                    detail: (dict["description"] as? String) ?? "",
                    sha256: dict["sha256"] as? String,
                    size: dict["size"] as? Int
                )
            )
        }
        _ = sourceURL  // kept for provenance in the caller's records
        return .success(RepositorySource(name: name, apps: apps))
    }

    /// Numeric comparison, not string comparison: 1.10.0 is newer than 1.9.0.
    public static func isUpdate(installed: String, available: String) -> Bool {
        guard let current = iOSVersion(installed), let next = iOSVersion(available) else {
            return installed != available
        }
        return next > current
    }
}
