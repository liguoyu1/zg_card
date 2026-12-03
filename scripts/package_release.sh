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

# Play 控制台登记的签名证书指纹（上传密钥）。不一致时 Play 会拒绝上传。
# 若更换过 keystore，用 EXPECTED_SHA1=... 覆盖。
EXPECTED_SHA1="${EXPECTED_SHA1:-DB:8B:CE:51:14:98:B4:A6:53:E5:0D:6F:2E:D8:11:84:8C:E1:B1:CD}"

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

# ---- 签名与版本自检：避免上传到 Play 才被拒 ----
echo
echo "▸ 校验签名与版本"
# APK 走 v2/v3 签名，keytool 读不到，需用 apksigner；AAB 用 keytool。
APKSIGNER=""
for d in "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/build-tools/*/apksigner; do
  [ -x "$d" ] && APKSIGNER="$d"
done

sha1_of() {
  case "$1" in
    *.apk)
      if [ -n "$APKSIGNER" ]; then
        "$APKSIGNER" verify --print-certs "$1" 2>/dev/null \
          | sed -n 's/.*certificate SHA-1 digest: *//p' | head -1
      fi
      ;;
    *)
      keytool -printcert -jarfile "$1" 2>/dev/null | sed -n 's/.*SHA1: *//p' | head -1
      ;;
  esac
}
fail=0
for pair in "aab:aab" "apk:apk" "ipa:ipa"; do
  ext=${pair%%:*}
  f="$DIST/$APP_NAME$SUFFIX.$ext"
  [ -f "$f" ] || continue
  case "$ext" in
    aab|apk)
      # 归一化：apksigner 输出无冒号小写，keytool 输出带冒号大写
      got=$(sha1_of "$f" | tr -d ':' | tr 'a-f' 'A-F' | tr -d ' ')
      exp=$(printf '%s' "$EXPECTED_SHA1" | tr -d ':' | tr 'a-f' 'A-F' | tr -d ' ')
      if [ -z "$got" ]; then
        echo "  ✗ $ext 未签名或无法读取证书"; fail=1
      elif [ "$got" != "$exp" ]; then
        echo "  ✗ $ext 签名指纹不符"; echo "      期望: $EXPECTED_SHA1"; echo "      实际: $(sha1_of "$f")"; fail=1
      else
        echo "  ✓ $ext 签名: $(sha1_of "$f")"
      fi
      ;;
    ipa)
      tmp=$(mktemp -d)
      unzip -o -q "$f" "Payload/Runner.app/Info.plist" -d "$tmp" 2>/dev/null || true
      if [ -f "$tmp/Payload/Runner.app/Info.plist" ]; then
        v=$(plutil -extract CFBundleShortVersionString raw "$tmp/Payload/Runner.app/Info.plist" 2>/dev/null || echo '?')
        b=$(plutil -extract CFBundleVersion raw "$tmp/Payload/Runner.app/Info.plist" 2>/dev/null || echo '?')
        if [ "$v" = "$VER" ] && [ "$b" = "$BUILD" ]; then
          echo "  ✓ ipa 版本: $v ($b)"
        else
          echo "  ✗ ipa 版本不符: $v ($b)，期望 $VER ($BUILD)"; fail=1
        fi
      fi
      rm -rf "$tmp"
      ;;
  esac
done

echo
echo "版本: $VER+$BUILD   输出目录: $DIST/"
ls -lh "$DIST"
[ "$fail" -eq 0 ] || { echo "✗ 自检未通过，请勿上传"; exit 1; }
echo "✓ 自检通过，可以上传"
