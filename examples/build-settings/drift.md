# Build settings drift

Base: **main@4f2c1d0**, head: **pr\-131@2d9e6f1**

41 setting changes in 6 of 6 target configurations present in both; 0 only in base, 2 only in head. 33 supported settings compared.

## Summary

| Category | Changes | Settings |
|---|---:|---|
| Deployment targets | 2 | `IPHONEOS_DEPLOYMENT_TARGET` |
| Swift | 4 | `SWIFT_VERSION`, `SWIFT_STRICT_CONCURRENCY` |
| Optimization | 2 | `SWIFT_OPTIMIZATION_LEVEL`, `DEBUG_INFORMATION_FORMAT` |
| SDK | 18 | `SDKROOT`, `SDK_NAME`, `SDK_VERSION` |
| Architectures | 1 | `ONLY_ACTIVE_ARCH` |
| Signing (redacted) | 2 | `CODE_SIGN_STYLE`, `PROVISIONING_PROFILE_SPECIFIER` |
| Xcode | 12 | `XCODE_VERSION_ACTUAL`, `XCODE_PRODUCT_BUILD_VERSION` |

## Highlights

### Deployment targets

`IPHONEOS_DEPLOYMENT_TARGET`: The oldest iOS version the target runs on. Raising it drops support for older devices; lowering it needs availability checks for newer APIs.

- raised from 17\.0 to 18\.0 in WeatherApp (Debug), WeatherApp (Release)

### Swift

`SWIFT_VERSION`: The Swift language mode. A newer mode enables stricter checking (Swift 6 enforces data-race safety) and can turn warnings into errors.

- raised from 5\.0 to 6\.0 in WeatherKit (Debug), WeatherKit (Release)

`SWIFT_STRICT_CONCURRENCY`: How strictly concurrency is checked in the Swift 5 language mode (minimal, targeted or complete).

- removed (was complete) in WeatherKit (Debug), WeatherKit (Release)

### Optimization

`SWIFT_OPTIMIZATION_LEVEL`: Swift optimization: -Onone for debugging, -O for speed, -Osize for size. Affects run-time performance, binary size, debugging and build time.

- changed from \-O to \-Osize in WeatherApp (Release)

`DEBUG_INFORMATION_FORMAT`: dwarf or dwarf-with-dsym. Without a dSYM, crash reports from release builds cannot be symbolicated.

- changed from dwarf\-with\-dsym to dwarf in WeatherApp (Release)

### SDK

`SDKROOT`: The base SDK. Absolute paths keep only the SDK's file name.

- changed from &lt;path&gt;/iPhoneOS18\.2\.sdk to &lt;path&gt;/iPhoneOS26\.0\.sdk in WeatherApp (Debug), WeatherApp (Release), WeatherAppTests (Debug), WeatherAppTests (Release), WeatherKit (Debug), WeatherKit (Release)

`SDK_NAME`: The SDK the target is built with, including its version. A newer SDK adds APIs and deprecations and can change default behavior of apps linked against it.

- changed from iphoneos18\.2 to iphoneos26\.0 in WeatherApp (Debug), WeatherApp (Release), WeatherAppTests (Debug), WeatherAppTests (Release), WeatherKit (Debug), WeatherKit (Release)

`SDK_VERSION`: The version of the SDK the target is built with.

- raised from 18\.2 to 26\.0 in WeatherApp (Debug), WeatherApp (Release), WeatherAppTests (Debug), WeatherAppTests (Release), WeatherKit (Debug), WeatherKit (Release)

### Architectures

`ONLY_ACTIVE_ARCH`: YES builds only for the machine or device in use. Usually YES for Debug and NO for Release; YES in a release build can ship a binary that is missing architectures.

- changed from NO to YES in WeatherKit (Release)

### Signing (redacted)

`CODE_SIGN_STYLE`: Automatic or Manual code signing.

- changed from Automatic to Manual in WeatherApp (Release)

`PROVISIONING_PROFILE_SPECIFIER`: The provisioning profile. Its value is never recorded; only whether it is set is compared.

- set to &lt;provisioning profile&gt; in WeatherApp (Release)

### Xcode

`XCODE_VERSION_ACTUAL`: The version of the Xcode that resolved the settings (for example 1620 for Xcode 16.2). A different Xcode often explains SDK changes.

- changed from 1620 to 2600 in WeatherApp (Debug), WeatherApp (Release), WeatherAppTests (Debug), WeatherAppTests (Release), WeatherKit (Debug), WeatherKit (Release)

`XCODE_PRODUCT_BUILD_VERSION`: The build number of the Xcode that resolved the settings.

- changed from 16C5032a to 17A324 in WeatherApp (Debug), WeatherApp (Release), WeatherAppTests (Debug), WeatherAppTests (Release), WeatherKit (Debug), WeatherKit (Release)

## Targets and configurations

| Target | Configuration | Status |
|---|---|---|
| WeatherApp | Debug | 6 changes |
| WeatherApp | Release | 10 changes |
| WeatherAppTests | Debug | 5 changes |
| WeatherAppTests | Release | 5 changes |
| WeatherKit | Debug | 7 changes |
| WeatherKit | Release | 8 changes |
| WeatherWidget | Debug | only in head |
| WeatherWidget | Release | only in head |

## Changes by target

### WeatherApp (Debug)

