import Foundation

/// The command-line interface, kept in the library so it can be tested in-process.
public struct CommandLineTool {
    public static let exitOK: Int32 = 0
    public static let exitRegression: Int32 = 1
    public static let exitError: Int32 = 2

    public static let usage = """
    xcode-build-receipt \(Version.current)
    Creates privacy-conscious receipts from Xcode result bundles and compares them.

    Usage:
      xcode-build-receipt create <bundle.xcresult> [--label <text>] [--source-root <dir>]
                                 [--output <receipt.json>] [--force]
      xcode-build-receipt compare <base.json> <head.json> [--output <report.md>] [--force]
                                  [--fail-on-regression]
      xcode-build-receipt --help | --version

    create    Reads one explicitly selected .xcresult bundle with `xcrun xcresulttool` (Xcode 16
              or later) and prints a JSON receipt. Paths, user and host names, signing identities,
              team IDs, e-mail addresses, UUIDs and credentials are redacted. Paths inside
              --source-root are kept relative to it; other paths keep only the file name.
    compare   Prints a Markdown report comparing two receipts. With --fail-on-regression, exits
              with 1 when the head adds errors, warnings or failing tests, or stops succeeding.

    Exit codes: 0 success; 1 regression found (compare --fail-on-regression); 2 usage or input error.

    """

    public var stdout: (Data) -> Void
    public var stderr: (String) -> Void
    public var importerFactory: (Redactor) -> Importer
    public var redactorFactory: (String?) -> Redactor

    public init(
        stdout: @escaping (Data) -> Void,
        stderr: @escaping (String) -> Void,
        importerFactory: @escaping (Redactor) -> Importer = { Importer(redactor: $0) },
        redactorFactory: @escaping (String?) -> Redactor = { Redactor.forCurrentEnvironment(sourceRoot: $0) }
    ) {
        self.stdout = stdout
        self.stderr = stderr
        self.importerFactory = importerFactory
        self.redactorFactory = redactorFactory
    }

    struct UsageError: Error {
        var message: String
    }

    struct Parsed {
        var positional: [String] = []
        var options: [String: String] = [:]
        var flags: Set<String> = []
    }

    static func parse(_ args: [String], valueOptions: Set<String>, flagOptions: Set<String>) throws -> Parsed {
        var parsed = Parsed()
        var i = 0
        var onlyPositional = false
        while i < args.count {
            let arg = args[i]
            i += 1
            if onlyPositional || !arg.hasPrefix("-") || arg == "-" {
                parsed.positional.append(arg)
                continue
            }
            if arg == "--" {
                onlyPositional = true
                continue
            }
            var name = arg
            var inline: String?
            if let eq = arg.firstIndex(of: "="), arg.hasPrefix("--") {
                name = String(arg[..<eq])
                inline = String(arg[arg.index(after: eq)...])
            }
            if flagOptions.contains(name) {
                if inline != nil { throw UsageError(message: "\(name) takes no value") }
                parsed.flags.insert(name)
            } else if valueOptions.contains(name) {
                if parsed.options[name] != nil { throw UsageError(message: "\(name) was given more than once") }
                if let value = inline {
                    parsed.options[name] = value
                } else {
                    guard i < args.count else { throw UsageError(message: "\(name) needs a value") }
                    parsed.options[name] = args[i]
                    i += 1
                }
            } else {
                throw UsageError(message: "unknown option \(arg)")
            }
        }
        return parsed
    }

