// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FLPluginOrganizer",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "fl-organize", targets: ["fl-organize"]),
        .executable(name: "FLPluginOrganizer", targets: ["FLPluginOrganizer"]),
        .library(name: "OrganizerCore", targets: ["OrganizerCore"]),
    ],
    targets: [
        .target(name: "OrganizerCore"),
        .executableTarget(name: "fl-organize", dependencies: ["OrganizerCore"]),
        .executableTarget(name: "FLPluginOrganizer", dependencies: ["OrganizerCore"]),
        // Framework-free tests: `swift run selftest` (works without Xcode).
        .executableTarget(name: "selftest", dependencies: ["OrganizerCore"]),
        .testTarget(name: "OrganizerCoreTests", dependencies: ["OrganizerCore"]),
    ]
)
