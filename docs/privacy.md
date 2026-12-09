# Privacy

Result bundles contain far more than a build summary: absolute paths to your checkout and
DerivedData, your account name, device names and identifiers, signing identities and team IDs in
code-signing messages, and whatever tests and tools printed. A receipt keeps only a summary and
redacts what it keeps.

## What is never recorded

- The bundle's location (only its file name), logs, attachments, test activities, screenshots,
  code coverage and diagnostics.
- Test failure messages and the test environment description (they often contain paths, host
  names or data from the test).
- Device names and device identifiers.
- Anything about the machine that is not in the bundle: no environment variables, no Xcode
  installation paths, no timestamps of when the receipt was made.

## What is redacted in recorded text

Applied to every string copied from the bundle (warning and error messages, targets, test
identifiers, action titles, the bundle name and the label you give):

| Pattern | Becomes |
|---|---|
| Absolute paths and `file://` URLs inside `--source-root` | the path relative to the source root |
| Other absolute paths, `~/` paths, DerivedData, temporary folders | `<path>/<file name>` |
| Your account name, full name and its parts (3+ characters) | `<user>` |
| The machine's host name (full and short) | `<host>` |
| Code-signing identities (`Apple Development: Name (TEAMID)`, `Developer ID Application`, ...) | `<signing identity>` |
| Team IDs next to "team", `DEVELOPMENT_TEAM`, or in parentheses | `<team id>` |
| E-mail addresses | `<email>` |
| UUIDs (device, simulator and provisioning-profile identifiers) | `<uuid>` |
| `password=`, `token:`, `api_key=`, bearer tokens, credentials in URLs, GitHub/AWS/Slack/OpenAI-style tokens, PEM private keys | `<redacted>` / `<private key>` |
| Control characters, line breaks, bidirectional overrides | a space |

Messages are cut to 500 characters.

## Build settings snapshots

`create-settings` and `compare-settings` keep only an allowlist of build settings (see
[build-settings.md](build-settings.md)); everything else that `xcodebuild -showBuildSettings`
prints, such as `HOME`, `USER`, project and DerivedData paths, bundle identifiers and compiler
flags, is dropped. The kept values, target names, configuration names and labels are redacted with
the rules above. `CODE_SIGN_IDENTITY`, `DEVELOPMENT_TEAM` and `PROVISIONING_PROFILE_SPECIFIER` are
never recorded: a set value becomes `<signing identity>`, `<team id>` or `<provisioning profile>`.
Error messages name only the file, not its location.

## Limits

Redaction is pattern-based. It removes the identifiers listed above for the user and machine that
creates the receipt, but it cannot recognise every secret or every name:

- Names of other people, project or company names, server names, and secrets in formats it does
  not know can remain in warning messages.
- Paths relative to the source root, file names, target names and test names are kept, because
  they are what makes a receipt useful. Choose `--source-root` so it does not reveal more than you
  want, and avoid personal data in file and test names.
- Warning counts, durations and OS versions are recorded as they are.
- The user and host names are those of the machine that runs `create`. A bundle made on another
  machine is still redacted by the path, identity and credential rules, but that machine's user
  name only where it appears inside a path.

Review receipts before publishing them, as you would review a build log.
