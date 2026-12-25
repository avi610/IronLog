// swift-tools-version: 6.0
import PackageDescription

// Pure logic and storage. macOS is listed so `swift test` runs without a simulator.
let package = Package(
    name: "IronLogCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: ["Domain", "Programs", "Persistence", "Session", "Backup", "TestSupport"].map {
        .library(name: $0, targets: [$0])
    },
    targets: [
        .target(name: "Domain"),
        .target(name: "Programs", dependencies: ["Domain"]),
        .target(name: "Persistence", dependencies: ["Domain"], resources: [.process("Seed")]),
        .target(name: "Session", dependencies: ["Domain", "Programs"]),
        .target(name: "Backup", dependencies: ["Domain"]),
        .target(name: "TestSupport", dependencies: ["Domain"]),
        .testTarget(name: "DomainTests", dependencies: ["Domain", "TestSupport"]),
        .testTarget(name: "ProgramsTests", dependencies: ["Programs", "TestSupport"]),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "TestSupport"]),
        .testTarget(name: "SessionTests", dependencies: ["Session", "TestSupport"]),
        .testTarget(name: "IntegrationTests", dependencies: ["Backup", "Persistence", "Programs", "Session"]),
        .testTarget(name: "BackupTests", dependencies: ["Backup", "TestSupport"]),
    ]
)
