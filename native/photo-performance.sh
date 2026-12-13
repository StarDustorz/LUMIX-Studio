#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/_build/native"
mkdir -p "$work/modules"
run=$(mktemp -d "$work/photos23.XXXXXX")
trap 'rm -rf "$run"' EXIT
export HOME="$run/home" CFFIXED_USER_HOME="$run/home" MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p "$HOME"
views=()
for source in native/Sources/Studio/*.swift; do
  [[ "$source" == */StudioApp.swift ]] || views+=("$source")
done
swiftc "${SWIFT_OPT:--O}" -j 4 -module-cache-path "$work/modules" native/Sources/Engine/*.swift "${views[@]}" native/Tests/PhotoPerformance.swift -o "$run/bench"
for n in 879 10000 100000; do
    "$run/bench" "$n" "$run/photos"
done

"$run/bench" 10000 "$run/photos" --timeline
