# Build receipt comparison

Base: **main@4f2c1d0** (WeatherApp\-main\.xcresult), head: **pr\-128@9b8e7a6** (WeatherApp\-pr\-128\.xcresult)

| | main@4f2c1d0 | pr\-128@9b8e7a6 | Change |
|---|---:|---:|---:|
| Build status | succeeded | succeeded | same |
| Build duration | 84.3 s | 97.6 s | +13.4 s (+15.8%) |
| Errors | 0 | 0 | 0 |
| Warnings | 2 | 4 | +2 |
| Analyzer warnings | unavailable | 1 | n/a |
| Test result | Passed | Failed | changed |
| Tests | 48 | 51 | +3 |
| Passed | 47 | 48 | +1 |
| Failed | 0 | 2 | +2 |
| Skipped | 1 | 1 | 0 |
| Expected failures | unavailable | 0 | n/a |
| Test duration | 41.5 s | 49.8 s | +8.3 s (+19.9%) |

## Build issues

**New warnings** (2)

- unknown file \[WeatherApp\]: Signing for \"WeatherApp\" uses \"&lt;signing identity&gt;\" with provisioning profile &lt;uuid&gt; from &lt;path&gt;/entitlements\.plist
- Packages/WeatherKit/Sources/RateLimiter\.swift:23 \[WeatherKit\]: Capture of 'self' with non\-sendable type 'RateLimiter' in a '@Sendable' closure

Changes in analyzer warnings are unavailable (see below).

## Tests

**Newly failing** (2)

- CacheTests/testExpiry\(\)
- RateLimiterTests/testRejectsEleventhRequest\(\)

## Unavailable data

These fields were not in the result bundles. They are shown as unavailable rather than estimated.

- main@4f2c1d0, analyzer warning count: build\-results has no analyzerWarningCount
- main@4f2c1d0, analyzer warnings: build\-results has no analyzerWarnings
- main@4f2c1d0, expected failures: test\-results summary has no expectedFailures

Durations are wall-clock times recorded by Xcode and vary between machines and runs.
