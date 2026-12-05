import Foundation
import XCTest
@testable import JailbreakCore

final class InstallTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let device = "00008030-001A2C3D4E5F6071"
    private let other = "00008110-000E1F2A3B4C5D6E"
    private let bundle = "dev.local.lab"

    private func profile(
        devices: [String]? = ["00008030001a2c3d4e5f6071"],
        allDevices: Bool = false,
        expiresIn days: Double = 7,
        appIdentifier: String? = "ABCDE12345.dev.local.lab",
        teamIdentifier: String? = "ABCDE12345"
    ) -> ProvisioningProfile {
        ProvisioningProfile(
            expirationDate: now.addingTimeInterval(days * 86_400),
            name: "Profil",
            teamName: "Team",
            teamIdentifier: teamIdentifier,
            provisionedDevices: devices,
            provisionsAllDevices: allDevices,
            applicationIdentifier: appIdentifier
        )
    }

    private func verdict(
        _ profile: ProvisioningProfile?,
        udid: String? = nil,
        bundle: String? = nil
    ) -> InstallVerdict {
        Install.verdict(
            profile: profile,
            bundleIdentifier: bundle ?? self.bundle,
            udid: udid ?? device,
            now: now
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
        XCTAssertNil(Install.normalizeUDID("00008030001a2c3d4e5f607"))      // 23 digits
        XCTAssertNil(Install.normalizeUDID("00008030001a2c3d4e5f60711"))     // 25 digits
        XCTAssertNil(Install.normalizeUDID("00008030001a2c3d4e5f60zz"))      // not hex
    }

    // MARK: - Verdict

    func testRegisteredDeviceIsReady() {
        XCTAssertEqual(verdict(profile()), .ready)
        XCTAssertTrue(verdict(profile()).isReady)
    }

    func testLowercaseUDIDFromCopyPasteStillMatches() {
        XCTAssertEqual(verdict(profile(), udid: device.lowercased()), .ready)
    }

    func testForeignDeviceIsRefusedBeforeInstalling() {
        XCTAssertEqual(
            verdict(profile(), udid: other),
            .deviceNotRegistered(udid: "00008110000E1F2A3B4C5D6E", registered: 1)
        )
    }

    /// The bridge the app relies on: a pairing file writes the dashed form, a
    /// profile lists the packed form, and both must be the same device.
    func testDashedPairingUDIDMatchesPackedProfileEntry() {
        let fromPairingFile = "00008030-001A2C3D4E5F6071"
        let fromProfile = "00008030001a2c3d4e5f6071"
        XCTAssertEqual(verdict(profile(devices: [fromProfile]), udid: fromPairingFile), .ready)
    }

    func testMissingUDIDIsNotTreatedAsMatch() {
        guard case .deviceNotRegistered = verdict(profile(), udid: "") else {
            return XCTFail("ohne UDID darf nichts als installierbar gelten")
        }
        guard case .deviceNotRegistered = verdict(profile(), udid: "unsinn") else {
            return XCTFail("unbrauchbare UDID darf nichts freischalten")
        }
    }

    func testExpiredProfileWinsOverRegistration() {
        XCTAssertEqual(verdict(profile(expiresIn: -1)), .expired)
    }

    func testEnterpriseProfileNeedsNoDeviceList() {
        XCTAssertEqual(
            verdict(profile(devices: nil, allDevices: true), udid: ""), .ready
        )
    }

    func testProfileWithoutDevicesCannotBeInstalled() {
        XCTAssertEqual(verdict(profile(devices: nil)), .noDeviceList)
        XCTAssertEqual(verdict(profile(devices: [])), .noDeviceList)
    }

    func testUnsignedIPAVerdictExplainsItself() {
        XCTAssertEqual(verdict(nil), .unsigned)
        XCTAssertEqual(Install.verdict(profile: nil, bundleIdentifier: bundle, udid: device, now: now), .unsigned)
        XCTAssertTrue(InstallVerdict.unsigned.description.contains("kein Signaturprofil"))
    }

    // MARK: - Does the profile belong to this app?

    func testProfileForThisBundleIsAccepted() throws {
        let parts = try XCTUnwrap(Install.splitAppIdentifier("ABCDE12345.dev.local.lab"))
        XCTAssertEqual(parts.team, "ABCDE12345")
        XCTAssertEqual(parts.bundle, "dev.local.lab")
        XCTAssertFalse(parts.team.contains("."), "Team-Anteil darf beim ersten Punkt enden")
        XCTAssertEqual(verdict(profile()), .ready)
    }

    func testProfileForAnotherAppIsRefused() {
        let foreign = profile(appIdentifier: "ABCDE12345.com.other.app")
        XCTAssertEqual(
            verdict(foreign),
            .profileMismatch(appIdentifier: "ABCDE12345.com.other.app", bundleIdentifier: bundle)
        )
        XCTAssertFalse(verdict(foreign).isReady)
    }

    func testWildcardProfileCoversMatchingBundleOnly() {
        XCTAssertEqual(verdict(profile(appIdentifier: "ABCDE12345.dev.local.*")), .ready)
        // One star stands for every remaining component, so a deeper bundle is
        // still covered - but a different top label is not.
        XCTAssertEqual(verdict(profile(appIdentifier: "ABCDE12345.dev.*"), bundle: "dev.other.app"), .ready)
        XCTAssertEqual(
            verdict(profile(appIdentifier: "ABCDE12345.dev.*"), bundle: "prod.other.app"),
            .profileMismatch(appIdentifier: "ABCDE12345.dev.*", bundleIdentifier: "prod.other.app")
        )
        // A wildcard must stop at a label boundary, not match mid-word.
        XCTAssertEqual(
            verdict(profile(appIdentifier: "ABCDE12345.dev.loc*"), bundle: "dev.local.lab"),
            .profileMismatch(appIdentifier: "ABCDE12345.dev.loc*", bundleIdentifier: "dev.local.lab")
        )
        XCTAssertEqual(verdict(profile(appIdentifier: "ABCDE12345.*")), .ready)
    }

    func testTeamIdentifierMustAgreeWithTheAppIdentifier() {
        XCTAssertEqual(
            verdict(profile(teamIdentifier: "ZZZZZ99999")),
            .teamMismatch(applicationTeam: "ABCDE12345", profileTeam: "ZZZZZ99999")
        )
    }

    func testMissingApplicationIdentifierIsIncompleteNotReady() {
        XCTAssertEqual(verdict(profile(appIdentifier: nil)), .profileIncomplete)
        XCTAssertEqual(verdict(profile(appIdentifier: "")), .profileIncomplete)
        XCTAssertEqual(verdict(profile(appIdentifier: "ABCDE12345")), .profileIncomplete)
        XCTAssertEqual(verdict(profile(appIdentifier: ".dev.local.lab")), .profileIncomplete)
    }

    func testBundleCheckRunsBeforeDeviceCheck() {
        // Wrong app and unregistered device: the mismatch must be what is shown.
        XCTAssertEqual(
            verdict(profile(appIdentifier: "ABCDE12345.com.other.app"), udid: other),
            .profileMismatch(appIdentifier: "ABCDE12345.com.other.app", bundleIdentifier: bundle)
        )
    }

    func testCoversIsAPlainPrefixRuleOnLabels() {
        XCTAssertTrue(Install.covers(covered: "dev.local.lab", bundleIdentifier: "dev.local.lab"))
        XCTAssertTrue(Install.covers(covered: "dev.local.*", bundleIdentifier: "dev.local.lab"))
        XCTAssertTrue(Install.covers(covered: "*", bundleIdentifier: "anything.at.all"))
        XCTAssertFalse(Install.covers(covered: "dev.local.la", bundleIdentifier: "dev.local.lab"))
        XCTAssertFalse(Install.covers(covered: "dev.*", bundleIdentifier: "devother.app"))
        XCTAssertFalse(Install.covers(covered: ".*", bundleIdentifier: "dev.local.lab"))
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
