import XCTest
@testable import XcodeBuildReceipt

final class RedactionTests: XCTestCase {
    let r = testRedactor

    func testPathsInsideTheSourceRootBecomeRelative() {
        XCTAssertEqual(r.path("/Users/alice/Code/SampleApp/Sources/App.swift"), "Sources/App.swift")
        XCTAssertEqual(r.path("/Users/alice/Code/SampleApp/Sources/../Tests/A.swift"), "Tests/A.swift")
        XCTAssertEqual(r.path("/Users/alice/Code/SampleApp/Sources/My%20File.swift"), "Sources/My File.swift")
        XCTAssertEqual(r.path("/Users/alice/Code/SampleApp"), ".")
    }

    func testPathsOutsideTheSourceRootKeepOnlyTheFileName() {
        XCTAssertEqual(r.path("/Users/alice/Library/Developer/Xcode/DerivedData/App-abc/Build/x.o"), "<path>/x.o")
        XCTAssertEqual(r.path("/Users/alice/Code/SampleAppOther/x.swift"), "<path>/x.swift", "a sibling with a common prefix is outside the root")
        XCTAssertEqual(r.path("/private/var/folders/ab/T/alice/x.swift"), "<path>/x.swift")
        XCTAssertEqual(r.path("/"), "<path>")
    }

    func testFileNamesContainingTheUserNameAreScrubbed() {
        XCTAssertEqual(r.path("/tmp/alice-notes.txt"), "<path>/<user>-notes.txt")
    }

    func testAbsolutePathsInMessages() {
        XCTAssertEqual(r.text("cannot open /Users/alice/Library/Developer/Xcode/DerivedData/App-x/Build/Products/App.app/Info.plist"),
                       "cannot open <path>/Info.plist")
        XCTAssertEqual(r.text("see /Users/alice/Code/SampleApp/Sources/A.swift:12"), "see Sources/A.swift:12")
        XCTAssertEqual(r.text("module file:///Users/alice/Code/SampleApp/Package.swift#L1 failed"), "module Package.swift failed")
        XCTAssertEqual(r.text("file at ~/Library/Keychains/login.keychain-db"), "file at <path>/login.keychain-db")
        XCTAssertEqual(r.text("temp /private/var/folders/xy/abc123/T/build.log"), "temp <path>/build.log")
    }

    func testURLsAndOrdinaryTextAreLeftAlone() {
        XCTAssertEqual(r.text("see https://developer.apple.com/documentation/xcode/build"), "see https://developer.apple.com/documentation/xcode/build")
        XCTAssertEqual(r.text("ratio 1/2 and/or 3/4"), "ratio 1/2 and/or 3/4")
        XCTAssertEqual(r.text("'init(contentsOf:)' was deprecated in iOS 18.0"), "'init(contentsOf:)' was deprecated in iOS 18.0")
    }

    func testUserAndHostNames() {
        XCTAssertEqual(r.text("built by Alice Example on alice-macbook.local"), "built by <user> on <host>")
        XCTAssertEqual(r.text("ALICE signed in"), "<user> signed in")
        XCTAssertEqual(r.text("malice is not a name match"), "malice is not a name match")
    }

    func testSigningIdentitiesAndTeamIDs() {
        XCTAssertEqual(r.text("Signing with \"Apple Development: Alice Example (AB12CD34EF)\""), "Signing with \"<signing identity>\"")
        XCTAssertEqual(r.text("Developer ID Application: Example Corp (Z9Y8X7W6V5) is valid"), "<signing identity> is valid")
        XCTAssertEqual(r.text("No signing certificate \"iPhone Distribution\" found"), "No signing certificate \"<signing identity>\" found")
        XCTAssertEqual(r.text("DEVELOPMENT_TEAM = AB12CD34EF"), "DEVELOPMENT_TEAM = <team id>")
        XCTAssertEqual(r.text("team AB12CD34EF has no profile"), "team <team id> has no profile")
        XCTAssertEqual(r.text("profile for (AB12CD34EF) expired"), "profile for (<team id>) expired")
        XCTAssertEqual(r.text("constant (MAXIMUMLEN) stays"), "constant (MAXIMUMLEN) stays")
        XCTAssertEqual(r.text("the team identifier is missing"), "the team identifier is missing")
    }

    func testIdentifiersEmailsAndCredentials() {
        XCTAssertEqual(r.text("device 6F1A2B3C-4D5E-4F60-8A9B-0C1D2E3F4A5B booted"), "device <uuid> booted")
        XCTAssertEqual(r.text("contact bob.smith+ci@example.com"), "contact <email>")
        XCTAssertEqual(r.text("password=hunter2 token: abc.def"), "password=<redacted> token: <redacted>")
        XCTAssertEqual(r.text("API_KEY=\"s3cr3t value\" next"), "API_KEY=<redacted> next")
        XCTAssertEqual(r.text("Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload"), "Authorization: Bearer <redacted>")
        XCTAssertEqual(r.text("using ghp_abcdefghijklmnopqrstuvwxyz0123456789"), "using <redacted>")
        XCTAssertEqual(r.text("key AKIAABCDEFGHIJKLMNOP"), "key <redacted>")
        XCTAssertEqual(r.text("clone https://bob:pa55@git.server.test/repo.git"), "clone https://<redacted>@git.server.test/repo.git")
        XCTAssertEqual(r.text("-----BEGIN RSA PRIVATE KEY-----\nMIIEow\n-----END RSA PRIVATE KEY----- done"), "<private key> done")
    }

    func testControlCharactersNewlinesAndLength() {
        XCTAssertEqual(r.text("line one\nline two\r\n\tindented"), "line one line two indented")
        XCTAssertEqual(r.text("bell\u{07} and escape\u{1B}[31m red"), "bell and escape [31m red")
        XCTAssertEqual(r.text("rtl\u{202E}txt.exe"), "rtl txt.exe")
        let long = String(repeating: "a", count: 600)
        XCTAssertEqual(r.text(long), String(repeating: "a", count: 500) + "...")
    }

    func testCurrentEnvironmentRedactorRedactsThisMachine() {
        let current = Redactor.forCurrentEnvironment(sourceRoot: nil)
        let home = NSHomeDirectory()
        let out = current.text("log at \(home)/Library/Logs/build.log by \(NSUserName())")
        XCTAssertFalse(out.contains(home))
        XCTAssertFalse(out.contains(NSUserName()))
    }
}
