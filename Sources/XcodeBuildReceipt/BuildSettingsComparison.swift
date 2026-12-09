import Foundation

/// Compares the supported build settings of two snapshots by target and configuration and renders
/// a deterministic Markdown drift report that explains each change.
public struct BuildSettingsComparison: Sendable {
    public let base: BuildSettingsSnapshot
    public let head: BuildSettingsSnapshot
    /// Supported settings recorded by both snapshots, in report order.
    public let compared: [BuildSettingDefinition]
    /// Supported settings that at least one snapshot did not record, sorted.
    public let notCompared: [String]
    /// Every target and configuration in either snapshot, sorted by target, then configuration.
    public let targets: [TargetComparison]

    public enum ChangeKind: String, Sendable {
        case added
        case removed
        case raised
        case lowered
        case changed
    }

    public struct SettingChange: Equatable, Sendable {
        public var setting: String
        public var base: String?
        public var head: String?
        public var kind: ChangeKind
    }

    public struct TargetComparison: Equatable, Sendable {
        public var target: String
        public var configuration: String
        public var inBase: Bool
        public var inHead: Bool
        /// Changes in report order; empty unless the target configuration is in both snapshots.
        public var changes: [SettingChange]
    }

    public init(base: BuildSettingsSnapshot, head: BuildSettingsSnapshot) {
        self.base = base
        self.head = head
        let names = Set(base.settingNames).intersection(head.settingNames)
        let compared = BuildSettingDefinition.supported.filter { names.contains($0.name) }
        self.compared = compared
        self.notCompared = BuildSettingDefinition.supported.map(\.name).filter { !names.contains($0) }.sorted()

        var baseByKey: [String: BuildSettingsEntry] = [:]
        for entry in base.entries { baseByKey[entry.key] = entry }
        var headByKey: [String: BuildSettingsEntry] = [:]
        for entry in head.entries { headByKey[entry.key] = entry }
        var all: [String: (target: String, configuration: String)] = [:]
        for entry in base.entries + head.entries { all[entry.key] = (target: entry.target, configuration: entry.configuration) }
        let keys = all.keys.sorted { (all[$0]!.target, all[$0]!.configuration) < (all[$1]!.target, all[$1]!.configuration) }

        targets = keys.map { key in
            let old = baseByKey[key]
            let new = headByKey[key]
            var changes: [SettingChange] = []
            if let old, let new {
                for definition in compared {
                    let o = old.settings[definition.name]
                    let n = new.settings[definition.name]
                    if let kind = BuildSettingsComparison.changeKind(definition, base: o, head: n) {
                        changes.append(SettingChange(setting: definition.name, base: o, head: n, kind: kind))
                    }
                }
            }
            return TargetComparison(target: all[key]!.target, configuration: all[key]!.configuration, inBase: old != nil, inHead: new != nil, changes: changes)
        }
    }

    static func changeKind(_ definition: BuildSettingDefinition, base: String?, head: String?) -> ChangeKind? {
        switch (base, head) {
        case (nil, nil):
            return nil
        case (nil, _):
            return .added
        case (_, nil):
            return .removed
        case let (old?, new?):
            if old == new { return nil }
            if case .version = definition.kind, let order = BuildSettingDefinition.compareVersions(old, new), order != 0 {
                return order < 0 ? .raised : .lowered
            }
            return .changed
        }
    }

    /// True when a supported setting changed, or a target configuration is in only one snapshot.
    public var hasDrift: Bool {
        targets.contains { !$0.changes.isEmpty || $0.inBase != $0.inHead }
    }

    // MARK: - Markdown

    static func plural(_ n: Int, _ singular: String, _ pluralForm: String) -> String {
        "\(n) \(n == 1 ? singular : pluralForm)"
    }

    static func value(_ v: String?) -> String {
        v.map(Comparison.escape) ?? "not set"
    }

    static func transition(_ kind: ChangeKind, base: String?, head: String?) -> String {
        switch kind {
        case .added: return "set to \(value(head))"
        case .removed: return "removed (was \(value(base)))"
        case .raised: return "raised from \(value(base)) to \(value(head))"
        case .lowered: return "lowered from \(value(base)) to \(value(head))"
        case .changed: return "changed from \(value(base)) to \(value(head))"
        }
    }

    static func name(_ t: TargetComparison) -> String {
        "\(Comparison.escape(t.target)) (\(Comparison.escape(t.configuration)))"
    }

