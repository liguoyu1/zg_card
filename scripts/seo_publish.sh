#!/bin/sh
# ============================================================================
# seo_publish.sh —— 发布后的 SEO 收尾（一条命令跑完，避免"忘了推 IndexNow"）
#
# 为什么需要：Bing 控制台会报
#   · Some of your recently published pages were not submitted via IndexNow
#   · Some of your important new pages are missing from your sitemaps
# 前者是因为页面更新后没人调 IndexNow；后者是 sitemap 没跟上页面改动。
# 本脚本把「sitemap 一致性 → 线上是否真的生效 → 只推变更页给 IndexNow」串起来。
#
# 用法（部署后运行）：
#   sh scripts/seo_publish.sh
#
# 可选环境变量：
#   DEPLOY_URL     线上站点根（默认 https://wscard.games）
#   MAX_WAIT_SEC   等待线上 sitemap 与本地产物一致的秒数（默认 600）
#   POLL_INTERVAL  轮询间隔（默认 20）
# ============================================================================
set -eu

DEPLOY_URL="${DEPLOY_URL:-https://wscard.games}"
MAX_WAIT_SEC="${MAX_WAIT_SEC:-600}"
POLL_INTERVAL="${POLL_INTERVAL:-20}"
cd "$(dirname "$0")/.."

echo "── 1/3 本地一致性 ───────────────────────────────────────"
python3 scripts/gen_sitemap.py --check
python3 scripts/seo_verify.py

echo "── 2/3 等待线上 sitemap 与本地产物一致 ──────────────────"
LOCAL_LOCS=$(grep -o '<loc>[^<]*' web/sitemap.xml | sed 's/<loc>//' | sort)
LOCAL_SHA=$(shasum -a 256 web/sitemap.xml | awk '{print $1}')
START=$(date +%s)
while :; do
  LIVE_SHA=$(curl -sS --max-time 20 "$DEPLOY_URL/sitemap.xml" | shasum -a 256 | awk '{print $1}')
  LIVE_LOCS=$(curl -sS --max-time 20 "$DEPLOY_URL/sitemap.xml" | grep -o '<loc>[^<]*' | sed 's/<loc>//' | sort)
  if [ "$LIVE_SHA" = "$LOCAL_SHA" ]; then
    echo "✓ 线上 sitemap 已更新（$(printf '%s\n' "$LOCAL_LOCS" | grep -c .) 条 URL）"
    break
  fi
  if [ "$LIVE_LOCS" != "$LOCAL_LOCS" ]; then
    echo "  ! 线上 URL 集合与本地不同："
    printf '%s\n' "$LOCAL_LOCS" > /tmp/zg_local_locs.txt
    printf '%s\n' "$LIVE_LOCS"  > /tmp/zg_live_locs.txt
    echo "    线上缺：$(comm -23 /tmp/zg_local_locs.txt /tmp/zg_live_locs.txt | tr '\n' ' ')"
    echo "    线上多：$(comm -13 /tmp/zg_local_locs.txt /tmp/zg_live_locs.txt | tr '\n' ' ')"
  fi
  NOW=$(date +%s)
  if [ $((NOW - START)) -ge "$MAX_WAIT_SEC" ]; then
    echo "✗ ${MAX_WAIT_SEC}s 内线上 sitemap 未更新：Railway 还没部署完，或本次没推 web/ 改动。"
    echo "  先确认部署成功（scripts/verify_deploy.sh）再重跑本脚本。"
    exit 1
  fi
  echo "  [$(($(date +%s) - START))s] 等待部署…"
  sleep "$POLL_INTERVAL"
done

echo "── 3/3 只把变更页推给 IndexNow ──────────────────────────"
python3 scripts/indexnow.py --changed

cat <<'EOF'
────────────────────────────────────────────────────────────
Bing 控制台还需要人工确认一次（只做一次）：
  1. https://www.bing.com/webmasters → 站点 → Sitemaps
     确认 https://wscard.games/sitemap.xml 状态为 Success、URL 数正确
  2. 同页 → URL Submission / IndexNow
     确认 Key 已被识别（不是 "Key not found"）
  3. 三天后复查「IndexNow」与「Sitemap」两条提示是否消失
EOF
