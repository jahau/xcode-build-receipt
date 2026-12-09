import Foundation

/// One supported build setting: the only settings that are read from build settings files,
/// recorded in snapshots and compared. Everything else in `xcodebuild -showBuildSettings` output
/// (paths, user names, bundle identifiers, environment variables, ...) is ignored.
public struct BuildSettingDefinition: Sendable {
    public enum Category: Int, CaseIterable, Sendable {
        case deploymentTarget
        case swift
        case optimization
        case sdk
        case architecture
        case signing
        case xcode

        public var title: String {
            switch self {
            case .deploymentTarget: return "Deployment targets"
            case .swift: return "Swift"
            case .optimization: return "Optimization"
            case .sdk: return "SDK"
            case .architecture: return "Architectures"
            case .signing: return "Signing (redacted)"
            case .xcode: return "Xcode"
            }
        }
    }

    public enum Kind: Sendable {
        /// Compared as written (after redaction).
        case text
        /// A dotted version such as 17.0; a change is reported as raised or lowered.
        case version
        /// A space-separated list; order and duplicates are ignored.
        case list
        /// The value is never recorded. A non-empty value becomes the placeholder, so only
        /// whether the setting is set is compared.
        case presenceOnly(String)
    }

    public let name: String
    public let category: Category
    public let kind: Kind
    /// Why a change matters; plain text without Markdown.
    public let explanation: String

    init(_ name: String, _ category: Category, _ kind: Kind, _ explanation: String) {
        self.name = name
        self.category = category
        self.kind = kind
        self.explanation = explanation
    }

