#!/usr/bin/env bash
# 本地体验入口：不打包、不装模板，两种方式跑同一份工程
#
#   ./tools/play_local.sh            # 原生窗口（直接跑项目，非导出包）
#   ./tools/play_local.sh --web      # 起本地静态服务，用浏览器打开 build/web
#   ./tools/play_local.sh --web --port 9000
#
# --web 不会自动拉起浏览器（避免抢焦点），只打印地址，自己点开即可。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="${GODOT:-/opt/homebrew/bin/godot}"
PORT=8123
MODE=native

while [ $# -gt 0 ]; do
  case "$1" in
    --web) MODE=web ;;
    --port) PORT="$2"; shift ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "未知参数：$1"; exit 2 ;;
  esac
  shift
done

if [ "$MODE" = web ]; then
  WEB="$ROOT/build/web"
  [ -f "$WEB/index.pck" ] || { echo "！还没构建 Web，先跑 ./tools/build_web.sh"; exit 1; }
  if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "▸ 端口 $PORT 已在服务，直接打开即可"
  else
    ( cd "$WEB" && nohup python3 -m http.server "$PORT" --bind 127.0.0.1 >/tmp/zg_web.log 2>&1 & )
    sleep 1
    echo "▸ 已在后台启动静态服务（日志 /tmp/zg_web.log）"
  fi
  echo "▸ 打开： http://127.0.0.1:$PORT/"
  echo "  结束服务： lsof -nP -iTCP:$PORT -sTCP:LISTEN -t | xargs kill"
  exit 0
fi

[ -x "$GODOT" ] || { echo "！找不到 Godot：$GODOT（用 GODOT=/path/to/godot 指定）"; exit 1; }
echo "▸ 原生窗口启动 $("$GODOT" --version 2>/dev/null || echo godot) · 工程 $ROOT"
exec "$GODOT" --path "$ROOT" "$@"