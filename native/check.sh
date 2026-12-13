#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/_build/native"
mkdir -p "$work"
home=$(mktemp -d "$work/test.XXXXXX")
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" MACOSX_DEPLOYMENT_TARGET=13.0
swiftc -module-cache-path "$work/modules" native/Sources/Engine/*.swift native/Sources/Studio/{S9Geometry,S9Materials,CameraHardware,CameraMechanics}.swift native/Tests/EngineTests/Check.swift -o "$work/check"
"$work/check" "$home/results"
mkdir -p "$work/proofs"
for img in "$home/results/"*.png; do
  if [[ "$(basename "$img")" != roundtrip.png ]]; then cp "$img" "$work/proofs/"; fi
done

# 传输回归单独编译，只包含内存设备，无 USB 枚举或真实相机写入。
swiftc -module-cache-path "$work/modules" native/Sources/Engine/*.swift native/Sources/Studio/{S9Writer,S9Geometry,S9Materials,CameraHardware,CameraMechanics}.swift native/Tests/S9BatchCheck.swift -o "$home/s9batch"
"$home/s9batch"