    /// The allowlist, in report order (grouped by category).
    public static let supported: [BuildSettingDefinition] = [
        .init("IPHONEOS_DEPLOYMENT_TARGET", .deploymentTarget, .version,
              "The oldest iOS version the target runs on. Raising it drops support for older devices; lowering it needs availability checks for newer APIs."),
        .init("MACOSX_DEPLOYMENT_TARGET", .deploymentTarget, .version,
              "The oldest macOS version the target runs on. Raising it drops support for older Macs; lowering it needs availability checks for newer APIs."),
        .init("TVOS_DEPLOYMENT_TARGET", .deploymentTarget, .version,
              "The oldest tvOS version the target runs on."),
        .init("WATCHOS_DEPLOYMENT_TARGET", .deploymentTarget, .version,
              "The oldest watchOS version the target runs on."),
        .init("XROS_DEPLOYMENT_TARGET", .deploymentTarget, .version,
              "The oldest visionOS version the target runs on."),

        .init("SWIFT_VERSION", .swift, .version,
              "The Swift language mode. A newer mode enables stricter checking (Swift 6 enforces data-race safety) and can turn warnings into errors."),
        .init("SWIFT_STRICT_CONCURRENCY", .swift, .text,
              "How strictly concurrency is checked in the Swift 5 language mode (minimal, targeted or complete)."),
        .init("SWIFT_DEFAULT_ACTOR_ISOLATION", .swift, .text,
              "The actor isolation of code without an explicit annotation (Xcode 26 and later). MainActor runs such code on the main actor."),
        .init("SWIFT_APPROACHABLE_CONCURRENCY", .swift, .text,
              "Enables the upcoming Swift features grouped as approachable concurrency (Xcode 26 and later), which change where async code runs."),
        .init("SWIFT_ACTIVE_COMPILATION_CONDITIONS", .swift, .list,
              "Conditions for #if checks, such as DEBUG. Changing them changes which code is compiled."),
        .init("SWIFT_COMPILATION_MODE", .swift, .text,
              "Incremental (singlefile) or whole-module compilation. Whole-module builds optimize across files but rebuild more after a change."),
        .init("SWIFT_TREAT_WARNINGS_AS_ERRORS", .swift, .text,
              "When YES, any Swift warning fails the build."),

        .init("SWIFT_OPTIMIZATION_LEVEL", .optimization, .text,
              "Swift optimization: -Onone for debugging, -O for speed, -Osize for size. Affects run-time performance, binary size, debugging and build time."),
        .init("GCC_OPTIMIZATION_LEVEL", .optimization, .text,
              "C, Objective-C and C++ optimization level (0, 1, 2, 3, s, fast or z)."),
        .init("ENABLE_TESTABILITY", .optimization, .text,
              "Exposes internal symbols to @testable imports, which prevents some optimizations. Usually YES for Debug only."),
        .init("DEBUG_INFORMATION_FORMAT", .optimization, .text,
              "dwarf or dwarf-with-dsym. Without a dSYM, crash reports from release builds cannot be symbolicated."),
        .init("LLVM_LTO", .optimization, .text,
              "Link-time optimization (NO, YES or YES_THIN). Can make code faster and smaller at the cost of link time."),
        .init("DEAD_CODE_STRIPPING", .optimization, .text,
              "Removes unreferenced code at link time, which reduces binary size."),

        .init("SDKROOT", .sdk, .text,
              "The base SDK. Absolute paths keep only the SDK's file name."),
        .init("SDK_NAME", .sdk, .text,
              "The SDK the target is built with, including its version. A newer SDK adds APIs and deprecations and can change default behavior of apps linked against it."),
        .init("SDK_VERSION", .sdk, .version,
              "The version of the SDK the target is built with."),
        .init("PLATFORM_NAME", .sdk, .text,
              "The platform being built for, such as iphoneos, iphonesimulator or macosx."),
        .init("SUPPORTED_PLATFORMS", .sdk, .list,
              "The platforms the target can be built for."),
        .init("TARGETED_DEVICE_FAMILY", .sdk, .text,
              "Device families: 1 iPhone, 2 iPad, 3 Apple TV, 4 Apple Watch, 6 Mac Catalyst, 7 Apple Vision."),

        .init("ARCHS", .architecture, .list,
              "The architectures built. Dropping one removes support for those devices or Macs (for example x86_64 for Intel Macs)."),
        .init("EXCLUDED_ARCHS", .architecture, .list,
              "Architectures removed from ARCHS for this SDK."),
        .init("ONLY_ACTIVE_ARCH", .architecture, .text,
              "YES builds only for the machine or device in use. Usually YES for Debug and NO for Release; YES in a release build can ship a binary that is missing architectures."),

        .init("CODE_SIGN_STYLE", .signing, .text,
              "Automatic or Manual code signing."),
        .init("CODE_SIGN_IDENTITY", .signing, .presenceOnly("<signing identity>"),
              "The signing identity. Its value is never recorded; only whether it is set is compared."),
        .init("DEVELOPMENT_TEAM", .signing, .presenceOnly("<team id>"),
              "The development team. Its value is never recorded; only whether it is set is compared."),
        .init("PROVISIONING_PROFILE_SPECIFIER", .signing, .presenceOnly("<provisioning profile>"),
              "The provisioning profile. Its value is never recorded; only whether it is set is compared."),

        .init("XCODE_VERSION_ACTUAL", .xcode, .text,
              "The version of the Xcode that resolved the settings (for example 1620 for Xcode 16.2). A different Xcode often explains SDK changes."),
        .init("XCODE_PRODUCT_BUILD_VERSION", .xcode, .text,
              "The build number of the Xcode that resolved the settings."),
    ]

    public static func named(_ name: String) -> BuildSettingDefinition? {
        supported.first { $0.name == name }
    }

    /// The value as recorded in a snapshot, or nil when the setting counts as not set (missing or
    /// empty).
    public func normalize(_ raw: String, redactor: Redactor) -> String? {
        switch kind {
        case .presenceOnly(let placeholder):
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : placeholder
        case .list:
            let items = Set(redactor.text(raw).split(separator: " ").map(String.init))
            return items.isEmpty ? nil : items.sorted().joined(separator: " ")
        case .text, .version:
            let value = redactor.text(raw)
            return value.isEmpty ? nil : value
        }
    }

