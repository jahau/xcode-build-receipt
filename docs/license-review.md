# Dependency and licence review

Reviewed for v0.2.0 on 2026-12-09 (first review: v0.1.0 on 2026-12-02). xcode-build-receipt is
MIT-licensed.

## Runtime

| Component | Licence | Notes |
|---|---|---|
| Foundation (macOS system framework) | Apple system software | Linked dynamically from the operating system; nothing is redistributed. |
| Swift standard library (macOS system library) | Apache-2.0 with Runtime Library Exception | Part of macOS 13 and later; nothing is redistributed. |

There are no package dependencies (`Package.swift` declares none), so builds do not fetch any
third-party code.

## Tools invoked at run time

`xcrun` and `xcresulttool` are part of Xcode and run as separate processes. They are not
distributed with this project, and invoking them creates no licence obligation for it. The tool
never runs `xcodebuild`; build settings are read from files you save with it.

## Format knowledge

The JSON fields read from xcresulttool were taken from its output. Field names and the 0-based
line numbers in `sourceURL` were cross-checked against the publicly available
[swift-xcresult-parser](https://github.com/diogot/swift-xcresult-parser) (MIT) test fixtures and
Chromium's `xcode_log_parser.py` (BSD-3-Clause). No code from either project is included; facts
about a data format are not subject to their licences.

## Build, test and CI

| Tool | Licence |
|---|---|
| Swift toolchain, XCTest (from Xcode) | Apache-2.0 with Runtime Library Exception; Xcode licence terms |
| GitHub Actions `actions/checkout`, `actions/upload-artifact` | MIT; pinned to full commit SHAs |
| `xcodebuild` (from Xcode; CI uses it to save build settings for the integration test) | Xcode licence terms |
| Python 3 (CI check scripts, preinstalled on the runner) | PSF License |

## Demo and fixtures

All fixtures and the demo in `examples/` are synthetic and written for this repository; names,
paths, identities and identifiers in them are invented. `IntegrationFixture/ReceiptSample` and
`IntegrationFixture/SettingsSample` are a minimal package and a minimal Xcode project written for
the CI integration tests. All are covered by the MIT licence.
