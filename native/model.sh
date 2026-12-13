#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/_build/native"
mkdir -p "$work/angles"
home=$(mktemp -d "$work/model.XXXXXX")
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" MACOSX_DEPLOYMENT_TARGET=13.0
swiftc -module-cache-path "$work/modules" native/Sources/Engine/*.swift native/Sources/Studio/{S9Geometry,S9Materials,CameraHardware,CameraMechanics}.swift native/Tests/Model.swift -o "$work/model"
"$work/model" "$work/angles"
if [[ "${1:-}" == "--movie" ]]; then
    "$work/model" "$work/angles" --movie | ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgba -s 1440x900 -r 30 -i - \
        -c:v libx264 -crf 16 -preset veryfast -pix_fmt yuv420p -movflags +faststart "$work/angles/CameraKit.mp4"
fi
