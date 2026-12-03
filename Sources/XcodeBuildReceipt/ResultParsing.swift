import Foundation

/// Turns the JSON printed by `xcresulttool get build-results` and `get test-results
/// summary|tests` (Xcode 16 and later) into receipt sections.
///
/// The parser is tolerant of unknown fields and strict about types: a field that is missing or
/// has an unexpected type is recorded as unavailable with a reason, never guessed. All strings are
/// passed through the redactor.
public struct ResultParser: Sendable {
    public let redactor: Redactor
    public static let maxIssuesPerKind = 1000

    public init(redactor: Redactor) {
        self.redactor = redactor
    }

    // MARK: - JSON helpers

    static func object(_ data: Data) -> [String: Any]? {
        guard let value = try? JSONSerialization.jsonObject(with: data), let dict = value as? [String: Any] else { return nil }
        return dict
    }

    /// A non-negative integer, accepting JSON numbers without a fractional part only.
    static func count(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, !isBool(number) else { return nil }
        let d = number.doubleValue
        guard d.isFinite, d >= 0, d == d.rounded(), d <= Double(Int32.max) else { return nil }
        return number.intValue
    }

    static func seconds(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, !isBool(number) else { return nil }
        let d = number.doubleValue
        return d.isFinite ? d : nil
    }

    static func string(_ value: Any?) -> String? {
        guard let s = value as? String, !s.isEmpty else { return nil }
        return s
    }

