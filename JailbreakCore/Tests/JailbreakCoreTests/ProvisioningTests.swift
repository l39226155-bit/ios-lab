import Foundation
import XCTest
@testable import JailbreakCore

final class ProvisioningTests: XCTestCase {
    private let expiration = Date(timeIntervalSince1970: 1_900_000_000)

    func testProfileInsideCMSEnvelopeIsParsed() throws {
        let payload = makeProvisioningProfile(
            expiration: expiration, name: "Lab Dev", team: "Lukas Team"
        )
        let envelope = wrapInCMSEnvelope(payload)

        let profile = try XCTUnwrap(Provisioning.profile(from: envelope))
        XCTAssertEqual(profile.expirationDate, expiration)
        XCTAssertEqual(profile.name, "Lab Dev")
        XCTAssertEqual(profile.teamName, "Lukas Team")
    }

    func testSurroundingCertificateBytesAreIgnored() throws {
        let payload = makeProvisioningProfile(expiration: expiration)
        // DER bytes after the plist that would break a naive whole-data parse.
        let envelope = wrapInCMSEnvelope(payload, suffix: [0x00, 0xff, 0x82, 0x01, 0xfe])
        let profile = try XCTUnwrap(Provisioning.profile(from: envelope))
        XCTAssertEqual(profile.expirationDate, expiration)
    }

    func testBarePlistIsAccepted() throws {
        let payload = makeProvisioningProfile(expiration: expiration)
        let profile = try XCTUnwrap(Provisioning.profile(from: payload))
        XCTAssertEqual(profile.expirationDate, expiration)
    }

    func testEntitlementsAndDeviceListAreParsed() throws {
        let payload = makeProvisioningProfile(
            expiration: expiration,
            teamIdentifier: "ABCDE12345",
            appIdentifier: "ABCDE12345.dev.local.lab",
            devices: ["00008030001a2c3d4e5f6071"]
        )
        let profile = try XCTUnwrap(Provisioning.profile(from: wrapInCMSEnvelope(payload)))
        XCTAssertEqual(profile.teamIdentifier, "ABCDE12345")
        XCTAssertEqual(profile.applicationIdentifier, "ABCDE12345.dev.local.lab")
        XCTAssertEqual(profile.provisionedDevices, ["00008030001a2c3d4e5f6071"])
        XCTAssertFalse(profile.provisionsAllDevices)
    }

    func testMissingDeviceKeysStayNilRatherThanEmpty() throws {
        let profile = try XCTUnwrap(Provisioning.profile(from: makeProvisioningProfile(expiration: expiration)))
        XCTAssertNil(profile.provisionedDevices)
        XCTAssertNil(profile.applicationIdentifier)
        XCTAssertNil(profile.teamIdentifier)
    }

    func testProfileWithoutExpirationDateIsRejected() {
        let payload = makeProvisioningProfile(expiration: nil)
        XCTAssertNil(Provisioning.profile(from: payload))
    }

    func testGarbageIsRejectedRatherThanGuessed() {
        XCTAssertNil(Provisioning.profile(from: Data()))
        XCTAssertNil(Provisioning.profile(from: Data([0x30, 0x82, 0x01, 0x0a, 0x02, 0x01])))
        // Plausible markers but broken plist content.
        let broken = Data([0x3c, 0x3f, 0x78, 0x6d, 0x6c, 0x20, 0x76]) + Data("<plist></plist>".utf8)
        XCTAssertNil(Provisioning.profile(from: broken))
    }

    func testSignatureIsReadFromAnArchive() throws {
        let profile = wrapInCMSEnvelope(makeProvisioningProfile(expiration: expiration))
        let archive = try ZipArchive(data: makeStoredZip([
            ("Payload/Lab.app/Info.plist", makeInfoPlist(bundleIdentifier: "dev.local.lab")),
            ("Payload/Lab.app/embedded.mobileprovision", profile),
        ]))

        let signature = try XCTUnwrap(IPA.signature(archive))
        XCTAssertEqual(signature.expirationDate, expiration)
        XCTAssertEqual(
            IPA.provisioningPath(in: archive.entries),
            "Payload/Lab.app/embedded.mobileprovision"
        )
    }

    func testUnsignedArchiveHasNoSignature() throws {
        let archive = try ZipArchive(data: makeStoredZip([
            ("Payload/Lab.app/Info.plist", makeInfoPlist(bundleIdentifier: "dev.local.lab")),
        ]))
        XCTAssertNil(IPA.signature(archive))
    }

    /// A helper app's profile must not stand in for the main app's.
    func testNestedHelperProfileIsIgnored() throws {
        let archive = try ZipArchive(data: makeStoredZip([
            ("Payload/Lab.app/Info.plist", makeInfoPlist(bundleIdentifier: "dev.local.lab")),
            (
                "Payload/Lab.app/PlugIns/Widget.app/embedded.mobileprovision",
                wrapInCMSEnvelope(makeProvisioningProfile(expiration: expiration))
            ),
        ]))
        XCTAssertNil(IPA.signature(archive))
    }
}
