// swift-tools-version:5.9
// Compiles the platform-independent core on its own, so its tests run anywhere Swift runs
// (`swift test`). The app itself is built from Marginalia.xcodeproj.
import PackageDescription

let package = Package(
    name: "MarginaliaCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    targets: [
        .target(name: "MarginaliaCore", path: "Marginalia/Core"),
        .testTarget(name: "MarginaliaCoreTests", dependencies: ["MarginaliaCore"], path: "CoreTests"),
    ]
)
