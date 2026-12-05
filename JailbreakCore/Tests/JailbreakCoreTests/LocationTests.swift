import XCTest
@testable import JailbreakCore

final class LocationTests: XCTestCase {
    func testEdgesOfTheRangeAreAllowed() {
        XCTAssertNotNil(Coordinate(90, 180))
        XCTAssertNotNil(Coordinate(-90, -180))
        XCTAssertNotNil(Coordinate(0, 0))
    }

    func testOutOfRangeIsRejected() {
        XCTAssertNil(Coordinate(90.0001, 0))
        XCTAssertNil(Coordinate(-90.0001, 0))
        XCTAssertNil(Coordinate(0, 180.0001))
        XCTAssertNil(Coordinate(0, -180.0001))
    }

    /// NaN compares false against every bound, so a naive range check would let
    /// it through and CoreLocation would receive a coordinate that is not one.
    func testNonFiniteIsRejected() {
        XCTAssertNil(Coordinate(.nan, 0))
        XCTAssertNil(Coordinate(0, .nan))
        XCTAssertNil(Coordinate(.infinity, 0))
        XCTAssertNil(Coordinate(0, -.infinity))
    }

    func testParsingAcceptsWhatPeoplePaste() {
        XCTAssertEqual(Coordinate("52.5163, 13.3777"), Coordinate(52.5163, 13.3777))
        XCTAssertEqual(Coordinate("52.5163 13.3777"), Coordinate(52.5163, 13.3777))
        XCTAssertEqual(Coordinate("52.5163;13.3777"), Coordinate(52.5163, 13.3777))
        XCTAssertEqual(Coordinate("  -33.8568 ,  151.2153 "), Coordinate(-33.8568, 151.2153))
    }

    func testParsingRejectsWrongShapes() {
        XCTAssertNil(Coordinate(""))
        XCTAssertNil(Coordinate("52.5163"))
        XCTAssertNil(Coordinate("52.5163, 13.3777, 12"))
        XCTAssertNil(Coordinate("Norden, Osten"))
        XCTAssertNil(Coordinate("1.2.3 4"))
        // Two numbers, but the second is outside the range.
        XCTAssertNil(Coordinate("52.5163, 213.3777"))
    }

    func testDescriptionKeepsFourDecimals() {
        XCTAssertEqual(Coordinate(52.5163, 13.3777)?.description, "52.5163, 13.3777")
        XCTAssertEqual(Coordinate(-33.8568, 151.2153)?.description, "-33.8568, 151.2153")
        XCTAssertEqual(Coordinate(0, 0)?.description, "0.0000, 0.0000")
    }

    func testCatalogEntriesAreValidAndDistinct() {
        XCTAssertEqual(LocationCatalog.presets.count, 7)
        let names = LocationCatalog.presets.map(\.name)
        XCTAssertEqual(Set(names).count, names.count, "doppelter Name im Katalog")
        for entry in LocationCatalog.presets {
            XCTAssertNotNil(entry.coordinate, "\(entry.name) hat keine gültige Koordinate")
            XCTAssertFalse(entry.name.isEmpty)
        }
    }

    func testGatePrefersTheDeveloperDiskImage() {
        XCTAssertEqual(LocationGate.channel(developerDiskImage: true, kernelAccess: true), .developerDiskImage)
        XCTAssertEqual(LocationGate.channel(developerDiskImage: true, kernelAccess: false), .developerDiskImage)
        XCTAssertEqual(LocationGate.channel(developerDiskImage: false, kernelAccess: true), .kernelTweak)
        XCTAssertEqual(LocationGate.channel(developerDiskImage: false, kernelAccess: false), .unavailable)
    }

    func testEveryChannelExplainsItself() {
        let channels: [LocationChannel] = [.developerDiskImage, .kernelTweak, .unavailable]
        for channel in channels {
            XCTAssertFalse(LocationGate.name(for: channel).isEmpty, "\(channel) ohne Namen")
            XCTAssertFalse(LocationGate.reason(for: channel).isEmpty, "\(channel) ohne Begründung")
        }
        XCTAssertTrue(LocationGate.reason(for: .unavailable).contains("CoreLocation"))
    }
}
