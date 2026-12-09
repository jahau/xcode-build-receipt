# Build settings drift

`create-settings` and `compare-settings` show which important build settings changed between two
builds, per target and build configuration, and explain why each change matters. They read files
you supply; they never run `xcodebuild`, build anything, or change projects or signing.

```console
$ xcodebuild -showBuildSettings -json -scheme App -configuration Debug   > debug.json
$ xcodebuild -showBuildSettings -json -scheme App -configuration Release > release.json
$ xcode-build-receipt create-settings debug.json release.json --label "main@4f2c1d0" --output base.settings.json
$ xcode-build-receipt compare-settings base.settings.json head.settings.json --output drift.md
```

## Input formats

Both commands accept, in any combination:

1. **The JSON printed by `xcodebuild -showBuildSettings -json`.** This is an array with one object
   per target:

   ```json
   [
     {
       "action" : "build",
       "buildSettings" : { "CONFIGURATION" : "Debug", "IPHONEOS_DEPLOYMENT_TARGET" : "17.0", ... },
       "target" : "App"
     }
   ]
   ```

   Each object must have a non-empty `target` string and a `buildSettings` object whose values
   are strings. `action` and any other keys are ignored. Several `xcodebuild` outputs can be joined
   into one array.

2. **A build settings snapshot** written by `create-settings` (described below).

### How the configuration is determined

`xcodebuild` includes the resolved `CONFIGURATION` in each target's `buildSettings` (the
configuration given with `-configuration`, or the scheme's or project's default). That value is
used. `--configuration <name>` is only needed for files that lack it, for example hand-trimmed
ones; when an entry has a `CONFIGURATION` that differs from `--configuration`, the file is
rejected rather than relabelled.

`xcodebuild` prints one configuration per invocation. To compare Debug and Release, save one file
per configuration and pass both to `create-settings`, or join them into one array.

A target may appear more than once for the same configuration (for example from `build` and `test`
actions) only if its supported settings are identical; otherwise the input is rejected.

### Unsupported input

These are rejected with exit code 2 and a message naming the file (never its location):

- The text output of `xcodebuild -showBuildSettings` without `-json` ("run it again with -json").
- Files that are not JSON, JSON that is not an array of targets or a snapshot (for example
  `xcodebuild -list -json`), build receipts, and empty arrays.
- Array items without a `target` or `buildSettings`, and supported settings or `CONFIGURATION`
  values that are not strings.
- Snapshots with another `formatVersion`, and files larger than 64 MiB.

## Supported settings

Only these settings are read, recorded and compared. All other settings, including paths, user
and host names, bundle identifiers, compiler flags, preprocessor definitions and environment
values, are ignored.

| Category | Settings |
|---|---|
| Deployment targets | `IPHONEOS_DEPLOYMENT_TARGET`, `MACOSX_DEPLOYMENT_TARGET`, `TVOS_DEPLOYMENT_TARGET`, `WATCHOS_DEPLOYMENT_TARGET`, `XROS_DEPLOYMENT_TARGET` |
| Swift | `SWIFT_VERSION`, `SWIFT_STRICT_CONCURRENCY`, `SWIFT_DEFAULT_ACTOR_ISOLATION`, `SWIFT_APPROACHABLE_CONCURRENCY`, `SWIFT_ACTIVE_COMPILATION_CONDITIONS`, `SWIFT_COMPILATION_MODE`, `SWIFT_TREAT_WARNINGS_AS_ERRORS` |
| Optimization | `SWIFT_OPTIMIZATION_LEVEL`, `GCC_OPTIMIZATION_LEVEL`, `ENABLE_TESTABILITY`, `DEBUG_INFORMATION_FORMAT`, `LLVM_LTO`, `DEAD_CODE_STRIPPING` |
| SDK | `SDKROOT`, `SDK_NAME`, `SDK_VERSION`, `PLATFORM_NAME`, `SUPPORTED_PLATFORMS`, `TARGETED_DEVICE_FAMILY` |
| Architectures | `ARCHS`, `EXCLUDED_ARCHS`, `ONLY_ACTIVE_ARCH` |
| Signing (redacted) | `CODE_SIGN_STYLE`, `CODE_SIGN_IDENTITY`, `DEVELOPMENT_TEAM`, `PROVISIONING_PROFILE_SPECIFIER` |
| Xcode | `XCODE_VERSION_ACTUAL`, `XCODE_PRODUCT_BUILD_VERSION` |

Values are normalized so that only meaningful differences are reported:

