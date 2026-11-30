import Darwin
import Foundation

/// How Dopamine gets tweaks into other processes, and why this app cannot.
enum TweakInjection {
    static let ellekit = "/var/jb/usr/lib/libellekit.dylib"

    /// What has to be true before a tweak can load into another app:
    ///
    /// 1. `libellekit.dylib` exists in /var/jb (needs a bootstrap).
    /// 2. The target process is launched with the dylib injected - either via
    ///    DYLD_INSERT_LIBRARIES from launchd, or by rewriting the dyld shared
    ///    cache, which needs kernel write access.
    /// 3. The target accepts a foreign dylib: library validation off
    ///    (`com.apple.private.skip-library-validation`) or the dylib is inside
    ///    the trust cache.
    ///
    /// Step 1 is a file copy. Steps 2 and 3 are the jailbreak.
    static let requirements: [String] = [
        "Bootstrap unter /var/jb vorhanden",
        "Prozessstart mit injizierter Dylib (launchd oder dyld-Shared-Cache-Patch)",
        "Library Validation aus bzw. Dylib im Trust Cache",
    ]

    static func probe() -> String {
        guard FileManager.default.fileExists(atPath: ellekit) else {
            return "\(ellekit) fehlt - ohne Bootstrap keine Injection."
        }
        guard let handle = dlopen(ellekit, RTLD_NOW) else {
            let reason = dlerror().map { String(cString: $0) } ?? "unbekannt"
            return "dlopen(\(ellekit)) -> \(reason)"
        }
        dlclose(handle)
        return "ElleKit geladen - Injection möglich."
    }
}
