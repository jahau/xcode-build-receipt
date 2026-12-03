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

Exit codes: 0 success; 1 regression found (`compare --fail-on-regression`); 2 usage or input
error.

### In CI

```yaml
- run: xcodebuild test -scheme App -destination 'platform=iOS Simulator,name=iPhone 16' -resultBundlePath build.xcresult
- run: xcode-build-receipt create build.xcresult --label "$GITHUB_SHA" --source-root . --output receipt.json
```

Keep `receipt.json` as a build artifact and compare it with the receipt of the base branch's last
build to see what a pull request changed.

## Privacy

Receipts are designed to be shared. Before anything is written, every string taken from the bundle
is redacted: absolute paths (and `file://` URLs), the home directory, the user's account and full
names, the host name, code-signing identities, team IDs, e-mail addresses, UUIDs (device and
provisioning-profile identifiers) and common credential formats. Device names and device
identifiers are never recorded, nor are test failure messages, logs, attachments or the
environment description. Redaction is pattern-based and has limits; read
[docs/privacy.md](docs/privacy.md) before publishing receipts.

## Safety

- Only `/usr/bin/xcrun xcresulttool` is run, with fixed argument arrays (`version`,
  `get build-results`, `get test-results summary`, `get test-results tests`), never through a
  shell, with a minimal environment, a timeout and an output limit. The bundle path is passed as an
  absolute path so it cannot be mistaken for an option.
- Nothing from a bundle or a receipt is executed. Build artifacts are not uploaded, copied or
  modified, and there is no network access.
- Receipts are validated (size limit, schema version, types) before they are compared.

## Related projects

[xcresultparser](https://github.com/a7ex/xcresultparser), [xcparse](https://github.com/ChargePoint/xcparse)
and [swift-xcresult-parser](https://github.com/diogot/swift-xcresult-parser) convert or parse result
bundles (JUnit, Cobertura, HTML, attachments, annotations). xcode-build-receipt instead produces a
small, redacted, versioned record meant to be stored and compared across builds.

## License

[MIT](LICENSE). See [docs/license-review.md](docs/license-review.md).
