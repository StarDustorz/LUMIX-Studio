#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/_build/native"
mkdir -p "$work/modules"
home=$(mktemp -d "$work/s5-check.XXXXXX")
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" MACOSX_DEPLOYMENT_TARGET=13.0
views=()
for source in native/Sources/Studio/*.swift; do
  [[ "$source" == */StudioApp.swift ]] || views+=("$source")
done
swiftc -j 5 -module-cache-path "$work/modules" native/Sources/Engine/*.swift "${views[@]}" native/Tests/S5LibraryCheck.swift -o "$home/test"
"$home/test"
if [[ $# -gt 0 ]]; then
  other=$(mktemp -d "$home/s5-check.XXXXXX")
  HOME="$other" CFFIXED_USER_HOME="$other" "$home/test" "$1"
fi
