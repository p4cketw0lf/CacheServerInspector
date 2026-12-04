// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CacheServerInspector",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "CacheInspectorCore", targets: ["CacheInspectorCore"]),
        .executable(name: "CacheServerInspector", targets: ["CacheServerInspector"]),
        .executable(name: "CacheInspectorHelper", targets: ["CacheInspectorHelper"])
    ],
    targets: [
        .target(
            name: "CacheInspectorCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "CacheServerInspector",
            dependencies: ["CacheInspectorCore"]
        ),
        .executableTarget(
            name: "CacheInspectorHelper",
            dependencies: ["CacheInspectorCore"]
        )
    ]
)
