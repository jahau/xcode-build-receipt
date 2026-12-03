import Foundation

public struct CommandResult: Sendable {
    public var exitCode: Int32
    public var stdout: Data
    public var timedOut: Bool
    public var outputTooLarge: Bool

    public init(exitCode: Int32, stdout: Data, timedOut: Bool = false, outputTooLarge: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.timedOut = timedOut
        self.outputTooLarge = outputTooLarge
    }
}

/// Runs a program with a fixed argument array. Implementations must not use a shell.
public protocol CommandRunner: Sendable {
    /// Throws only when the program could not be started.
    func run(executable: String, arguments: [String]) throws -> CommandResult
}

/// Runs programs with Foundation's Process: no shell, a minimal environment, a timeout and a cap
/// on captured output. Standard error is discarded because it can contain absolute paths.
public struct ProcessRunner: CommandRunner {
    public var timeout: TimeInterval
    public var maxOutputBytes: Int

    public init(timeout: TimeInterval = 300, maxOutputBytes: Int = 64 * 1024 * 1024) {
        self.timeout = timeout
        self.maxOutputBytes = maxOutputBytes
    }

    /// Only what xcrun needs to locate the selected Xcode.
    static func environment() -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
        for key in ["DEVELOPER_DIR", "HOME", "TMPDIR"] {
            if let value = inherited[key] { env[key] = value }
        }
        return env
    }

    public func run(executable: String, arguments: [String]) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ProcessRunner.environment()
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var data = Data()
            var tooLarge = false
        }
        let collector = Collector()
        let limit = maxOutputBytes
        let readDone = DispatchSemaphore(value: 0)
        let handle = stdout.fileHandleForReading
        try process.run()
        DispatchQueue.global().async {
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                collector.lock.lock()
                if collector.data.count + chunk.count > limit {
                    collector.tooLarge = true
                } else {
                    collector.data.append(chunk)
                }
                collector.lock.unlock()
            }
            readDone.signal()
        }
        let exited = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            process.waitUntilExit()
            exited.signal()
        }
        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            _ = exited.wait(timeout: .now() + 5)
        }
        _ = readDone.wait(timeout: .now() + 5)
        collector.lock.lock()
        defer { collector.lock.unlock() }
        return CommandResult(
            exitCode: timedOut ? -1 : process.terminationStatus,
            stdout: collector.tooLarge ? Data() : collector.data,
            timedOut: timedOut,
            outputTooLarge: collector.tooLarge)
    }
}

public enum ImportError: Error, CustomStringConvertible, Equatable {
    case bundleNotFound
    case notAResultBundle(String)
    case xcrunUnavailable

    public var description: String {
        switch self {
        case .bundleNotFound: return "the result bundle does not exist"
        case .notAResultBundle(let why): return "not an Xcode result bundle: \(why)"
        case .xcrunUnavailable: return "/usr/bin/xcrun could not be started; Xcode 16 or later (or its command line tools) is required"
        }
    }
}

/// Creates receipts from result bundles by running Apple's xcresulttool through xcrun.
///
/// Only these fixed commands are run, each with an argument array (never through a shell):
/// `xcrun xcresulttool version`, `xcrun xcresulttool get build-results --path <bundle> --compact`,
/// `xcrun xcresulttool get test-results summary --path <bundle> --compact` and
/// `xcrun xcresulttool get test-results tests --path <bundle> --compact`.
/// Nothing from the bundle is ever executed, and nothing is uploaded or written.
public struct Importer: Sendable {
    public static let xcrun = "/usr/bin/xcrun"

    public let runner: CommandRunner
    public let redactor: Redactor

    public init(runner: CommandRunner = ProcessRunner(), redactor: Redactor) {
        self.runner = runner
        self.redactor = redactor
    }

    /// Validates an explicitly selected bundle path and returns its absolute, standardized URL.
    public static func validateBundle(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw ImportError.bundleNotFound
        }
        guard url.pathExtension.lowercased() == "xcresult" else {
            throw ImportError.notAResultBundle("the name does not end in .xcresult")
        }
        guard isDirectory.boolValue else {
            throw ImportError.notAResultBundle("it is a file, not a bundle directory")
        }
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("Info.plist").path) else {
            throw ImportError.notAResultBundle("it has no Info.plist")
        }
        return url
    }

    func xcresulttool(_ arguments: [String]) throws -> CommandResult {
        do {
            return try runner.run(executable: Importer.xcrun, arguments: ["xcresulttool"] + arguments)
        } catch {
            throw ImportError.xcrunUnavailable
        }
    }

    static func failureReason(_ result: CommandResult, what: String) -> String {
        if result.timedOut { return "xcresulttool timed out while reading \(what)" }
        if result.outputTooLarge { return "xcresulttool printed too much output for \(what)" }
        return "xcresulttool could not read \(what) (exit status \(result.exitCode)); the bundle may not contain them, or Xcode is older than 16"
    }

    /// Parses "xcresulttool version 23021, format version 3.53 (current)".
    static func version(_ data: Data) -> Field<String> {
        guard let text = String(data: data, encoding: .utf8) else { return .unavailable(reason: "xcresulttool version output was not text") }
        let pattern = try! NSRegularExpression(pattern: "version\\s+([0-9][0-9.]*)(?:,\\s*format version\\s+([0-9][0-9.]*))?")
        guard let m = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let toolRange = Range(m.range(at: 1), in: text) else {
            return .unavailable(reason: "xcresulttool version output was not recognised")
        }
        var value = String(text[toolRange])
        if let formatRange = Range(m.range(at: 2), in: text) {
            value += " (format \(text[formatRange]))"
        }
        return .available(value)
    }

    public func makeReceipt(bundlePath: String, label: String?) throws -> Receipt {
        let bundle = try Importer.validateBundle(bundlePath)
        let parser = ResultParser(redactor: redactor)

        let versionResult = try xcresulttool(["version"])
        let toolVersion: Field<String> = versionResult.exitCode == 0 ? Importer.version(versionResult.stdout) : .unavailable(reason: Importer.failureReason(versionResult, what: "its version"))

        let build: BuildSection
        let buildResult = try xcresulttool(["get", "build-results", "--path", bundle.path, "--compact"])
        if buildResult.exitCode == 0 {
            build = parser.buildSection(from: buildResult.stdout)
        } else {
            build = .allUnavailable(Importer.failureReason(buildResult, what: "build results"))
        }

        let summaryResult = try xcresulttool(["get", "test-results", "summary", "--path", bundle.path, "--compact"])
        let testsResult = try xcresulttool(["get", "test-results", "tests", "--path", bundle.path, "--compact"])
        let tests = parser.testSection(
            summary: summaryResult.exitCode == 0 ? summaryResult.stdout : nil,
            tests: testsResult.exitCode == 0 ? testsResult.stdout : nil,
            summaryMissingReason: Importer.failureReason(summaryResult, what: "test results"),
            testsMissingReason: Importer.failureReason(testsResult, what: "the test list"))

        let name = redactor.text(bundle.lastPathComponent)
        return Receipt(label: label.map(redactor.text), source: SourceInfo(bundleName: name, xcresulttoolVersion: toolVersion), build: build, tests: tests)
    }
}