    /// Compares dotted numeric versions ("17", "17.0", "17.0.1"). Returns nil when either value is
    /// not such a version.
    public static func compareVersions(_ a: String, _ b: String) -> Int? {
        func parts(_ s: String) -> [Int]? {
            let components = s.split(separator: ".", omittingEmptySubsequences: false)
            guard !components.isEmpty, components.count <= 4 else { return nil }
            var out: [Int] = []
            for c in components {
                guard !c.isEmpty, c.count <= 9, c.allSatisfy({ $0 >= "0" && $0 <= "9" }), let n = Int(c) else { return nil }
                out.append(n)
            }
            return out
        }
        guard var x = parts(a), var y = parts(b) else { return nil }
        while x.count < y.count { x.append(0) }
        while y.count < x.count { y.append(0) }
        for (p, q) in zip(x, y) where p != q { return p < q ? -1 : 1 }
        return 0
    }
}

/// The supported settings of one target in one build configuration.
public struct BuildSettingsEntry: Codable, Equatable, Sendable {
    public var target: String
    public var configuration: String
    /// Supported settings that are set, normalized and redacted. Settings that are missing or
    /// empty are left out.
    public var settings: [String: String]

    public init(target: String, configuration: String, settings: [String: String]) {
        self.target = target
        self.configuration = configuration
        self.settings = settings
    }

    var key: String { target + "\u{1F}" + configuration }
}

/// A redacted record of selected build settings per target and configuration, made from the
/// output of `xcodebuild -showBuildSettings -json`. Snapshots can be stored and compared later,
/// like receipts.
public struct BuildSettingsSnapshot: Codable, Equatable, Sendable {
    public static let formatName = "xcode-build-settings"
    public static let formatVersion = "1.0"

    public var format: String
    public var formatVersion: String
    public var tool: ToolInfo
    public var label: String?
    /// The settings that were looked for when the snapshot was made, sorted. Settings outside
    /// this list were not recorded and are not compared.
    public var settingNames: [String]
    /// Sorted by target, then configuration.
    public var entries: [BuildSettingsEntry]

    public init(label: String?, settingNames: [String], entries: [BuildSettingsEntry]) {
        self.format = BuildSettingsSnapshot.formatName
        self.formatVersion = BuildSettingsSnapshot.formatVersion
        self.tool = ToolInfo(name: "xcode-build-receipt", version: Version.current)
        self.label = label
        self.settingNames = Array(Set(settingNames)).sorted()
        self.entries = BuildSettingsSnapshot.sorted(entries)
    }

    static func sorted(_ entries: [BuildSettingsEntry]) -> [BuildSettingsEntry] {
        entries.sorted { ($0.target, $0.configuration) < ($1.target, $1.configuration) }
    }

    /// Combines snapshots, for example one per configuration. A target and configuration may
    /// appear in more than one input only with identical settings. Only settings recorded by
    /// every input are kept.
    public static func merged(_ snapshots: [BuildSettingsSnapshot], label: String?) throws -> BuildSettingsSnapshot {
        var names: Set<String>?
        var byKey: [String: BuildSettingsEntry] = [:]
        for snapshot in snapshots {
            names = names.map { $0.intersection(snapshot.settingNames) } ?? Set(snapshot.settingNames)
            for entry in snapshot.entries {
                if let existing = byKey[entry.key] {
                    guard existing == entry else {
                        throw BuildSettingsError.conflictingEntries(target: entry.target, configuration: entry.configuration)
                    }
                } else {
                    byKey[entry.key] = entry
                }
            }
        }
        let kept = names ?? []
        let entries = byKey.values.map { entry -> BuildSettingsEntry in
            var e = entry
            e.settings = e.settings.filter { kept.contains($0.key) }
            return e
        }
        guard !entries.isEmpty else { throw BuildSettingsError.noEntries }
        return BuildSettingsSnapshot(label: label, settingNames: Array(kept), entries: entries)
    }
}

public enum BuildSettingsError: Error, CustomStringConvertible, Equatable {
    case tooLarge(limit: Int)
    case notJSON
    case textOutput
    case receipt
    case unsupportedFormat(String)
    case unsupportedSnapshotVersion(found: String?)
    case malformedSnapshot(String)
    case noEntries
    case missingConfiguration(target: String)
    case configurationMismatch(target: String, found: String, given: String)
    case conflictingEntries(target: String, configuration: String)

