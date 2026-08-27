// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VoteFirst",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(name: "VoteFirst", targets: ["VoteFirst"]),
        .library(name: "VoteFirstKit", targets: ["VoteFirstKit"]),
        .library(name: "VoteFirstUI", targets: ["VoteFirstUI"])
    ],
    targets: [
        .target(
            name: "VoteFirstKit",
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        .target(name: "VoteFirstUI", dependencies: ["VoteFirstKit"]),
        .target(name: "VoteFirst", dependencies: ["VoteFirstKit", "VoteFirstUI"]),
        .testTarget(
            name: "VoteFirstKitTests",
            dependencies: ["VoteFirstKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "VoteFirstUITests", dependencies: ["VoteFirstUI", "VoteFirstKit"])
    ]
)
