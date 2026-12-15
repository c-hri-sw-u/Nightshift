// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nightshift",
    defaultLocalization: "en",
    platforms: [.macOS("14.2")],
    dependencies: [
        // The updater (MIT). build.sh puts its framework in the app
        .package(url: "https://github.com/sparkle-project/Sparkle", .upToNextMinor(from: "2.10.1")),
    ],
    targets: [
        .executableTarget(
            name: "Nightshift",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Nightshift",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        )
    ]
)
