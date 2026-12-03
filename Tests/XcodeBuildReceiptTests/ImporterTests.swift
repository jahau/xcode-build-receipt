import XCTest
@testable import XcodeBuildReceipt

final class ImporterTests: XCTestCase {
    func testRunsOnlyFixedXcresulttoolCommandsThroughXcrun() throws {
        let bundle = try makeBundle()
        let runner = FakeRunner.standard(build: try Fixtures.data("build-warnings.json"), summary: try Fixtures.data("summary-failed.json"), tests: try Fixtures.data("tests-tree.json"))
        let receipt = try Importer(runner: runner, redactor: testRedactor).makeReceipt(bundlePath: bundle.path, label: "main")
        XCTAssertEqual(runner.calls.map(\.executable), Array(repeating: "/usr/bin/xcrun", count: 4))
        let path = bundle.standardizedFileURL.resolvingSymlinksInPath().path
        XCTAssertEqual(runner.calls.map(\.arguments), [
            ["xcresulttool", "version"],
            ["xcresulttool", "get", "build-results", "--path", path, "--compact"],
            ["xcresulttool", "get", "test-results", "summary", "--path", path, "--compact"],
            ["xcresulttool", "get", "test-results", "tests", "--path", path, "--compact"],
        ])
        XCTAssertEqual(receipt.label, "main")
        XCTAssertEqual(receipt.source.bundleName, "Sample.xcresult")
        XCTAssertEqual(receipt.source.xcresulttoolVersion, .available("24053 (format 3.56)"))
        XCTAssertEqual(receipt.build.warningCount, .available(2))
        XCTAssertEqual(receipt.tests.failedCount, .available(1))
        XCTAssertEqual(receipt.schemaVersion, "1.0")
        XCTAssertEqual(receipt.tool.version, Version.current)
    }

    func testBundlePathIsAbsoluteSoItCannotBeReadAsAnOption() throws {
        let bundle = try makeBundle(named: "-p.xcresult")
        let runner = FakeRunner.standard(build: nil, summary: nil, tests: nil)
        let cwd = FileManager.default.currentDirectoryPath
        FileManager.default.changeCurrentDirectoryPath(bundle.deletingLastPathComponent().path)
        defer { FileManager.default.changeCurrentDirectoryPath(cwd) }
        _ = try Importer(runner: runner, redactor: testRedactor).makeReceipt(bundlePath: "-p.xcresult", label: nil)
        for call in runner.calls.dropFirst() {
            let index = try XCTUnwrap(call.arguments.firstIndex(of: "--path"))
            XCTAssertTrue(call.arguments[index + 1].hasPrefix("/"))
        }
    }

    func testFailedCommandsBecomeUnavailableFields() throws {
        let bundle = try makeBundle()
        let runner = FakeRunner(["xcresulttool version": FakeRunner.ok(Data("xcresulttool version 23021, format version 3.53 (current)".utf8))])
        let receipt = try Importer(runner: runner, redactor: testRedactor).makeReceipt(bundlePath: bundle.path, label: nil)
        XCTAssertEqual(receipt.build.status.unavailableReason?.hasPrefix("xcresulttool could not read build results (exit status 1)"), true)
        XCTAssertEqual(receipt.tests.totalCount.unavailableReason?.hasPrefix("xcresulttool could not read test results"), true)
        XCTAssertEqual(receipt.tests.failedTests.unavailableReason?.hasPrefix("xcresulttool could not read the test list"), true)
        XCTAssertNil(receipt.label)
    }

    func testTimeoutsAndOversizedOutputAreReported() throws {
        let bundle = try makeBundle()
        let runner = FakeRunner([
            "xcresulttool version": CommandResult(exitCode: -1, stdout: Data(), timedOut: true),
            "xcresulttool get build-results --path --compact": CommandResult(exitCode: 0, stdout: Data(), outputTooLarge: true),
        ])
        let receipt = try Importer(runner: runner, redactor: testRedactor).makeReceipt(bundlePath: bundle.path, label: nil)
        XCTAssertEqual(receipt.source.xcresulttoolVersion, .unavailable(reason: "xcresulttool timed out while reading its version"))
        // Output that was cut off is never parsed.
        XCTAssertNil(receipt.build.status.value)
    }

