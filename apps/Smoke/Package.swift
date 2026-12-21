// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "Smoke",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Smoke", path: "Sources/Smoke")]
)
