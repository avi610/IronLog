// swift-tools-version: 6.0
import PackageDescription

// Pure logic. macOS is listed so `swift test` runs without a simulator.
let package = Package(
    name: "IronLogCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
    ],
    targets: [
        .target(name: "Domain"),
        .testTarget(name: "DomainTests", dependencies: ["Domain"]),
    ]
)
