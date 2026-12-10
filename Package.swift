// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Moyur",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Moyur", targets: ["Moyur"]),
        // The bridge a coding agent runs to use Moyur (MCP over stdio), inside
        // the app beside it: nothing to install, no Python needed.
        .executable(name: "moyur-agent", targets: ["MoyurAgent"]),
        // A developer tools package: downloaded on request, never in the
        // app (build.sh devtools, DevToolsPackages.swift).
        .library(name: "DevToolsLite", type: .dynamic, targets: ["DevToolsLite"]),
        .library(name: "DevToolsFull", type: .dynamic, targets: ["DevToolsFull"]),
    ],
    targets: [
        // What Search and a developer tools package say to each other.
        .target(
            name: "MoyurPluginAPI",
            path: "Sources/MoyurPluginAPI",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "DevToolsLite",
            dependencies: ["MoyurPluginAPI"],
            path: "Sources/DevToolsLite",
            // What build.sh puts in the feed for it, not code.
            exclude: ["package.json"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Developer Tools Full: the Chrome-style panels. Its Lighthouse,
        // Recorder and device toolbar are Lite's, the same sources compiled
        // into each (Sources/DevToolsShared, linked in as Shared/).
        .target(
            name: "DevToolsFull",
            dependencies: ["MoyurPluginAPI"],
            path: "Sources/DevToolsFull",
            exclude: ["package.json"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Moyur",
            dependencies: ["MoyurPluginAPI"],
            path: "Sources/Moyur",
            // Same reasoning as the canvas app next door: the whole interface is
            // main-thread by nature, and Swift 6's strict isolation buys nothing
            // here but ceremony.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "MoyurAgent",
            path: "Sources/MoyurAgent",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Test-only: keeps every window the unit tests make off the screen.
        .target(
            name: "NoWindows",
            path: "Tests/NoWindows",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        .testTarget(
            name: "MoyurTests",
            dependencies: ["Moyur", "NoWindows"],
            path: "Tests/MoyurTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
