# Changelog

All notable changes are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). Receipts have their own schema version; see
[docs/receipt-format.md](docs/receipt-format.md).

## [Unreleased]

## [0.1.0] - 2026-12-02

### Added

- `create`: reads an explicitly selected `.xcresult` bundle with `xcrun xcresulttool` (Xcode 16 or
  later) and writes a versioned JSON receipt (schema 1.0) with build status, duration, warning,
  error and analyzer-warning counts and lists, destination, test result, test counts, test duration,
  failing test identifiers and test devices.
- Explicitly unavailable fields with reasons; nothing is inferred.
- Redaction of absolute paths, user and host names, signing identities, team IDs, e-mail
  addresses, UUIDs and credentials; device names and identifiers, failure messages and logs are
  never recorded. `--source-root` keeps project paths relative.
- `compare`: deterministic Markdown report with a summary table, introduced and resolved issues,
  newly failing and fixed tests and unavailable data; `--fail-on-regression` for CI.
- Safe subprocess handling: fixed argument arrays, no shell, minimal environment, timeout and
  output limit.
- Parser, malformed-input, redaction, importer, CLI and deterministic comparison tests, a synthetic
  demo checked byte for byte, and CI on macOS 15 (Xcode 16.0, 16.4) and macOS 26 (Xcode 26.6) with
  real result bundles.

[Unreleased]: https://github.com/jahau/xcode-build-receipt/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/jahau/xcode-build-receipt/releases/tag/v0.1.0
