#!/usr/bin/env bash
# 全量测试入口。三条都要跑，任何一条失败即整体失败。
#
# 分开跑是必须的：meta_runner 验本地经济规则（无网、秒级），
# e2e_spend 真的联网买东西、会改存档，e2e_offline 验断网不阻塞。
# 混在一起跑会互相污染（实测过：e2e 买下的卡背会让 meta 误判「已拥有」）。
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GODOT=${GODOT:-godot}
fail=0

run() {
  local name="$1" scene="$2" pattern="$3"
  echo "▸ $name"
  local out
  out=$("$GODOT" --headless --path . "$scene" 2>&1)
  if echo "$out" | grep -qE "$pattern"; then
    echo "$out" | grep -E "$pattern" | tail -1
  else
    echo "  ✗ 未通过"; echo "$out" | grep -E "✗|ERROR" | head -5; fail=1
  fi
}

run "meta（本地经济规则）"   tests/meta_runner.tscn "ALL PASS"
run "e2e 四入口全覆盖"       tests/e2e_all_entries.tscn "项, 失败 0"
run "e2e 联网消费链路"       tests/e2e_spend.tscn   "项, 失败 0"
run "e2e 离线不阻塞"         tests/e2e_offline.tscn "项, 失败 0"

[ $fail -eq 0 ] && echo "✓ 全部通过" || echo "✗ 有失败"
exit $fail
