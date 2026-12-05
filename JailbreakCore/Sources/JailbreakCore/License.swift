import Foundation

/// What a signing profile means for an app right now.
public enum LicenseState: Equatable, Sendable {
    /// The .ipa carries no provisioning profile, so there is no date to count
    /// down. This is not "never expires" - it is "nothing signed it".
    case unsigned
    case expired
    case active(days: Int)

    public var daysRemaining: Int? {
        if case .active(let days) = self { return days }
        return nil
    }

    public var isExpired: Bool { self == .expired }
}

/// All date arithmetic for the countdown lives here, with `now` passed in, so
/// it can be tested without waiting for a clock.
public enum License {
    /// Whole days left, rounded up: a profile that runs out in four hours still
    /// reads as one day, which is what a countdown should say to a person.
    public static func daysRemaining(until expiration: Date, now: Date) -> Int {
        let seconds = expiration.timeIntervalSince(now)
        guard seconds > 0 else { return 0 }
        return Int((seconds / 86_400).rounded(.up))
    }

    public static func state(until expiration: Date?, now: Date) -> LicenseState {
        guard let expiration else { return .unsigned }
        guard expiration > now else { return .expired }
        return .active(days: daysRemaining(until: expiration, now: now))
    }

    /// Short form for the pill in the app list.
    public static func badge(for state: LicenseState) -> String {
        switch state {
        case .unsigned:
            return "UNSIGNIERT"
        case .expired:
            return "ABGELAUFEN"
        case .active(let days):
            return days == 1 ? "1 TAG" : "\(days) TAGE"
        }
    }

    /// Long form for a detail line.
    public static func label(for state: LicenseState) -> String {
        switch state {
        case .unsigned:
            return "Ohne Signatur"
        case .expired:
            return "Abgelaufen"
        case .active(let days):
            return days == 1 ? "Noch 1 Tag" : "Noch \(days) Tage"
        }
    }
}
