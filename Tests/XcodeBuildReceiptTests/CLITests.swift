import XCTest
@testable import XcodeBuildReceipt

final class CLITests: XCTestCase {
    final class Capture: @unchecked Sendable {
        var out = Data()
        var err = ""
    }

    func tool(_ capture: Capture, runner: FakeRunner = FakeRunner.standard(build: Data("{}".utf8), summary: nil, tests: nil)) -> CommandLineTool {
        CommandLineTool(
            stdout: { capture.out.append($0) },
            stderr: { capture.err += $0 },
            importerFactory: { Importer(runner: runner, redactor: $0) },
            redactorFactory: { _ in testRedactor })
    }

    func tempFile(_ name: String, _ contents: Data) throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xbr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try contents.write(to: url)
        return url.path
    }

    func testHelpAndVersion() {
        let c = Capture()
        XCTAssertEqual(tool(c).run(["--version"]), 0)
        XCTAssertEqual(string(c.out), "\(Version.current)\n")
        let h = Capture()
        XCTAssertEqual(tool(h).run(["--help"]), 0)
        XCTAssertTrue(string(h.out).contains("Usage:"))
    }

    func testUsageErrors() {
        for args in [[], ["frobnicate"], ["create"], ["create", "a", "b"], ["compare", "one.json"], ["create", "x.xcresult", "--bogus"],
                     ["create", "x.xcresult", "--label"], ["create", "x.xcresult", "--label", ""], ["compare", "a", "b", "--force=yes"],
                     ["create", "x.xcresult", "--label", "a", "--label", "b"], ["create", "x.xcresult", "--source-root", "/nonexistent-dir-xyz"]] {
            let c = Capture()
            XCTAssertEqual(tool(c).run(args), 2, "\(args)")
            XCTAssertTrue(c.out.isEmpty, "\(args)")
            XCTAssertFalse(c.err.isEmpty, "\(args)")
        }
    }

    func testCreatePrintsAReceipt() throws {
        let bundle = try makeBundle()
        let c = Capture()
        XCTAssertEqual(tool(c).run(["create", bundle.path, "--label", "main@abc1234"]), 0, c.err)
        let receipt = try ReceiptCoding.decode(c.out)
        XCTAssertEqual(receipt.label, "main@abc1234")
        XCTAssertNil(receipt.build.status.value)
    }

    func testCreateReportsBundleProblemsWithoutPaths() throws {
        let c = Capture()
        XCTAssertEqual(tool(c).run(["create", "/Users/alice/missing.xcresult"]), 2)
        XCTAssertEqual(c.err, "xcode-build-receipt: the result bundle does not exist\n")
    }

    func testOutputFileIsNotOverwrittenWithoutForce() throws {
        let bundle = try makeBundle()
        let output = try tempFile("receipt.json", Data("keep".utf8))
        let c = Capture()
        XCTAssertEqual(tool(c).run(["create", bundle.path, "--output", output]), 2)
        XCTAssertTrue(c.err.contains("already exists"))
        XCTAssertEqual(string(try Data(contentsOf: URL(fileURLWithPath: output))), "keep")
        XCTAssertEqual(tool(Capture()).run(["create", bundle.path, "--output", output, "--force"]), 0)
        XCTAssertNoThrow(try ReceiptCoding.decode(try Data(contentsOf: URL(fileURLWithPath: output))))
    }

    func testCompareAndRegressionExitCode() throws {
        let parser = ResultParser(redactor: testRedactor)
        let base = Receipt(label: "base", source: SourceInfo(bundleName: "a.xcresult", xcresulttoolVersion: .available("1")),
                           build: parser.buildSection(from: Data(#"{"status":"succeeded","warnings":[],"errors":[],"analyzerWarnings":[]}"#.utf8)),
                           tests: .allUnavailable("none"))
        var head = base
        head.label = "head"
        head.build.warnings = .available([Issue(issueType: "Warning", message: "new")])
        let basePath = try tempFile("base.json", try ReceiptCoding.encode(base))
        let headPath = try tempFile("head.json", try ReceiptCoding.encode(head))

        let c = Capture()
        XCTAssertEqual(tool(c).run(["compare", basePath, headPath]), 0)
        XCTAssertTrue(string(c.out).hasPrefix("# Build receipt comparison"))
        XCTAssertEqual(tool(Capture()).run(["compare", basePath, headPath, "--fail-on-regression"]), 1)
        XCTAssertEqual(tool(Capture()).run(["compare", headPath, basePath, "--fail-on-regression"]), 0)
    }

    func testCompareRejectsBadReceipts() throws {
        let bad = try tempFile("bad.json", Data(#"{"schemaVersion":"9.9"}"#.utf8))
        let c = Capture()
        XCTAssertEqual(tool(c).run(["compare", bad, bad]), 2)
        XCTAssertTrue(c.err.contains("unsupported receipt schemaVersion \"9.9\""))
        let dir = FileManager.default.temporaryDirectory.path
        let d = Capture()
        XCTAssertEqual(tool(d).run(["compare", dir, dir]), 2)
        XCTAssertTrue(d.err.contains("not a regular file"))
    }
}
