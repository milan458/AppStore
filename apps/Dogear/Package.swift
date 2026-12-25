// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Dogear",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Dogear",
            path: "Sources/Dogear"
        ),
        // ShareExtension/ is compiled by Support/bundle-extras.sh (SwiftPM can't build .appex bundles).
        .testTarget(
            name: "DogearTests",
            dependencies: ["Dogear"],
            path: "Tests/DogearTests"
        ),
    ]
)
