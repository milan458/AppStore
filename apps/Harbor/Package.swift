// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Harbor",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LagoonDock", targets: ["Harbor"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "Harbor",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Harbor",
            // bundle-app.sh puts Sparkle.framework here.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
