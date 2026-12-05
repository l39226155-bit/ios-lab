import Foundation
import XCTest
@testable import JailbreakCore

final class LicenseTests: XCTestCase {
    /// Fixed instants so the countdown is deterministic everywhere.
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func later(seconds: TimeInterval) -> Date {
        now.addingTimeInterval(seconds)
    }

    func testWholeWeekCountsAsSevenDays() {
        let expiration = later(seconds: 7 * 86_400)
        XCTAssertEqual(License.daysRemaining(until: expiration, now: now), 7)
        XCTAssertEqual(License.state(until: expiration, now: now), .active(days: 7))
    }

    func testPartialDayRoundsUp() {
        XCTAssertEqual(License.daysRemaining(until: later(seconds: 4 * 3_600), now: now), 1)
        XCTAssertEqual(
            License.daysRemaining(until: later(seconds: 6 * 86_400 + 3_600), now: now), 7
        )
    }

    func testExpiredProfileHasNoDaysLeft() {
        let past = later(seconds: -86_400)
        XCTAssertEqual(License.state(until: past, now: now), .expired)
        XCTAssertEqual(License.daysRemaining(until: past, now: now), 0)
        XCTAssertNil(License.state(until: past, now: now).daysRemaining)
        XCTAssertTrue(License.state(until: past, now: now).isExpired)
    }

    func testExpirationAtThisInstantIsExpired() {
        XCTAssertEqual(License.state(until: now, now: now), .expired)
    }

    func testMissingProfileIsUnsignedNotInfinite() {
        XCTAssertEqual(License.state(until: nil, now: now), .unsigned)
        XCTAssertNil(License.state(until: nil, now: now).daysRemaining)
        XCTAssertEqual(License.badge(for: .unsigned), "UNSIGNIERT")
        XCTAssertEqual(License.label(for: .unsigned), "Ohne Signatur")
    }

    func testBadgeAndLabelReadLikeACountdown() {
        XCTAssertEqual(License.badge(for: .active(days: 7)), "7 TAGE")
        XCTAssertEqual(License.badge(for: .active(days: 1)), "1 TAG")
        XCTAssertEqual(License.badge(for: .expired), "ABGELAUFEN")
        XCTAssertEqual(License.label(for: .active(days: 7)), "Noch 7 Tage")
        XCTAssertEqual(License.label(for: .active(days: 1)), "Noch 1 Tag")
        XCTAssertEqual(License.label(for: .expired), "Abgelaufen")
    }
}
