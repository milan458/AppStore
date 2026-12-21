// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Harbor",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Harbor", targets: ["Harbor"])
    ],
    targets: [
        .executableTarget(
            name: "Harbor",
            path: "Sources/Harbor",
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        )
    ]
)
