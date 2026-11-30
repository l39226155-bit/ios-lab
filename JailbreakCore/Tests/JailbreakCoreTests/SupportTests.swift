import XCTest
@testable import JailbreakCore

final class SupportTests: XCTestCase {
    private let fugu15 = SupportDatabase.a12a13[0]
    private let momentarius = SupportDatabase.a12a13[1]

    func testWindowBoundsAreInclusive() {
        XCTAssertTrue(fugu15.contains(iOSVersion(15, 0)))
        XCTAssertTrue(fugu15.contains(iOSVersion(18, 7, 1)))
        XCTAssertTrue(momentarius.contains(iOSVersion(26, 0)))
        XCTAssertTrue(momentarius.contains(iOSVersion(26, 0, 1)))
    }

    func testWindowBoundsExcludeNeighbours() {
        XCTAssertFalse(fugu15.contains(iOSVersion(14, 8, 1)))
        XCTAssertFalse(fugu15.contains(iOSVersion(18, 7, 2)))
        XCTAssertFalse(momentarius.contains(iOSVersion(25, 7)))
        XCTAssertFalse(momentarius.contains(iOSVersion(26, 1)))
    }

    /// The case this project exists for: the device in question.
    func testUserDevice27_2_1IsNotSupported() {
        let version = iOSVersion("27.2.1")!
        XCTAssertNil(SupportDatabase.window(for: version))
        XCTAssertFalse(SupportDatabase.isSupported(version))

        let reason = SupportDatabase.reason(for: version)
        XCTAssertTrue(reason.contains("27.2.1"), reason)
        XCTAssertTrue(reason.contains("15.0 – 18.7.1"), reason)
        XCTAssertTrue(reason.contains("26.0 – 26.0.1"), reason)
    }

    /// A regression guard: the gap between the two windows must stay a gap, and
    /// nothing may quietly widen to cover 27.x.
    func testUnsupportedGapAndTail() {
        for text in ["18.7.2", "18.7.8", "19.0", "25.7", "26.1", "26.7.3", "27.0", "27.2", "27.3"] {
            let version = iOSVersion(text)!
            XCTAssertNil(SupportDatabase.window(for: version), "\(text) must not be covered")
        }
    }

    /// 17.3.2 is *inside* the A12/A13 window. The 17.4 boundary that caps A14
    /// and newer does not apply here, and a test that assumed otherwise would
    /// wrongly narrow the only range that still matters for this hardware.
    func testA13IsNotCappedAt17_3_1() {
        XCTAssertNotNil(SupportDatabase.window(for: iOSVersion("17.3.2")!))
        XCTAssertNotNil(SupportDatabase.window(for: iOSVersion("18.0")!))
    }

    func testEverySupportedVersionFindsItsWindow() {
        let cases: [(String, String)] = [
            ("15.0", "fugu15"),
            ("16.6.1", "fugu15"),
            ("17.0.1", "fugu15"),
            ("18.7.1", "fugu15"),
            ("26.0", "Momentarius"),
            ("26.0.1", "Momentarius"),
        ]
        for (text, expected) in cases {
            let window = SupportDatabase.window(for: iOSVersion(text)!)
            XCTAssertNotNil(window, text)
            XCTAssertTrue(window?.tool.contains(expected) == true, "\(text) -> \(window?.tool ?? "nil")")
        }
    }

    func testWindowsAreDisjointAndAscending() {
        let sorted = SupportDatabase.a12a13.sorted { $0.from < $1.from }
        XCTAssertEqual(sorted, SupportDatabase.a12a13, "windows must be listed in ascending order")
        for (left, right) in zip(sorted, sorted.dropFirst()) {
            XCTAssertLessThan(left.to, right.from, "windows \(left.text) and \(right.text) overlap")
        }
    }
}