- A setting that is missing and one that is empty or blank are both "not set".
- Space-separated lists (`ARCHS`, `EXCLUDED_ARCHS`, `SUPPORTED_PLATFORMS`,
  `SWIFT_ACTIVE_COMPILATION_CONDITIONS`) are compared as sets: order and duplicates are ignored.
- Deployment targets, `SWIFT_VERSION` and `SDK_VERSION` are compared as dotted versions, so a
  change is reported as raised or lowered (`6` and `6.0` are the same version but different text,
  and are reported as changed).

## Redaction

Every value, target name, configuration name and label goes through the same redactor as receipts
(see [privacy.md](privacy.md)): absolute paths keep only their last component (`SDKROOT` becomes
`<path>/iPhoneOS18.2.sdk`), and user and host names, e-mail addresses, UUIDs and credentials are
replaced. In addition:

| Setting | Recorded as |
|---|---|
| `CODE_SIGN_IDENTITY` | `<signing identity>` when set |
| `DEVELOPMENT_TEAM` | `<team id>` when set |
| `PROVISIONING_PROFILE_SPECIFIER` | `<provisioning profile>` when set |

Their values are never recorded, so a snapshot shows whether signing is configured but not by
whom. There is no option to turn redaction off.

## Snapshot format (`xcode-build-settings` 1.0)

UTF-8 JSON with sorted keys, two-space indentation and a trailing newline. The same inputs always
produce the same bytes. Snapshots are separate from receipts; the receipt format (schema 1.0) is
unchanged.

```json
{
  "entries" : [
    {
      "configuration" : "Debug",
      "settings" : { "IPHONEOS_DEPLOYMENT_TARGET" : "17.0", "SWIFT_VERSION" : "5.0", ... },
      "target" : "WeatherApp"
    }
  ],
  "format" : "xcode-build-settings",
  "formatVersion" : "1.0",
  "label" : "main@4f2c1d0",
  "settingNames" : [ "ARCHS", ... ],
  "tool" : { "name" : "xcode-build-receipt", "version" : "0.1.0" }
}
```

- `entries` are sorted by target, then configuration, and contain only supported settings that
  are set.
- `settingNames` lists the supported settings when the snapshot was made. When a later version
  supports more settings, settings that either snapshot did not look for are listed as not
  compared instead of being reported as added.
- Readers reject other `formatVersion` values.

## The report

`compare-settings` prints Markdown with:

- a one-line summary, then a table of changes per category;
- **Highlights**: per category and setting, what the setting does and each distinct change
  (for example "raised from 17.0 to 18.0 in WeatherApp (Debug), WeatherApp (Release)");
- every target and configuration with its status: `same`, the number of changes, `only in base`
  or `only in head`;
- a table of changes for each changed target configuration;
- notes on what was not compared.

Changes are `added` (not set before), `removed` (not set now), `raised` or `lowered` (versions) and
`changed`. Strings are escaped, so a crafted target name or value cannot add links, HTML or table
cells. The report is deterministic: it does not depend on the order of targets in the input.

`--fail-on-drift` exits with 1 when any supported setting changed or a target configuration exists
in only one of the files. Exit codes: 0 success, 1 drift found with `--fail-on-drift`, 2 usage or
input error.

See [examples/build-settings](../examples/build-settings) for a complete example.

## Limitations

- Only the settings listed above are compared. Drift in other settings, in compiler flags
  (`OTHER_SWIFT_FLAGS`, `OTHER_LDFLAGS`), in package dependencies or in the scheme is not detected.
- Settings are compared as `xcodebuild` resolved them for the scheme, configuration, SDK and
  destination you used. Files made with different `-sdk` or `-destination` arguments differ in
  their SDK and architecture settings for that reason.
- Signing values are not compared: a change from one team or identity to another is not reported,
  only whether one is set.
- Targets are identified by name and configuration. Two projects in a workspace with a target of
  the same name and configuration are rejected unless their supported settings are identical;
  renaming a target shows it as removed and added.
- Redaction is pattern-based (see [privacy.md](privacy.md)). Target names are kept; avoid personal
  data in them.
- `xcodebuild -showBuildSettings -json` prints an empty list (`[]`) for the scheme of a Swift
  package without an Xcode project (seen with Xcode 16.0 and 26.6), so packages cannot be compared
  this way; use an Xcode project or workspace that contains the targets.
- CI checks the format against real output of Xcode 16.0, 16.4 and 26.6 for a small macOS project
  (`IntegrationFixture/SettingsSample`); other project types are covered by synthetic fixtures.
- The tool never runs `xcodebuild`. Producing the input, and keeping it consistent between
  builds, is up to you.
