import XCTest
@testable import XcodeBuildReceipt

final class BuildSettingsTests: XCTestCase {
    let reader = BuildSettingsReader(redactor: testRedactor)

    func snapshot(_ fixture: String, configuration: String? = nil, label: String? = nil) throws -> BuildSettingsSnapshot {
        try reader.snapshot(from: try Fixtures.data(fixture), configuration: configuration, label: label)
    }

    func entry(_ s: BuildSettingsSnapshot, _ target: String, _ configuration: String) -> BuildSettingsEntry? {
        s.entries.first { $0.target == target && $0.configuration == configuration }
    }

    func error(_ body: () throws -> Void) -> BuildSettingsError? {
        do {
            try body()
            return nil
        } catch let e as BuildSettingsError {
            return e
        } catch {
            XCTFail("unexpected error \(error)")
            return nil
        }
    }

    // MARK: - Reading

    func testReadsXcodebuildJSONForMultipleTargetsAndConfigurations() throws {
        let s = try snapshot("settings-base.json", label: "main")
        XCTAssertEqual(s.format, "xcode-build-settings")
        XCTAssertEqual(s.formatVersion, "1.0")
        XCTAssertEqual(s.label, "main")
        XCTAssertEqual(s.settingNames, BuildSettingDefinition.supported.map(\.name).sorted())
        XCTAssertEqual(s.entries.map { "\($0.target)/\($0.configuration)" }, [
            "SampleApp/Debug", "SampleApp/Release", "SampleAppTests/Debug", "SampleAppTests/Release", "SampleKit/Debug", "SampleKit/Release",
        ])
        let app = try XCTUnwrap(entry(s, "SampleApp", "Release"))
        XCTAssertEqual(app.settings["IPHONEOS_DEPLOYMENT_TARGET"], "17.0")
        XCTAssertEqual(app.settings["SWIFT_VERSION"], "5.0")
        XCTAssertEqual(app.settings["SWIFT_OPTIMIZATION_LEVEL"], "-O")
        XCTAssertEqual(app.settings["SDK_NAME"], "iphoneos18.2")
        XCTAssertEqual(app.settings["ARCHS"], "arm64")
        XCTAssertEqual(app.settings["SUPPORTED_PLATFORMS"], "iphoneos iphonesimulator")
        XCTAssertNil(app.settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"], "an empty value counts as not set")
        XCTAssertNil(app.settings["EXCLUDED_ARCHS"])
        XCTAssertNil(app.settings["PROVISIONING_PROFILE_SPECIFIER"])
        let tests = try XCTUnwrap(entry(s, "SampleAppTests", "Debug"))
        XCTAssertNil(tests.settings["SWIFT_OPTIMIZATION_LEVEL"], "a missing setting is not set")
        XCTAssertNil(tests.settings["CODE_SIGN_IDENTITY"])
        XCTAssertEqual(entry(s, "SampleKit", "Debug")?.settings["SWIFT_STRICT_CONCURRENCY"], "targeted")
    }

    func testOnlySupportedSettingsAreRecordedAndSensitiveValuesAreRedacted() throws {
        let s = try snapshot("settings-base.json")
        let app = try XCTUnwrap(entry(s, "SampleApp", "Debug"))
        XCTAssertTrue(Set(app.settings.keys).isSubset(of: Set(BuildSettingDefinition.supported.map(\.name))))
        XCTAssertNil(app.settings["PRODUCT_BUNDLE_IDENTIFIER"])
        XCTAssertNil(app.settings["HOME"])
        XCTAssertEqual(app.settings["SDKROOT"], "<path>/iPhoneOS18.2.sdk")
        XCTAssertEqual(app.settings["CODE_SIGN_IDENTITY"], "<signing identity>")
        XCTAssertEqual(app.settings["DEVELOPMENT_TEAM"], "<team id>")
        let json = string(try BuildSettingsCoding.encode(s))
        for secret in ["/Users", "alice", "Alice", "AB12CD34EF", "Apple Development", "com.alice", "DerivedData", "Xcode_16.2.app", "/Applications"] {
            XCTAssertFalse(json.contains(secret), "snapshot contains \(secret)")
        }
    }

    func testTargetNamesAndValuesFromOtherMachinesAreRedacted() throws {
        let input = #"[{"action":"build","target":"alice-macbook Tools","buildSettings":{"CONFIGURATION":"Debug","SDKROOT":"/Users/bob/SDKs/Custom.sdk","SWIFT_ACTIVE_COMPILATION_CONDITIONS":"DEBUG token=abc123 FEATURE_X"}}]"#
        let s = try reader.snapshot(from: Data(input.utf8), configuration: nil, label: nil)
        XCTAssertEqual(s.entries.first?.target, "<host> Tools")
        XCTAssertEqual(s.entries.first?.settings["SDKROOT"], "<path>/Custom.sdk")
        XCTAssertEqual(s.entries.first?.settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"], "DEBUG FEATURE_X token=<redacted>")
    }

    func testMissingConfigurationNeedsTheOption() throws {
        XCTAssertEqual(error { _ = try snapshot("settings-no-configuration.json") }, .missingConfiguration(target: "SampleApp"))
        let s = try snapshot("settings-no-configuration.json", configuration: "Debug")
        XCTAssertEqual(s.entries.map(\.configuration), ["Debug", "Debug"])
        let app = try XCTUnwrap(entry(s, "SampleApp", "Debug"))
        XCTAssertEqual(app.settings["ARCHS"], "arm64", "list values are trimmed and de-duplicated")
        XCTAssertEqual(app.settings["SDKROOT"], "iphoneos")
        XCTAssertNil(app.settings["CODE_SIGN_IDENTITY"], "a blank identity is not set")
        let kit = try XCTUnwrap(entry(s, "SampleKit", "Debug"))
        XCTAssertNil(kit.settings["SWIFT_VERSION"])
        XCTAssertNil(kit.settings["IPHONEOS_DEPLOYMENT_TARGET"])
    }

    func testConfigurationOptionMustMatchTheFile() {
        XCTAssertEqual(error { _ = try snapshot("settings-base.json", configuration: "Debug") },
                       .configurationMismatch(target: "SampleApp", found: "Release", given: "Debug"))
    }

    func testUnsupportedInputFormats() throws {
        XCTAssertEqual(error { _ = try snapshot("settings-text-output.txt") }, .textOutput)
        XCTAssertEqual(error { _ = try snapshot("not-json.txt") }, .notJSON)
        XCTAssertEqual(error { _ = try snapshot("settings-snapshot-future.json") }, .unsupportedSnapshotVersion(found: "2.0"))
        guard case .unsupportedFormat(let why)? = error({ _ = try snapshot("settings-list-output.json") }) else { return XCTFail("list output") }
        XCTAssertTrue(why.contains("neither"), why)
        guard case .unsupportedFormat(let types)? = error({ _ = try snapshot("settings-wrong-types.json") }) else { return XCTFail("wrong types") }
        XCTAssertEqual(types, "the ARCHS build setting of target SampleApp is not a string")
        XCTAssertEqual(error { _ = try snapshot("array.json") }, .unsupportedFormat("item 1 of the array is not an object"))

        let receipt = try Data(contentsOf: Fixtures.repositoryRoot.appendingPathComponent("examples/synthetic-build/base.receipt.json"))
        XCTAssertEqual(error { _ = try reader.snapshot(from: receipt, configuration: nil, label: nil) }, .receipt)

        let cases: [(String, BuildSettingsError)] = [
            ("[]", .noEntries),
            (#"[{"target":"A"}]"#, .unsupportedFormat("item 1 has no \"buildSettings\" object")),
            (#"[{"buildSettings":{}}]"#, .unsupportedFormat("item 1 has no \"target\" name")),
            (#"[{"target":"","buildSettings":{}}]"#, .unsupportedFormat("item 1 has no \"target\" name")),
            (#"[{"target":"A","buildSettings":[]}]"#, .unsupportedFormat("item 1 has no \"buildSettings\" object")),
            (#"[{"target":"A","buildSettings":{"CONFIGURATION":7}}]"#, .unsupportedFormat("the CONFIGURATION build setting of target A is not a non-empty string")),
            (#"{"format":"xcode-build-settings"}"#, .unsupportedSnapshotVersion(found: nil)),
            (#"{"format":"xcode-build-settings","formatVersion":"1.0","entries":"x"}"#, .malformedSnapshot("it does not have the expected fields and types")),
        ]
        for (input, expected) in cases {
            XCTAssertEqual(error { _ = try reader.snapshot(from: Data(input.utf8), configuration: nil, label: nil) }, expected, input)
        }
        for scalar in [#""settings""#, "42", "null"] {
            XCTAssertNotNil(error { _ = try reader.snapshot(from: Data(scalar.utf8), configuration: nil, label: nil) }, scalar)
        }
    }

    func testDuplicateTargetConfigurations() throws {
        XCTAssertEqual(error { _ = try snapshot("settings-conflict.json") }, .conflictingEntries(target: "SampleApp", configuration: "Debug"))
        let same = #"[{"target":"A","buildSettings":{"CONFIGURATION":"Debug","SWIFT_VERSION":"6.0"}},{"action":"test","target":"A","buildSettings":{"CONFIGURATION":"Debug","SWIFT_VERSION":"6.0"}}]"#
        XCTAssertEqual(try reader.snapshot(from: Data(same.utf8), configuration: nil, label: nil).entries.count, 1)
    }

    func testSnapshotsRoundTripAndMerge() throws {
        let base = try snapshot("settings-base.json", label: "main")
        let encoded = try BuildSettingsCoding.encode(base)
        XCTAssertEqual(try BuildSettingsCoding.decode(encoded), base)
        XCTAssertEqual(try reader.snapshot(from: encoded, configuration: nil, label: nil), base, "a snapshot is read as a snapshot")
        XCTAssertEqual(try BuildSettingsCoding.encode(try BuildSettingsCoding.decode(encoded)), encoded)

        let debug = BuildSettingsSnapshot(label: nil, settingNames: base.settingNames, entries: base.entries.filter { $0.configuration == "Debug" })
        let release = BuildSettingsSnapshot(label: nil, settingNames: base.settingNames, entries: base.entries.filter { $0.configuration == "Release" })
        XCTAssertEqual(try BuildSettingsSnapshot.merged([release, debug], label: "main"), base)
        XCTAssertEqual(try BuildSettingsSnapshot.merged([base, debug], label: "main"), base, "identical repeats are allowed")
        var changed = debug
        changed.entries[0].settings["SWIFT_VERSION"] = "6.0"
        XCTAssertThrowsError(try BuildSettingsSnapshot.merged([base, changed], label: nil))

        // Settings that one input did not record are dropped.
        let older = BuildSettingsSnapshot(label: nil, settingNames: base.settingNames.filter { $0 != "SWIFT_VERSION" }, entries: [])
        let merged = try BuildSettingsSnapshot.merged([base, older], label: nil)
        XCTAssertFalse(merged.settingNames.contains("SWIFT_VERSION"))
        XCTAssertTrue(merged.entries.allSatisfy { $0.settings["SWIFT_VERSION"] == nil })
    }

    func testVersionComparison() {
        XCTAssertEqual(BuildSettingDefinition.compareVersions("17.0", "18.0"), -1)
        XCTAssertEqual(BuildSettingDefinition.compareVersions("17.10", "17.9"), 1)
        XCTAssertEqual(BuildSettingDefinition.compareVersions("6", "6.0"), 0)
        XCTAssertEqual(BuildSettingDefinition.compareVersions("16.0.1", "16.0"), 1)
        XCTAssertNil(BuildSettingDefinition.compareVersions("5.0", "latest"))
        XCTAssertNil(BuildSettingDefinition.compareVersions("5..0", "5.0"))
        XCTAssertNil(BuildSettingDefinition.compareVersions("", "5.0"))
    }

    func testAllowlistIsUniqueAndExcludesUnredactableSettings() {
        let names = BuildSettingDefinition.supported.map(\.name)
        XCTAssertEqual(names.count, Set(names).count)
        for excluded in ["PRODUCT_BUNDLE_IDENTIFIER", "HOME", "USER", "PROJECT_DIR", "SRCROOT", "BUILD_DIR", "OTHER_SWIFT_FLAGS", "GCC_PREPROCESSOR_DEFINITIONS", "INFOPLIST_FILE"] {
            XCTAssertFalse(names.contains(excluded), excluded)
        }
        for definition in BuildSettingDefinition.supported where definition.category == .signing && definition.name != "CODE_SIGN_STYLE" {
            guard case .presenceOnly = definition.kind else { return XCTFail("\(definition.name) must be presence-only") }
        }
    }

    // MARK: - Comparison

    func comparison() throws -> BuildSettingsComparison {
        BuildSettingsComparison(base: try snapshot("settings-base.json", label: "main"), head: try snapshot("settings-head.json", label: "pr-7"))
    }

    func testTargetLevelDiffs() throws {
        let c = try comparison()
        XCTAssertTrue(c.hasDrift)
        XCTAssertEqual(c.notCompared, [])
        let status = c.targets.map { "\($0.target)/\($0.configuration):\($0.inBase ? "B" : "")\($0.inHead ? "H" : ""):\($0.changes.count)" }
        XCTAssertEqual(status, [
            "SampleApp/Debug:BH:1", "SampleApp/Release:BH:4", "SampleAppTests/Debug:BH:0", "SampleAppTests/Release:B:0",
            "SampleKit/Debug:BH:2", "SampleKit/Release:BH:3", "SampleWidget/Debug:H:0", "SampleWidget/Release:H:0",
        ])
        typealias Change = BuildSettingsComparison.SettingChange
        XCTAssertEqual(c.targets[1].changes, [
            Change(setting: "IPHONEOS_DEPLOYMENT_TARGET", base: "17.0", head: "18.0", kind: .raised),
            Change(setting: "SWIFT_OPTIMIZATION_LEVEL", base: "-O", head: "-Osize", kind: .changed),
            Change(setting: "ARCHS", base: "arm64", head: "arm64 arm64e", kind: .changed),
            Change(setting: "ONLY_ACTIVE_ARCH", base: "NO", head: "YES", kind: .changed),
        ], "a different signing identity and team are not reported: their values are not recorded")
        XCTAssertEqual(c.targets[5].changes, [
            Change(setting: "SWIFT_VERSION", base: "5.0", head: "6.0", kind: .raised),
            Change(setting: "SWIFT_STRICT_CONCURRENCY", base: "targeted", head: nil, kind: .removed),
            Change(setting: "DEVELOPMENT_TEAM", base: "<team id>", head: nil, kind: .removed),
        ])
        let reverse = BuildSettingsComparison(base: c.head, head: c.base)
        XCTAssertEqual(reverse.targets[1].changes.first, Change(setting: "IPHONEOS_DEPLOYMENT_TARGET", base: "18.0", head: "17.0", kind: .lowered))
        XCTAssertEqual(reverse.targets[5].changes.last, Change(setting: "DEVELOPMENT_TEAM", base: nil, head: "<team id>", kind: .added))
    }

    func testReportIsDeterministicAndExplainsChanges() throws {
        let report = try comparison().markdown()
        XCTAssertEqual(report, try comparison().markdown())
        // Input order does not matter: the head fixture lists its targets in reverse.
        let head = try snapshot("settings-head.json", label: "pr-7")
        let shuffled = BuildSettingsSnapshot(label: "pr-7", settingNames: head.settingNames.reversed(), entries: head.entries.reversed())
        XCTAssertEqual(BuildSettingsComparison(base: try snapshot("settings-base.json", label: "main"), head: shuffled).markdown(), report)

        let lines = report.components(separatedBy: "\n")
        for expected in [
            "# Build settings drift",
            "Base: **main**, head: **pr\\-7**",
            "10 setting changes in 4 of 5 target configurations present in both; 1 only in base, 2 only in head. 33 supported settings compared.",
            "| Deployment targets | 2 | `IPHONEOS_DEPLOYMENT_TARGET` |",
            "| Swift | 4 | `SWIFT_VERSION`, `SWIFT_STRICT_CONCURRENCY` |",
            "| Optimization | 1 | `SWIFT_OPTIMIZATION_LEVEL` |",
            "| SDK | 0 | none |",
            "| Architectures | 2 | `ARCHS`, `ONLY_ACTIVE_ARCH` |",
            "| Signing (redacted) | 1 | `DEVELOPMENT_TEAM` |",
            "- raised from 17\\.0 to 18\\.0 in SampleApp (Debug), SampleApp (Release)",
            "- raised from 5\\.0 to 6\\.0 in SampleKit (Debug), SampleKit (Release)",
            "- removed (was targeted) in SampleKit (Debug), SampleKit (Release)",
            "- changed from \\-O to \\-Osize in SampleApp (Release)",
            "- removed (was &lt;team id&gt;) in SampleKit (Release)",
            "| SampleAppTests | Release | only in base |",
            "| SampleWidget | Debug | only in head |",
            "| SampleApp | Release | 4 changes |",
            "| SampleAppTests | Debug | same |",
            "### SampleApp (Release)",
            "| `ARCHS` | arm64 | arm64 arm64e | changed |",
            "| `SWIFT_STRICT_CONCURRENCY` | targeted | not set | removed |",
        ] {
            XCTAssertTrue(lines.contains(expected), "missing line: \(expected)\n\(report)")
        }
        let explanation = try XCTUnwrap(BuildSettingDefinition.named("SWIFT_VERSION")?.explanation)
        XCTAssertTrue(lines.contains("`SWIFT_VERSION`: \(explanation)"))
        XCTAssertFalse(report.contains("### SDK"), "categories without changes have no highlights")
        XCTAssertFalse(report.contains("### SampleAppTests"), "unchanged target configurations have no table")
        XCTAssertTrue(report.hasSuffix("compared only as set or not set.\n"))
    }

    func testNoDrift() throws {
        let base = try snapshot("settings-base.json")
        let c = BuildSettingsComparison(base: base, head: base)
        XCTAssertFalse(c.hasDrift)
        let report = c.markdown()
        XCTAssertTrue(report.contains("No drift: 33 supported settings compared in 6 target configurations, and none changed."), report)
        XCTAssertFalse(report.contains("## Highlights"))
        XCTAssertFalse(report.contains("## Changes by target"))
    }

    func testSettingsOneSnapshotDidNotRecordAreNotCompared() throws {
        let base = try snapshot("settings-base.json")
        var older = try snapshot("settings-head.json")
        older.settingNames.removeAll { $0 == "SWIFT_VERSION" || $0 == "ARCHS" }
        let c = BuildSettingsComparison(base: base, head: older)
        XCTAssertEqual(c.notCompared, ["ARCHS", "SWIFT_VERSION"])
        XCTAssertFalse(c.targets.flatMap(\.changes).contains { $0.setting == "SWIFT_VERSION" || $0.setting == "ARCHS" })
        XCTAssertTrue(c.markdown().contains("- Not compared because a snapshot did not record them: `ARCHS`, `SWIFT_VERSION`."))
    }

    func testReportEscapesNamesAndValues() {
        let names = BuildSettingDefinition.supported.map(\.name)
        let base = BuildSettingsSnapshot(label: "<b>main</b>", settingNames: names, entries: [
            BuildSettingsEntry(target: "App|[x](http://evil)", configuration: "Debug", settings: ["SWIFT_VERSION": "5.0", "SDKROOT": "a|b"]),
        ])
        let head = BuildSettingsSnapshot(label: nil, settingNames: names, entries: [
            BuildSettingsEntry(target: "App|[x](http://evil)", configuration: "Debug", settings: ["SWIFT_VERSION": "<img src=x>", "SDKROOT": "c*d"]),
        ])
        let report = BuildSettingsComparison(base: base, head: head).markdown()
        XCTAssertFalse(report.contains("<b>"))
        XCTAssertFalse(report.contains("<img"))
        XCTAssertFalse(report.contains("[x]("))
        XCTAssertTrue(report.contains("| App\\|\\[x\\]\\(http://evil\\) | Debug | 2 changes |"), report)
        XCTAssertTrue(report.contains("- changed from 5\\.0 to &lt;img src=x&gt; in App\\|\\[x\\]\\(http://evil\\) (Debug)"), report)
    }
}
