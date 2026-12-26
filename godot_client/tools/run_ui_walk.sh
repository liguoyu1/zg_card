#!/usr/bin/env bash
# 全屏 UI 按钮自动化走查（隔离存档 + 本地 mock 后端，结束后自动恢复真实存档）。
#   cd godot_client && ./tools/run_ui_walk.sh
# 可选：WALK_ONLY=menu 只跑一屏；WALK_OUT=/tmp/xxx.json；GODOT=/path/to/godot
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
GODOT="${GODOT:-godot}"
USERDIR="$HOME/Library/Application Support/Godot/app_userdata/Warring States Card"
BK="$(mktemp -d /tmp/zg_uiwalk_backup.XXXXXX)"
if [ -d "$USERDIR" ]; then cp -R "$USERDIR/." "$BK/"; fi
MOCK_PID=""
restore() {
  [ -n "$MOCK_PID" ] && kill "$MOCK_PID" 2>/dev/null
  mkdir -p "$USERDIR"
  find "$USERDIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  cp -R "$BK/." "$USERDIR/"
  rm -rf "$BK"
}
trap restore EXIT
find "$USERDIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
python3 tools/ui_walk_mock.py >/tmp/ui_walk_mock.log 2>&1 &
MOCK_PID=$!
sleep 1
export ZG_API_BASE=http://127.0.0.1:8792
if [ -z "${WALK_ONLY:-}" ]; then
  "$GODOT" --headless --path "$ROOT" tests/e2e_ui_walk.tscn
else
  "$GODOT" --headless --path "$ROOT" tests/e2e_ui_walk.tscn
fi
RC=$?
if [ -z "${WALK_ONLY:-}" ]; then
  # 非 Button 手势专项：设置页两条音量滑条（value_changed → SaveData 持久化）
  "$GODOT" --headless --quit-after 400 --path "$ROOT" tests/e2e_gestures.tscn
  GRC=$?
  [ "$RC" -eq 0 ] && RC=$GRC
fi
echo "UI_WALK_EXIT=$RC"
exit $RC
