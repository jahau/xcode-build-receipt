# Demo: build settings drift between main and a pull request

The synthetic iOS app WeatherApp from [../synthetic-build](../synthetic-build), with the targets
WeatherApp, WeatherKit and WeatherAppTests. Pull request 131 moves the project from Xcode 16.2 to
Xcode 26.0 and also:

- raises the app's iOS deployment target from 17.0 to 18.0;
- moves WeatherKit to the Swift 6 language mode (dropping `SWIFT_STRICT_CONCURRENCY`);
- builds the app's Release configuration with `-Osize` and, by mistake, without a dSYM;
- builds WeatherKit's Release configuration for the active architecture only (also a mistake);
- switches the app's Release signing to manual with a provisioning profile and a distribution
  identity;
- adds a WeatherWidget extension.

`base/` and `head/` contain what `xcodebuild -showBuildSettings -json -configuration Debug` and
`-configuration Release` print, trimmed to about fifty settings per target. The data is invented
but has the real shape, including what snapshots must not leak: `HOME`, `USER`, project and
DerivedData paths under `/Users/demo`, Xcode paths, bundle identifiers, a signing identity, a team
ID and a provisioning profile name with a UUID.

The snapshots and the report were created as if by:

```console
xcode-build-receipt create-settings base/debug.json base/release.json --label main@4f2c1d0 \
  --output base.settings.json
xcode-build-receipt create-settings head/debug.json head/release.json --label pr-131@2d9e6f1 \
  --output head.settings.json
xcode-build-receipt compare-settings base.settings.json head.settings.json --output drift.md
```

Results:

- [base.settings.json](base.settings.json) and [head.settings.json](head.settings.json): only
  the supported settings, sorted by target and configuration. `SDKROOT` keeps only the SDK's file
  name, and signing values are `<signing identity>`, `<team id>` and `<provisioning profile>`.
- [drift.md](drift.md): the highlights explain each change. The new Xcode accounts for the SDK and
  Xcode rows in every target; the other rows are the pull request's own changes. The switch from
  a development to a distribution identity is not shown, because signing values are not recorded.
  WeatherWidget is listed as only in head. With `--fail-on-drift` the exit code would be 1.

`ExampleTests` recreates the three files through the real reader, redactor and report and fails if
they differ by a single byte. After an intended change, run `UPDATE_EXAMPLES=1 swift test` to
regenerate them.
