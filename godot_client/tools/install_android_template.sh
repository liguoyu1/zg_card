#!/usr/bin/env bash
# 安装 Android 自定义构建模板（AAB 必须走 Gradle，必须有这份模板）
#
#   ./tools/install_android_template.sh
#
# 背景：`godot --headless --install-android-build-template` 在无头模式下不会真的落盘，
# 所以这里直接从已安装的导出模板里解压，并补上 Godot 需要的两个标记：
#   1. android/build/            ← android_source.zip 的全部内容
#   2. android/.build_version    ← 内容必须是导出模板标识（4.7.2.stable）
# 缺 .build_version（或放错到 build/ 里）导出会报「版本信息不存在」。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-godot}"
VERSION="$("$GODOT" --version 2>/dev/null | head -1 | awk '{print $NF}')"   # 4.7.2.stable.official.ed1daf0bf
IDENT="$(echo "$VERSION" | cut -d. -f1-3)"                                  # 4.7.2
STATUS="$(echo "$VERSION" | cut -d. -f4)"                                   # stable
BUILD_ID="${IDENT}.${STATUS}"                                               # 4.7.2.stable

TPL_DIR="$HOME/Library/Application Support/Godot/export_templates/$BUILD_ID"
ZIP="$TPL_DIR/android_source.zip"
if [ ! -f "$ZIP" ]; then
  # 部分平台模板目录带完整版本号后缀，退一步按通配找
  ZIP="$(ls "$HOME/Library/Application Support/Godot/export_templates/"*/android_source.zip 2>/dev/null | tail -1)"
fi
[ -f "$ZIP" ] || { echo "✗ 找不到 android_source.zip，先在 Godot 里安装导出模板"; exit 1; }

echo "▸ 模板标识：$BUILD_ID"
echo "▸ 来源：$ZIP"

rm -rf android
mkdir -p android/build
unzip -q "$ZIP" -d android/build
printf '%s' "$BUILD_ID" > android/.build_version
# build/ 里也放一份，早期版本引擎从这个位置读
printf '%s' "$BUILD_ID" > android/build/.build_version
# 编辑器不索引这份模板（否则导出会把上次生成进模板的 pck 内容当项目资源递归再导）
: > android/build/.gdignore

echo "▸ 完成：android/build ($(du -sh android/build | cut -f1))"
echo "  下一步：./tools/build_android.sh --aab"