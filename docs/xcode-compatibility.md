# Xcode compatibility

| Xcode | Status |
|---|---|
| 26.x | Supported. CI creates real result bundles with Xcode 26.6 on macOS 26. |
| 16.x | Supported. CI creates real result bundles with Xcode 16.0 and 16.4 on macOS 15. |
| 15 and earlier | Not supported for `create`: their xcresulttool has no `get build-results` or `get test-results` commands. Fields are reported as unavailable with a reason that says Xcode 16 or later is needed. `compare` works with any receipts. |

## Commands used

Receipts use only the structured commands Apple introduced with Xcode 16, not the deprecated
`--legacy` object graph:

```console
xcrun xcresulttool version
xcrun xcresulttool get build-results --path <bundle> --compact
xcrun xcresulttool get test-results summary --path <bundle> --compact
xcrun xcresulttool get test-results tests --path <bundle> --compact
```

Apple documents the JSON shape of these commands through `xcrun xcresulttool help get
build-results` and the `--schema` option rather than a published format reference. The parser
reads only the fields listed in [receipt-format.md](receipt-format.md), ignores fields it does not
know, and labels missing ones as unavailable, so additions in later Xcode versions do not break it.

Known differences between versions:

- `get build-results` may not list every warning that appears in the build log; this was reported
  for some Xcode 16 releases. Receipts record what xcresulttool returns.
- Bundles from `xcodebuild build` contain no test results; test fields are then unavailable.
- Bundles merged with `xcresulttool merge` are read like any other bundle.

## Selecting Xcode

The Xcode chosen with `xcode-select` is used, or the one in `DEVELOPER_DIR`, which is passed
through to `xcrun`. The receipt records xcresulttool's version (for example `24053 (format 3.56)`)
so receipts made with different Xcode versions can be told apart.
