// swift-tools-version: 6.0
import PackageDescription

// TestSupport supplies sample data for previews.
let core: [Target.Dependency] = ["Domain", "Programs", "Session", "TestSupport"].map { .product(name: $0, package: "IronLogCore") }
let features = [
    "FeatureWorkout", "FeatureRoutines", "FeatureExercises", "FeatureHistory",
    "FeatureProgress", "FeaturePrograms", "FeatureSettings",
]

let package = Package(
    name: "IronLogUI",
    platforms: [.iOS("26.0")],
    products: (["DesignSystem", "SystemSurfaces", "ExercisePicker"] + features).map {
        .library(name: $0, targets: [$0])
    },
    dependencies: [.package(path: "../IronLogCore")],
    targets: [
        .target(name: "DesignSystem", dependencies: [.product(name: "Domain", package: "IronLogCore")]),
        .target(name: "SystemSurfaces", dependencies: core + ["DesignSystem"]),
        .target(name: "ExercisePicker", dependencies: core + ["DesignSystem"]),
    ] + features.map { name in
        .target(
            name: name,
            dependencies: core + ["DesignSystem", "ExercisePicker"]
                + (name == "FeatureSettings" ? [.product(name: "Backup", package: "IronLogCore")] : []))
    } + [
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
    ] + ["ExercisePicker", "FeatureWorkout", "FeatureRoutines", "FeatureHistory"].map { name in
        .testTarget(name: "\(name)Tests", dependencies: core + [.target(name: name)])
    }
)
