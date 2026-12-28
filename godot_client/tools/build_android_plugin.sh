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
  echo "▸ gradle 缓存无 play-services-ads 25.3.0，改从 Google Maven 下载（编译期 classpath）"
  mkdir -p "$WORK/maven"
  for a in play-services-ads play-services-ads-api; do
    curl -fsSL -m 60 -o "$WORK/maven/$a.aar" \
      "https://dl.google.com/dl/android/maven2/com/google/android/gms/$a/25.3.0/$a-25.3.0.aar" || true
    [ -s "$WORK/maven/$a.aar" ] && ADS_AARS="$ADS_AARS $WORK/maven/$a.aar"
  done
fi
if [ -z "$ADS_AARS" ]; then
  echo "✗ 没有可用的 play-services-ads aar（缓存与 Google Maven 都取不到）" >&2
  exit 1
fi
# AdvertisingIdClient 不在 play-services-ads 里，而是独立的 play-services-ads-identifier；
# 它的方法签名又牵出 play-services-basement 里的 GooglePlayServicesNotAvailableException。
# 这两包以前靠 gradle 缓存「偶然命中」，缓存一变就报「程序包/类找不到」。
# 统一按「缓存优先、Google Maven 兜底」补进 classpath。
for spec in "play-services-ads-identifier:18.0.0" "play-services-basement:18.9.0"; do
  name="${spec%%:*}"
  ver="${spec##*:}"
  aar="$(find "$HOME/.gradle/caches" -name "$name-*.aar" 2>/dev/null | head -1)"
  if [ -z "$aar" ]; then
    echo "▸ gradle 缓存无 $name，改从 Google Maven 下载 $ver"
    mkdir -p "$WORK/maven"
    curl -fsSL -m 60 -o "$WORK/maven/$name.aar" \
      "https://dl.google.com/dl/android/maven2/com/google/android/gms/$name/$ver/$name-$ver.aar" || true
    [ -s "$WORK/maven/$name.aar" ] && aar="$WORK/maven/$name.aar"
  fi
  if [ -z "$aar" ]; then
    echo "✗ 没有可用的 $name aar（广告标识符相关类无法编译）" >&2
    exit 1
  fi
  ADS_AARS="$ADS_AARS $aar"
done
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

# android/build 的自定义 Gradle 构建用 implementation files("libs/AdMobBridge.jar") 打包：
# 重新导出 APK/AAB 前必须把它也换成同一份新 jar，否则打出来的还是旧类。
mkdir -p "$ROOT/android/build/libs"
cp "$OUT/AdMobBridge.jar" "$ROOT/android/build/libs/AdMobBridge.jar"

echo "▸ 完成：$(ls -la "$OUT/AdMobBridge.jar" | awk '{print $5}') B  android_plugins/AdMobBridge/bin/AdMobBridge.jar（已同步 android/build/libs/）"