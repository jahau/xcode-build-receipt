import Foundation

/// Removes information that should not leave the machine from text taken out of a result bundle:
/// absolute paths, the user's name and home directory, the host name, signing identities and team
/// identifiers, e-mail addresses, UUIDs (device and provisioning-profile identifiers) and
/// credentials. Redaction is applied to every string copied into a receipt.
public struct Redactor: Sendable {
    /// Absolute, standardized source root without a trailing slash; paths inside it are kept
    /// relative to it.
    public let sourceRoot: String?
    public let homeDirectory: String?
    public let userNames: [String]
    public let hostNames: [String]
    public let maxLength: Int

    public init(sourceRoot: String? = nil, homeDirectory: String? = nil, userNames: [String] = [], hostNames: [String] = [], maxLength: Int = 500) {
        self.sourceRoot = sourceRoot.map(Redactor.normalizeDirectory)
        self.homeDirectory = homeDirectory.map(Redactor.normalizeDirectory).flatMap { $0.count > 1 ? $0 : nil }
        // Short names would redact ordinary words; very common account names are still redacted
        // inside paths by the path rule.
        self.userNames = Array(Set(userNames.filter { $0.count >= 3 })).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
        self.hostNames = Array(Set(hostNames.filter { $0.count >= 3 })).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
        self.maxLength = maxLength
    }

    /// A redactor for the current user and machine.
    public static func forCurrentEnvironment(sourceRoot: String?) -> Redactor {
        var users = [NSUserName()]
        users.append(contentsOf: NSFullUserName().split(separator: " ").map(String.init))
        users.append(NSFullUserName())
        var hosts: [String] = []
        var buffer = [CChar](repeating: 0, count: 256)
        if gethostname(&buffer, buffer.count) == 0 {
            let host = String(cString: buffer)
            hosts.append(host)
            if let short = host.split(separator: ".").first { hosts.append(String(short)) }
        }
        return Redactor(sourceRoot: sourceRoot, homeDirectory: NSHomeDirectory(), userNames: users, hostNames: hosts)
    }

