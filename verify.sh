#!/bin/bash
# 默认仅运行隔离的模拟测试，不读取外部图集、不发出 USB 写入指令。
set -euo pipefail
cd "$(dirname "$0")"
unset VERIFY_LOCAL_CUBE VERIFY_S9_CUBE READ_LIBRARY READ_TEXTURES QA
for step in check photo-check s5-check card-browser-check timeline-check interaction model; do
  echo "== $step =="
  bash "native/$step.sh"
done
