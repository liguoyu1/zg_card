#!/bin/sh
# ============================================================================
# package_release.sh —— 生成「以应用名命名」的移动端发布包
#
# Flutter 的默认产物名是 app-release.aab / app-release.apk / *.ipa，
# 上传商店时不易区分版本。本脚本把它们统一复制为：
#   dist/warring_states_card-<version>+<build>.aab
#   dist/warring_states_card-<version>+<build>.apk
#   dist/warring_states_card-<version>+<build>.ipa
#
# 用法:
#   scripts/package_release.sh            # 只收集已构建产物
#   scripts/package_release.sh --build    # 先构建（AAB/APK/IPA）再收集
#
# 版本号自动取自 pubspec.yaml 的 `version: x.y.z+n`
# ============================================================================
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

APP_NAME="warring_states_card"
DIST="dist"

if [ "${1:-}" = "--build" ]; then
  VERSION_LINE=$(grep -m1 '^version:' pubspec.yaml)
  VER=$(printf '%s' "$VERSION_LINE" | sed 's/^version: *//; s/+.*$//')
  BUILD=$(printf '%s' "$VERSION_LINE" | sed 's/.*+//')
  echo "▸ 构建 $APP_NAME $VER+$BUILD"
  ./.flutter-sdk/bin/flutter build appbundle --release --build-name="$VER" --build-number="$BUILD"
  ./.flutter-sdk/bin/flutter build apk --release --build-name="$VER" --build-number="$BUILD"
  ./.flutter-sdk/bin/flutter build ipa --release --build-name="$VER" --build-number="$BUILD" \
    --export-options-plist=ios/ExportOptions.plist
fi

VERSION_LINE=$(grep -m1 '^version:' pubspec.yaml)
VER=$(printf '%s' "$VERSION_LINE" | sed 's/^version: *//; s/+.*$//')
BUILD=$(printf '%s' "$VERSION_LINE" | sed 's/.*+//')
SUFFIX="-$VER+$BUILD"

mkdir -p "$DIST"

copy() {
  src=$1
  ext=$2
  if [ ! -f "$src" ]; then
    echo "✗ 缺少产物: $src（先运行 scripts/package_release.sh --build）"
    return 1
  fi
  dst="$DIST/$APP_NAME$SUFFIX.$ext"
  cp -f "$src" "$dst"
  printf '✓ %-52s %s\n' "$dst" "$(du -h "$dst" | cut -f1)"
}

copy "build/app/outputs/bundle/release/app-release.aab" aab
copy "build/app/outputs/flutter-apk/app-release.apk" apk
copy "build/ios/ipa/warring_states_card.ipa" ipa

echo
echo "版本: $VER+$BUILD   输出目录: $DIST/"
ls -lh "$DIST"
