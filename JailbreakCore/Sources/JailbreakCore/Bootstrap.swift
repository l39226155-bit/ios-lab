import Foundation

/// Anything that can answer "does this path exist". Injected so the bootstrap
/// check can be tested without a jailbroken device, and so the package stays
/// free of UIKit and of assumptions about the host platform.
public protocol FileSystemProbe: Sendable {
    func exists(atPath path: String) -> Bool
}

public struct RealFileSystem: FileSystemProbe {
    public init() {}

    public func exists(atPath path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

/// The rootless layout Dopamine creates in /var/jb, described as data.
public enum RootlessBootstrap {
    public static let root = "/var/jb"

    public struct Item: Hashable, Sendable {
        /// Relative to `root`, e.g. "/usr/bin/jbctl".
        public let path: String
        public let purpose: String

        public init(path: String, purpose: String) {
            self.path = path
            self.purpose = purpose
        }

        public var absolutePath: String { root + path }
    }

    public static let layout: [Item] = [
        Item(path: "/usr/bin/jbctl", purpose: "Steuerung: jailbreakd, Injection, Respring"),
        Item(path: "/usr/bin/sileo", purpose: "Paketmanager (rootless)"),
        Item(path: "/usr/lib/libjailbreak.dylib", purpose: "Entitlement-/Signatur-Bypass für Prozesse"),
        Item(path: "/usr/lib/libellekit.dylib", purpose: "Tweak-Injection (Substrate-Nachfolger)"),
        Item(path: "/basebin/jbctl", purpose: "Kopie für den Pre-Bootstrap-Zustand"),
        Item(path: "/Library/LaunchDaemons", purpose: "Persistente Dienste, von launchd gestartet"),
        Item(path: "/etc/apt/sources.list.d", purpose: "Repos"),
        Item(path: "/var/lib/dpkg", purpose: "Paketdatenbank"),
        Item(path: "/Applications", purpose: "Systemweite Apps (Sileo, Zebra)"),
    ]

    public struct Report: Equatable, Sendable {
        public let present: [Item]
        public let missing: [Item]

        public var total: Int { present.count + missing.count }
        public var isComplete: Bool { missing.isEmpty && !present.isEmpty }

        public var summary: String {
            "\(present.count) / \(total) Bootstrap-Pfade vorhanden"
        }
    }

    /// A bootstrap needs a writable /var/jb, which needs kernel access. Without
    /// it the answer is always "0 / 9" - copying files inside the app container
    /// does not help, because the sandbox maps the container elsewhere.
    public static func report(using probe: FileSystemProbe = RealFileSystem()) -> Report {
        var present: [Item] = []
        var missing: [Item] = []
        for item in layout {
            if probe.exists(atPath: item.absolutePath) {
                present.append(item)
            } else {
                missing.append(item)
            }
        }
        return Report(present: present, missing: missing)
    }

    public static func summary(using probe: FileSystemProbe = RealFileSystem()) -> String {
        report(using: probe).summary
    }
}
