import Foundation

/// Compares two receipts and renders a deterministic Markdown report.
public struct Comparison: Sendable {
    public let base: Receipt
    public let head: Receipt

    public init(base: Receipt, head: Receipt) {
        self.base = base
        self.head = head
    }

    // MARK: - Issue and test differences

    public struct IssueChanges: Equatable, Sendable {
        public var introduced: [Issue]
        public var resolved: [Issue]
    }

    /// Issues are matched by type, file and message; line numbers are ignored because unrelated
    /// edits move them. Duplicates are counted.
    static func issueKey(_ issue: Issue) -> String {
        [issue.issueType, issue.file ?? "", issue.message].joined(separator: "\u{1F}")
    }

    static func diff(_ old: [Issue], _ new: [Issue]) -> IssueChanges {
        var oldCounts: [String: Int] = [:]
        for issue in old { oldCounts[issueKey(issue), default: 0] += 1 }
        var newCounts: [String: Int] = [:]
        for issue in new { newCounts[issueKey(issue), default: 0] += 1 }
        var introduced: [Issue] = []
        var seen: [String: Int] = [:]
        for issue in new {
            let key = issueKey(issue)
            seen[key, default: 0] += 1
            if seen[key]! > (oldCounts[key] ?? 0) { introduced.append(issue) }
        }
        var resolved: [Issue] = []
        seen = [:]
        for issue in old {
            let key = issueKey(issue)
            seen[key, default: 0] += 1
            if seen[key]! > (newCounts[key] ?? 0) { resolved.append(issue) }
        }
        return IssueChanges(introduced: ResultParser.sorted(introduced), resolved: ResultParser.sorted(resolved))
    }

    public func issueChanges(_ keyPath: KeyPath<BuildSection, Field<[Issue]>>) -> IssueChanges? {
        guard let old = base.build[keyPath: keyPath].value, let new = head.build[keyPath: keyPath].value else { return nil }
        return Comparison.diff(old, new)
    }

    public struct TestChanges: Equatable, Sendable {
        public var newlyFailing: [String]
        public var fixed: [String]
        public var stillFailing: [String]
    }

    public var testChanges: TestChanges? {
        guard let old = base.tests.failedTests.value, let new = head.tests.failedTests.value else { return nil }
        let o = Set(old)
        let n = Set(new)
        return TestChanges(newlyFailing: n.subtracting(o).sorted(), fixed: o.subtracting(n).sorted(), stillFailing: o.intersection(n).sorted())
    }

    /// True when the head introduces errors, warnings or failing tests, or its build or test
    /// result is no longer a success. Unavailable data is not a regression by itself.
    public var hasRegression: Bool {
        if let c = issueChanges(\.errors), !c.introduced.isEmpty { return true }
        if let c = issueChanges(\.warnings), !c.introduced.isEmpty { return true }
        if let c = issueChanges(\.analyzerWarnings), !c.introduced.isEmpty { return true }
        if let t = testChanges, !t.newlyFailing.isEmpty { return true }
        if let o = base.build.status.value, let n = head.build.status.value, o.lowercased() == "succeeded", n.lowercased() != "succeeded" { return true }
        if let o = base.tests.result.value, let n = head.tests.result.value, o == "Passed", n != "Passed" { return true }
        return false
    }

    // MARK: - Formatting (integer arithmetic only, so output is identical everywhere)

    static func seconds(_ ms: Int) -> String {
        let tenths = (ms + 50) / 100
        return "\(tenths / 10).\(tenths % 10) s"
    }

    static func signedSeconds(_ ms: Int) -> String {
        if ms == 0 { return "0.0 s" }
        return (ms > 0 ? "+" : "-") + seconds(abs(ms))
    }

    static func percent(_ delta: Int, of base: Int) -> String? {
        guard base > 0 else { return nil }
        // Tenths of a percent, rounded half away from zero.
        let scaled = (Int64(abs(delta)) * 2000 / Int64(base) + 1) / 2
        if scaled == 0 { return "0.0%" }
        return (delta < 0 ? "-" : "+") + "\(scaled / 10).\(scaled % 10)%"
    }