    static func normalizeDirectory(_ path: String) -> String {
        var p = (path as NSString).standardizingPath
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    // MARK: - Rules

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are constants; a failure here is a programming error caught by the tests.
        return try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let privateKey = regex("-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\\s\\S]*?(-----END [A-Z0-9 ]*PRIVATE KEY-----|$)")
    private static let knownTokens = regex(
        "\\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9_-]{20,}|glpat-[A-Za-z0-9_-]{20,})")
    private static let bearer = regex("(?i)\\b(bearer|basic)\\s+[A-Za-z0-9._~+/=-]{8,}")
    private static let credential = regex(
        "(?i)\\b(password|passwd|pwd|secret|client[_-]?secret|token|access[_-]?token|api[_-]?key|access[_-]?key|private[_-]?key)(\\s*[:=]\\s*)(\"[^\"]*\"|'[^']*'|[^\\s,;]+)")
    private static let urlCredentials = regex("(?i)\\b([a-z][a-z0-9+.-]*://)[^\\s/:@]+:[^\\s/@]+@")
    private static let signingIdentity = regex(
        "(Apple Development|Apple Distribution|iPhone Developer|iPhone Distribution|Mac Developer|Mac App Distribution|Developer ID Application|Developer ID Installer|3rd Party Mac Developer Application|3rd Party Mac Developer Installer)(:\\s*[^\\n\"'()]*?\\s*\\([A-Z0-9]{10}\\))?")
    private static let teamID = regex("(?i)\\b(team\\s*id|team|development_team|teamidentifier)(\\s*[:=]?\\s*\"?)((?-i:(?=[A-Z0-9]*[0-9])[A-Z0-9]{10}))\\b")
    private static let parenthesizedTeamID = regex("\\(([A-Z0-9]{10})\\)")
    private static let email = regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
    private static let uuid = regex("\\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\\b")
    private static let fileURL = regex("file://(/[^\\s\"'#?]*)(#[^\\s\"']*)?")
    private static let tildePath = regex("(?<![A-Za-z0-9_.~/:-])~/[^\\s\"'():,;]*")
    private static let absolutePath = regex("(?<![A-Za-z0-9_.~/:-])/(?:[^/\\s\"'():,;<>]+/)+[^/\\s\"'():,;<>]*")

    private static func replace(_ re: NSRegularExpression, in text: String, template: String) -> String {
        re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func replace(_ re: NSRegularExpression, in text: String, using transform: (NSTextCheckingResult, NSString) -> String) -> String {
        let ns = text as NSString
        var result = ""
        var last = 0
        for match in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            result += transform(match, ns)
            last = match.range.location + match.range.length
        }
        result += ns.substring(from: last)
        return result
    }

    /// Replaces an absolute path with a path relative to the source root, or with
    /// "<path>/<file name>".
    public func path(_ absolute: String) -> String {
        var p = absolute
        if let decoded = p.removingPercentEncoding { p = decoded }
        p = (p as NSString).standardizingPath
        if let root = sourceRoot, p == root || p.hasPrefix(root + "/") {
            let relative = String(p.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return relative.isEmpty ? "." : scrubNames(relative)
        }
        let last = (p as NSString).lastPathComponent
        return last.isEmpty || last == "/" ? "<path>" : "<path>/" + scrubNames(last)
    }

    private func scrubNames(_ text: String) -> String {
        var t = text
        if let home = homeDirectory { t = t.replacingOccurrences(of: home, with: "~") }
        // Host names first: they often contain the user name ("alice-macbook").
        for host in hostNames {
            t = Redactor.replace(Redactor.regex("(?i)(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: host) + "(?![A-Za-z0-9])"), in: t, template: "<host>")
        }
        for name in userNames {
            t = Redactor.replace(Redactor.regex("(?i)(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z0-9])"), in: t, template: "<user>")
        }
        return t
    }

    /// Redacts free text such as a warning message.
    public func text(_ input: String) -> String {
        var t = input
        t = Redactor.replace(Redactor.privateKey, in: t, template: "<private key>")
        t = Redactor.replace(Redactor.urlCredentials, in: t, template: "$1<redacted>@")
        t = Redactor.replace(Redactor.knownTokens, in: t, template: "<redacted>")
        t = Redactor.replace(Redactor.bearer, in: t, template: "$1 <redacted>")
        t = Redactor.replace(Redactor.credential, in: t, template: "$1$2<redacted>")
        t = Redactor.replace(Redactor.signingIdentity, in: t, template: "<signing identity>")
        t = Redactor.replace(Redactor.teamID, in: t, template: "$1$2<team id>")
        t = Redactor.replace(Redactor.email, in: t, template: "<email>")
        t = Redactor.replace(Redactor.uuid, in: t, template: "<uuid>")
        t = Redactor.replace(Redactor.fileURL, in: t) { match, ns in self.path(ns.substring(with: match.range(at: 1))) }
        t = Redactor.replace(Redactor.tildePath, in: t) { match, ns in
            let last = (ns.substring(with: match.range) as NSString).lastPathComponent
            return last.isEmpty || last == "~" ? "<path>" : "<path>/" + last
        }
        // The home directory is an absolute path and is handled by the path rule.
        t = Redactor.replace(Redactor.absolutePath, in: t) { match, ns in self.path(ns.substring(with: match.range)) }
        t = Redactor.replace(Redactor.parenthesizedTeamID, in: t) { match, ns in
            // Only all-uppercase-and-digit tokens that mix letters and digits look like team IDs.
            let id = ns.substring(with: match.range(at: 1))
            let hasDigit = id.rangeOfCharacter(from: .decimalDigits) != nil
            let hasLetter = id.rangeOfCharacter(from: .uppercaseLetters) != nil
            return hasDigit && hasLetter ? "(<team id>)" : ns.substring(with: match.range)
        }
        t = scrubNames(t)
        return clean(t)
    }

    /// Single line, no control characters, bounded length.
    private func clean(_ input: String) -> String {
        var out = ""
        var lastWasSpace = false
        for scalar in input.unicodeScalars {
            let v = scalar.value
            let isControl = v < 0x20 || (v >= 0x7F && v <= 0x9F) || v == 0x2028 || v == 0x2029 || (v >= 0x202A && v <= 0x202E) || (v >= 0x2066 && v <= 0x2069)
            if isControl || scalar == " " {
                if !lastWasSpace && !out.isEmpty { out.append(" ") }
                lastWasSpace = true
            } else {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            }
        }
        while out.hasSuffix(" ") { out.removeLast() }
        if out.count > maxLength {
            out = String(out.prefix(maxLength)) + "..."
        }
        return out
    }
}
