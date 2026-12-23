// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Harbor",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LagoonDock", targets: ["Harbor"])
    ],
    targets: [
        .executableTarget(
            name: "Harbor",
            path: "Sources/Harbor"
        )
    ]
)
