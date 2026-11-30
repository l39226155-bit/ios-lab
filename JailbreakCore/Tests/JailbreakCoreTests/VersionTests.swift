import XCTest
@testable import JailbreakCore

final class VersionTests: XCTestCase {
    func testParsesFullVersion() {
        let version = iOSVersion("27.2.1")
        XCTAssertEqual(version?.major, 27)
        XCTAssertEqual(version?.minor, 2)
        XCTAssertEqual(version?.patch, 1)
    }

    func testParsesShortVersionsWithZeroPadding() {
        XCTAssertEqual(iOSVersion("18.7"), iOSVersion(18, 7, 0))
        XCTAssertEqual(iOSVersion("26"), iOSVersion(26, 0, 0))
        XCTAssertEqual(iOSVersion(" 26.0.1 "), iOSVersion(26, 0, 1))
    }

    func testRejectsGarbage() {
        XCTAssertNil(iOSVersion(""))
        XCTAssertNil(iOSVersion("   "))
        XCTAssertNil(iOSVersion("abc"))
        XCTAssertNil(iOSVersion("18.x"))
        XCTAssertNil(iOSVersion("27.2.1.4"))
        XCTAssertNil(iOSVersion("27..1"))
        XCTAssertNil(iOSVersion("-1.0"))
    }

    func testOrdersNumericallyNotLexically() {
        // The two cases a string comparison gets wrong.
        XCTAssertLessThan(iOSVersion(18, 7, 1), iOSVersion(18, 7, 10))
        XCTAssertLessThan(iOSVersion(9, 3, 5), iOSVersion(18, 0))
        XCTAssertLessThan(iOSVersion(26, 0, 1), iOSVersion(26, 1))
        XCTAssertLessThan(iOSVersion(26, 1), iOSVersion(27, 0))
        XCTAssertLessThan(iOSVersion(27, 0), iOSVersion(27, 2, 1))
        XCTAssertLessThan(iOSVersion(17, 3, 1), iOSVersion(17, 4))
    }

    func testEqualVersionsCompareEqual() {
        XCTAssertEqual(iOSVersion("27.2.0"), iOSVersion(27, 2))
        XCTAssertFalse(iOSVersion(27, 2, 1) < iOSVersion(27, 2, 1))
        XCTAssertFalse(iOSVersion(27, 2, 1) > iOSVersion(27, 2, 1))
    }

    func testDescriptionKeepsMeaningfulShapes() {
        XCTAssertEqual(iOSVersion("27.2.1")?.description, "27.2.1")
        XCTAssertEqual(iOSVersion("18.7")?.description, "18.7")
        XCTAssertEqual(iOSVersion(26, 0, 0).description, "26.0")
        XCTAssertEqual(iOSVersion(15, 0, 2).description, "15.0.2")
    }
}