    private static func isBool(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    static func duration(start: Any?, end: Any?, source: String, startKey: String, endKey: String) -> Field<Int> {
        guard let s = seconds(start) else { return .unavailable(reason: "\(source) has no usable \(startKey)") }
        guard let e = seconds(end) else { return .unavailable(reason: "\(source) has no usable \(endKey)") }
        guard e >= s else { return .unavailable(reason: "\(source) has \(endKey) before \(startKey)") }
        let ms = ((e - s) * 1000).rounded()
        guard ms <= Double(Int32.max) else { return .unavailable(reason: "\(source) has an implausible duration") }
        return .available(Int(ms))
    }

    func countField(_ dict: [String: Any], _ key: String, source: String) -> Field<Int> {
        guard let raw = dict[key] else { return .unavailable(reason: "\(source) has no \(key)") }
        guard let value = ResultParser.count(raw) else { return .unavailable(reason: "\(source) has an unexpected value for \(key)") }
        return .available(value)
    }

    func stringField(_ dict: [String: Any], _ key: String, source: String) -> Field<String> {
        guard let raw = dict[key] else { return .unavailable(reason: "\(source) has no \(key)") }
        guard let value = ResultParser.string(raw) else { return .unavailable(reason: "\(source) has an unexpected value for \(key)") }
        return .available(redactor.text(value))
    }

    func destination(_ value: Any?) -> Destination? {
        guard let d = value as? [String: Any] else { return nil }
        // deviceName and deviceId identify a physical device or person and are not recorded.
        let destination = Destination(
            platform: ResultParser.string(d["platform"]).map(redactor.text),
            architecture: ResultParser.string(d["architecture"]).map(redactor.text),
            osVersion: ResultParser.string(d["osVersion"]).map(redactor.text),
            modelName: ResultParser.string(d["modelName"]).map(redactor.text))
        return destination == Destination() ? nil : destination
    }

    // MARK: - Build results

    /// Parses `sourceURL` values such as
    /// `file:///path/File.swift#EndingColumnNumber=4&StartingLineNumber=13`.
    /// xcresulttool line numbers are 0-based; receipts use 1-based lines like Xcode's UI.
    func location(_ sourceURL: String?) -> (file: String?, line: Int?) {
        guard let url = sourceURL, url.hasPrefix("file://") else { return (nil, nil) }
        let parts = url.dropFirst("file://".count).split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let rawPath = String(parts.first ?? "")
        let file = rawPath.isEmpty ? nil : redactor.path(rawPath)
        var line: Int?
        if parts.count > 1 {
            for pair in parts[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2, kv[0] == "StartingLineNumber", let n = Int(kv[1]), n >= 0, n < Int(Int32.max) {
                    line = n + 1
                }
            }
        }
        return (file, line)
    }

    func issues(_ dict: [String: Any], _ key: String, defaultType: String) -> Field<[Issue]> {
        guard let raw = dict[key] else { return .unavailable(reason: "build-results has no \(key)") }
        guard let list = raw as? [Any] else { return .unavailable(reason: "build-results has an unexpected value for \(key)") }
        var out: [Issue] = []
        for item in list.prefix(ResultParser.maxIssuesPerKind) {
            guard let issue = item as? [String: Any], let message = ResultParser.string(issue["message"]) else {
                return .unavailable(reason: "build-results has an entry in \(key) without a message")
            }
            let loc = location(issue["sourceURL"] as? String)
            out.append(Issue(
                issueType: redactor.text(ResultParser.string(issue["issueType"]) ?? defaultType),
                message: redactor.text(message),
                target: ResultParser.string(issue["targetName"]).map(redactor.text),
                file: loc.file,
                line: loc.line))
        }
        return .available(ResultParser.sorted(out))
    }

    static func sortKey(_ d: Destination) -> [String] {
        [d.platform ?? "", d.osVersion ?? "", d.modelName ?? "", d.architecture ?? ""]
    }

    static func sorted(_ issues: [Issue]) -> [Issue] {
        issues.sorted { a, b in
            (a.file ?? "", a.line ?? 0, a.issueType, a.message, a.target ?? "") < (b.file ?? "", b.line ?? 0, b.issueType, b.message, b.target ?? "")
        }
    }

    public func buildSection(from data: Data) -> BuildSection {
        guard let dict = ResultParser.object(data) else {
            return .allUnavailable("build-results output was not a JSON object")
        }
        let source = "build-results"
        let destination: Field<Destination>
        if let raw = dict["destination"] {
            if let d = self.destination(raw) { destination = .available(d) } else { destination = .unavailable(reason: "build-results has an unexpected value for destination") }
        } else {
            destination = .unavailable(reason: "build-results has no destination")
        }
        return BuildSection(
            action: stringField(dict, "actionTitle", source: source),
            status: stringField(dict, "status", source: source),
            durationMilliseconds: ResultParser.duration(start: dict["startTime"], end: dict["endTime"], source: source, startKey: "startTime", endKey: "endTime"),
            warningCount: countField(dict, "warningCount", source: source),
            errorCount: countField(dict, "errorCount", source: source),
            analyzerWarningCount: countField(dict, "analyzerWarningCount", source: source),
            warnings: issues(dict, "warnings", defaultType: "Warning"),
            errors: issues(dict, "errors", defaultType: "Error"),
            analyzerWarnings: issues(dict, "analyzerWarnings", defaultType: "Analyzer Warning"),
            destination: destination)
    }

    // MARK: - Test results

    /// Combines `get test-results summary` (counts, result, timing) with `get test-results tests`
    /// (failed test identifiers, devices). Either may be nil when it could not be read; the
    /// corresponding fields are then unavailable with `missingReason`.
    public func testSection(summary: Data?, tests: Data?, summaryMissingReason: String, testsMissingReason: String) -> TestSection {
        var section = TestSection.allUnavailable(summaryMissingReason)
        if let data = summary {
            if let s = ResultParser.object(data) {
                let source = "test-results summary"
                section.result = stringField(s, "result", source: source)
                section.totalCount = countField(s, "totalTestCount", source: source)
                section.passedCount = countField(s, "passedTests", source: source)
                section.failedCount = countField(s, "failedTests", source: source)
                section.skippedCount = countField(s, "skippedTests", source: source)
                section.expectedFailureCount = countField(s, "expectedFailures", source: source)
                section.durationMilliseconds = ResultParser.duration(start: s["startTime"], end: s["finishTime"], source: source, startKey: "startTime", endKey: "finishTime")
            } else {
                section = TestSection.allUnavailable("test-results summary output was not a JSON object")
            }
        }
        section.failedTests = .unavailable(reason: testsMissingReason)
        section.devices = .unavailable(reason: testsMissingReason)
        if let data = tests {
            guard let t = ResultParser.object(data) else {
                section.failedTests = .unavailable(reason: "test-results tests output was not a JSON object")
                section.devices = .unavailable(reason: "test-results tests output was not a JSON object")
                return section
            }
            if let nodes = t["testNodes"] as? [Any] {
                var failed = Set<String>()
                var ok = true
                collectFailures(nodes, depth: 0, into: &failed, ok: &ok)
                section.failedTests = ok ? .available(failed.sorted()) : .unavailable(reason: "test-results tests has malformed or too deeply nested test nodes")
            } else {
                section.failedTests = .unavailable(reason: "test-results tests has no testNodes")
            }
            if let devices = t["devices"] as? [Any] {
                let parsed = devices.compactMap { destination($0) }
                let unique: [Destination] = Array(Set(parsed))
                section.devices = .available(unique.sorted { ResultParser.sortKey($0).lexicographicallyPrecedes(ResultParser.sortKey($1)) })
            } else {
                section.devices = .unavailable(reason: "test-results tests has no devices")
            }
        }
        return section
    }

    private func collectFailures(_ nodes: [Any], depth: Int, into failed: inout Set<String>, ok: inout Bool) {
        guard depth < 64 else {
            ok = false
            return
        }
        for item in nodes {
            guard let node = item as? [String: Any] else {
                ok = false
                return
            }
            if (node["nodeType"] as? String) == "Test Case", (node["result"] as? String) == "Failed" {
                if let id = ResultParser.string(node["nodeIdentifier"]) ?? ResultParser.string(node["name"]) {
                    failed.insert(redactor.text(id))
                }
            }
            if let children = node["children"] as? [Any] {
                collectFailures(children, depth: depth + 1, into: &failed, ok: &ok)
            }
        }
    }
}
