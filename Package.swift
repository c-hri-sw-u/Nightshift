// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nightshift",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "Nightshift",
            path: "Sources/Nightshift",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        )
    ]
)
