// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-photos-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "PhotosMCPCore"),
        .executableTarget(
            name: "apple-photos-mcp",
            dependencies: ["PhotosMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "PhotosMCPCoreTests", dependencies: ["PhotosMCPCore"]),
    ]
)
