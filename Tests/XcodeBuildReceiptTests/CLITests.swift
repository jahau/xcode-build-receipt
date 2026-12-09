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

    // MARK: - Build settings

    func testCreateAndCompareSettings() throws {
        let basePath = try tempFile("base.json", try Fixtures.data("settings-base.json"))
        let headPath = try tempFile("head.json", try Fixtures.data("settings-head.json"))

        let c = Capture()
        XCTAssertEqual(tool(c).run(["create-settings", basePath, "--label", "main"]), 0, c.err)
        let snapshot = try BuildSettingsCoding.decode(c.out)
        XCTAssertEqual(snapshot.label, "main")
        XCTAssertEqual(snapshot.entries.count, 6)
        let snapshotPath = try tempFile("base.settings.json", c.out)

        let report = Capture()
        XCTAssertEqual(tool(report).run(["compare-settings", snapshotPath, headPath]), 0, report.err)
        let text = string(report.out)
        XCTAssertTrue(text.hasPrefix("# Build settings drift\n\nBase: **main**, head: **head**\n"), text)
        XCTAssertEqual(tool(Capture()).run(["compare-settings", basePath, headPath, "--fail-on-drift"]), 1)
        XCTAssertEqual(tool(Capture()).run(["compare-settings", basePath, snapshotPath, "--fail-on-drift"]), 0)

        let raw = Capture()
        XCTAssertEqual(tool(raw).run(["compare-settings", basePath, headPath]), 0)
        XCTAssertEqual(string(raw.out), text.replacingOccurrences(of: "**main**", with: "**base**").replacingOccurrences(of: "| main |", with: "| base |"),
                       "a snapshot compares like the xcodebuild output it was made from")
    }

    func testCreateSettingsCombinesConfigurationsAndRefusesConflicts() throws {
        let data = try Fixtures.data("settings-base.json")
        let all = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        func part(_ configuration: String) throws -> String {
            let items = all.filter { (($0["buildSettings"] as? [String: Any])?["CONFIGURATION"] as? String) == configuration }
            return try tempFile("\(configuration).json", try JSONSerialization.data(withJSONObject: items))
        }
        let c = Capture()
        XCTAssertEqual(tool(c).run(["create-settings", try part("Release"), try part("Debug")]), 0, c.err)
        let whole = Capture()
        XCTAssertEqual(tool(whole).run(["create-settings", try tempFile("all.json", data)]), 0, whole.err)
        XCTAssertEqual(string(c.out), string(whole.out))

        let conflict = Capture()
        XCTAssertEqual(tool(conflict).run(["create-settings", try tempFile("conflict.json", try Fixtures.data("settings-conflict.json"))]), 2)
        XCTAssertEqual(conflict.err, "xcode-build-receipt: conflict.json: target SampleApp appears more than once for configuration Debug with different settings; use one xcodebuild invocation per configuration\n")
    }

    func testSettingsInputErrorsNameOnlyTheFile() throws {
        let text = try tempFile("settings.txt", try Fixtures.data("settings-text-output.txt"))
        let c = Capture()
        XCTAssertEqual(tool(c).run(["compare-settings", text, text]), 2)
        XCTAssertEqual(c.err, "xcode-build-receipt: settings.txt: unsupported build settings format: this is the text output of \"xcodebuild -showBuildSettings\"; run it again with -json\n")
        XCTAssertTrue(c.out.isEmpty)

        let noConfiguration = try tempFile("trimmed.json", try Fixtures.data("settings-no-configuration.json"))
        let m = Capture()
        XCTAssertEqual(tool(m).run(["create-settings", noConfiguration]), 2)
        XCTAssertTrue(m.err.contains("pass --configuration <name>"), m.err)
        XCTAssertEqual(tool(Capture()).run(["create-settings", noConfiguration, "--configuration", "Debug"]), 0)

        let missing = Capture()
        XCTAssertEqual(tool(missing).run(["compare-settings", "/Users/alice/missing.json", noConfiguration]), 2)
        XCTAssertTrue(missing.err.hasPrefix("xcode-build-receipt: cannot read build settings file missing.json\n"), missing.err)

        for args in [["create-settings"], ["compare-settings", noConfiguration], ["compare-settings", noConfiguration, noConfiguration, "--configuration", ""],
                     ["create-settings", noConfiguration, "--fail-on-drift"], ["compare-settings", noConfiguration, noConfiguration, "--label", "x"]] {
            let u = Capture()
            XCTAssertEqual(tool(u).run(args), 2, "\(args)")
            XCTAssertTrue(u.out.isEmpty, "\(args)")
            XCTAssertFalse(u.err.isEmpty, "\(args)")
        }
    }
}
