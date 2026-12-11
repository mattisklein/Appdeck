// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Appdeck",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.20"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "AppdeckKit", dependencies: ["ZIPFoundation"]),
        .executableTarget(name: "AppdeckInspector", dependencies: ["AppdeckKit"]),
        .executableTarget(
            name: "Appdeck",
            dependencies: ["AppdeckKit", .product(name: "Sparkle", package: "Sparkle")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "AppdeckKitTests", dependencies: ["AppdeckKit"]),
    ]
)
