// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Separatron",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "SeparatronKit"),
        .executableTarget(
            name: "Separatron",
            dependencies: ["SeparatronKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SeparatronKitTests", dependencies: ["SeparatronKit"], exclude: ["Fixtures"]),
    ]
)
