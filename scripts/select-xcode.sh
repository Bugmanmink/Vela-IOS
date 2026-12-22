#!/bin/bash
# Picks an Xcode with the iOS 26 SDK or later and uses it for the rest of the job.
# Set VELA_XCODE (for example "27.1") to try a specific version first.
set -euo pipefail

minimum_sdk=26

find_xcode() {
    local version
    for version in ${VELA_XCODE:-} 27.2 27.1 27.0 27 26.6 26.5 26.4.1; do
        if [[ -d "/Applications/Xcode_${version}.app" ]]; then
            echo "/Applications/Xcode_${version}.app"
            return
        fi
    done
    # None of the known versions is here, so take the newest release that isn't a beta.
    find /Applications -maxdepth 1 -name 'Xcode*.app' ! -iname '*beta*' | sort -V | tail -n 1
}

xcode="$(find_xcode)"
if [[ -z "$xcode" ]]; then
    echo "::error::This runner has no Xcode. Run the workflow again with a different runner."
    exit 1
fi

export DEVELOPER_DIR="$xcode/Contents/Developer"
sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
if (( ${sdk%%.*} < minimum_sdk )); then
    echo "::error::$xcode has the iOS $sdk SDK, but Vela needs iOS $minimum_sdk or later."
    exit 1
fi

xcodebuild -version
echo "Using $xcode with the iOS $sdk SDK"

if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
    echo "ready=true" >> "$GITHUB_OUTPUT"
fi
