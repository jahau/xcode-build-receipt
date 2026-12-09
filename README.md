# xcode-build-receipt

[![CI](https://github.com/jahau/xcode-build-receipt/actions/workflows/ci.yml/badge.svg)](https://github.com/jahau/xcode-build-receipt/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/jahau/xcode-build-receipt)](https://github.com/jahau/xcode-build-receipt/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

`xcode-build-receipt` turns an Xcode result bundle (`.xcresult`) into a small, versioned JSON
**receipt** (build status and duration, warnings, errors, analyzer warnings and test results), and
compares two receipts as a Markdown report. Receipts are redacted so they can be kept as CI
artifacts or attached to pull requests without leaking paths, user names, host names, signing
identities, team IDs or credentials.

```console
$ xcode-build-receipt create Build.xcresult --label "main@4f2c1d0" --source-root . --output base.json
$ xcode-build-receipt create PR.xcresult --label "pr-128@9b8e7a6" --source-root . --output head.json
$ xcode-build-receipt compare base.json head.json --fail-on-regression
```

| | main@4f2c1d0 | pr\-128@9b8e7a6 | Change |
|---|---:|---:|---:|
| Build status | succeeded | succeeded | same |
| Build duration | 84.3 s | 97.6 s | +13.4 s (+15.8%) |
| Warnings | 2 | 4 | +2 |
| Analyzer warnings | unavailable | 1 | n/a |
| Test result | Passed | Failed | changed |
| Failed | 0 | 2 | +2 |

(excerpt; the full report of this synthetic example is
[examples/synthetic-build/comparison.md](examples/synthetic-build/comparison.md))

It can also compare **build settings** saved with `xcodebuild -showBuildSettings -json`, per target
and configuration, and explain what changed: deployment targets, Swift versions, optimization,
SDKs and architectures (see [Build settings drift](#build-settings-drift)).

## Requirements and installation

- macOS 13 or later with **Xcode 16 or later** selected (`xcode-select -p`, or `DEVELOPER_DIR`).
  Receipts are created with the `xcresulttool get build-results` and `get test-results` commands
  introduced in Xcode 16. See [docs/xcode-compatibility.md](docs/xcode-compatibility.md).
- Comparing receipts needs no Xcode.

Build from source with Swift 5.10 or later (included in Xcode 16):

```console
git clone https://github.com/jahau/xcode-build-receipt.git
cd xcode-build-receipt
swift build -c release
cp "$(swift build -c release --show-bin-path)/xcode-build-receipt" /usr/local/bin/
```

The package has no dependencies beyond Foundation.

## Creating a receipt

```console
xcode-build-receipt create <bundle.xcresult> [--label <text>] [--source-root <dir>]
                           [--output <receipt.json>] [--force]
```

- The bundle must be selected explicitly: a directory whose name ends in `.xcresult` and that
  contains an `Info.plist`. Nothing else is read.
- `--label` names the receipt in reports, for example a branch and commit.
- `--source-root` keeps source paths inside your checkout relative to it
  (`Sources/App/Model.swift`). Without it, and for files outside it, only the file name is kept
  (`<path>/Model.swift`).
- `--output` writes the receipt to a file (never overwriting one unless `--force` is given);
  otherwise it goes to standard output.

Every field is either `{"available": true, "value": ...}` or `{"available": false, "reason": ...}`.
A field Xcode did not record, for example test counts in a build-only bundle, is labelled
unavailable with the reason, never estimated. The format is described in
[docs/receipt-format.md](docs/receipt-format.md).

## Comparing receipts

```console
xcode-build-receipt compare <base.json> <head.json> [--output <report.md>] [--force] [--fail-on-regression]
```

The Markdown report has a summary table, the errors, warnings and analyzer warnings introduced or
resolved (matched by type, file and message, so moved lines do not count as changes), the newly
failing, fixed and still failing tests, and a list of everything that was unavailable.
`--fail-on-regression` exits with 1 when the head adds errors, warnings, analyzer warnings or
failing tests, or its build or test result stops succeeding. Unavailable data is never treated as
a regression. Strings from receipts are escaped, so a crafted warning message cannot add links,
HTML or table cells to the report.

Exit codes: 0 success; 1 regression found (`compare --fail-on-regression`) or drift found
(`compare-settings --fail-on-drift`); 2 usage or input error.

## Build settings drift

```console
xcode-build-receipt create-settings <settings.json>... [--configuration <name>] [--label <text>]
                                    [--source-root <dir>] [--output <snapshot.json>] [--force]
xcode-build-receipt compare-settings <base.json> <head.json> [--configuration <name>]
                                     [--source-root <dir>] [--output <report.md>] [--force] [--fail-on-drift]
```

Save the settings yourself; the tool never runs `xcodebuild`:

```console
$ xcodebuild -showBuildSettings -json -scheme WeatherApp -configuration Debug   > debug.json
$ xcodebuild -showBuildSettings -json -scheme WeatherApp -configuration Release > release.json
$ xcode-build-receipt create-settings debug.json release.json --label "main@4f2c1d0" --output base.settings.json
$ xcode-build-receipt compare-settings base.settings.json head.settings.json --fail-on-drift
```

- Inputs are the JSON array printed by `xcodebuild -showBuildSettings -json`, or snapshots made by
  `create-settings`. The configuration comes from each target's `CONFIGURATION` setting;
  `--configuration` names it for files without one. Text output (without `-json`) and other
  formats are rejected with a clear message.
- `create-settings` writes a small, redacted snapshot of an **allowlist** of 33 settings per
  target and configuration (deployment targets, Swift, optimization, SDK, architectures, signing
  and Xcode version), combining several files, for example one per configuration. Everything else
  in the output, such as paths, user names and bundle identifiers, is dropped.
- `compare-settings` prints a deterministic Markdown report: a summary per category, highlights
  that explain each change ("`IPHONEOS_DEPLOYMENT_TARGET` raised from 17.0 to 18.0 in WeatherApp
  (Debug), WeatherApp (Release)"), the status of every target and configuration, and a table of
  changes per target. `--fail-on-drift` exits with 1 when anything changed.
- Signing identities, team IDs and provisioning profiles are never recorded, only whether they
  are set; absolute paths keep only their last component (`<path>/iPhoneOS18.2.sdk`).

| Category | Changes | Settings |
|---|---:|---|
| Deployment targets | 2 | `IPHONEOS_DEPLOYMENT_TARGET` |
| Swift | 4 | `SWIFT_VERSION`, `SWIFT_STRICT_CONCURRENCY` |
| Optimization | 2 | `SWIFT_OPTIMIZATION_LEVEL`, `DEBUG_INFORMATION_FORMAT` |
| SDK | 18 | `SDKROOT`, `SDK_NAME`, `SDK_VERSION` |
| Architectures | 1 | `ONLY_ACTIVE_ARCH` |

`IPHONEOS_DEPLOYMENT_TARGET`: The oldest iOS version the target runs on. Raising it drops support
for older devices; lowering it needs availability checks for newer APIs.

- raised from 17\.0 to 18\.0 in WeatherApp (Debug), WeatherApp (Release)

(excerpt; the full report is [examples/build-settings/drift.md](examples/build-settings/drift.md).
The format, the allowlist, redaction and limitations are described in
[docs/build-settings.md](docs/build-settings.md).)

### In CI

```yaml
- run: xcodebuild test -scheme App -destination 'platform=iOS Simulator,name=iPhone 16' -resultBundlePath build.xcresult
- run: xcode-build-receipt create build.xcresult --label "$GITHUB_SHA" --source-root . --output receipt.json
```

Keep `receipt.json` as a build artifact and compare it with the receipt of the base branch's last
build to see what a pull request changed. Build settings work the same way:

```yaml
- run: xcodebuild -showBuildSettings -json -scheme App -configuration Release > settings.json
- run: xcode-build-receipt create-settings settings.json --label "$GITHUB_SHA" --output settings.snapshot.json
```

## Privacy

Receipts are designed to be shared. Before anything is written, every string taken from the bundle
is redacted: absolute paths (and `file://` URLs), the home directory, the user's account and full
names, the host name, code-signing identities, team IDs, e-mail addresses, UUIDs (device and
provisioning-profile identifiers) and common credential formats. Device names and device
identifiers are never recorded, nor are test failure messages, logs, attachments or the
environment description. Redaction is pattern-based and has limits; read
[docs/privacy.md](docs/privacy.md) before publishing receipts.

## Safety

- Only `/usr/bin/xcrun xcresulttool` is run, and only by `create`, with fixed argument arrays
  (`version`, `get build-results`, `get test-results summary`, `get test-results tests`), never
  through a shell, with a minimal environment, a timeout and an output limit. The bundle path is
  passed as an absolute path so it cannot be mistaken for an option. The other commands run
  nothing.
- `xcodebuild` is never run: build settings are read only from files you supply. Nothing is
  built, and Xcode projects and signing configuration are never changed.
- Nothing from a bundle, a receipt or a settings file is executed. Build artifacts are not
  uploaded, copied or modified, and there is no network access.
- Receipts, settings files and snapshots are validated (size limit, format version, types) before
  they are compared.

## Related projects

[xcresultparser](https://github.com/a7ex/xcresultparser), [xcparse](https://github.com/ChargePoint/xcparse)
and [swift-xcresult-parser](https://github.com/diogot/swift-xcresult-parser) convert or parse result
bundles (JUnit, Cobertura, HTML, attachments, annotations). xcode-build-receipt instead produces a
small, redacted, versioned record meant to be stored and compared across builds.

## License

[MIT](LICENSE). See [docs/license-review.md](docs/license-review.md).
