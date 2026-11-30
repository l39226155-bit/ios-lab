import XCTest
@testable import JailbreakCore

/// A bootstrap check that can be pointed at any imaginary device.
private struct FakeFileSystem: FileSystemProbe {
    let existing: Set<String>

    init(_ existing: [String]) {
        self.existing = Set(existing)
    }

    func exists(atPath path: String) -> Bool {
        existing.contains(path)
    }
}

final class BootstrapTests: XCTestCase {
    func testLayoutIsWellFormed() {
        XCTAssertEqual(RootlessBootstrap.root, "/var/jb")
        XCTAssertEqual(RootlessBootstrap.layout.count, 9)

        let paths = RootlessBootstrap.layout.map(\.path)
        XCTAssertEqual(Set(paths).count, paths.count, "duplicate path in layout")

        for item in RootlessBootstrap.layout {
            XCTAssertTrue(item.path.hasPrefix("/"), "\(item.path) must be absolute below the root")
            XCTAssertFalse(item.path.hasSuffix("/"), "\(item.path) must not end in a slash")
            XCTAssertTrue(item.absolutePath.hasPrefix("/var/jb/"), item.absolutePath)
            XCTAssertFalse(item.purpose.isEmpty, "\(item.path) has no purpose")
        }
    }

    func testStockDeviceReportsNothingPresent() {
        let report = RootlessBootstrap.report(using: FakeFileSystem([]))
        XCTAssertEqual(report.present.count, 0)
        XCTAssertEqual(report.missing.count, 9)
        XCTAssertEqual(report.total, 9)
        XCTAssertFalse(report.isComplete)
        XCTAssertEqual(report.summary, "0 / 9 Bootstrap-Pfade vorhanden")
    }

    func testCompleteBootstrap() {
        let all = RootlessBootstrap.layout.map(\.absolutePath)
        let report = RootlessBootstrap.report(using: FakeFileSystem(all))
        XCTAssertEqual(report.present.count, 9)
        XCTAssertTrue(report.missing.isEmpty)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.summary, "9 / 9 Bootstrap-Pfade vorhanden")
    }

    func testPartialBootstrapCountsExactly() {
        let partial = [
            "/var/jb/usr/bin/jbctl",
            "/var/jb/usr/lib/libellekit.dylib",
            "/var/jb/Library/LaunchDaemons",
        ]
        let report = RootlessBootstrap.report(using: FakeFileSystem(partial))

        XCTAssertEqual(report.present.count, 3)
        XCTAssertEqual(report.missing.count, 6)
        XCTAssertEqual(report.summary, "3 / 9 Bootstrap-Pfade vorhanden")
        XCTAssertEqual(report.present.map(\.absolutePath), partial)
        XCTAssertFalse(report.isComplete)
    }

    /// The check must compare whole paths: a lookalike such as /var/jbx must
    /// never be counted as the bootstrap, and a file inside the app container
    /// that merely ends in "jbctl" must not either.
    func testLookalikePathsAreNotCounted() {
        let lookalikes = [
            "/var/jbx/usr/bin/jbctl",
            "/private/var/jb/usr/bin/jbctl",
            "/var/jb/usr/bin/jbctl.bak",
        ]
        let report = RootlessBootstrap.report(using: FakeFileSystem(lookalikes))
        XCTAssertEqual(report.present.count, 0)
        XCTAssertEqual(report.summary, "0 / 9 Bootstrap-Pfade vorhanden")
    }

    func testSummaryMatchesReport() {
        let report = RootlessBootstrap.report(using: FakeFileSystem(["/var/jb/usr/bin/jbctl"]))
        XCTAssertEqual(RootlessBootstrap.summary(using: FakeFileSystem(["/var/jb/usr/bin/jbctl"])),
                       report.summary)
        XCTAssertEqual(report.summary, "1 / 9 Bootstrap-Pfade vorhanden")
    }
}
