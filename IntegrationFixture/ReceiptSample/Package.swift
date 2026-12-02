// swift-tools-version: 5.10
// A tiny package used by CI to produce real .xcresult bundles: one deliberate compiler warning,
// and one passing, one failing, one skipped and one expected-failure test.
import PackageDescription

let package = Package(
    name: "ReceiptSample",
    platforms: [.macOS(.v13)],
    products: [.library(name: "ReceiptSample", targets: ["ReceiptSample"])],
    targets: [
        .target(name: "ReceiptSample"),
        .testTarget(name: "ReceiptSampleTests", dependencies: ["ReceiptSample"]),
    ]
)