| Setting | main@4f2c1d0 | pr\-131@2d9e6f1 | Change |
|---|---|---|---|
| `IPHONEOS_DEPLOYMENT_TARGET` | 17\.0 | 18\.0 | raised |
| `SDKROOT` | &lt;path&gt;/iPhoneOS18\.2\.sdk | &lt;path&gt;/iPhoneOS26\.0\.sdk | changed |
| `SDK_NAME` | iphoneos18\.2 | iphoneos26\.0 | changed |
| `SDK_VERSION` | 18\.2 | 26\.0 | raised |
| `XCODE_VERSION_ACTUAL` | 1620 | 2600 | changed |
| `XCODE_PRODUCT_BUILD_VERSION` | 16C5032a | 17A324 | changed |

### WeatherApp (Release)

| Setting | main@4f2c1d0 | pr\-131@2d9e6f1 | Change |
|---|---|---|---|
| `IPHONEOS_DEPLOYMENT_TARGET` | 17\.0 | 18\.0 | raised |
| `SWIFT_OPTIMIZATION_LEVEL` | \-O | \-Osize | changed |
| `DEBUG_INFORMATION_FORMAT` | dwarf\-with\-dsym | dwarf | changed |
| `SDKROOT` | &lt;path&gt;/iPhoneOS18\.2\.sdk | &lt;path&gt;/iPhoneOS26\.0\.sdk | changed |
| `SDK_NAME` | iphoneos18\.2 | iphoneos26\.0 | changed |
| `SDK_VERSION` | 18\.2 | 26\.0 | raised |
| `CODE_SIGN_STYLE` | Automatic | Manual | changed |
| `PROVISIONING_PROFILE_SPECIFIER` | not set | &lt;provisioning profile&gt; | added |
| `XCODE_VERSION_ACTUAL` | 1620 | 2600 | changed |
| `XCODE_PRODUCT_BUILD_VERSION` | 16C5032a | 17A324 | changed |

### WeatherAppTests (Debug)

| Setting | main@4f2c1d0 | pr\-131@2d9e6f1 | Change |
|---|---|---|---|
| `SDKROOT` | &lt;path&gt;/iPhoneOS18\.2\.sdk | &lt;path&gt;/iPhoneOS26\.0\.sdk | changed |
| `SDK_NAME` | iphoneos18\.2 | iphoneos26\.0 | changed |
| `SDK_VERSION` | 18\.2 | 26\.0 | raised |
| `XCODE_VERSION_ACTUAL` | 1620 | 2600 | changed |
| `XCODE_PRODUCT_BUILD_VERSION` | 16C5032a | 17A324 | changed |

### WeatherAppTests (Release)

| Setting | main@4f2c1d0 | pr\-131@2d9e6f1 | Change |
|---|---|---|---|
| `SDKROOT` | &lt;path&gt;/iPhoneOS18\.2\.sdk | &lt;path&gt;/iPhoneOS26\.0\.sdk | changed |
| `SDK_NAME` | iphoneos18\.2 | iphoneos26\.0 | changed |
| `SDK_VERSION` | 18\.2 | 26\.0 | raised |
| `XCODE_VERSION_ACTUAL` | 1620 | 2600 | changed |
| `XCODE_PRODUCT_BUILD_VERSION` | 16C5032a | 17A324 | changed |

### WeatherKit (Debug)

| Setting | main@4f2c1d0 | pr\-131@2d9e6f1 | Change |
|---|---|---|---|
| `SWIFT_VERSION` | 5\.0 | 6\.0 | raised |
| `SWIFT_STRICT_CONCURRENCY` | complete | not set | removed |
| `SDKROOT` | &lt;path&gt;/iPhoneOS18\.2\.sdk | &lt;path&gt;/iPhoneOS26\.0\.sdk | changed |
| `SDK_NAME` | iphoneos18\.2 | iphoneos26\.0 | changed |
| `SDK_VERSION` | 18\.2 | 26\.0 | raised |
| `XCODE_VERSION_ACTUAL` | 1620 | 2600 | changed |
| `XCODE_PRODUCT_BUILD_VERSION` | 16C5032a | 17A324 | changed |

### WeatherKit (Release)

| Setting | main@4f2c1d0 | pr\-131@2d9e6f1 | Change |
|---|---|---|---|
| `SWIFT_VERSION` | 5\.0 | 6\.0 | raised |
| `SWIFT_STRICT_CONCURRENCY` | complete | not set | removed |
| `SDKROOT` | &lt;path&gt;/iPhoneOS18\.2\.sdk | &lt;path&gt;/iPhoneOS26\.0\.sdk | changed |
| `SDK_NAME` | iphoneos18\.2 | iphoneos26\.0 | changed |
| `SDK_VERSION` | 18\.2 | 26\.0 | raised |
| `ONLY_ACTIVE_ARCH` | NO | YES | changed |
| `XCODE_VERSION_ACTUAL` | 1620 | 2600 | changed |
| `XCODE_PRODUCT_BUILD_VERSION` | 16C5032a | 17A324 | changed |

## Notes

- Only the 33 supported settings are compared; all other build settings are ignored. A setting that is missing and one that is empty are both shown as not set.
- Target configurations in only one snapshot are listed but their settings are not compared.
- Values are redacted: absolute paths keep only their last component, and signing identities, team IDs and provisioning profiles are compared only as set or not set.
