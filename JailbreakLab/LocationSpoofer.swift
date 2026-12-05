import Foundation
import JailbreakCore

// Where a location could come from, and what this app can actually do about
// it. Same shape as ExploitProvider in KernelPrimitives.swift: the mechanism is
// named precisely and then reports why it is not available, instead of a UI
// that pretends to move a pin.

enum LocationOutcome: Equatable {
    case applied(String)
    case unavailable(String)
}

protocol LocationProvider {
    var name: String { get }
    var delegation: String { get }
    func apply(_ coordinate: Coordinate) -> LocationOutcome
}

/// Every channel this build knows about ends here: naming the mechanism is the
/// honest half, having neither the bootstrap nor a paired host is the other.
struct DelegatedLocation: LocationProvider {
    let name: String
    let delegation: String

    func apply(_ coordinate: Coordinate) -> LocationOutcome {
        .unavailable(delegation)
    }
}

enum LocationSimulation {
    /// The developer disk image is mounted here when Xcode or a tooling app has
    /// pushed it. Its presence is what would make `com.apple.dt.simulatelocation`
    /// exist at all - reachable still only from a host over usbmuxd.
    static let developerDiskImagePath = "/Developer"

    static func hasDeveloperDiskImage() -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: developerDiskImagePath, isDirectory: &isDirectory
        )
        return exists && isDirectory.boolValue
    }

    static func channel(kernelAccess: Bool) -> LocationChannel {
        LocationGate.channel(
            developerDiskImage: hasDeveloperDiskImage(),
            kernelAccess: kernelAccess
        )
    }

    static func provider(kernelAccess: Bool) -> LocationProvider {
        let channel = channel(kernelAccess: kernelAccess)
        return DelegatedLocation(
            name: LocationGate.name(for: channel),
            delegation: LocationGate.reason(for: channel)
        )
    }

    /// One line for the header: the channel that would be used, or why none is.
    static func summary(kernelAccess: Bool) -> String {
        let channel = channel(kernelAccess: kernelAccess)
        return channel == .unavailable
            ? "Kein Kanal: \(LocationGate.reason(for: channel))"
            : "Kanal: \(LocationGate.name(for: channel))"
    }

    /// Mirrors ExploitRegistry: no provider in this build hands out a
    /// KernelAccess, so this stays false until one does.
    static var current: LocationProvider { provider(kernelAccess: false) }

    static func summary() -> String { summary(kernelAccess: false) }
}
