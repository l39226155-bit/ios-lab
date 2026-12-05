import Foundation
import XCTest
@testable import JailbreakCore

final class InstallTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let device = "00008030-001A2C3D4E5F6071"
    private let other = "00008110-000E1F2A3B4C5D6E"

    private func profile(
        devices: [String]? = ["00008030001a2c3d4e5f6071"],
        allDevices: Bool = false,
        expiresIn days: Double = 7
    ) -> ProvisioningProfile {
        ProvisioningProfile(
            expirationDate: now.addingTimeInterval(days * 86_400),
            name: "Profil",
            teamName: "Team",
            provisionedDevices: devices,
            provisionsAllDevices: allDevices
        )
    }

    // MARK: - UDID

    func testUDIDNormalisation() {
        XCTAssertEqual(Install.normalizeUDID(device), "00008030001A2C3D4E5F6071")
        // Older devices use the 40 digit form; both must pass.
        XCTAssertEqual(
            Install.normalizeUDID("b8c1d2e3f4a5b6c7d8e9f0a1b2c3d4e5f6071829"),
            "B8C1D2E3F4A5B6C7D8E9F0A1B2C3D4E5F6071829"
        )
        XCTAssertEqual(Install.normalizeUDID(" 00008030001a2c3d4e5f6071 "), "00008030001A2C3D4E5F6071")
        XCTAssertEqual(Install.normalizeUDID("00008030-001A-2C3D-4E5F-6071"), "00008030001A2C3D4E5F6071")
        XCTAssertNil(Install.normalizeUDID(""))
        XCTAssertNil(Install.normalizeUDID("00008030001a2c3d4e5f607"))      // 39 digits
        XCTAssertNil(Install.normalizeUDID("00008030001a2c3d4e5f60711"))     // 41 digits
        XCTAssertNil(Install.normalizeUDID("00008030001a2c3d4e5f60zz"))      // not hex
    }

    // MARK: - Verdict

    func testRegisteredDeviceIsReady() {
        let verdict = Install.verdict(profile: profile(), udid: device, now: now)
        XCTAssertEqual(verdict, .ready)
        XCTAssertTrue(verdict.isReady)
    }

    func testLowercaseUDIDFromCopyPasteStillMatches() {
        XCTAssertEqual(
            Install.verdict(profile: profile(), udid: device.lowercased(), now: now), .ready
        )
    }

    func testForeignDeviceIsRefusedBeforeInstalling() {
        XCTAssertEqual(
            Install.verdict(profile: profile(), udid: other, now: now),
            .deviceNotRegistered(udid: "00008110000E1F2A3B4C5D6E", registered: 1)
        )
    }

    func testMissingUDIDIsNotTreatedAsMatch() {
        guard case .deviceNotRegistered = Install.verdict(profile: profile(), udid: nil, now: now) else {
            return XCTFail("ohne UDID darf nichts als installierbar gelten")
        }
        guard case .deviceNotRegistered = Install.verdict(profile: profile(), udid: "unsinn", now: now) else {
            return XCTFail("unbrauchbare UDID darf nichts freischalten")
        }
    }

    func testExpiredProfileWinsOverRegistration() {
        XCTAssertEqual(
            Install.verdict(profile: profile(expiresIn: -1), udid: device, now: now), .expired
        )
    }

    func testEnterpriseProfileNeedsNoDeviceList() {
        XCTAssertEqual(
            Install.verdict(profile: profile(devices: nil, allDevices: true), udid: nil, now: now),
            .ready
        )
    }

    func testProfileWithoutDevicesCannotBeInstalled() {
        XCTAssertEqual(
            Install.verdict(profile: profile(devices: nil), udid: device, now: now), .noDeviceList
        )
        XCTAssertEqual(
            Install.verdict(profile: profile(devices: []), udid: device, now: now), .noDeviceList
        )
    }

    func testUnsignedIPAVerdictExplainsItself() {
        XCTAssertEqual(Install.verdict(profile: nil, udid: device, now: now), .unsigned)
        XCTAssertTrue(InstallVerdict.unsigned.description.contains("kein Signaturprofil"))
    }

    // MARK: - Manifest

    func testManifestIsTheShapeInstalldExpects() throws {
        let ipa = URL(string: "http://127.0.0.1:8080/app.ipa")!
        let data = try XCTUnwrap(
            OTAManifest.make(ipaURL: ipa, bundleIdentifier: "dev.local.lab", version: "1.2.3", title: "Lab")
        )
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let root = try XCTUnwrap(object as? [String: Any])
        let items = try XCTUnwrap(root["items"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1)

        let assets = try XCTUnwrap(items[0]["assets"] as? [[String: Any]])
        XCTAssertEqual(assets.first?["kind"] as? String, "software-package")
        XCTAssertEqual(assets.first?["url"] as? String, "http://127.0.0.1:8080/app.ipa")

        let metadata = try XCTUnwrap(items[0]["metadata"] as? [String: Any])
        XCTAssertEqual(metadata["bundle-identifier"] as? String, "dev.local.lab")
        XCTAssertEqual(metadata["bundle-version"] as? String, "1.2.3")
        XCTAssertEqual(metadata["kind"] as? String, "software")
        XCTAssertEqual(metadata["title"] as? String, "Lab")
    }

    func testManifestIsXMLSoInstalldCanReadIt() throws {
        let data = try XCTUnwrap(
            OTAManifest.make(
                ipaURL: URL(string: "http://127.0.0.1:1/a.ipa")!,
                bundleIdentifier: "dev.local.lab",
                version: "1",
                title: "Lab"
            )
        )
        XCTAssertTrue(String(decoding: data, as: UTF8.self).hasPrefix("<?xml"))
    }
}
