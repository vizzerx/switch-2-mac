// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Switch2Mac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Switch2Mac", targets: ["Switch2Mac"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Aeastr/SettingsKit", from: "4.0.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
    ],
    targets: [
        // Everything that can be tested without a controller, a window or permissions.
        .target(name: "Switch2Core"),
        .executableTarget(
            name: "Switch2Mac",
            dependencies: ["Switch2Core", "SettingsKit", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "Switch2CoreTests",
            dependencies: ["Switch2Core"],
            path: "tests/Switch2CoreTests"
        ),
    ]
)
