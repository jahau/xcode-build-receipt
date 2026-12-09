import Foundation

/// A value that was either observed in the result bundle or is explicitly unavailable, with the
/// reason. Nothing is ever filled in by inference.
///
/// Encoded as `{"available": true, "value": ...}` or `{"available": false, "reason": "..."}`.
public enum Field<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    case available(Value)
    case unavailable(reason: String)

    private enum CodingKeys: String, CodingKey {
        case available, value, reason
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if try container.decode(Bool.self, forKey: .available) {
            self = .available(try container.decode(Value.self, forKey: .value))
        } else {
            self = .unavailable(reason: try container.decode(String.self, forKey: .reason))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .available(let value):
            try container.encode(true, forKey: .available)
            try container.encode(value, forKey: .value)
        case .unavailable(let reason):
            try container.encode(false, forKey: .available)
            try container.encode(reason, forKey: .reason)
        }
    }

    public var value: Value? {
        if case .available(let value) = self { return value }
        return nil
    }

    public var unavailableReason: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }
}

/// One build issue (warning, error or analyzer warning), redacted.
public struct Issue: Codable, Equatable, Hashable, Sendable {
    public var issueType: String
    public var message: String
    public var target: String?
    /// Source file relative to --source-root, or only the file name.
    public var file: String?
    /// 1-based line number.
    public var line: Int?

    public init(issueType: String, message: String, target: String? = nil, file: String? = nil, line: Int? = nil) {
        self.issueType = issueType
        self.message = message
        self.target = target
        self.file = file
        self.line = line
    }
}

/// Where the action ran. Device names and identifiers are deliberately not recorded.
public struct Destination: Codable, Equatable, Hashable, Sendable {
    public var platform: String?
    public var architecture: String?
    public var osVersion: String?
    public var modelName: String?

    public init(platform: String? = nil, architecture: String? = nil, osVersion: String? = nil, modelName: String? = nil) {
        self.platform = platform
        self.architecture = architecture
        self.osVersion = osVersion
        self.modelName = modelName
    }
}

public struct BuildSection: Codable, Equatable, Sendable {
    public var action: Field<String>
    public var status: Field<String>
    public var durationMilliseconds: Field<Int>
    public var warningCount: Field<Int>
    public var errorCount: Field<Int>
    public var analyzerWarningCount: Field<Int>
    public var warnings: Field<[Issue]>
    public var errors: Field<[Issue]>
    public var analyzerWarnings: Field<[Issue]>
    public var destination: Field<Destination>

    public static func allUnavailable(_ reason: String) -> BuildSection {
        BuildSection(
            action: .unavailable(reason: reason), status: .unavailable(reason: reason),
            durationMilliseconds: .unavailable(reason: reason), warningCount: .unavailable(reason: reason),
            errorCount: .unavailable(reason: reason), analyzerWarningCount: .unavailable(reason: reason),
            warnings: .unavailable(reason: reason), errors: .unavailable(reason: reason),
            analyzerWarnings: .unavailable(reason: reason), destination: .unavailable(reason: reason))
    }
}

public struct TestSection: Codable, Equatable, Sendable {
    public var result: Field<String>
    public var totalCount: Field<Int>
    public var passedCount: Field<Int>
    public var failedCount: Field<Int>
    public var skippedCount: Field<Int>
    public var expectedFailureCount: Field<Int>
    public var durationMilliseconds: Field<Int>
    /// Identifiers of test cases whose result is "Failed", sorted.
    public var failedTests: Field<[String]>
    public var devices: Field<[Destination]>

    public static func allUnavailable(_ reason: String) -> TestSection {
        TestSection(
            result: .unavailable(reason: reason), totalCount: .unavailable(reason: reason),
            passedCount: .unavailable(reason: reason), failedCount: .unavailable(reason: reason),
            skippedCount: .unavailable(reason: reason), expectedFailureCount: .unavailable(reason: reason),
            durationMilliseconds: .unavailable(reason: reason), failedTests: .unavailable(reason: reason),
            devices: .unavailable(reason: reason))
    }
}

