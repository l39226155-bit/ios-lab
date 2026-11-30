import Foundation
import JailbreakCore

// Dopamine's userspace needs exactly four things from the kernel. Everything
// else in the app - bootstrap, injection, UI - is ordinary code that can be
// written today. This file defines that boundary so the missing part is one
// small, honest hole instead of a lie spread over the whole project.

/// What the rest of the app is allowed to assume once an exploit has run.
protocol KernelAccess {
    var provider: String { get }
    func read(address: UInt64, count: Int) -> Data?
    func write(address: UInt64, data: Data) -> Bool
    func kernelTaskPort() -> UInt32?
}

/// A jailbreak tool supplies a KernelAccess. On a build without a bug, it
/// supplies nil - and that is the only reason this app cannot jailbreak.
protocol ExploitProvider {
    var name: String { get }
    var supportedWindow: String { get }
    /// Where the chain would come from, or why there is none.
    var delegation: String { get }
    func obtainKernelAccess() -> KernelAccess?
}

/// Used for every build this project knows about, including supported ones:
/// shipping an exploit chain is not something an app can do "architecturally",
/// it is the whole job. Dopamine itself carries it; this app points at it.
struct DelegatedExploit: ExploitProvider {
    let name: String
    let supportedWindow: String
    let delegation: String

    func obtainKernelAccess() -> KernelAccess? { nil }
}

enum ExploitRegistry {
    static func provider(for version: iOSVersion) -> ExploitProvider {
        guard let window = SupportDatabase.window(for: version) else {
            return DelegatedExploit(
                name: "kein Kandidat",
                supportedWindow: "—",
                delegation: SupportDatabase.reason(for: version)
            )
        }
        return DelegatedExploit(
            name: window.tool,
            supportedWindow: window.text,
            delegation: "Dieser Build liegt im Fenster, aber den Exploit liefert Dopamine - nicht diese IPA."
        )
    }
}
