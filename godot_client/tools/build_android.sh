#!/usr/bin/env bash
# Android 导出
#
#   ./tools/build_android.sh           # 签名 APK（真机/内测）
#   ./tools/build_android.sh --aab     # 签名 AAB（Google Play 上架）
#   ./tools/build_android.sh --debug   # 调试 APK（不签名，仅本机安装）
#
# 签名复用 Flutter 工程那把 release.keystore（同一 applicationId 必须同一把钥匙），
# 密码从 ../android/key.properties 读，不写进 export_presets.cfg，避免进版本库。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-godot}"
PRESET_CFG="export_presets.cfg"
FORMAT="apk"       # apk | aab | debug

# 每次构建前清掉模板里上一次生成的中间资产：否则 src/main/assets 会被再次当成项目资源
# 导进去（自我嵌套，AAB 直接 Build failed）。.gdignore 保证编辑器永远不索引这份模板。
clean_template_assets() {
  rm -rf android/build/build \
         android/build/src/main/assets \
         android/build/assetPackInstallTime/src/main/assets
  [ -d android/build ] && : > android/build/.gdignore
}

for arg in "$@"; do
  case "$arg" in
    --aab)   FORMAT="aab" ;;
    --debug) FORMAT="debug" ;;
    *) echo "未知参数: $arg"; exit 2 ;;
  esac
done

# ── 0. 工具链检查 ─────────────────────────────────────────
if [ -z "${ANDROID_HOME:-}" ] && [ -d "$HOME/Library/Android/sdk" ]; then
  export ANDROID_HOME="$HOME/Library/Android/sdk"
fi
if [ -z "${JAVA_HOME:-}" ]; then
  if [ -x "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java" ]; then
    export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
  elif command -v /opt/homebrew/opt/openjdk@17/bin/java >/dev/null 2>&1; then
    export JAVA_HOME="/opt/homebrew/opt/openjdk@17"
  fi
fi

echo "▸ ANDROID_HOME=${ANDROID_HOME:-未设置}"
echo "▸ JAVA_HOME=${JAVA_HOME:-未设置}"
[ -d "${ANDROID_HOME:-/nonexistent}" ] || { echo "✗ 找不到 Android SDK，先在 Godot 编辑器里设置 Editor Settings → export/android"; exit 1; }

# ── 1. 版本号自检：必须与 Flutter 版的 pubspec 大版本对得上 ─
CODE=$(awk '/^\[preset\.1\.options\]/{f=1} f && /^version\/code=/{sub(/^version\/code=/,""); print; exit}' "$PRESET_CFG")
NAME=$(awk '/^\[preset\.1\.options\]/{f=1} f && /^version\/name=/{sub(/^version\/name=/,""); print; exit}' "$PRESET_CFG" | tr -d '"')
echo "▸ 版本 ${NAME:-?} (${CODE:-?})"

OUT_DIR="build/android"
mkdir -p "$OUT_DIR"

# ── 2. 调试包：不碰签名配置 ────────────────────────────────
if [ "$FORMAT" = "debug" ]; then
  echo "▸ 导出调试 APK"
  # preset 里 export_format 默认可能是 1(AAB)，而 use_gradle_build=false 时 AAB 非法，
  # 调试包也必须先把格式切回 APK，否则导出直接报配置错误
  sed -i '' 's|^gradle_build/export_format=.*|gradle_build/export_format=0|' "$PRESET_CFG"
  "$GODOT" --headless --path . --export-debug "Android" "$OUT_DIR/warring-states-card-debug.apk"
  echo "▸ 完成：$OUT_DIR/warring-states-card-debug.apk"
  exit 0
fi

# ── 3. 正式包：临时注入签名，导出后还原 ───────────────────
KEY_PROPS="../android/key.properties"
KEYSTORE="../android/keystore/release.keystore"
if [ ! -f "$KEY_PROPS" ] || [ ! -f "$KEYSTORE" ]; then
  echo "✗ 找不到 $KEY_PROPS 或 $KEYSTORE（签名密钥是上架身份，必须复用 Flutter 工程那把）"
  exit 1
fi

get_prop() { grep -E "^$1=" "$KEY_PROPS" | head -1 | cut -d= -f2- ; }
STORE_PASS=$(get_prop storePassword)
KEY_PASS=$(get_prop keyPassword)
ALIAS=$(get_prop keyAlias)

if [ "$FORMAT" = "aab" ]; then
  EXPORT_PATH="$OUT_DIR/warring-states-card.aab"
  EXPORT_FLAG="--export-release"
  sed -i '' 's|^gradle_build/export_format=.*|gradle_build/export_format=1|' "$PRESET_CFG"
