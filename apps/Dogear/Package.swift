// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Dogear",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Dogear",
            path: "Sources/Dogear",
            swiftSettings: [.unsafeFlags(["-parse-as-library"])]
        )
    ]
)