    func testXcrunMissingIsAnError() throws {
        let bundle = try makeBundle()
        let runner = FakeRunner()
        runner.failToStart = true
        XCTAssertThrowsError(try Importer(runner: runner, redactor: testRedactor).makeReceipt(bundlePath: bundle.path, label: nil)) {
            XCTAssertEqual($0 as? ImportError, .xcrunUnavailable)
        }
    }

    func testBundleValidation() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString).xcresult")
        XCTAssertThrowsError(try Importer.validateBundle(missing.path)) { XCTAssertEqual($0 as? ImportError, .bundleNotFound) }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xbr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let wrongName = dir.appendingPathComponent("Results")
        try FileManager.default.createDirectory(at: wrongName, withIntermediateDirectories: true)
        XCTAssertThrowsError(try Importer.validateBundle(wrongName.path)) { XCTAssertEqual($0 as? ImportError, .notAResultBundle("the name does not end in .xcresult")) }

        let file = dir.appendingPathComponent("File.xcresult")
        try Data().write(to: file)
        XCTAssertThrowsError(try Importer.validateBundle(file.path)) { XCTAssertEqual($0 as? ImportError, .notAResultBundle("it is a file, not a bundle directory")) }

        let noPlist = dir.appendingPathComponent("Empty.xcresult")
        try FileManager.default.createDirectory(at: noPlist, withIntermediateDirectories: true)
        XCTAssertThrowsError(try Importer.validateBundle(noPlist.path)) { XCTAssertEqual($0 as? ImportError, .notAResultBundle("it has no Info.plist")) }

        let good = try makeBundle(named: "Good.XCRESULT")
        XCTAssertNoThrow(try Importer.validateBundle(good.path))
    }

    func testVersionParsing() {
        XCTAssertEqual(Importer.version(Data("xcresulttool version 23021, format version 3.53 (current)\n".utf8)), .available("23021 (format 3.53)"))
        XCTAssertEqual(Importer.version(Data("xcresulttool version 24053\n".utf8)), .available("24053"))
        XCTAssertNil(Importer.version(Data("garbage".utf8)).value)
    }

    func testProcessRunnerUsesMinimalEnvironmentAndNoShell() throws {
        let env = ProcessRunner.environment()
        XCTAssertEqual(env["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin")
        XCTAssertTrue(Set(env.keys).isSubset(of: ["PATH", "LC_ALL", "DEVELOPER_DIR", "HOME", "TMPDIR"]))
        // Arguments are passed verbatim: shell syntax is not interpreted.
        let result = try ProcessRunner(timeout: 10).run(executable: "/bin/echo", arguments: ["$(touch /tmp/xbr-should-not-exist)", ";", "|"])
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(string(result.stdout), "$(touch /tmp/xbr-should-not-exist) ; |\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: "/tmp/xbr-should-not-exist"))
    }

    func testProcessRunnerTimeoutAndOutputCap() throws {
        let slow = try ProcessRunner(timeout: 1).run(executable: "/bin/sleep", arguments: ["30"])
        XCTAssertTrue(slow.timedOut)
        let big = try ProcessRunner(timeout: 30, maxOutputBytes: 1000).run(executable: "/bin/cat", arguments: ["/usr/share/dict/words"])
        XCTAssertTrue(big.outputTooLarge)
        XCTAssertTrue(big.stdout.isEmpty)
        XCTAssertThrowsError(try ProcessRunner().run(executable: "/nonexistent/xcrun", arguments: []))
    }
}

final class ReceiptCodingTests: XCTestCase {
    func sampleReceipt() throws -> Receipt {
        let parser = ResultParser(redactor: testRedactor)
        return Receipt(
            label: "main",
            source: SourceInfo(bundleName: "Sample.xcresult", xcresulttoolVersion: .available("24053")),
            build: parser.buildSection(from: try Fixtures.data("build-warnings.json")),
            tests: parser.testSection(summary: try Fixtures.data("summary-failed.json"), tests: try Fixtures.data("tests-tree.json"), summaryMissingReason: "x", testsMissingReason: "y"))
    }

    func testRoundTripIsDeterministic() throws {
        let receipt = try sampleReceipt()
        let first = try ReceiptCoding.encode(receipt)
        let second = try ReceiptCoding.encode(try ReceiptCoding.decode(first))
        XCTAssertEqual(first, second)
        XCTAssertEqual(try ReceiptCoding.decode(first), receipt)
        XCTAssertTrue(string(first).hasSuffix("}\n"))
        XCTAssertTrue(string(first).contains("\"value\" : []"), "empty lists are written as []")
    }

    func testEmptyContainersAreNormalized() {
        XCTAssertEqual(ReceiptCoding.normalizeEmptyContainers("{\n  \"a\" : [\n\n  ],\n  \"b\" : {\n  }\n}"), "{\n  \"a\" : [],\n  \"b\" : {}\n}")
        XCTAssertEqual(ReceiptCoding.normalizeEmptyContainers("{\n  \"a\" : [\n    1\n  ]\n}"), "{\n  \"a\" : [\n    1\n  ]\n}")
    }

    func testReceiptsContainNoSensitiveValues() throws {
        let text = string(try ReceiptCoding.encode(try sampleReceipt()))
        for secret in ["/Users/alice", "alice", "Alice", "AB12CD34EF", "alice@example.com", "C9052A05", "Alice's iPhone", "hunter2", "DerivedData"] {
            XCTAssertFalse(text.contains(secret), "receipt contains \(secret)")
        }
        XCTAssertTrue(text.contains("<signing identity>"))
    }

    func testRejectsMalformedReceipts() throws {
        XCTAssertThrowsError(try ReceiptCoding.decode(Data("not json".utf8))) { XCTAssertEqual($0 as? ReceiptCodingError, .notJSON) }
        XCTAssertThrowsError(try ReceiptCoding.decode(Data("[]".utf8))) { XCTAssertEqual($0 as? ReceiptCodingError, .notJSON) }
        XCTAssertThrowsError(try ReceiptCoding.decode(Data(#"{"schemaVersion": "2.0"}"#.utf8))) { XCTAssertEqual($0 as? ReceiptCodingError, .unsupportedSchema(found: "2.0")) }
        XCTAssertThrowsError(try ReceiptCoding.decode(Data("{}".utf8))) { XCTAssertEqual($0 as? ReceiptCodingError, .unsupportedSchema(found: nil)) }
        XCTAssertThrowsError(try ReceiptCoding.decode(Data(#"{"schemaVersion": "1.0"}"#.utf8))) {
            guard case .malformed(let detail)? = $0 as? ReceiptCodingError else { return XCTFail("\($0)") }
            XCTAssertTrue(detail.hasPrefix("missing"), detail)
        }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: try ReceiptCoding.encode(try sampleReceipt())) as? [String: Any])
        var build = try XCTUnwrap(object["build"] as? [String: Any])
        build["warningCount"] = ["available": true, "value": "two"]
        object["build"] = build
        XCTAssertThrowsError(try ReceiptCoding.decode(try JSONSerialization.data(withJSONObject: object))) {
            guard case .malformed(let detail)? = $0 as? ReceiptCodingError else { return XCTFail("\($0)") }
            XCTAssertTrue(detail.contains("build.warningCount"), detail)
        }
        let huge = Data(repeating: 0x20, count: ReceiptCoding.maxReceiptBytes + 1)
        XCTAssertThrowsError(try ReceiptCoding.decode(huge)) { XCTAssertEqual($0 as? ReceiptCodingError, .tooLarge(limit: ReceiptCoding.maxReceiptBytes)) }
    }
}