    public func markdown() -> String {
        let baseName = Comparison.escape(base.label ?? "base")
        let headName = Comparison.escape(head.label ?? "head")
        var lines: [String] = []
        lines.append("# Build settings drift")
        lines.append("")
        lines.append("Base: **\(baseName)**, head: **\(headName)**")
        lines.append("")

        let inBoth = targets.filter { $0.inBase && $0.inHead }
        let changed = inBoth.filter { !$0.changes.isEmpty }
        let onlyBase = targets.filter { $0.inBase && !$0.inHead }
        let onlyHead = targets.filter { !$0.inBase && $0.inHead }
        let changeCount = changed.reduce(0) { $0 + $1.changes.count }
        let settingsCompared = Self.plural(compared.count, "supported setting", "supported settings")
        if !hasDrift {
            lines.append("No drift: \(settingsCompared) compared in \(Self.plural(inBoth.count, "target configuration", "target configurations")), and none changed.")
        } else {
            var sentence = "\(Self.plural(changeCount, "setting change", "setting changes")) in \(changed.count) of \(Self.plural(inBoth.count, "target configuration", "target configurations")) present in both"
            sentence += "; \(onlyBase.count) only in base, \(onlyHead.count) only in head. \(settingsCompared) compared."
            lines.append(sentence)
        }

        // Every change, with the target configuration it belongs to.
        var all: [(target: TargetComparison, change: SettingChange)] = []
        for t in changed {
            for c in t.changes { all.append((target: t, change: c)) }
        }

        lines.append("")
        lines.append("## Summary")
        lines.append("")
        lines.append("| Category | Changes | Settings |")
        lines.append("|---|---:|---|")
        for category in BuildSettingDefinition.Category.allCases {
            let inCategory = all.filter { BuildSettingDefinition.named($0.change.setting)?.category == category }
            var names: [String] = []
            for item in inCategory where !names.contains(item.change.setting) { names.append(item.change.setting) }
            let order = compared.map(\.name)
            names.sort { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
            let list = names.isEmpty ? "none" : names.map { "`\($0)`" }.joined(separator: ", ")
            lines.append("| \(category.title) | \(inCategory.count) | \(list) |")
        }

        if !all.isEmpty {
            lines.append("")
            lines.append("## Highlights")
            for category in BuildSettingDefinition.Category.allCases {
                let definitions = compared.filter { $0.category == category }
                let withChanges = definitions.filter { d in all.contains { $0.change.setting == d.name } }
                guard !withChanges.isEmpty else { continue }
                lines.append("")
                lines.append("### \(category.title)")
                for definition in withChanges {
                    lines.append("")
                    lines.append("`\(definition.name)`: \(definition.explanation)")
                    lines.append("")
                    // Group identical transitions; groups appear in the order of their first
                    // target configuration, which is sorted.
                    var groups: [(kind: ChangeKind, base: String?, head: String?, places: [String])] = []
                    for item in all where item.change.setting == definition.name {
                        let label = Self.name(item.target)
                        if let i = groups.firstIndex(where: { $0.kind == item.change.kind && $0.base == item.change.base && $0.head == item.change.head }) {
                            groups[i].places.append(label)
                        } else {
                            groups.append((kind: item.change.kind, base: item.change.base, head: item.change.head, places: [label]))
                        }
                    }
                    for group in groups {
                        var list = group.places.prefix(10).joined(separator: ", ")
                        if group.places.count > 10 { list += " and \(group.places.count - 10) more" }
                        lines.append("- \(Self.transition(group.kind, base: group.base, head: group.head)) in \(list)")
                    }
                }
            }
        }

        lines.append("")
        lines.append("## Targets and configurations")
        lines.append("")
        lines.append("| Target | Configuration | Status |")
        lines.append("|---|---|---|")
        for t in targets {
            let status: String
            if !t.inHead {
                status = "only in base"
            } else if !t.inBase {
                status = "only in head"
            } else if t.changes.isEmpty {
                status = "same"
            } else {
                status = Self.plural(t.changes.count, "change", "changes")
            }
            lines.append("| \(Comparison.escape(t.target)) | \(Comparison.escape(t.configuration)) | \(status) |")
        }

        if !changed.isEmpty {
            lines.append("")
            lines.append("## Changes by target")
            for t in changed {
                lines.append("")
                lines.append("### \(Self.name(t))")
                lines.append("")
                lines.append("| Setting | \(baseName) | \(headName) | Change |")
                lines.append("|---|---|---|---|")
                for c in t.changes {
                    lines.append("| `\(c.setting)` | \(Self.value(c.base)) | \(Self.value(c.head)) | \(c.kind.rawValue) |")
                }
            }
        }

        lines.append("")
        lines.append("## Notes")
        lines.append("")
        lines.append("- Only the \(compared.count) supported settings are compared; all other build settings are ignored. A setting that is missing and one that is empty are both shown as not set.")
        if !notCompared.isEmpty {
            lines.append("- Not compared because a snapshot did not record them: \(notCompared.map { "`\($0)`" }.joined(separator: ", ")).")
        }
        if !onlyBase.isEmpty || !onlyHead.isEmpty {
            lines.append("- Target configurations in only one snapshot are listed but their settings are not compared.")
        }
        lines.append("- Values are redacted: absolute paths keep only their last component, and signing identities, team IDs and provisioning profiles are compared only as set or not set.")
        return lines.joined(separator: "\n") + "\n"
    }
}
