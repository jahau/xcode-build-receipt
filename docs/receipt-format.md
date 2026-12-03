# Receipt format (schema 1.0)

A receipt is a UTF-8 JSON object with sorted keys, two-space indentation and a trailing newline.
The same inputs always produce the same bytes: there are no timestamps of when the receipt was
made, and lists are sorted.

```json
{
  "build" : { ... },
  "label" : "main@4f2c1d0",
  "schemaVersion" : "1.0",
  "source" : {
    "bundleName" : "WeatherApp-main.xcresult",
    "xcresulttoolVersion" : { "available" : true, "value" : "24053 (format 3.56)" }
  },
  "tests" : { ... },
  "tool" : { "name" : "xcode-build-receipt", "version" : "0.1.0" }
}
```

## Fields that may be unavailable

Every value taken from the bundle is wrapped:

```json
{ "available" : true, "value" : 2 }
{ "available" : false, "reason" : "build-results has no analyzerWarningCount" }
```

A field is unavailable when xcresulttool could not read that part of the bundle (for example, a
bundle from `xcodebuild build` has no test results), when the output did not contain the field, or
when the field had an unexpected type (a count that is not a non-negative whole number, an end time
before the start time). Values are never derived from other values: if the summary has no
`skippedTests`, the receipt does not compute it from the other counts.

## `build`

From `xcrun xcresulttool get build-results`.

| Field | Type | Source |
|---|---|---|
| `action` | string | `actionTitle` (redacted) |
| `status` | string | `status`, for example `succeeded` or `failed` |
| `durationMilliseconds` | integer | `endTime - startTime`, rounded to milliseconds |
| `warningCount`, `errorCount`, `analyzerWarningCount` | integer | the counts as Xcode reports them |
| `warnings`, `errors`, `analyzerWarnings` | list of issues | at most 1000 of each, sorted by file, line, type and message |
| `destination` | object | `platform`, `architecture`, `osVersion`, `modelName`; `deviceName` and `deviceId` are dropped |

An issue has `issueType`, `message` (redacted, single line, at most 500 characters), and when Xcode
provides them `target`, `file` (relative to `--source-root`, or `<path>/<file name>`) and `line`
(1-based; xcresulttool's line numbers are 0-based and are converted).

## `tests`

From `xcrun xcresulttool get test-results summary` and `get test-results tests`.

| Field | Type | Source |
|---|---|---|
| `result` | string | summary `result`, for example `Passed` or `Failed` |
| `totalCount` | integer | summary `totalTestCount` |
| `passedCount`, `failedCount`, `skippedCount`, `expectedFailureCount` | integer | summary `passedTests`, `failedTests`, `skippedTests`, `expectedFailures` |
| `durationMilliseconds` | integer | summary `finishTime - startTime` |
| `failedTests` | list of strings | `nodeIdentifier` of every test case node whose result is `Failed`, sorted |
| `devices` | list of objects | the test run's devices, without names or identifiers |

Failure messages, test activities, attachments, logs, insights and the environment description are
not recorded.

## Compatibility

`schemaVersion` changes when the format changes. Readers reject other versions with a clear
message instead of guessing. Within a major version, fields may be added; an existing field never
changes its meaning or type.
