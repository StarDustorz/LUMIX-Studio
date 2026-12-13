#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/_build/native"
mkdir -p "$work/modules"
home=$(mktemp -d "$work/photo-check.XXXXXX")
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" MACOSX_DEPLOYMENT_TARGET=13.0
swiftc -j 4 -module-cache-path "$work/modules" native/Sources/Engine/*.swift native/Sources/Studio/{S9Geometry,S9Materials,CameraHardware,CameraMechanics}.swift native/Tests/PhotoRecoveryCheck.swift -o "$home/check"
"$home/check" "$home"