else
  EXPORT_PATH="$OUT_DIR/warring-states-card.apk"
  EXPORT_FLAG="--export-release"
  sed -i '' 's|^gradle_build/export_format=.*|gradle_build/export_format=0|' "$PRESET_CFG"
fi

BACKUP="$(mktemp)"
cp "$PRESET_CFG" "$BACKUP"
restore() { cp "$BACKUP" "$PRESET_CFG"; rm -f "$BACKUP"; }
trap restore EXIT

sed -i '' "s|^keystore/release=.*|keystore/release=\"$KEYSTORE\"|" "$PRESET_CFG"
sed -i '' "s|^keystore/release_user=.*|keystore/release_user=\"$ALIAS\"|" "$PRESET_CFG"
sed -i '' "s|^keystore/release_password=.*|keystore/release_password=\"$STORE_PASS\"|" "$PRESET_CFG"

# 走不走 Gradle：
#   · AAB 必须走（Play 只收 AAB）
#   · 装了 Android 插件（android/plugins 非空）必须走，否则插件不会进包
#     —— AdMob 就属于这种，见 docs/ads.md
#   · 其余情况用内置模板，APK 出得更快
NEED_GRADLE=0
if [ "$FORMAT" = "aab" ]; then NEED_GRADLE=1; fi
if [ -n "$(ls -A android/plugins 2>/dev/null)" ]; then NEED_GRADLE=1; fi
if [ -n "${GRADLE_BUILD:-}" ]; then NEED_GRADLE=1; fi

if [ "$NEED_GRADLE" = "1" ]; then
  sed -i '' 's|^gradle_build/use_gradle_build=.*|gradle_build/use_gradle_build=true|' "$PRESET_CFG"
else
  sed -i '' 's|^gradle_build/use_gradle_build=.*|gradle_build/use_gradle_build=false|' "$PRESET_CFG"
fi

# Gradle 构建需要 android/build 这套源码模板（不进版本库，按需解压）
if [ "$NEED_GRADLE" = "1" ] && [ ! -d "android/build" ]; then
  echo "▸ 未发现 Android 构建模板，先安装"
  bash tools/install_android_template.sh
fi

# Gradle 构建前把广告插件 jar 编好并放进模板 libs（build.gradle 直接 implementation 它）
if [ "$NEED_GRADLE" = "1" ]; then
  if [ -f "android_plugins/AdMobBridge/src/games/yidian/wscard/admob/AdRunner.java" ]; then
    echo "▸ 编译 AdMob 插件 jar"
    JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk}" \
      ANDROID_HOME="$ANDROID_HOME" bash tools/build_android_plugin.sh >/dev/null
    mkdir -p android/build/libs
    cp android_plugins/AdMobBridge/bin/AdMobBridge.jar android/build/libs/AdMobBridge.jar
  fi
fi

echo "▸ 导出 $FORMAT → $EXPORT_PATH"
clean_template_assets
"$GODOT" --headless --path . "$EXPORT_FLAG" "Android" "$EXPORT_PATH"

# ── 4. 产物级校验：广告 ID 权限必须在包里 ─────────────────
AAPT2="$(command -v aapt2 || true)"
if [ -z "$AAPT2" ]; then
  AAPT2="$(ls -1 "$ANDROID_HOME"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)"
fi

if [ "$FORMAT" = "apk" ]; then
  if [ -n "$AAPT2" ]; then
    # 注意 set -o pipefail 下 grep -q 命中即退出会让上游收到 SIGPIPE，
    # 整条管道被判失败（曾因此误报"缺权限"）。统一先落变量再判定。
    AD_PERMS="$("$AAPT2" dump permissions "$EXPORT_PATH" 2>/dev/null || true)"
    case "$AD_PERMS" in
      *gms.permission.AD_ID*) : ;;
      *) echo "✗ 包里缺少 AD_ID 权限，Play 会屏蔽版本"; exit 1 ;;
    esac
    echo "▸ AD_ID 权限校验通过"
  else
    echo "! 没找到 aapt2，跳过 AD_ID 校验（上架前务必手工确认）"
  fi
else
  AD_PERMS="$(unzip -p "$EXPORT_PATH" base/manifest/AndroidManifest.xml 2>/dev/null | strings || true)"
  case "$AD_PERMS" in
    *gms.permission.AD_ID*) : ;;
    *) echo "✗ AAB 里缺少 AD_ID 权限，Play 会屏蔽版本"; exit 1 ;;
  esac
  echo "▸ AD_ID 权限校验通过"
fi

echo "▸ 完成：$(du -h "$EXPORT_PATH" | cut -f1)  $EXPORT_PATH"