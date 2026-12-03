# Demo: comparing a pull request build with main

A synthetic iOS app, WeatherApp, built and tested in CI twice: on `main` and on pull request 128,
which adds a rate limiter. The `base/` and `head/` folders contain what `xcresulttool` prints for
`get build-results`, `get test-results summary` and `get test-results tests`. The data is invented
but has the shape of real Xcode 16+ output, including the kind of information receipts must not
leak: absolute paths under `/Users/demo`, a DerivedData path, a signing identity with a team ID, a
provisioning-profile UUID and a simulator device identifier.

The receipts were created as if by:

```console
xcode-build-receipt create WeatherApp-main.xcresult --label main@4f2c1d0 \
  --source-root /Users/demo/Projects/WeatherApp --output base.receipt.json
xcode-build-receipt create WeatherApp-pr-128.xcresult --label pr-128@9b8e7a6 \
  --source-root /Users/demo/Projects/WeatherApp --output head.receipt.json
xcode-build-receipt compare base.receipt.json head.receipt.json --output comparison.md
```

Results:

- [base.receipt.json](base.receipt.json) and [head.receipt.json](head.receipt.json): note the
  relative paths, `<signing identity>` in place of the identity and its team ID, `<uuid>` in place
  of the provisioning profile, and no device identifier. The base build predates analyzer runs and its summary has no expected-failure count,
  so those fields are unavailable rather than zero.
- [comparison.md](comparison.md): two new warnings and one analyzer warning, a slower build, and
  two newly failing tests. With `--fail-on-regression` the exit code would be 1.

`ExampleTests` in the test suite recreates all three files through the real parser and redactor
(with a fake `xcrun`) and fails if they differ by a single byte. After an intended change, run
`UPDATE_EXAMPLES=1 swift test` to regenerate them.
