import XCTest
@testable import XcodeBuildReceipt

/// Rebuilds the committed demo in examples/synthetic-build from synthetic xcresulttool output and
/// checks that the receipts and the Markdown comparison match the committed files byte for byte.
/// Set UPDATE_EXAMPLES=1 to rewrite them after an intended change.
final class ExampleTests: XCTestCase {
    /// The demo machine: a developer "demo" whose checkout is at /Users/demo/Projects/WeatherApp.
    let demoRedactor = Redactor(
        sourceRoot: "/Users/demo/Projects/WeatherApp",
        homeDirectory: "/Users/demo",
        userNames: ["demo", "Demo Developer", "Developer"],
        hostNames: ["demo-mac", "demo-mac.local"])

    var exampleDir: URL { Fixtures.repositoryRoot.appendingPathComponent("examples/synthetic-build") }

    func receipt(side: String, bundleName: String, label: String) throws -> Receipt {
        let input = exampleDir.appendingPathComponent(side)
        let runner = FakeRunner.standard(
            build: try Data(contentsOf: input.appendingPathComponent("build-results.json")),
            summary: try Data(contentsOf: input.appendingPathComponent("test-summary.json")),
            tests: try Data(contentsOf: input.appendingPathComponent("test-tests.json")),
            version: "xcresulttool version 24053, format version 3.56 (current)")
        let bundle = try makeBundle(named: bundleName)
        return try Importer(runner: runner, redactor: demoRedactor).makeReceipt(bundlePath: bundle.path, label: label)
    }

    func check(_ data: Data, against name: String) throws {
        let url = exampleDir.appendingPathComponent(name)
        if ProcessInfo.processInfo.environment["UPDATE_EXAMPLES"] == "1" {
            try data.write(to: url)
            return
        }
        let expected = try Data(contentsOf: url)
        XCTAssertEqual(string(data), string(expected), "\(name) is out of date; run the tests with UPDATE_EXAMPLES=1")
    }

    func testSyntheticBuildComparison() throws {
        let base = try receipt(side: "base", bundleName: "WeatherApp-main.xcresult", label: "main@4f2c1d0")
        let head = try receipt(side: "head", bundleName: "WeatherApp-pr-128.xcresult", label: "pr-128@9b8e7a6")
        let baseJSON = try ReceiptCoding.encode(base)
        let headJSON = try ReceiptCoding.encode(head)
        for json in [baseJSON, headJSON] {
            let text = string(json)
            for secret in ["/Users/demo", "DerivedData", "AB12CD34EF", "6F1A2B3C", "0A1B2C3D", "Demo Developer", "demo-mac"] {
                XCTAssertFalse(text.contains(secret), "receipt contains \(secret)")
            }
        }
        try check(baseJSON, against: "base.receipt.json")
        try check(headJSON, against: "head.receipt.json")
        let comparison = Comparison(base: try ReceiptCoding.decode(baseJSON), head: try ReceiptCoding.decode(headJSON))
        XCTAssertTrue(comparison.hasRegression)
        try check(Data(comparison.markdown().utf8), against: "comparison.md")
    }
}
