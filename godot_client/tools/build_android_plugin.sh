#!/usr/bin/env bash
# 编译 Godot Android 插件（AdMobBridge.jar）
#
#   ./tools/build_android_plugin.sh
#
# 为什么要自己编：Godot 4 的 Android 插件是「Java 类 + plugin.gdap」，不需要 NDK，
# 只要 javac + godot-lib 的 classes.jar。本机没有把 godot-lib 装进 SDK，所以这里
# 直接从官方导出模板的 android_source.zip 里取（同一版本，不会错配）。
#
# 产出：android_plugins/AdMobBridge/bin/AdMobBridge.jar
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk}"
JAVAC="$JAVA_HOME/bin/javac"
JAR="$JAVA_HOME/bin/jar"
ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
TEMPLATES="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable"

if [ ! -x "$JAVAC" ]; then
  echo "✗ 找不到 javac（$JAVAC）。装 JDK：brew install openjdk" >&2
  exit 1
fi
ANDROID_JAR="$(ls -d "$ANDROID_HOME"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -1)"
if [ -z "$ANDROID_JAR" ]; then
  echo "✗ 找不到 android.jar（$ANDROID_HOME/platforms）" >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "▸ 取 godot-lib classes.jar"
unzip -o -q "$TEMPLATES/android_source.zip" libs/release/godot-lib.template_release.aar -d "$WORK"
unzip -o -q "$WORK/libs/release/godot-lib.template_release.aar" classes.jar -d "$WORK"
GODOT_CLASSES="$WORK/classes.jar"

echo "▸ 取 play-services-ads classes.jar（用 gradle 缓存里已有的 25.3.0，不联网）"
# 25.x 把 API 拆成了 play-services-ads 与 play-services-ads-api 两个 aar，
# 两个都要进 classpath 才找得到 InterstitialAd / RewardedAd / AdRequest
ADS_AARS="$(find "$HOME/.gradle/caches" -name "play-services-ads*-25.3.0.aar" 2>/dev/null)"
if [ -z "$ADS_AARS" ]; then
  echo "✗ 缓存里没有 play-services-ads 的 aar，先让 Flutter 工程构建一次 Android" >&2
  exit 1
fi
ADS_CP=""
i=0
for aar in $ADS_AARS; do
  i=$((i + 1))
  unzip -o -q "$aar" classes.jar -d "$WORK/ads$i" 2>/dev/null || continue
  ADS_CP="$ADS_CP:$WORK/ads$i/classes.jar"
done

# androidx.annotation 只在编译期用到注解，缓存里的 jar 就够
ANNOTATION_JAR="$(find "$HOME/.gradle/caches" -name "annotation-jvm-*.jar" -o -name "annotation-1.*.jar" 2>/dev/null | head -1)"

CP="$GODOT_CLASSES$ADS_CP:$ANDROID_JAR"
if [ -n "$ANNOTATION_JAR" ]; then
  CP="$CP:$ANNOTATION_JAR"
fi

OUT="$ROOT/android_plugins/AdMobBridge/bin"
mkdir -p "$OUT"
echo "▸ javac"
"$JAVAC" -nowarn -source 17 -target 17 -encoding UTF-8 \
  -classpath "$CP" \
  -d "$OUT/classes" \
  $(find android_plugins/AdMobBridge/src -name "AdRunner.java")

echo "▸ jar"
"$JAR" --create --file "$OUT/AdMobBridge.jar" -C "$OUT/classes" .
rm -rf "$OUT/classes"

# plugin.gdap 与 jar 放在同一目录才算一个完整插件
cat > "$ROOT/android_plugins/AdMobBridge/plugin.gdap" <<'GDAP'
[plugin]
name="AdMobBridge"
binary_type="local"
binary="bin/AdMobBridge.jar"
GDAP

echo "▸ 完成：$(ls -la "$OUT/AdMobBridge.jar" | awk '{print $5}') B  android_plugins/AdMobBridge/bin/AdMobBridge.jar"