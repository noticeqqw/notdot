#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
scratch="$(mktemp -d "$PWD/build/.tests.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
check=(-typecheck -warnings-as-errors -target "$(uname -m)-apple-macosx13.0" -module-cache-path "$scratch/ModuleCache")
xcrun swiftc "${check[@]}" Sources/*.swift
xcrun swiftc "${check[@]}" -application-extension -parse-as-library Finder/FinderCommand.swift Finder/Extension/*.swift
xcrun swiftc "${check[@]}" Finder/FinderCommand.swift Finder/Service/*.swift
xcrun swiftc "${check[@]}" Finder/Probe/main.swift

for component in ScrollWheel PointerSpeed ScreenClip CleanMyKeyboard ClipboardHistory WindowPlacement; do
    xcrun swiftc -O -warnings-as-errors -module-cache-path "$scratch/ModuleCache" \
        "Sources/$component.swift" "Tests/${component}Tests.swift" -o "$scratch/$component"
    "$scratch/$component"
done
xcrun swiftc -O -warnings-as-errors -module-cache-path "$scratch/ModuleCache" \
    Sources/GlobalShortcut.swift Sources/WindowPlacement.swift Sources/ShortcutStore.swift \
    Tests/GlobalShortcutTests.swift -o "$scratch/GlobalShortcut"
"$scratch/GlobalShortcut"
xcrun swiftc -O -warnings-as-errors -module-cache-path "$scratch/ModuleCache" \
    Finder/Extension/FinderContext.swift Finder/FinderCommand.swift \
    Finder/Service/FinderActions.swift Finder/Service/NewFile.swift Tests/FinderContextTests.swift \
    -o "$scratch/FinderContext"
"$scratch/FinderContext"
for template in Finder/Service/Templates/Blank.{docx,xlsx,pptx}; do
    unzip -tq "$template"
done
