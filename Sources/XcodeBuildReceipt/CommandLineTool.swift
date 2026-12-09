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
      xcode-build-receipt create-settings <settings.json>... [--configuration <name>] [--label <text>]
                                          [--source-root <dir>] [--output <snapshot.json>] [--force]
      xcode-build-receipt compare-settings <base.json> <head.json> [--configuration <name>]
                                           [--source-root <dir>] [--output <report.md>] [--force]
                                           [--fail-on-drift]
      xcode-build-receipt --help | --version

    create    Reads one explicitly selected .xcresult bundle with `xcrun xcresulttool` (Xcode 16
              or later) and prints a JSON receipt. Paths, user and host names, signing identities,
              team IDs, e-mail addresses, UUIDs and credentials are redacted. Paths inside
              --source-root are kept relative to it; other paths keep only the file name.
    compare   Prints a Markdown report comparing two receipts. With --fail-on-regression, exits
              with 1 when the head adds errors, warnings or failing tests, or stops succeeding.
    create-settings
              Reads files you saved from `xcodebuild -showBuildSettings -json` (or snapshots) and
              prints a redacted JSON snapshot of the supported settings per target and
              configuration. Several files, for example one per configuration, are combined.
              Nothing is built and xcodebuild is never run.
    compare-settings
              Prints a Markdown drift report comparing the supported build settings of two files
              (xcodebuild JSON or snapshots) by target and configuration. With --fail-on-drift,
              exits with 1 when a supported setting changed or a target configuration was added
              or removed. --configuration names the configuration of entries without a
              CONFIGURATION setting.

    Exit codes: 0 success; 1 regression or drift found (--fail-on-regression, --fail-on-drift);
    2 usage or input error.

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

    /// A build settings file that could not be used; `file` is its redacted file name.
    struct SettingsFileError: Error {
        var file: String
        var error: BuildSettingsError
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
            case "create-settings": return try createSettings(rest)
            case "compare-settings": return try compareSettings(rest)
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
        } catch let error as BuildSettingsError {
            stderr("xcode-build-receipt: \(error.description)\n")
        } catch let error as SettingsFileError {
            stderr("xcode-build-receipt: \(error.file): \(error.error.description)\n")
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
        try CommandLineTool.checkLength(p, "--label")
        let importer = importerFactory(redactorFactory(try CommandLineTool.sourceRoot(p)))
        let receipt = try importer.makeReceipt(bundlePath: p.positional[0], label: p.options["--label"])
        try emit(try ReceiptCoding.encode(receipt), output: p.options["--output"], force: p.flags.contains("--force"))
        return CommandLineTool.exitOK
    }

    static func checkLength(_ p: Parsed, _ option: String) throws {
        if let value = p.options[option], value.isEmpty || value.count > 200 {
            throw UsageError(message: "\(option) must be 1 to 200 characters")
        }
    }

    /// The absolute, standardized --source-root, which must be a directory.
    static func sourceRoot(_ p: Parsed) throws -> String? {
        guard let root = p.options["--source-root"] else { return nil }
        var isDirectory: ObjCBool = false
        let url = URL(fileURLWithPath: root).standardizedFileURL.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw UsageError(message: "--source-root is not a directory")
        }
        return url.path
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

    // MARK: - build settings

    /// Reads one build settings file. Errors name the file, never its location.
    static func readSettings(_ path: String, reader: BuildSettingsReader, configuration: String?, label: String?) throws -> BuildSettingsSnapshot {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch {
            throw UsageError(message: "cannot read build settings file \(name)")
        }
        if (attributes[.type] as? FileAttributeType) != .typeRegular {
            throw UsageError(message: "build settings file \(name) is not a regular file")
        }
        if let size = attributes[.size] as? NSNumber, size.intValue > BuildSettingsCoding.maxInputBytes {
            throw BuildSettingsError.tooLarge(limit: BuildSettingsCoding.maxInputBytes)
        }
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw UsageError(message: "cannot read build settings file \(name)")
        }
        do {
            return try reader.snapshot(from: data, configuration: configuration, label: label)
        } catch let error as BuildSettingsError {
            throw SettingsFileError(file: reader.redactor.text(name), error: error)
        }
    }

    func createSettings(_ args: [String]) throws -> Int32 {
        let p = try CommandLineTool.parse(args, valueOptions: ["--configuration", "--label", "--source-root", "--output"], flagOptions: ["--force"])
        guard !p.positional.isEmpty else { throw UsageError(message: "create-settings needs at least one build settings file") }
        try CommandLineTool.checkLength(p, "--label")
        try CommandLineTool.checkLength(p, "--configuration")
        let reader = BuildSettingsReader(redactor: redactorFactory(try CommandLineTool.sourceRoot(p)))
        var snapshots: [BuildSettingsSnapshot] = []
        for path in p.positional {
            snapshots.append(try CommandLineTool.readSettings(path, reader: reader, configuration: p.options["--configuration"], label: nil))
        }
        let snapshot = try BuildSettingsSnapshot.merged(snapshots, label: p.options["--label"].map(reader.redactor.text))
        try emit(try BuildSettingsCoding.encode(snapshot), output: p.options["--output"], force: p.flags.contains("--force"))
        return CommandLineTool.exitOK
    }

    func compareSettings(_ args: [String]) throws -> Int32 {
        let p = try CommandLineTool.parse(args, valueOptions: ["--configuration", "--source-root", "--output"], flagOptions: ["--force", "--fail-on-drift"])
        guard p.positional.count == 2 else { throw UsageError(message: "compare-settings needs two build settings files: <base.json> <head.json>") }
        try CommandLineTool.checkLength(p, "--configuration")
        let reader = BuildSettingsReader(redactor: redactorFactory(try CommandLineTool.sourceRoot(p)))
        let configuration = p.options["--configuration"]
        let base = try CommandLineTool.readSettings(p.positional[0], reader: reader, configuration: configuration, label: nil)
        let head = try CommandLineTool.readSettings(p.positional[1], reader: reader, configuration: configuration, label: nil)
        let comparison = BuildSettingsComparison(base: base, head: head)
        try emit(Data(comparison.markdown().utf8), output: p.options["--output"], force: p.flags.contains("--force"))
        if p.flags.contains("--fail-on-drift") && comparison.hasDrift { return CommandLineTool.exitRegression }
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
