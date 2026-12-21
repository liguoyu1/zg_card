#!/bin/sh
# IndexNow 推送（Bing / Yandex / Seznam / Naver 共享）：部署后运行。
#
# 实际逻辑在 scripts/indexnow.py（自动识别 Key、预检线上 200/noindex、
# 只推变更页、失败返回非 0）。这里保留 .sh 入口是因为文档和历史命令都用它。
#
# 用法:
#   sh scripts/indexnow.sh              # 只推本次变更的页面（发布流程用）
#   sh scripts/indexnow.sh --all        # 推 sitemap 全部 URL
#   sh scripts/indexnow.sh --dry-run    # 只打印，不提交
set -e
cd "$(dirname "$0")/.."
case "${1:-}" in
  --all)     shift; exec python3 scripts/indexnow.py "$@" ;;
  --dry-run) exec python3 scripts/indexnow.py --dry-run ;;
  "")        exec python3 scripts/indexnow.py --changed ;;
  *)         exec python3 scripts/indexnow.py "$@" ;;
esac
