// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "YouMix",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "YouMix",
            path: "Sources/YouMix",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("WebKit"),
                .linkedFramework("CoreMIDI"),
                .linkedFramework("Security"),
            ]
        )
    ]
)
