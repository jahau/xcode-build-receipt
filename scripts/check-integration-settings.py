"""Checks a build settings snapshot created in CI from the real output of
`xcodebuild -showBuildSettings -json` for IntegrationFixture/ReceiptSample (Debug and Release).

Usage: python3 scripts/check-integration-settings.py <snapshot.json>
"""
import getpass
import json
import os
import socket
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()
snapshot = json.loads(text)
failures = []


def expect(condition, message):
    if not condition:
        failures.append(message)


expect(snapshot["format"] == "xcode-build-settings", "format")
expect(snapshot["formatVersion"] == "1.0", "formatVersion")
entries = {(e["target"], e["configuration"]): e["settings"] for e in snapshot["entries"]}
for configuration in ["Debug", "Release"]:
    settings = entries.get(("ReceiptSample", configuration))
    expect(settings is not None, f"ReceiptSample ({configuration}) is in the snapshot")
    if settings is None:
        continue
    expect(settings.get("MACOSX_DEPLOYMENT_TARGET", "").startswith("13"), f"{configuration}: MACOSX_DEPLOYMENT_TARGET is 13.x")
    expect(settings.get("SDK_NAME", "").startswith("macosx"), f"{configuration}: SDK_NAME is a macOS SDK")
    expect("SWIFT_VERSION" in settings, f"{configuration}: SWIFT_VERSION is recorded")
    expect("ARCHS" in settings, f"{configuration}: ARCHS is recorded")
    sdkroot = settings.get("SDKROOT", "")
    expect(sdkroot == "macosx" or sdkroot.startswith("<path>/"), f"{configuration}: SDKROOT is redacted ({sdkroot})")
    for name in settings:
        expect(name in snapshot["settingNames"], f"{configuration}: {name} is a supported setting")

# Nothing identifying the machine may appear.
sensitive = [os.environ["HOME"], "/Users/", "/Applications/", getpass.getuser(), socket.gethostname().split(".")[0], "DerivedData"]
if os.environ.get("RUNNER_TEMP"):
    sensitive.append(os.environ["RUNNER_TEMP"])
if os.environ.get("GITHUB_WORKSPACE"):
    sensitive.append(os.environ["GITHUB_WORKSPACE"])
for s in sensitive:
    expect(s not in text, f"snapshot contains a sensitive value ({len(s)} characters)")

print(text)
if failures:
    sys.exit("integration settings check failed:\n- " + "\n- ".join(failures))
print("integration settings check passed")