public struct ToolInfo: Codable, Equatable, Sendable {
    public var name: String
    public var version: String
}

public struct SourceInfo: Codable, Equatable, Sendable {
    /// The bundle's file name only (for example "Build.xcresult"), never its location.
    public var bundleName: String
    public var xcresulttoolVersion: Field<String>
}

/// A versioned, privacy-conscious summary of one Xcode result bundle.
public struct Receipt: Codable, Equatable, Sendable {
    public static let schemaVersion = "1.0"

    public var schemaVersion: String
    public var tool: ToolInfo
    public var label: String?
    public var source: SourceInfo
    public var build: BuildSection
    public var tests: TestSection

    public init(label: String?, source: SourceInfo, build: BuildSection, tests: TestSection) {
        self.schemaVersion = Receipt.schemaVersion
        self.tool = ToolInfo(name: "xcode-build-receipt", version: Version.current)
        self.label = label
        self.source = source
        self.build = build
        self.tests = tests
    }
}

public enum Version {
    public static let current = "0.2.0"
}

public enum ReceiptCodingError: Error, CustomStringConvertible, Equatable {
    case tooLarge(limit: Int)
    case notJSON
    case unsupportedSchema(found: String?)
    case malformed(String)

    public var description: String {
        switch self {
        case .tooLarge(let limit): return "the receipt is larger than \(limit) bytes"
        case .notJSON: return "the receipt is not valid JSON"
        case .unsupportedSchema(let found):
            return "unsupported receipt schemaVersion \(found.map { "\"\($0)\"" } ?? "(missing)"); this version reads \"\(Receipt.schemaVersion)\""
        case .malformed(let detail): return "the receipt is malformed: \(detail)"
        }
    }
}

public enum ReceiptCoding {
    public static let maxReceiptBytes = 16 * 1024 * 1024

    /// Deterministic JSON: sorted keys, two-space indentation, trailing newline.
    public static func encode(_ receipt: Receipt) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let text = String(decoding: try encoder.encode(receipt), as: UTF8.self)
        return Data((normalizeEmptyContainers(text) + "\n").utf8)
    }

    /// Foundation versions differ in how they pretty-print empty arrays and objects ("[]" or "["
    /// and "]" on separate lines). Writing them as "[]" and "{}" keeps receipts byte-identical
    /// across Xcode and macOS versions. Strings cannot contain a raw line break, so this never
    /// changes string values.
    static func normalizeEmptyContainers(_ json: String) -> String {
        let pattern = try! NSRegularExpression(pattern: "([\\[{])\\n[ \\n]*([\\]}])")
        return pattern.stringByReplacingMatches(in: json, range: NSRange(json.startIndex..., in: json), withTemplate: "$1$2")
    }

    public static func decode(_ data: Data) throws -> Receipt {
        if data.count > maxReceiptBytes { throw ReceiptCodingError.tooLarge(limit: maxReceiptBytes) }
        guard let object = try? JSONSerialization.jsonObject(with: data), let dict = object as? [String: Any] else {
            throw ReceiptCodingError.notJSON
        }
        let version = dict["schemaVersion"] as? String
        guard version == Receipt.schemaVersion else { throw ReceiptCodingError.unsupportedSchema(found: version) }
        do {
            return try JSONDecoder().decode(Receipt.self, from: data)
        } catch let DecodingError.keyNotFound(key, context) {
            throw ReceiptCodingError.malformed("missing \(path(context.codingPath + [key]))")
        } catch let DecodingError.typeMismatch(_, context) {
            throw ReceiptCodingError.malformed("wrong type at \(path(context.codingPath))")
        } catch let DecodingError.valueNotFound(_, context) {
            throw ReceiptCodingError.malformed("missing value at \(path(context.codingPath))")
        } catch {
            throw ReceiptCodingError.malformed("could not be decoded")
        }
    }

    private static func path(_ keys: [CodingKey]) -> String {
        keys.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined().trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}