    public var description: String {
        switch self {
        case .tooLarge(let limit):
            return "the build settings file is larger than \(limit) bytes"
        case .notJSON:
            return "unsupported build settings format: the file is not JSON; use the output of \"xcodebuild -showBuildSettings -json\" or a snapshot made with create-settings"
        case .textOutput:
            return "unsupported build settings format: this is the text output of \"xcodebuild -showBuildSettings\"; run it again with -json"
        case .receipt:
            return "unsupported build settings format: this is a build receipt; compare receipts with \"compare\""
        case .unsupportedFormat(let why):
            return "unsupported build settings format: \(why)"
        case .unsupportedSnapshotVersion(let found):
            return "unsupported build settings snapshot formatVersion \(found.map { "\"\($0)\"" } ?? "(missing)"); this version reads \"\(BuildSettingsSnapshot.formatVersion)\""
        case .malformedSnapshot(let detail):
            return "the build settings snapshot is malformed: \(detail)"
        case .noEntries:
            return "the build settings file lists no targets (xcodebuild prints an empty list for a Swift package scheme; use an Xcode project or workspace)"
        case .missingConfiguration(let target):
            return "target \(target) has no CONFIGURATION build setting; pass --configuration <name>"
        case .configurationMismatch(let target, let found, let given):
            return "--configuration \(given) does not match CONFIGURATION \(found) of target \(target)"
        case .conflictingEntries(let target, let configuration):
            return "target \(target) appears more than once for configuration \(configuration) with different settings; use one xcodebuild invocation per configuration"
        }
    }
}

public enum BuildSettingsCoding {
    public static let maxInputBytes = 64 * 1024 * 1024

    /// Deterministic JSON, written like receipts: sorted keys, two-space indentation, trailing
    /// newline.
    public static func encode(_ snapshot: BuildSettingsSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let text = String(decoding: try encoder.encode(snapshot), as: UTF8.self)
        return Data((ReceiptCoding.normalizeEmptyContainers(text) + "\n").utf8)
    }

    public static func decode(_ data: Data) throws -> BuildSettingsSnapshot {
        if data.count > maxInputBytes { throw BuildSettingsError.tooLarge(limit: maxInputBytes) }
        guard let object = try? JSONSerialization.jsonObject(with: data), let dict = object as? [String: Any] else {
            throw BuildSettingsError.notJSON
        }
        guard dict["format"] as? String == BuildSettingsSnapshot.formatName else {
            throw BuildSettingsError.unsupportedFormat("the JSON object is not a build settings snapshot")
        }
        let version = dict["formatVersion"] as? String
        guard version == BuildSettingsSnapshot.formatVersion else { throw BuildSettingsError.unsupportedSnapshotVersion(found: version) }
        var snapshot: BuildSettingsSnapshot
        do {
            snapshot = try JSONDecoder().decode(BuildSettingsSnapshot.self, from: data)
        } catch {
            throw BuildSettingsError.malformedSnapshot("it does not have the expected fields and types")
        }
        var seen = Set<String>()
        for entry in snapshot.entries {
            guard !entry.target.isEmpty, !entry.configuration.isEmpty else {
                throw BuildSettingsError.malformedSnapshot("an entry has an empty target or configuration")
            }
            guard seen.insert(entry.key).inserted else {
                throw BuildSettingsError.malformedSnapshot("two entries have the same target and configuration")
            }
        }
        guard !snapshot.entries.isEmpty else { throw BuildSettingsError.noEntries }
        snapshot.entries = BuildSettingsSnapshot.sorted(snapshot.entries)
        snapshot.settingNames = Array(Set(snapshot.settingNames)).sorted()
        return snapshot
    }
}

/// Reads explicitly supplied build settings files: the JSON printed by
/// `xcodebuild -showBuildSettings -json`, or a snapshot written by `create-settings`.
///
/// Nothing is run: the tool never invokes xcodebuild, builds, or changes projects or signing.
/// Only the supported settings are read, and every value is normalized and redacted.
public struct BuildSettingsReader: Sendable {
    public let redactor: Redactor

