// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Line4rKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "Line4rCore", targets: ["Line4rCore"]),
        .executable(name: "line4r-mcp", targets: ["line4r-mcp"]),
    ],
    targets: [
        .target(
            name: "Line4rCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "line4r-mcp",
            dependencies: ["Line4rCore"]
        ),
        .testTarget(
            name: "Line4rCoreTests",
            dependencies: ["Line4rCore"],
            exclude: ["Fixtures"]
        ),
        .testTarget(
            name: "MCPTests",
            dependencies: ["line4r-mcp", "Line4rCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
