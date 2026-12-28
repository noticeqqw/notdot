#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
source ./Finder/build-finder.sh
identity="$(signing_identity)"
build_dir="$PWD/build"
mkdir -p "$build_dir"
scratch="$(mktemp -d "$build_dir/.build.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

name="$(plutil -extract CFBundleDisplayName raw Info.plist)"
executable="$(plutil -extract CFBundleExecutable raw Info.plist)"
bundle="$scratch/$name.app"
destination="$build_dir/$name.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Resources/AppIcon.icns "$bundle/Contents/Resources/"
cp Info.plist "$bundle/Contents/Info.plist"
sdk="$(xcrun --sdk macosx --show-sdk-path)"

build_finder "$bundle" "$scratch" "$identity" arm64 x86_64

for arch in arm64 x86_64; do
    xcrun swiftc -O -warnings-as-errors -target "$arch-apple-macosx13.0" \
        -sdk "$sdk" -module-cache-path "$scratch/ModuleCache" \
        -o "$scratch/$executable-$arch" Sources/*.swift
done

xcrun lipo -create "$scratch/$executable-arm64" "$scratch/$executable-x86_64" \
    -output "$bundle/Contents/MacOS/$executable"
codesign --force --sign "$identity" --timestamp=none "$bundle"
codesign --verify --strict --all-architectures \
    -R="identifier \"local.mouse-scroll.MouseScroll\" and certificate leaf = H\"$identity\"" "$bundle"

if [[ -d "$destination" ]]; then
    mv "$destination" "$scratch/previous.app"
fi
mv "$bundle" "$destination"
printf 'Готово: %s\n' "$destination"
