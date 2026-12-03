import Foundation
import XCTest
@testable import XcodeBuildReceipt

enum Fixtures {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures") else {
            throw NSError(domain: "Fixtures", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing fixture \(name)"])
        }
        return try Data(contentsOf: url)
    }

    /// The repository root, for the committed examples.
    static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
}

/// A redactor with fixed identities, so results do not depend on the machine running the tests.
let testRedactor = Redactor(
    sourceRoot: "/Users/alice/Code/SampleApp",
    homeDirectory: "/Users/alice",
    userNames: ["alice", "Alice Example", "Alice", "Example"],
    hostNames: ["alice-macbook", "alice-macbook.local"])

/// Records every invocation and answers from a table keyed by the argument list.
final class FakeRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: CommandResult]
    private(set) var calls: [(executable: String, arguments: [String])] = []
    var failToStart = false

    init(_ responses: [String: CommandResult] = [:]) {
        self.responses = responses
    }

    static func key(_ arguments: [String]) -> String {
        arguments.filter { !$0.hasPrefix("/") }.joined(separator: " ")
    }

    func run(executable: String, arguments: [String]) throws -> CommandResult {
        lock.lock()
        defer { lock.unlock() }
        calls.append((executable, arguments))
        if failToStart { throw NSError(domain: "FakeRunner", code: 2) }
        return responses[FakeRunner.key(arguments)] ?? CommandResult(exitCode: 1, stdout: Data())
    }

    static func ok(_ data: Data) -> CommandResult { CommandResult(exitCode: 0, stdout: data) }

    /// Responses for a complete bundle.
    static func standard(build: Data?, summary: Data?, tests: Data?, version: String = "xcresulttool version 24053, format version 3.56 (current)") -> FakeRunner {
        var table: [String: CommandResult] = ["xcresulttool version": ok(Data(version.utf8))]
        if let build { table["xcresulttool get build-results --path --compact"] = ok(build) }
        if let summary { table["xcresulttool get test-results summary --path --compact"] = ok(summary) }
        if let tests { table["xcresulttool get test-results tests --path --compact"] = ok(tests) }
        return FakeRunner(table)
    }
}

/// Creates a minimal directory that passes bundle validation.
func makeBundle(named name: String = "Sample.xcresult") throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xbr-\(UUID().uuidString)")
    let bundle = dir.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    try Data("<plist/>".utf8).write(to: bundle.appendingPathComponent("Info.plist"))
    return bundle
}

func string(_ data: Data) -> String {
    String(decoding: data, as: UTF8.self)
}