    static func signed(_ n: Int) -> String {
        n > 0 ? "+\(n)" : "\(n)"
    }

    /// Escapes text for Markdown and HTML so that strings from receipts cannot add links, images,
    /// HTML or table cells.
    public static func escape(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "&": out += "&amp;"
            case "\n", "\r", "\t": out += " "
            case "\\", "`", "*", "_", "{", "}", "[", "]", "(", ")", "#", "+", "-", ".", "!", "|", "~", "\"":
                out += "\\" + String(ch)
            default: out.append(ch)
            }
        }
        return out
    }

    // MARK: - Markdown

    struct Row {
        var name: String
        var base: String
        var head: String
        var change: String
    }

    private func label(_ receipt: Receipt, fallback: String) -> String {
        Comparison.escape(receipt.label ?? fallback)
    }

    private func textRow(_ name: String, _ old: Field<String>, _ new: Field<String>) -> Row {
        let o = old.value.map(Comparison.escape) ?? "unavailable"
        let n = new.value.map(Comparison.escape) ?? "unavailable"
        let change: String
        if old.value == nil || new.value == nil { change = "n/a" } else { change = old.value == new.value ? "same" : "changed" }
        return Row(name: name, base: o, head: n, change: change)
    }

    private func countRow(_ name: String, _ old: Field<Int>, _ new: Field<Int>) -> Row {
        guard let o = old.value, let n = new.value else {
            return Row(name: name, base: old.value.map(String.init) ?? "unavailable", head: new.value.map(String.init) ?? "unavailable", change: "n/a")
        }
        return Row(name: name, base: "\(o)", head: "\(n)", change: n == o ? "0" : Comparison.signed(n - o))
    }

    private func durationRow(_ name: String, _ old: Field<Int>, _ new: Field<Int>) -> Row {
        guard let o = old.value, let n = new.value else {
            return Row(name: name, base: old.value.map(Comparison.seconds) ?? "unavailable", head: new.value.map(Comparison.seconds) ?? "unavailable", change: "n/a")
        }
        var change = Comparison.signedSeconds(n - o)
        if let p = Comparison.percent(n - o, of: o) { change += " (\(p))" }
        return Row(name: name, base: Comparison.seconds(o), head: Comparison.seconds(n), change: change)
    }

    private func issueList(_ title: String, _ issues: [Issue], into lines: inout [String], limit: Int = 50) {
        guard !issues.isEmpty else { return }
        lines.append("")
        lines.append("**\(title)** (\(issues.count))")
        lines.append("")
        for issue in issues.prefix(limit) {
            var location = issue.file.map(Comparison.escape) ?? "unknown file"
            if let line = issue.line { location += ":\(line)" }
            let target = issue.target.map { " \\[\(Comparison.escape($0))\\]" } ?? ""
            lines.append("- \(location)\(target): \(Comparison.escape(issue.message))")
        }
        if issues.count > limit { lines.append("- ... and \(issues.count - limit) more") }
    }

    private func unavailableNotes(_ receipt: Receipt, side: String, into notes: inout [String]) {
        func note<T: Codable & Equatable & Sendable>(_ name: String, _ field: Field<T>) {
            if let reason = field.unavailableReason { notes.append("- \(side), \(name): \(Comparison.escape(reason))") }
        }
        note("xcresulttool version", receipt.source.xcresulttoolVersion)
        note("build status", receipt.build.status)
        note("build duration", receipt.build.durationMilliseconds)
        note("warning count", receipt.build.warningCount)
        note("error count", receipt.build.errorCount)
        note("analyzer warning count", receipt.build.analyzerWarningCount)
        note("warnings", receipt.build.warnings)
        note("errors", receipt.build.errors)
        note("analyzer warnings", receipt.build.analyzerWarnings)
        note("destination", receipt.build.destination)
        note("test result", receipt.tests.result)
        note("total tests", receipt.tests.totalCount)
        note("passed tests", receipt.tests.passedCount)
        note("failed tests", receipt.tests.failedCount)
        note("skipped tests", receipt.tests.skippedCount)
        note("expected failures", receipt.tests.expectedFailureCount)
        note("test duration", receipt.tests.durationMilliseconds)
        note("failing test list", receipt.tests.failedTests)
        note("test devices", receipt.tests.devices)
    }

    public func markdown() -> String {
        let baseName = label(base, fallback: "base")
        let headName = label(head, fallback: "head")
        var lines: [String] = []
        lines.append("# Build receipt comparison")
        lines.append("")
        lines.append("Base: **\(baseName)** (\(Comparison.escape(base.source.bundleName))), head: **\(headName)** (\(Comparison.escape(head.source.bundleName)))")
        lines.append("")

        let rows: [Row] = [
            textRow("Build status", base.build.status, head.build.status),
            durationRow("Build duration", base.build.durationMilliseconds, head.build.durationMilliseconds),
            countRow("Errors", base.build.errorCount, head.build.errorCount),
            countRow("Warnings", base.build.warningCount, head.build.warningCount),
            countRow("Analyzer warnings", base.build.analyzerWarningCount, head.build.analyzerWarningCount),
            textRow("Test result", base.tests.result, head.tests.result),
            countRow("Tests", base.tests.totalCount, head.tests.totalCount),
            countRow("Passed", base.tests.passedCount, head.tests.passedCount),
            countRow("Failed", base.tests.failedCount, head.tests.failedCount),
            countRow("Skipped", base.tests.skippedCount, head.tests.skippedCount),
            countRow("Expected failures", base.tests.expectedFailureCount, head.tests.expectedFailureCount),
            durationRow("Test duration", base.tests.durationMilliseconds, head.tests.durationMilliseconds),
        ]
        lines.append("| | \(baseName) | \(headName) | Change |")
        lines.append("|---|---:|---:|---:|")
        for row in rows {
            lines.append("| \(row.name) | \(row.base) | \(row.head) | \(row.change) |")
        }

        lines.append("")
        lines.append("## Build issues")
        var anyIssueSection = false
        for (title, keyPath) in [("errors", \BuildSection.errors), ("warnings", \BuildSection.warnings), ("analyzer warnings", \BuildSection.analyzerWarnings)] {
            guard let changes = issueChanges(keyPath) else {
                lines.append("")
                lines.append("Changes in \(title) are unavailable (see below).")
                anyIssueSection = true
                continue
            }
            if !changes.introduced.isEmpty || !changes.resolved.isEmpty { anyIssueSection = true }
            issueList("New \(title)", changes.introduced, into: &lines)
            issueList("Resolved \(title)", changes.resolved, into: &lines)
        }
        if !anyIssueSection {
            lines.append("")
            lines.append("No errors, warnings or analyzer warnings were introduced or resolved.")
        }

        lines.append("")
        lines.append("## Tests")
        lines.append("")
        if let t = testChanges {
            if t.newlyFailing.isEmpty && t.fixed.isEmpty && t.stillFailing.isEmpty {
                lines.append("No failing tests in either receipt.")
            }
            for (title, list) in [("Newly failing", t.newlyFailing), ("Fixed", t.fixed), ("Still failing", t.stillFailing)] where !list.isEmpty {
                lines.append("**\(title)** (\(list.count))")
                lines.append("")
                for name in list.prefix(100) { lines.append("- \(Comparison.escape(name))") }
                if list.count > 100 { lines.append("- ... and \(list.count - 100) more") }
                lines.append("")
            }
            if lines.last == "" { lines.removeLast() }
        } else {
            lines.append("The failing test list is unavailable in at least one receipt (see below).")
        }

        var notes: [String] = []
        unavailableNotes(base, side: baseName, into: &notes)
        unavailableNotes(head, side: headName, into: &notes)
        lines.append("")
        lines.append("## Unavailable data")
        lines.append("")
        if notes.isEmpty {
            lines.append("None: every field was available in both receipts.")
        } else {
            lines.append("These fields were not in the result bundles. They are shown as unavailable rather than estimated.")
            lines.append("")
            lines.append(contentsOf: notes)
        }
        lines.append("")
        lines.append("Durations are wall-clock times recorded by Xcode and vary between machines and runs.")
        return lines.joined(separator: "\n") + "\n"
    }
}
