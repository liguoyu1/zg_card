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

# 给 AndroidManifest 注入支付回跳的 intent-filter。
#
# 为什么必须做：Android 上付款走系统浏览器，付款完成后 Xsolla 会 302 到
# return_url。如果 return_url 是网页地址，玩家就困在浏览器里了 —— App 的设备
# 会话在网页版没有登录态，等于把人丢了。所以要用自定义 scheme 唤回 App。
#
# Godot 每次导出都会重新生成 android/build/src/main/AndroidManifest.xml，
# 所以不能手改那份文件，只能导出后幂等补上：已经存在就跳过，避免重复插入。
patch_manifest() {
  local MF="android/build/src/main/AndroidManifest.xml"
  [ -f "$MF" ] || { echo "! 没有 $MF，跳过支付回跳注入"; return 0; }
  if grep -q 'android:name="\.ZgPaymentReturn"' "$MF" 2>/dev/null; then
    echo "▸ 支付回跳入口 .ZgPaymentReturn 已存在，跳过注入"
    return 0
  fi
  python3 - "$MF" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
# 不能把过滤器挂在 .GodotApp 上（exported=false，外部 intent 进不来）；
# 也不能只挂在 .GodotAppLauncher 上：Godot 4.7.2 导出时生成的 release overlay
# 对同名 alias 使用 tools:node="mergeOnlyAttributes"，会把 main 里新增的子
# intent-filter 丢掉（最终 APK 缺 zgcard://payment-return，Android 付款后回不来）。
# 因此用独立的 exported alias .ZgPaymentReturn，存活于 manifest merge。
alias = """
        <activity-alias
            android:name=".ZgPaymentReturn"
            android:targetActivity=".GodotApp"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="zgcard" android:host="payment-return" />
            </intent-filter>
        </activity-alias>
"""
if "ZgPaymentReturn" not in s:
    if "    </application>" not in s:
        print("! 缺少 </application>，未注入", file=sys.stderr)
        sys.exit(1)
    s = s.replace("    </application>", alias + "    </application>", 1)
    open(p, "w", encoding="utf-8").write(s)
print("▸ 已注入 zgcard://payment-return 入口 .ZgPaymentReturn")
PYEOF
}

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

# 模板就位后立刻注入支付回跳 scheme：必须早于 godot --export，
# 因为导出会拿这份 Manifest 去建包；晚一步就白注入了。
# 注意：不能只在 NEED_GRADLE=1 时做——增量导出时 NEED_GRADLE 常为 0，
# 曾导致改了 AdRunner.java 却继续打旧 jar、改了 manifest 却没重新注入。
if [ -d "android/build" ]; then
  patch_manifest
fi

# Gradle 构建前把广告插件 jar 编好并放进模板 libs（build.gradle 直接 implementation 它）
if [ -d "android/build" ]; then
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

# ── 支付回跳 scheme 校验 ───────────────────────────────────
# 缺这个 filter，Android 玩家付完款会被扔在浏览器里回不来，
# 而且钻石不进 App 账号 —— 属于「钱付了、货没到」，必须在打包时就拦住。
# 注意：二进制 AXML 的字符串池是 UTF-16LE，`strings` 默认只扫 ASCII/UTF-8 序列，
# 会漏掉 payment-return / zgcard（实测新包明明有也报缺失）。这里按 UTF-16LE + UTF-8 双编码查字节。
DL_CHECK="$(python3 - "$EXPORT_PATH" "$FORMAT" <<'PYEOF'
import sys, zipfile
path, fmt = sys.argv[1], sys.argv[2]
entry = 'base/manifest/AndroidManifest.xml' if fmt == 'aab' else 'AndroidManifest.xml'
try:
    b = zipfile.ZipFile(path).read(entry)
except Exception as e:
    print('read_error:' + str(e)); sys.exit(0)
ok = lambda s: (s.encode('utf-8') in b) or (s.encode('utf-16le') in b)
print('ok' if (ok('payment-return') and ok('zgcard')) else 'missing')
PYEOF
)"
case "$DL_CHECK" in
  ok) echo "▸ 支付回跳 scheme 校验通过（zgcard://payment-return 在最终包清单内）" ;;
  *) echo "✗ 包里缺少 zgcard://payment-return，Android 支付无法唤回 App（$DL_CHECK）"; exit 1 ;;
esac

echo "▸ 完成：$(du -h "$EXPORT_PATH" | cut -f1)  $EXPORT_PATH"