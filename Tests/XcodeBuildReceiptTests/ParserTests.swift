import XCTest
@testable import XcodeBuildReceipt

final class ParserTests: XCTestCase {
    let parser = ResultParser(redactor: testRedactor)

    func testBuildResultsWithWarnings() throws {
        let build = parser.buildSection(from: try Fixtures.data("build-warnings.json"))
        XCTAssertEqual(build.status, .available("succeeded"))
        XCTAssertEqual(build.action, .available("Build project SampleApp with scheme SampleApp"))
        XCTAssertEqual(build.durationMilliseconds, .available(32500))
        XCTAssertEqual(build.warningCount, .available(2))
        XCTAssertEqual(build.errorCount, .available(0))
        XCTAssertEqual(build.analyzerWarningCount, .available(1))
        XCTAssertEqual(build.errors, .available([]))
        let warnings = try XCTUnwrap(build.warnings.value)
        XCTAssertEqual(warnings.count, 2)
        // Sorted by file: the issue without a file comes first.
        XCTAssertNil(warnings[0].file)
        XCTAssertEqual(warnings[1].file, "Sources/Content View.swift")
        XCTAssertEqual(warnings[1].line, 14, "0-based StartingLineNumber 13 is line 14")
        XCTAssertEqual(warnings[1].issueType, "Swift Compiler Warning")
        XCTAssertEqual(build.analyzerWarnings.value?.first?.file, "Sources/Buffer.m")
        XCTAssertEqual(build.analyzerWarnings.value?.first?.line, 41)
    }

    func testDestinationDropsDeviceNameAndIdentifier() throws {
        let build = parser.buildSection(from: try Fixtures.data("build-warnings.json"))
        XCTAssertEqual(build.destination, .available(Destination(platform: "iOS Simulator", architecture: "arm64", osVersion: "26.1", modelName: "iPhone 16 Pro")))
        let encoded = string(try JSONEncoder().encode(build))
        XCTAssertFalse(encoded.contains("Alice's iPhone"))
        XCTAssertFalse(encoded.contains("C9052A05"))
    }

    func testBuildErrors() throws {
        let build = parser.buildSection(from: try Fixtures.data("build-errors.json"))
        XCTAssertEqual(build.status, .available("failed"))
        XCTAssertEqual(build.durationMilliseconds, .available(10500))
        let error = try XCTUnwrap(build.errors.value?.first)
        XCTAssertEqual(error.message, "Cannot find 'Forecast' in scope")
        XCTAssertEqual(error.file, "<path>/Model.swift", "outside the source root only the file name is kept")
        XCTAssertEqual(error.line, 1)
        XCTAssertEqual(build.destination.unavailableReason, "build-results has no destination")
    }

    func testMissingFieldsAreUnavailableNotGuessed() throws {
        let build = parser.buildSection(from: try Fixtures.data("build-minimal.json"))
        XCTAssertEqual(build.status, .available("succeeded"))
        XCTAssertEqual(build.warningCount, .unavailable(reason: "build-results has no warningCount"))
        XCTAssertEqual(build.warnings, .unavailable(reason: "build-results has no warnings"))
        XCTAssertEqual(build.durationMilliseconds, .unavailable(reason: "build-results has no usable startTime"))
        XCTAssertEqual(build.action, .unavailable(reason: "build-results has no actionTitle"))
    }

    func testWrongTypesAreUnavailable() throws {
        let build = parser.buildSection(from: try Fixtures.data("build-wrong-types.json"))
        XCTAssertNil(build.action.value)
        XCTAssertNil(build.status.value, "an empty status is not a status")
        XCTAssertEqual(build.warningCount, .unavailable(reason: "build-results has an unexpected value for warningCount"))
        XCTAssertNil(build.errorCount.value, "negative counts are rejected")
        XCTAssertNil(build.analyzerWarningCount.value, "fractional counts are rejected")
        XCTAssertNil(build.warnings.value)
        XCTAssertEqual(build.errors, .unavailable(reason: "build-results has an entry in errors without a message"))
        XCTAssertEqual(build.durationMilliseconds, .unavailable(reason: "build-results has no usable startTime"))
        XCTAssertNil(build.destination.value)
    }

    func testBooleansAreNotCountsAndReversedTimesAreRejected() throws {
        let build = parser.buildSection(from: try Fixtures.data("build-reversed-times.json"))
        XCTAssertNil(build.warningCount.value)
        XCTAssertEqual(build.durationMilliseconds, .unavailable(reason: "build-results has endTime before startTime"))
    }

    func testNonObjectOutputMakesEverythingUnavailable() throws {
        for name in ["not-json.txt", "array.json"] {
            let build = parser.buildSection(from: try Fixtures.data(name))
            XCTAssertEqual(build, BuildSection.allUnavailable("build-results output was not a JSON object"), name)
        }
        XCTAssertEqual(parser.buildSection(from: Data()), BuildSection.allUnavailable("build-results output was not a JSON object"))
    }

