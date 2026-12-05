import Foundation
import XCTest
@testable import JailbreakCore

final class RepositoryTests: XCTestCase {
    private let sourceURL = URL(string: "https://apps.example.com/repo.json")!

    private func json(_ apps: String, name: String = "Beispiel") -> Data {
        Data("""
        { "name": "\(name)", "apps": [\(apps)] }
        """.utf8)
    }

    private let oneApp = """
    { "name": "Beispiel App",
      "bundleIdentifier": "com.example.app",
      "version": "1.0.0",
      "downloadURL": "https://apps.example.com/app.ipa",
      "description": "Eine App" }
    """

    func testParsesAWellFormedRepository() throws {
        let source = try Repository.parse(json(oneApp), sourceURL: sourceURL).get()

        XCTAssertEqual(source.name, "Beispiel")
        XCTAssertEqual(source.apps.count, 1)
        let app = try XCTUnwrap(source.apps.first)
        XCTAssertEqual(app.name, "Beispiel App")
        XCTAssertEqual(app.bundleIdentifier, "com.example.app")
        XCTAssertEqual(app.version, "1.0.0")
        XCTAssertEqual(app.downloadURL.absoluteString, "https://apps.example.com/app.ipa")
        XCTAssertEqual(app.detail, "Eine App")
        XCTAssertEqual(app.id, "com.example.app@1.0.0")
    }

    func testSourceURLMustBeHTTPS() {
        XCTAssertNil(Repository.validateSourceURL("https://apps.example.com/repo.json"))
        XCTAssertNotNil(Repository.validateSourceURL("http://apps.example.com/repo.json"))
        XCTAssertNotNil(Repository.validateSourceURL("ftp://apps.example.com/repo.json"))
        XCTAssertNotNil(Repository.validateSourceURL("apps.example.com/repo.json"))
        XCTAssertNotNil(Repository.validateSourceURL("   "))
    }

    /// A repository is untrusted input; an http download URL inside an https
    /// repository would still be a plaintext binary.
    func testPlainHTTPDownloadURLIsRefused() {
        let plain = oneApp.replacingOccurrences(of: "https://apps.example.com/app.ipa",
                                                with: "http://apps.example.com/app.ipa")
        XCTAssertEqual(Repository.parse(json(plain), sourceURL: sourceURL),
                       .failure(.invalidURLEntry("http://apps.example.com/app.ipa")))
    }

    func testMissingFieldsAreNamed() {
        let noVersion = """
        { "name": "X", "bundleIdentifier": "com.example.x",
          "downloadURL": "https://apps.example.com/x.ipa" }
        """
        XCTAssertEqual(Repository.parse(json(noVersion), sourceURL: sourceURL),
                       .failure(.missingField("apps[0].version")))

        let badBundle = oneApp.replacingOccurrences(of: "com.example.app", with: "keinPunkt")
        XCTAssertEqual(Repository.parse(json(badBundle), sourceURL: sourceURL),
                       .failure(.missingField("apps[0].bundleIdentifier")))
    }

    func testMalformedJSONAndEmptyRepository() {
        XCTAssertEqual(Repository.parse(Data("kein json".utf8), sourceURL: sourceURL),
                       .failure(.invalidJSON("Wurzel ist kein Objekt")))
        XCTAssertEqual(Repository.parse(json(""), sourceURL: sourceURL), .failure(.empty))
        XCTAssertEqual(Repository.parse(Data("""
        { "apps": [] }
        """.utf8), sourceURL: sourceURL), .failure(.missingField("name")))
    }

    func testUpdateComparisonIsNumeric() {
        XCTAssertTrue(Repository.isUpdate(installed: "1.9.0", available: "1.10.0"))
        XCTAssertTrue(Repository.isUpdate(installed: "1.0", available: "1.0.1"))
        XCTAssertFalse(Repository.isUpdate(installed: "2.0.0", available: "1.9.9"))
        XCTAssertFalse(Repository.isUpdate(installed: "1.0.0", available: "1.0.0"))
        // Unparseable versions still answer, by plain inequality.
        XCTAssertTrue(Repository.isUpdate(installed: "beta", available: "release"))
        XCTAssertFalse(Repository.isUpdate(installed: "beta", available: "beta"))
    }
}