    public init(redactor: Redactor) {
        self.redactor = redactor
    }

    /// - Parameter configuration: used for entries without a `CONFIGURATION` build setting. When
    ///   an entry has one, it must match.
    public func snapshot(from data: Data, configuration: String?, label: String?) throws -> BuildSettingsSnapshot {
        if data.count > BuildSettingsCoding.maxInputBytes { throw BuildSettingsError.tooLarge(limit: BuildSettingsCoding.maxInputBytes) }
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            let start = String(decoding: data.prefix(64 * 1024), as: UTF8.self)
            if start.contains("Build settings for action") { throw BuildSettingsError.textOutput }
            throw BuildSettingsError.notJSON
        }
        if let array = object as? [Any] {
            return try fromXcodebuild(array, configuration: configuration, label: label)
        }
        if let dict = object as? [String: Any] {
            if dict["format"] as? String == BuildSettingsSnapshot.formatName {
                var snapshot = try BuildSettingsCoding.decode(data)
                if let label { snapshot.label = redactor.text(label) }
                return snapshot
            }
            if dict["schemaVersion"] != nil && dict["build"] != nil { throw BuildSettingsError.receipt }
            throw BuildSettingsError.unsupportedFormat(
                "a JSON object that is neither the output of \"xcodebuild -showBuildSettings -json\" (an array of targets) nor a build settings snapshot")
        }
        throw BuildSettingsError.unsupportedFormat("expected a JSON array of targets from \"xcodebuild -showBuildSettings -json\"")
    }

    func fromXcodebuild(_ array: [Any], configuration: String?, label: String?) throws -> BuildSettingsSnapshot {
        guard !array.isEmpty else { throw BuildSettingsError.noEntries }
        var byKey: [String: BuildSettingsEntry] = [:]
        for (index, element) in array.enumerated() {
            let item = "item \(index + 1)"
            guard let object = element as? [String: Any] else {
                throw BuildSettingsError.unsupportedFormat("\(item) of the array is not an object")
            }
            guard let rawTarget = ResultParser.string(object["target"]) else {
                throw BuildSettingsError.unsupportedFormat("\(item) has no \"target\" name")
            }
            guard let buildSettings = object["buildSettings"] as? [String: Any] else {
                throw BuildSettingsError.unsupportedFormat("\(item) has no \"buildSettings\" object")
            }
            let target = redactor.text(rawTarget)

            let resolvedConfiguration: String
            if let raw = buildSettings["CONFIGURATION"] {
                guard let found = ResultParser.string(raw) else {
                    throw BuildSettingsError.unsupportedFormat("the CONFIGURATION build setting of target \(target) is not a non-empty string")
                }
                if let given = configuration, given != found {
                    throw BuildSettingsError.configurationMismatch(target: target, found: redactor.text(found), given: redactor.text(given))
                }
                resolvedConfiguration = redactor.text(found)
            } else if let given = configuration {
                resolvedConfiguration = redactor.text(given)
            } else {
                throw BuildSettingsError.missingConfiguration(target: target)
            }

            var settings: [String: String] = [:]
            for definition in BuildSettingDefinition.supported {
                guard let raw = buildSettings[definition.name] else { continue }
                guard let value = raw as? String else {
                    throw BuildSettingsError.unsupportedFormat("the \(definition.name) build setting of target \(target) is not a string")
                }
                if let normalized = definition.normalize(value, redactor: redactor) {
                    settings[definition.name] = normalized
                }
            }

            let entry = BuildSettingsEntry(target: target, configuration: resolvedConfiguration, settings: settings)
            if let existing = byKey[entry.key] {
                guard existing == entry else {
                    throw BuildSettingsError.conflictingEntries(target: target, configuration: resolvedConfiguration)
                }
            } else {
                byKey[entry.key] = entry
            }
        }
        return BuildSettingsSnapshot(
            label: label.map(redactor.text),
            settingNames: BuildSettingDefinition.supported.map(\.name),
            entries: Array(byKey.values))
    }
}
