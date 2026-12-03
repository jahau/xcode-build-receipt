# Security

xcode-build-receipt reads result bundles and receipts that may come from untrusted builds, such as
pull requests from forks. Its boundaries:

- **No execution from inputs.** The only program run is `/usr/bin/xcrun xcresulttool`, with fixed
  argument arrays and no shell, so shell syntax in paths or data has no effect. Nothing found in a
  bundle or receipt is executed, opened or followed.
- **Constrained subprocess.** A minimal environment (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`, plus
  `DEVELOPER_DIR`, `HOME` and `TMPDIR`), a temporary working directory, no standard input, a
  five-minute timeout and a 64 MiB output limit. Standard error is discarded because it can contain
  paths; truncated output is never parsed.
- **Explicit input.** `create` accepts one bundle path, which must end in `.xcresult`, be a directory
  and contain `Info.plist`. It is passed to xcresulttool as an absolute path, so a name starting
  with `-` cannot be read as an option.
- **Strict parsing.** Unexpected types are reported as unavailable rather than coerced; lists and
  nesting depth are bounded. Receipts are limited to 16 MiB and must have the supported schema
  version.
- **Privacy by default.** See [docs/privacy.md](docs/privacy.md) for what is never recorded and
  what is redacted.
- **Safe reports.** All strings from receipts are escaped in Markdown, so they cannot add HTML,
  links, images or table cells to a report rendered on GitHub.
- **No network, no uploads.** Output goes to standard output or to a file you name; existing files
  are replaced only with `--force`, atomically.

## Reporting a vulnerability

Please report security issues privately through
[GitHub Security Advisories](https://github.com/jahau/xcode-build-receipt/security/advisories/new)
rather than in a public issue.
