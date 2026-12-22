#!/bin/bash
# Builds Vela without signing it and packages build/Vela.ipa for ESign to sign.
set -euo pipefail
cd "$(dirname "$0")/.."

build_dir="$PWD/build"
app="$build_dir/DerivedData/Build/Products/Release-iphoneos/Vela.app"

fail() {
    echo "::error::$1"
    exit 1
}

beautify() {
    if command -v xcbeautify > /dev/null; then
        xcbeautify --renderer github-actions
    else
        cat
    fi
}

rm -rf "$build_dir"
mkdir -p "$build_dir/Payload"
xcodegen generate --spec project.yml

xcodebuild build \
    -project Vela.xcodeproj \
    -scheme Vela \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$build_dir/DerivedData" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" \
    2>&1 | tee "$build_dir/xcodebuild.log" | beautify

# Catch a bad package here instead of on the phone.
plist="$app/Info.plist"
[[ -f "$app/Vela" && -f "$plist" ]] || fail "The build finished without producing Vela.app."

architectures="$(lipo -archs "$app/Vela")"
[[ "$architectures" == "arm64" ]] || fail "Expected an arm64 app, but got: $architectures"

background_modes="$(/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$plist" || true)"
[[ "$background_modes" == *audio* ]] || fail "Background audio is missing from the built Info.plist."

for icon in AppIcon-Winter AppIcon-Blue; do
    /usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundleAlternateIcons:$icon" "$plist" > /dev/null \
        || fail "$icon is missing from the built Info.plist."
done

cp -R "$app" "$build_dir/Payload/"
(cd "$build_dir" && zip -qry Vela.ipa Payload)
echo "Built $build_dir/Vela.ipa ($(du -h "$build_dir/Vela.ipa" | cut -f1 | tr -d ' '))"
