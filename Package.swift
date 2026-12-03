// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cloy",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Cloy", targets: ["Cloy"])
    ],
    targets: [
        .executableTarget(
            name: "Cloy",
            path: "Sources/Cloy",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreGraphics")
            ]
        )
    ]
)
