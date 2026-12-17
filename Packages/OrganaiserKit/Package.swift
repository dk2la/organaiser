// swift-tools-version: 6.0
import PackageDescription

// Shared code for the macOS and iOS apps: the domain model and the command
// layer (ADR 0002). The app targets in project.yml stay thin wrappers over it.
let package = Package(
    name: "OrganaiserKit",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(name: "OrganaiserCore", targets: ["OrganaiserCore"]),
        .library(name: "OrganaiserCloudKit", targets: ["OrganaiserCloudKit"])
    ],
    targets: [
        .target(name: "OrganaiserCore"),
        .testTarget(name: "OrganaiserCoreTests", dependencies: ["OrganaiserCore"]),
        // The production storage adapter (ADR 0001): the only code that imports CloudKit.
        .target(name: "OrganaiserCloudKit", dependencies: ["OrganaiserCore"]),
        .testTarget(name: "OrganaiserCloudKitTests", dependencies: ["OrganaiserCloudKit"])
    ]
)
