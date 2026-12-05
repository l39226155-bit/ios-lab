import Combine
import Darwin
import Foundation
import JailbreakCore
import UIKit

/// The Dopamine flow as a state machine: check the build, obtain kernel access,
/// install the bootstrap, inject, done. On 27.2.1 it stops after step one, and
/// the log says exactly why.
@MainActor
final class JailbreakController: ObservableObject {
    enum Stage: Equatable {
        case idle
        case unsupported(String)
        case exploiting(String)
        case bootstrapping
        case injecting
        case ready
        case failed(String)

        var title: String {
            switch self {
            case .idle:                 return "Bereit"
            case .unsupported:          return "Nicht unterstützt"
            case .exploiting(let name): return "Exploit: \(name)"
            case .bootstrapping:        return "Bootstrap wird installiert"
            case .injecting:            return "Injection wird vorbereitet"
            case .ready:                return "Jailbroken"
            case .failed:               return "Fehlgeschlagen"
            }
        }

        var isRunning: Bool {
            switch self {
            case .exploiting, .bootstrapping, .injecting: return true
            default: return false
            }
        }

        var isBlocked: Bool {
            if case .unsupported = self { return true }
            return false
        }
    }

    struct LogLine: Identifiable {
        let id = UUID()
        let text: String
        let isError: Bool
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var log: [LogLine] = []

    let version: iOSVersion
    let deviceName: String

    init(versionText: String = UIDevice.current.systemVersion,
         deviceName: String = JailbreakController.hardwareIdentifier()) {
        self.version = iOSVersion(versionText) ?? iOSVersion(0, 0)
        self.deviceName = deviceName
    }

    var supportWindow: SupportedWindow? { SupportDatabase.window(for: version) }

    var statusLine: String {
        if let window = supportWindow {
            return "Unterstützt von \(window.tool) (\(window.text))"
        }
        return "Kein Exploit für \(version) auf A13"
    }

    func run() async {
        guard !stage.isRunning else { return }
        log.removeAll()
        append("Gerät: \(deviceName)")
        append("System: iOS \(version)")

        guard let window = supportWindow else {
            stage = .unsupported(SupportDatabase.reason(for: version))
            append("Kein Exploit-Fenster. Kette endet hier, wie bei jeder IPA.")
            append("Bootstrap: \(RootlessBootstrap.summary())")
            append("Injection: \(TweakInjection.probe())")
            return
        }

        append("Fenster: \(window.tool) (\(window.text))")
        let provider = ExploitRegistry.provider(for: version)
        stage = .exploiting(provider.name)
        append("Exploit-Provider: \(provider.name)")

        guard provider.obtainKernelAccess() != nil else {
            append(provider.delegation, isError: true)
            stage = .failed(provider.delegation)
            return
        }

        // Unreachable while every provider returns nil, but kept whole so the
        // flow matches Dopamine's once a real KernelAccess exists.
        stage = .bootstrapping
        append("Bootstrap-Ziel: \(RootlessBootstrap.root) (\(RootlessBootstrap.layout.count) Pfade)")

        stage = .injecting
        append("Injection über \(TweakInjection.ellekit)")

        stage = .ready
        append("Fertig.")
    }

    func reset() {
        guard !stage.isRunning else { return }
        stage = .idle
        log.removeAll()
    }

    private func append(_ text: String, isError: Bool = false) {
        log.append(LogLine(text: text, isError: isError))
    }

    // `uname` touches no actor-isolated state, and the default argument above
    // runs before self exists, so this must not inherit @MainActor.
    nonisolated private static func hardwareIdentifier() -> String {
        var info = utsname()
        uname(&info)
        let machine = withUnsafePointer(to: &info.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 256) {
                String(cString: $0)
            }
        }
        switch machine {
        case "iPhone12,1": return "iPhone 11 (iPhone12,1 / n104ap)"
        case "iPhone12,3": return "iPhone 11 Pro (iPhone12,3 / d421ap)"
        case "iPhone12,5": return "iPhone 11 Pro Max (iPhone12,5 / d431ap)"
        default: return machine
        }
    }
}
