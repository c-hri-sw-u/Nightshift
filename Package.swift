// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nightshift",
    defaultLocalization: "en",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "Nightshift",
            path: "Sources/Nightshift",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        )
    ]
)
