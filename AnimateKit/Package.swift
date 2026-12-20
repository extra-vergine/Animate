// swift-tools-version:5.9
// AnimateKit: motion paths, export settings and timing (Foundation only, so it also builds and tests on Linux).
// The Animate app (Animate.xcodeproj) uses it as a local package.
import PackageDescription

let package = Package(
    name: "AnimateKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AnimateKit", targets: ["AnimateKit"]),
    ],
    targets: [
        .target(name: "AnimateKit"),
        .testTarget(name: "AnimateKitTests", dependencies: ["AnimateKit"]),
    ]
)
