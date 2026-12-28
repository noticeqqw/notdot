#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/build"

app=notdot.app
image=notdot.dmg
codesign --verify --strict --deep --all-architectures "$app"
archs="$(xcrun lipo -archs "$app/Contents/MacOS/notdot")"
for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || { echo "В сборке нет $arch" >&2; exit 1; }
done

scratch="$(mktemp -d "$PWD/.package.XXXXXX")"
mount="$scratch/mounted"
cleanup() {
    if [[ -d "$mount" ]]; then
        hdiutil detach -quiet "$mount" || return 1
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT

folder="$scratch/notdot"
mkdir "$folder"
ditto --noextattr --norsrc "$app" "$folder/$app"
ln -s /Applications "$folder/Applications"
# A Finder window layout for this volume only. No Finder automation is required.
cp ../Resources/DMGLayout "$folder/.DS_Store"
hdiutil create -quiet -fs HFS+ -format UDZO -volname notdot -srcfolder "$folder" "$scratch/$image"
hdiutil verify -quiet "$scratch/$image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$scratch/$image"
[[ "$(readlink "$mount/Applications")" == /Applications ]]
codesign --verify --strict --deep --all-architectures "$mount/$app"
diff -qr "$app" "$mount/$app"
hdiutil detach -quiet "$mount"
mv "$scratch/$image" "$image"
shasum -a 256 "$image" | tee "$image.sha256"
