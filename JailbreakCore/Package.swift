// swift-tools-version:5.9
import PackageDescription

// Pure logic: no UIKit, no SwiftUI, no Darwin-only APIs. This is what lets the
// version matrix and the bootstrap check be compiled and exercised outside
// Xcode - on Linux or Windows with a plain Swift toolchain.
let package = Package(
    name: "JailbreakCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(name: "JailbreakCore", targets: ["JailbreakCore"]),
    ],
    targets: [
        .target(name: "JailbreakCore"),
        .testTarget(name: "JailbreakCoreTests", dependencies: ["JailbreakCore"]),
    ]
)
