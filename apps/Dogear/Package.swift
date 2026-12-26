// swift-tools-version:5.10
import PackageDescription

// The app is called Savelark; the folder, the module and the data folder keep the older name.
let package = Package(
    name: "Dogear",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Savelark", targets: ["Dogear"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "Dogear",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Dogear",
            // bundle-app.sh puts Sparkle.framework here.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // ShareExtension/ is compiled by Support/bundle-extras.sh (SwiftPM can't build .appex bundles).
        .testTarget(
            name: "DogearTests",
            dependencies: ["Dogear"],
            path: "Tests/DogearTests"
        ),
    ]
)
