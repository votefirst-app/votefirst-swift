// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Stress",
    platforms: [.macOS(.v12)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "Stress",
            dependencies: [.product(name: "VoteFirstKit", package: "swift")]
        )
    ]
)
