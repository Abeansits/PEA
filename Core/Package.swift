// swift-tools-version:5.9
import PackageDescription

// Platform-independent logic for PEA (history, paste stack, secret detection,
// search, window layout, keep-awake sessions, release check). Kept free of
// AppKit, IOKit, and CloudKit so it can be unit-tested anywhere.
let package = Package(
    name: "PEACore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "PEACore", targets: ["PEACore"])],
    targets: [
        .target(name: "PEACore"),
        .testTarget(name: "PEACoreTests", dependencies: ["PEACore"]),
    ]
)
