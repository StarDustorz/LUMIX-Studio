#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/_build/native"
mkdir -p "$work"
stage=$(mktemp -d "$work/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/LUMIX Studio.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
swiftc -j 4 -parse-as-library -module-name LumixStudio -target "$(uname -m)-apple-macos13.0" -module-cache-path "$work/modules" \
    -Osize native/Sources/{Engine,Studio}/*.swift -o "$app/Contents/MacOS/LumixStudio"
strip -x "$app/Contents/MacOS/LumixStudio"
(cd native/Sources/Fonts && shasum -a 256 -c SHA256SUMS)
ditto native/Notices "$app/Contents/Resources/Notices"
ditto native/Sources/Fonts "$app/Contents/Resources/Fonts"
swiftc -module-cache-path "$work/modules" native/Tools/PackFonts.swift -o "$stage/packFonts"
"$stage/packFonts" "$app/Contents/Resources/Fonts/"*/*.[ot]tf
cp native/Info.plist "$app/Contents/"
mkdir -p "$stage/Lumix.iconset"
swiftc -module-cache-path "$work/modules" native/Tools/Icon.swift -o "$stage/makeIcon"
"$stage/makeIcon" "$stage/Lumix.iconset"
iconutil -c icns "$stage/Lumix.iconset" -o "$app/Contents/Resources/StudioCamera.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
# 保存曾被旧草稿引用的资源，避免更新应用包时移除唯一副本。
prior="$work/LUMIX Studio.app/Contents/Resources/alpine.jpg"
if [[ -f "$prior" ]]; then
    mkdir -p "$work/before-interaction"
    cp -n "$prior" "$work/before-interaction/alpine.jpg"
fi
if [[ -d "$work/LUMIX Studio.app" ]]; then mv "$work/LUMIX Studio.app" "$stage/previous.app"; fi
mv "$app" "$work/LUMIX Studio.app"
echo "$work/LUMIX Studio.app"