    func testTestSummaryAndTree() throws {
        let tests = parser.testSection(
            summary: try Fixtures.data("summary-failed.json"), tests: try Fixtures.data("tests-tree.json"),
            summaryMissingReason: "x", testsMissingReason: "y")
        XCTAssertEqual(tests.result, .available("Failed"))
        XCTAssertEqual(tests.totalCount, .available(6))
        XCTAssertEqual(tests.passedCount, .available(3))
        XCTAssertEqual(tests.failedCount, .available(1))
        XCTAssertEqual(tests.skippedCount, .available(1))
        XCTAssertEqual(tests.expectedFailureCount, .available(1))
        XCTAssertEqual(tests.durationMilliseconds, .available(42250))
        XCTAssertEqual(tests.failedTests, .available(["SampleAppTests/testAlwaysFails()"]))
        XCTAssertEqual(tests.devices, .available([Destination(platform: "iOS Simulator", architecture: "arm64", osVersion: "26.1", modelName: "iPhone 16 Pro")]))
    }

    func testFailureTextIsNotRecorded() throws {
        let tests = parser.testSection(summary: try Fixtures.data("summary-failed.json"), tests: nil, summaryMissingReason: "x", testsMissingReason: "y")
        let encoded = string(try JSONEncoder().encode(tests))
        XCTAssertFalse(encoded.contains("hunter2"))
        XCTAssertFalse(encoded.contains("XCTAssertEqual failed"))
        XCTAssertFalse(encoded.contains("alice-macbook"))
    }

    func testPartialSummaryDoesNotInferMissingCounts() throws {
        let tests = parser.testSection(summary: try Fixtures.data("summary-partial.json"), tests: nil, summaryMissingReason: "x", testsMissingReason: "no list")
        XCTAssertEqual(tests.totalCount, .available(2))
        XCTAssertEqual(tests.skippedCount, .unavailable(reason: "test-results summary has no skippedTests"))
        XCTAssertEqual(tests.expectedFailureCount, .unavailable(reason: "test-results summary has no expectedFailures"))
        XCTAssertEqual(tests.durationMilliseconds, .unavailable(reason: "test-results summary has no usable finishTime"))
        XCTAssertEqual(tests.failedTests, .unavailable(reason: "no list"))
    }

    func testMissingTestResultsUseTheGivenReason() {
        let tests = parser.testSection(summary: nil, tests: nil, summaryMissingReason: "no tests in bundle", testsMissingReason: "no list")
        XCTAssertEqual(tests.result, .unavailable(reason: "no tests in bundle"))
        XCTAssertEqual(tests.passedCount, .unavailable(reason: "no tests in bundle"))
        XCTAssertEqual(tests.failedTests, .unavailable(reason: "no list"))
    }

    func testMalformedTreeIsUnavailable() {
        let bad = Data(#"{"testNodes": [1, 2], "devices": "none"}"#.utf8)
        let tests = parser.testSection(summary: nil, tests: bad, summaryMissingReason: "x", testsMissingReason: "y")
        XCTAssertNil(tests.failedTests.value)
        XCTAssertEqual(tests.devices, .unavailable(reason: "test-results tests has no devices"))
        let notJSON = parser.testSection(summary: Data("nope".utf8), tests: Data("nope".utf8), summaryMissingReason: "x", testsMissingReason: "y")
        XCTAssertEqual(notJSON.result, .unavailable(reason: "test-results summary output was not a JSON object"))
        XCTAssertEqual(notJSON.failedTests, .unavailable(reason: "test-results tests output was not a JSON object"))
    }

    func testDeeplyNestedTreeIsRejectedWithoutCrashing() {
        var json = #"{"nodeType": "Test Case", "result": "Failed", "name": "deep()"}"#
        for _ in 0..<200 { json = #"{"nodeType": "Test Suite", "name": "s", "children": ["# + json + "]}" }
        let document: String = "{\"testNodes\": [" + json + "]}"
        let data = Data(document.utf8)
        let tests = parser.testSection(summary: nil, tests: data, summaryMissingReason: "x", testsMissingReason: "y")
        XCTAssertNil(tests.failedTests.value)
    }

    func testIssueListIsBounded() {
        let many = (0..<(ResultParser.maxIssuesPerKind + 50)).map { #"{"issueType": "Warning", "message": "w\#($0)"}"# }.joined(separator: ",")
        let document: String = "{\"warnings\": [" + many + "]}"
        let data = Data(document.utf8)
        XCTAssertEqual(parser.buildSection(from: data).warnings.value?.count, ResultParser.maxIssuesPerKind)
    }
}