    public func run(_ args: [String]) -> Int32 {
        do {
            guard let command = args.first else {
                stderr(CommandLineTool.usage)
                return CommandLineTool.exitError
            }
            let rest = Array(args.dropFirst())
            switch command {
            case "create": return try create(rest)
            case "compare": return try compare(rest)
            case "--help", "-h", "help":
                stdout(Data(CommandLineTool.usage.utf8))
                return CommandLineTool.exitOK
            case "--version":
                stdout(Data((Version.current + "\n").utf8))
                return CommandLineTool.exitOK
            default:
                throw UsageError(message: "unknown command \"\(command)\"")
            }
        } catch let error as UsageError {
            stderr("xcode-build-receipt: \(error.message)\nRun \"xcode-build-receipt --help\" for usage.\n")
        } catch let error as ImportError {
            stderr("xcode-build-receipt: \(error.description)\n")
        } catch let error as ReceiptCodingError {
            stderr("xcode-build-receipt: \(error.description)\n")
        } catch let error as OutputError {
            stderr("xcode-build-receipt: \(error.description)\n")
        } catch {
            stderr("xcode-build-receipt: unexpected error\n")
        }
        return CommandLineTool.exitError
    }

    // MARK: - create

    func create(_ args: [String]) throws -> Int32 {
        let p = try CommandLineTool.parse(args, valueOptions: ["--label", "--source-root", "--output"], flagOptions: ["--force"])
        guard p.positional.count == 1 else { throw UsageError(message: "create needs exactly one .xcresult bundle") }
        if let label = p.options["--label"], label.isEmpty || label.count > 200 {
            throw UsageError(message: "--label must be 1 to 200 characters")
        }
        var sourceRoot: String?
        if let root = p.options["--source-root"] {
            var isDirectory: ObjCBool = false
            let url = URL(fileURLWithPath: root).standardizedFileURL.resolvingSymlinksInPath()
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw UsageError(message: "--source-root is not a directory")
            }
            sourceRoot = url.path
        }
        let importer = importerFactory(redactorFactory(sourceRoot))
        let receipt = try importer.makeReceipt(bundlePath: p.positional[0], label: p.options["--label"])
        try emit(try ReceiptCoding.encode(receipt), output: p.options["--output"], force: p.flags.contains("--force"))
        return CommandLineTool.exitOK
    }

    // MARK: - compare

    static func readReceipt(_ path: String) throws -> Receipt {
        let url = URL(fileURLWithPath: path)
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch {
            throw UsageError(message: "cannot read receipt \(URL(fileURLWithPath: path).lastPathComponent)")
        }
        if (attributes[.type] as? FileAttributeType) != .typeRegular {
            throw UsageError(message: "receipt \(url.lastPathComponent) is not a regular file")
        }
        if let size = attributes[.size] as? NSNumber, size.intValue > ReceiptCoding.maxReceiptBytes {
            throw ReceiptCodingError.tooLarge(limit: ReceiptCoding.maxReceiptBytes)
        }
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw UsageError(message: "cannot read receipt \(url.lastPathComponent)")
        }
        return try ReceiptCoding.decode(data)
    }

    func compare(_ args: [String]) throws -> Int32 {
        let p = try CommandLineTool.parse(args, valueOptions: ["--output"], flagOptions: ["--force", "--fail-on-regression"])
        guard p.positional.count == 2 else { throw UsageError(message: "compare needs two receipts: <base.json> <head.json>") }
        let base = try CommandLineTool.readReceipt(p.positional[0])
        let head = try CommandLineTool.readReceipt(p.positional[1])
        let comparison = Comparison(base: base, head: head)
        try emit(Data(comparison.markdown().utf8), output: p.options["--output"], force: p.flags.contains("--force"))
        if p.flags.contains("--fail-on-regression") && comparison.hasRegression { return CommandLineTool.exitRegression }
        return CommandLineTool.exitOK
    }

    // MARK: - output

    enum OutputError: Error, CustomStringConvertible {
        case exists(String)
        case writeFailed(String)

        var description: String {
            switch self {
            case .exists(let name): return "\(name) already exists; use --force to replace it"
            case .writeFailed(let name): return "could not write \(name)"
            }
        }
    }

    func emit(_ data: Data, output: String?, force: Bool) throws {
        guard let output else {
            stdout(data)
            return
        }
        let url = URL(fileURLWithPath: output)
        if FileManager.default.fileExists(atPath: url.path) && !force {
            throw OutputError.exists(url.lastPathComponent)
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw OutputError.writeFailed(url.lastPathComponent)
        }
    }
}
