// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IronLogUI",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "FeatureWorkout", targets: ["FeatureWorkout"]),
    ],
    dependencies: [
        .package(path: "../IronLogCore"),
    ],
    targets: [
        .target(
            name: "FeatureWorkout",
            dependencies: [.product(name: "Domain", package: "IronLogCore")]
        ),
    ]
)
