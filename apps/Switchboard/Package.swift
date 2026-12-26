// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Switchboard",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LagoonBar", targets: ["Switchboard"])
    ],
    targets: [
        .executableTarget(
            name: "Switchboard",
            path: "Sources/Switchboard",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        .testTarget(name: "SwitchboardTests", dependencies: ["Switchboard"], path: "Tests/SwitchboardTests")
    ]
)
