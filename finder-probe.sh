#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./Finder/build-finder.sh
identity="$(signing_identity)"

# Isolate this experiment from the installed app and its Launch Services registration.
root="$PWD/build/FinderProbe"
mkdir -p "$root/Finder Test"
stage="$(mktemp -d "$root/.build.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
name="notdot Finder Test"
identifier="local.mouse-scroll.MouseScroll.FinderTest"
app="$stage/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
plutil -replace CFBundleDisplayName -string "$name" "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$identifier" "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string FinderTest "$app/Contents/Info.plist"
plutil -replace CFBundleName -string FinderTest "$app/Contents/Info.plist"

build_finder "$app" "$stage" "$identity" "$(uname -m)"
xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macosx13.0" -module-cache-path "$stage/ModuleCache" \
    Finder/Probe/main.swift -o "$app/Contents/MacOS/FinderTest"
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --strict --deep -R="identifier \"$identifier\" and certificate leaf = H\"$identity\"" "$app"
if [[ -d "$root/$name.app" ]]; then
    mv "$root/$name.app" "$stage/previous.app"
fi
mv "$app" "$root/"
printf 'Готово: %s\n' "$root/$name.app"
