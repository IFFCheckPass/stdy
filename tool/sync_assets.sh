#!/usr/bin/env bash
# 把 core 包的共享资产复制到 App 的 assets 目录。
# 权威副本：packages/core/assets/（core 单元测试与鸿蒙 ArkTS 端都读它）
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assets
cp packages/core/assets/pinyin_dict.json assets/pinyin_dict.json
echo "已同步: assets/pinyin_dict.json"
