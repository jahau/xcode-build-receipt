// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "xcode-build-receipt",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "xcode-build-receipt", targets: ["xcode-build-receipt"]),
        .library(name: "XcodeBuildReceipt", targets: ["XcodeBuildReceipt"]),
    ],
    targets: [
        .target(name: "XcodeBuildReceipt"),
        .executableTarget(name: "xcode-build-receipt", dependencies: ["XcodeBuildReceipt"]),
        .testTarget(
            name: "XcodeBuildReceiptTests",
            dependencies: ["XcodeBuildReceipt"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
