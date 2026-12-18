#!/usr/bin/env bash
# 全量测试入口。任何一条失败即整体失败。
#
# F16 双校验（最终优化报告）：每条用例必须同时满足
#   1) 进程退出码 == 0（防"测试崩了但日志里有 PASS 字样"的误判）
#   2) 成功标记 + 断言计数都解析得到，且断言数 >= 下限
#      （防 grep 误判：空跑/静默失败没有断言数，一样算失败）
#
# 分开跑是必须的：meta_runner 验本地经济规则（无网、秒级），
# security_probe 验资金/订单/同意的安全回归（无网、秒级），
# e2e_spend 真的联网买东西、会改存档，e2e_offline 验断网不阻塞。
# 混在一起跑会互相污染（实测过：e2e 买下的卡背会让 meta 误判「已拥有」）。
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
GODOT=${GODOT:-godot}
fail=0

run() {
  local name="$1" scene="$2" pattern="$3" min_checks="$4"
  echo "[run] ${name}"
  local out rc n=""
  out=$("$GODOT" --headless --path . "$scene" 2>&1)
  rc=$?
  if [ ${rc} -ne 0 ]; then
    echo "  [FAIL] exit=${rc} (expect 0)"
    echo "$out" | grep -E "FAILED|ERROR|SCRIPT" | head -5
    fail=1; return
  fi
  if ! echo "$out" | grep -qE "${pattern}"; then
    echo "  [FAIL] success marker not found: ${pattern}"
    echo "$out" | grep -E "FAILED|ERROR|SCRIPT" | head -5
    fail=1; return
  fi
  # 断言计数：兼容三种输出格式
  n=$(echo "$out" | grep -oE "ALL PASS \([0-9]+ checks\)" | grep -oE "[0-9]+" | tail -1)
  if [ -z "${n}" ]; then
    n=$(echo "$out" | grep -oE "SEC OK \([0-9]+ checks\)" | grep -oE "[0-9]+" | tail -1)
  fi
  if [ -z "${n}" ]; then
    n=$(echo "$out" | grep -oE "[0-9]+ 项, 失败 0" | grep -oE "^[0-9]+" | tail -1)
  fi
  if [ -z "${n}" ]; then
    echo "  [FAIL] marker matched but no assertion count parsed (untrustworthy)"
    fail=1; return
  fi
  if [ "${n}" -lt "${min_checks}" ]; then
    echo "  [FAIL] checks=${n} < min=${min_checks} (silent failure?)"
    fail=1; return
  fi
  echo "  [OK] exit=0 checks=${n} (>= ${min_checks})"
}

run "meta local economy"    tests/meta_runner.tscn     "ALL PASS"   900
run "security probe (SEC)"  tests/security_probe.tscn  "SEC OK"     16
run "e2e all entries"       tests/e2e_all_entries.tscn "项, 失败 0" 2
run "e2e spend (online)"    tests/e2e_spend.tscn       "项, 失败 0" 5
run "e2e offline"           tests/e2e_offline.tscn     "项, 失败 0" 4

if [ ${fail} -eq 0 ]; then
  echo "[DONE] all passed"
else
  echo "[DONE] failures present"
fi
exit ${fail}
