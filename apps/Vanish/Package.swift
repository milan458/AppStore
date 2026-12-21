// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Vanish",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Vanish",
            path: "Sources/Vanish",
            swiftSettings: [.unsafeFlags(["-parse-as-library"])],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
