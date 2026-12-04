// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CacheInspectorCLI",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "CacheInspectorCLI",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
