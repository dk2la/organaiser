// swift-tools-version: 6.0
import PackageDescription

// Shared code for the macOS and iOS apps: the domain model and the command
// layer (ADR 0002). The app targets in project.yml stay thin wrappers over it.
// OrganaiserMCP is the Agent's way in (ADR 0001): an MCP server over the command
// layer, linked only into the Mac app.
let package = Package(
    name: "OrganaiserKit",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(name: "OrganaiserCore", targets: ["OrganaiserCore"]),
        .library(name: "OrganaiserCloudKit", targets: ["OrganaiserCloudKit"]),
        .library(name: "OrganaiserMCP", targets: ["OrganaiserMCP"]),
        .library(name: "OrganaiserDesign", targets: ["OrganaiserDesign"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk", .upToNextMajor(from: "1.0.0")),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.65.0")
    ],
    targets: [
        .target(name: "OrganaiserCore"),
        .testTarget(name: "OrganaiserCoreTests", dependencies: ["OrganaiserCore"]),
        // The production storage adapter (ADR 0001): the only code that imports CloudKit.
        .target(name: "OrganaiserCloudKit", dependencies: ["OrganaiserCore"]),
        .testTarget(name: "OrganaiserCloudKitTests", dependencies: ["OrganaiserCloudKit"]),
        // The MCP server for Agents (ADR 0001): linked only into the Mac app.
        .target(
            name: "OrganaiserMCP",
            dependencies: [
                "OrganaiserCore",
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio")
            ]
        ),
        .testTarget(
            name: "OrganaiserMCPTests",
            dependencies: [
                "OrganaiserCore",
                "OrganaiserMCP",
                .product(name: "MCP", package: "swift-sdk")
            ]
        ),
        // The design layer (ADR 0004): tokens and shared styles for both apps and the widgets.
        // Uses OrganaiserCore only for domain types; imports no CloudKit, MCP or EventKit.
        .target(name: "OrganaiserDesign", dependencies: ["OrganaiserCore"]),
        .testTarget(name: "OrganaiserDesignTests", dependencies: ["OrganaiserDesign"])
    ]
)
