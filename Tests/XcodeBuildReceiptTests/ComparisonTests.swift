import XCTest
@testable import XcodeBuildReceipt

final class ComparisonTests: XCTestCase {
    func receipt(label: String?, warnings: [Issue], failed: [String], status: String = "succeeded", testResult: String = "Passed", buildMs: Int = 60000) -> Receipt {
        var build = BuildSection.allUnavailable("not recorded")
        build.status = .available(status)
        build.durationMilliseconds = .available(buildMs)
        build.warningCount = .available(warnings.count)
        build.errorCount = .available(0)
        build.warnings = .available(warnings)
        build.errors = .available([])
        build.analyzerWarnings = .available([])
        var tests = TestSection.allUnavailable("not recorded")
        tests.result = .available(testResult)
        tests.failedCount = .available(failed.count)
        tests.failedTests = .available(failed)
        return Receipt(label: label, source: SourceInfo(bundleName: "B.xcresult", xcresulttoolVersion: .available("1")), build: build, tests: tests)
    }

    let w1 = Issue(issueType: "Warning", message: "old warning", file: "A.swift", line: 1)
    let w1moved = Issue(issueType: "Warning", message: "old warning", file: "A.swift", line: 9)
    let w2 = Issue(issueType: "Warning", message: "new warning", file: "B.swift", line: 2)

    func testIssuesAreMatchedIgnoringLineNumbers() {
        let c = Comparison(base: receipt(label: "a", warnings: [w1], failed: []), head: receipt(label: "b", warnings: [w1moved, w2], failed: []))
        XCTAssertEqual(c.issueChanges(\.warnings), Comparison.IssueChanges(introduced: [w2], resolved: []))
        XCTAssertTrue(c.hasRegression)
    }

    func testDuplicateIssuesAreCounted() {
        let c = Comparison(base: receipt(label: nil, warnings: [w1], failed: []), head: receipt(label: nil, warnings: [w1, w1moved], failed: []))
        XCTAssertEqual(c.issueChanges(\.warnings)?.introduced.count, 1)
        let back = Comparison(base: receipt(label: nil, warnings: [w1, w1], failed: []), head: receipt(label: nil, warnings: [w1], failed: []))
        XCTAssertEqual(back.issueChanges(\.warnings)?.resolved.count, 1)
        XCTAssertFalse(back.hasRegression)
    }

    func testTestChangesAndRegressions() {
        let c = Comparison(base: receipt(label: nil, warnings: [], failed: ["T/a()", "T/b()"]), head: receipt(label: nil, warnings: [], failed: ["T/b()", "T/c()"], testResult: "Failed"))
        XCTAssertEqual(c.testChanges, Comparison.TestChanges(newlyFailing: ["T/c()"], fixed: ["T/a()"], stillFailing: ["T/b()"]))
        XCTAssertTrue(c.hasRegression)
        let fixedOnly = Comparison(base: receipt(label: nil, warnings: [], failed: ["T/a()"], testResult: "Failed"), head: receipt(label: nil, warnings: [], failed: []))
        XCTAssertFalse(fixedOnly.hasRegression)
        let broke = Comparison(base: receipt(label: nil, warnings: [], failed: []), head: receipt(label: nil, warnings: [], failed: [], status: "failed"))
        XCTAssertTrue(broke.hasRegression)
    }

    func testUnavailableDataIsLabelledAndNeverARegression() {
        var head = receipt(label: nil, warnings: [], failed: [])
        head.build.warnings = .unavailable(reason: "xcresulttool could not read build results")
        head.tests.failedTests = .unavailable(reason: "no test list")
        let c = Comparison(base: receipt(label: nil, warnings: [w1], failed: ["T/a()"]), head: head)
        XCTAssertNil(c.issueChanges(\.warnings))
        XCTAssertNil(c.testChanges)
        XCTAssertFalse(c.hasRegression)
        let md = c.markdown()
        XCTAssertTrue(md.contains("Changes in warnings are unavailable"))
        XCTAssertTrue(md.contains("- head, warnings: xcresulttool could not read build results"))
        XCTAssertTrue(md.contains("| Skipped | unavailable | unavailable | n/a |"))
    }

    func testFormatting() {
        XCTAssertEqual(Comparison.seconds(84250), "84.3 s")
        XCTAssertEqual(Comparison.seconds(0), "0.0 s")
        XCTAssertEqual(Comparison.seconds(49), "0.0 s")
        XCTAssertEqual(Comparison.seconds(50), "0.1 s")
        XCTAssertEqual(Comparison.signedSeconds(-1250), "-1.3 s")
        XCTAssertEqual(Comparison.percent(13350, of: 84250), "+15.8%")
        XCTAssertEqual(Comparison.percent(-5, of: 1000), "-0.5%")
        XCTAssertEqual(Comparison.percent(0, of: 10), "0.0%")
        XCTAssertNil(Comparison.percent(5, of: 0))
        XCTAssertEqual(Comparison.signed(3), "+3")
        XCTAssertEqual(Comparison.signed(-3), "-3")
    }

    func testMarkdownEscapesReceiptStrings() {
        let hostile = Issue(issueType: "Warning", message: "| injected | cell <script>alert(1)</script> [link](https://evil.test) `code` *bold*\nnew line", file: "A.swift")
        var head = receipt(label: "pr | <b>x</b>", warnings: [hostile], failed: ["T/[x](y)"])
        head.source.bundleName = "<img src=x>.xcresult"
        let md = Comparison(base: receipt(label: "main", warnings: [], failed: []), head: head).markdown()
        XCTAssertFalse(md.contains("<script>"))
        XCTAssertFalse(md.contains("<img"))
        XCTAssertFalse(md.contains("<b>"))
        XCTAssertFalse(md.contains("](https://evil.test)"))
        XCTAssertFalse(md.contains("| injected |"))
        XCTAssertTrue(md.contains("&lt;script&gt;"))
        XCTAssertTrue(md.contains("\\[x\\]\\(y\\)"))
        for line in md.split(separator: "\n") where line.hasPrefix("| ") {
            let unescapedPipes = line.replacingOccurrences(of: "\\|", with: "").filter { $0 == "|" }.count
            XCTAssertEqual(unescapedPipes, 5, "table row has extra cells: \(line)")
        }
    }

    func testMarkdownIsDeterministicAndOrderIndependent() {
        let a = receipt(label: "a", warnings: [w1, w2], failed: ["T/b()", "T/a()"])
        let b = receipt(label: "b", warnings: [w2, w1], failed: ["T/a()", "T/b()"])
        let md1 = Comparison(base: receipt(label: "base", warnings: [], failed: []), head: a).markdown()
        var b2 = b
        b2.label = "a"
        let md2 = Comparison(base: receipt(label: "base", warnings: [], failed: []), head: b2).markdown()
        XCTAssertEqual(md1, md2)
        XCTAssertEqual(md1, Comparison(base: receipt(label: "base", warnings: [], failed: []), head: a).markdown())
    }
}
