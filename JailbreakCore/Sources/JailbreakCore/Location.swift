import Foundation

/// A WGS-84 point, validated the way CoreLocation would report it.
public struct Coordinate: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let latitude: Double
    public let longitude: Double

    public static let latitudeRange = -90.0...90.0
    public static let longitudeRange = -180.0...180.0

    /// Rejects NaN, infinity and out-of-range values. Every other entry point
    /// goes through here, so an impossible coordinate cannot exist.
    public init?(_ latitude: Double, _ longitude: Double) {
        guard latitude.isFinite, longitude.isFinite,
              Self.latitudeRange.contains(latitude),
              Self.longitudeRange.contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Accepts what people actually paste: "52.52, 13.405", "52.52 13.405",
    /// "52.52;13.405". Anything that is not exactly two numbers is rejected -
    /// swapping latitude and longitude silently would be worse than failing.
    public init?(_ text: String) {
        let parts = text
            .replacingOccurrences(of: ";", with: " ")
            .split(whereSeparator: { $0 == "," || $0.isWhitespace })
        guard parts.count == 2,
              let latitude = Double(parts[0]),
              let longitude = Double(parts[1]) else { return nil }
        self.init(latitude, longitude)
    }

    public var description: String {
        String(format: "%.4f, %.4f", latitude, longitude)
    }
}

/// A named place. The raw numbers stay unvalidated so a typo in the table is
/// visible in `coordinate` (nil) and fails a test, instead of vanishing.
public struct NamedLocation: Equatable, Sendable {
    public let name: String
    public let latitude: Double
    public let longitude: Double

    public init(name: String, latitude: Double, longitude: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }

    public var coordinate: Coordinate? { Coordinate(latitude, longitude) }
}

public enum LocationCatalog {
    public static let presets: [NamedLocation] = [
        NamedLocation(name: "Apple Park", latitude: 37.3349, longitude: -122.0090),
        NamedLocation(name: "Berlin, Brandenburger Tor", latitude: 52.5163, longitude: 13.3777),
        NamedLocation(name: "München, Marienplatz", latitude: 48.1374, longitude: 11.5755),
        NamedLocation(name: "London, Big Ben", latitude: 51.5007, longitude: -0.1246),
        NamedLocation(name: "New York, Times Square", latitude: 40.7580, longitude: -73.9855),
        NamedLocation(name: "Tokio, Shibuya", latitude: 35.6595, longitude: 139.7005),
        NamedLocation(name: "Sydney, Opera House", latitude: -33.8568, longitude: 151.2153),
    ]
}

/// How a location could be forced onto the device, and which way is open.
public enum LocationChannel: String, Equatable, Sendable {
    /// Xcode's "Simulate Location": the developer disk image plus DTServiceHub.
    case developerDiskImage
    /// A jailbreak tweak that replaces CLLocationManager (Relocate, libLocation).
    case kernelTweak
    case unavailable
}

public enum LocationGate {
    /// Only two mechanisms exist; the order is the order of least damage.
    public static func channel(developerDiskImage: Bool, kernelAccess: Bool) -> LocationChannel {
        if developerDiskImage { return .developerDiskImage }
        if kernelAccess { return .kernelTweak }
        return .unavailable
    }

    public static func name(for channel: LocationChannel) -> String {
        switch channel {
        case .developerDiskImage: return "Developer Disk Image · com.apple.dt.simulatelocation"
        case .kernelTweak:        return "CoreLocation-Hook · Relocate/libLocation"
        case .unavailable:        return "kein Kanal"
        }
    }

    public static func reason(for channel: LocationChannel) -> String {
        switch channel {
        case .developerDiskImage:
            return "com.apple.dt.simulatelocation hängt an DTServiceHub und läuft über usbmuxd. "
                + "Aus dem Sandbox ist der Dienst nicht erreichbar - ein Host müsste die Position setzen."
        case .kernelTweak:
            return "Ein Hook auf CLLocationManager braucht den Bootstrap unter /var/jb und eine "
                + "Tweak-Dylib. Diese IPA bringt beides nicht mit."
        case .unavailable:
            return "CoreLocation ignoriert eine dritte Meinung. Entweder patcht ein Tweak "
                + "CLLocationManager (Jailbreak) oder ein Host schiebt die Position über das "
                + "Developer Disk Image - beides hat diese App nicht."
        }
    }
}
