"""Checks a receipt created in CI from the IntegrationFixture/ReceiptSample result bundle.

Usage: python3 scripts/check-integration-receipt.py <receipt.json>
"""
import getpass
import json
import os
import socket
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    text = f.read()
receipt = json.loads(text)


def value(field, name):
    if not field.get("available"):
        sys.exit(f"{name} is unavailable: {field.get('reason')}")
    return field["value"]


build = receipt["build"]
tests = receipt["tests"]
failures = []


def expect(condition, message):
    if not condition:
        failures.append(message)


expect(receipt["schemaVersion"] == "1.0", "schemaVersion")
expect(value(build["status"], "build.status") == "succeeded", "build status should be succeeded")
expect(value(build["durationMilliseconds"], "build.durationMilliseconds") > 0, "build duration")
expect(value(build["errorCount"], "build.errorCount") == 0, "no build errors")
warnings = value(build["warnings"], "build.warnings")
expect(value(build["warningCount"], "build.warningCount") >= 1, "at least one warning")
expect(
    any(w.get("file") == "Sources/ReceiptSample/Sample.swift" and "unused" in w["message"] for w in warnings),
    "the deliberate warning, with a path relative to --source-root",
)
expect(value(tests["result"], "tests.result") == "Failed", "test result should be Failed")
expect(value(tests["failedCount"], "tests.failedCount") == 1, "one failed test")
expect(value(tests["passedCount"], "tests.passedCount") == 1, "one passed test")
expect(value(tests["skippedCount"], "tests.skippedCount") == 1, "one skipped test")
expect(value(tests["expectedFailureCount"], "tests.expectedFailureCount") == 1, "one expected failure")
expect(value(tests["durationMilliseconds"], "tests.durationMilliseconds") >= 0, "test duration")
failed = value(tests["failedTests"], "tests.failedTests")
expect(len(failed) == 1 and failed[0].endswith("testDeliberateFailure()"), f"failed test list: {failed}")

# Nothing identifying the machine may appear.
sensitive = [os.environ["HOME"], getpass.getuser(), socket.gethostname().split(".")[0], "DerivedData"]
if os.environ.get("RUNNER_TEMP"):
    sensitive.append(os.environ["RUNNER_TEMP"])
if os.environ.get("GITHUB_WORKSPACE"):
    sensitive.append(os.environ["GITHUB_WORKSPACE"])
for s in sensitive:
    expect(s not in text, f"receipt contains a sensitive value ({len(s)} characters)")

if failures:
    print(text)
    sys.exit("integration receipt check failed:\n- " + "\n- ".join(failures))
print("integration receipt check passed")
