#!/usr/bin/env bash
# iOS 导出
#
#   ./tools/build_ios.sh             # 导出 Xcode 工程（默认，交给 Xcode 签名归档）
#   ./tools/build_ios.sh --ipa       # 直接出 IPA（需要本机有对应 provisioning profile）
#
# 说明：Godot 导出的「Xcode 工程」和 Flutter 版一样，最终要靠 Xcode 选 Team 归档上传。
# 本脚本默认走 export_project_only，产物在 build/ios/，用 Xcode 打开即可 Archive。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-godot}"
MODE="${1:-}"

OUT_DIR="build/ios"
# 重新导出会重建 .xcodeproj，用户在 Xcode 里手动配的 Team / Bundle ID / Profile
# 会被模板值覆盖。导出前先留一份 pbxproj，导出后把签名字段继承回来。
SIGN_BACKUP="build/.ios_signing_backup.pbxproj"
rm -f "$SIGN_BACKUP"
if [ -f "$OUT_DIR/warring-states-card.xcodeproj/project.pbxproj" ]; then
  cp "$OUT_DIR/warring-states-card.xcodeproj/project.pbxproj" "$SIGN_BACKUP"
  echo "▸ 已备份现有签名配置（Team / Bundle ID / Profile），导出后自动还原"
fi
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

echo "▸ xcodebuild: $(xcodebuild -version 2>/dev/null | head -1)"

# 只要 Xcode 工程：preset 里靠 export_project_only 控制，这里用 --export-debug 触发一次完整导入
if [ "$MODE" = "--ipa" ]; then
  echo "▸ 导出 IPA（需已安装对应 provisioning profile）"
  sed -i '' 's|^application/export_project_only=.*|application/export_project_only=false|' export_presets.cfg
  "$GODOT" --headless --path . --export-release "iOS" "$OUT_DIR/warring-states-card.ipa"
  sed -i '' 's|^application/export_project_only=.*|application/export_project_only=true|' export_presets.cfg
  echo "▸ 完成：$OUT_DIR/warring-states-card.ipa"
else
  echo "▸ 导出 Xcode 工程（不签名，交给 Xcode 归档）"
  # export_project_only=true 时 Godot 只写 pck，落下来的 .xcodeproj 是残缺的（没有 rootObject）。
  # 必须走完整导出路径才会写全工程；最后签名那步会失败，忽略即可。
  sed -i '' 's|^application/export_project_only=.*|application/export_project_only=false|' export_presets.cfg
  "$GODOT" --headless --path . --export-release "iOS" "$OUT_DIR/warring-states-card.ipa" || true
  sed -i '' 's|^application/export_project_only=.*|application/export_project_only=true|' export_presets.cfg
  PBX="$(ls "$OUT_DIR"/*.xcodeproj/project.pbxproj 2>/dev/null | head -1)"
  if [ -z "$PBX" ] || ! grep -q "rootObject" "$PBX"; then
    echo "✗ 导出的 Xcode 工程不完整（缺 rootObject），先别归档"
    exit 1
  fi
  echo "▸ 注入 iOS ATT 授权（引擎模板不自带，缺了 IDFA 恒为 0）"
  python3 tools/patch_ios_project.py
  if [ -f "$SIGN_BACKUP" ]; then
    python3 tools/patch_ios_project.py --inherit-signing "$SIGN_BACKUP"
  fi
  echo "▸ Xcode 工程已生成：$OUT_DIR"
  echo "  下一步：open \"$OUT_DIR\"/*.xcodeproj → Signing & Capabilities 选 Team → Product > Archive"
fi

cat <<'TIP'

提审前对齐 Flutter 版的既有配置（见仓库根 AGENTS.md）：
  · Bundle ID 必须还是 com.game.Warringstates
  · 不要开 Game Center（preset 里 capabilities/game_center=false，entitlements 也不写）——开了会卡在 Provisioning profile
  · 用了 IDFA（privacy/tracking_enabled=true）就必须在 App Store Connect 声明「用于跟踪的数据」，
    且首次启动要调 ATT 授权框——已由 ios_native/ATTHelper.m 注入（tools/patch_ios_project.py 自动执行）
  · 归档前自检：build/ios 里的 Info.plist 必须有 NSUserTrackingUsageDescription
TIP