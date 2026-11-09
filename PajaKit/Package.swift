// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PajaKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "PajaCore", targets: ["PajaCore"]),
        .executable(name: "paja-mcp", targets: ["paja-mcp"]),
    ],
    targets: [
        .target(
            name: "PajaCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "paja-mcp",
            dependencies: ["PajaCore"]
        ),
        .testTarget(
            name: "PajaCoreTests",
            dependencies: ["PajaCore"],
            exclude: ["Fixtures"]
        ),
        .testTarget(
            name: "MCPTests",
            dependencies: ["paja-mcp", "PajaCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
