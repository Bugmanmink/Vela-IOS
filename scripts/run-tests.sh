#!/bin/bash
# Runs the unit tests on the newest iPhone simulator this Mac has.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build
[[ -d Vela.xcodeproj ]] || xcodegen generate --spec project.yml

simulator="$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys

found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = tuple(int(part) for part in match.groups())
    found += [(version, device["udid"]) for device in devices if device["name"].startswith("iPhone")]
newest = max(found, default=None)
print(newest[1] if newest and newest[0] >= (26, 0) else "")
')"

if [[ -z "$simulator" ]]; then
    echo "::warning::This runner has no iPhone simulator with iOS 26 or later, so the tests were skipped."
    exit 0
fi

beautify() {
    if command -v xcbeautify > /dev/null; then
        xcbeautify --renderer github-actions
    else
        cat
    fi
}

xcodebuild test \
    -project Vela.xcodeproj \
    -scheme Vela \
    -destination "platform=iOS Simulator,id=$simulator" \
    -derivedDataPath build/TestDerivedData \
    CODE_SIGNING_ALLOWED=NO \
    2>&1 | tee build/tests.log | beautify
