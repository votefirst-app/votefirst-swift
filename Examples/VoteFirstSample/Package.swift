// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VoteFirstSample",
    platforms: [.macOS(.v12)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "VoteFirstSample",
            dependencies: [.product(name: "VoteFirst", package: "swift")]
        ),
        .executableTarget(
            name: "Human",
            dependencies: [.product(name: "VoteFirst", package: "swift")]
        ),
        .executableTarget(
            name: "Shots",
            dependencies: [.product(name: "VoteFirst", package: "swift")]
        )
    ]
)
