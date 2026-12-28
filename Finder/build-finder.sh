# The XPC service pins the extension's signing certificate by fingerprint.
signing_identity() {
    local identity="${NOTDOT_SIGN_IDENTITY:-}"
    if [[ -z "$identity" && -f .signing-identity ]]; then
        identity="$(<.signing-identity)"
    fi
    if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
        echo "Укажите SHA-1 сертификата подписи в NOTDOT_SIGN_IDENTITY или .signing-identity. См. CONTRIBUTING.md." >&2
        return 1
    fi
    printf '%s\n' "$identity"
}

build_finder() {
    local host="$1" work="$2" signer="$3"
    shift 3
    local plugin="$host/Contents/PlugIns/NotdotFinder.appex"
    local service="$plugin/Contents/XPCServices/FinderActions.xpc"
    local id version key arch part file
    local flags=() plugins=() services=()
    id="$(plutil -extract CFBundleIdentifier raw "$host/Contents/Info.plist").Finder"
    mkdir -p "$plugin/Contents/MacOS" "$service/Contents/MacOS" "$service/Contents/Resources"
    cp Finder/Extension/Info.plist "$plugin/Contents/"
    cp Finder/Service/Info.plist "$service/Contents/"
    cp Finder/Service/Templates/Blank.{docx,xlsx,pptx} "$service/Contents/Resources/"
    plutil -replace CFBundleIdentifier -string "$id" "$plugin/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string "$id.Actions" "$service/Contents/Info.plist"
    plutil -insert FinderClientRequirement -string "identifier \"$id\" and certificate leaf = H\"$signer\"" \
        "$service/Contents/Info.plist"
    for key in CFBundleVersion CFBundleShortVersionString; do
        version="$(plutil -extract "$key" raw "$host/Contents/Info.plist")"
        for part in "$plugin" "$service"; do
            plutil -replace "$key" -string "$version" "$part/Contents/Info.plist"
        done
    done
    for arch in "$@"; do
        flags=(-O -warnings-as-errors -target "$arch-apple-macosx13.0" -module-cache-path "$work/ModuleCache")
        xcrun swiftc "${flags[@]}" -application-extension -parse-as-library -module-name NotdotFinder \
            -Xlinker -e -Xlinker _NSExtensionMain -framework Foundation \
            Finder/FinderCommand.swift Finder/Extension/*.swift -o "$work/NotdotFinder-$arch"
        xcrun swiftc "${flags[@]}" -module-name FinderActionsService Finder/FinderCommand.swift \
            Finder/Service/*.swift -o "$work/FinderActions-$arch"
        plugins+=("$work/NotdotFinder-$arch")
        services+=("$work/FinderActions-$arch")
    done
    xcrun lipo -create "${plugins[@]}" -output "$plugin/Contents/MacOS/NotdotFinder"
    xcrun lipo -create "${services[@]}" -output "$service/Contents/MacOS/FinderActions"
    codesign --force --sign "$signer" --timestamp=none "$service"
    codesign --force --sign "$signer" --timestamp=none --entitlements Finder/Extension/Finder.entitlements "$plugin"
    for part in "$service" "$plugin"; do
        file="$(plutil -extract CFBundleIdentifier raw "$part/Contents/Info.plist")"
        codesign --verify --strict --all-architectures \
            -R="identifier \"$file\" and certificate leaf = H\"$signer\"" "$part"
    done
}
