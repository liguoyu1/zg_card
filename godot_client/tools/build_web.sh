#!/usr/bin/env bash
# Web 导出（wscard.games 用的就是这套产物）
#
#   ./tools/build_web.sh            # release
#   ./tools/build_web.sh --debug    # 调试版，带完整堆栈
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-godot}"
MODE="--export-release"
[ "${1:-}" = "--debug" ] && MODE="--export-debug"

OUT="build/web"
TMP="build/web_tmp"
# 先导出到临时目录，全部写完再整体替换 build/web。
# 直接往 build/web 里写的话，打包那 1~2 分钟内目录是空的/半成品，
# 本地预览正好刷新就会拿到写了一半的 pck，表现为白屏或卡在加载页。
rm -rf "$TMP"
mkdir -p "$TMP"

echo "▸ Godot: $("$GODOT" --version 2>/dev/null | tail -1)"

# 字形门禁：Web 端没有系统字体兜底，字体里缺的字符会直接变成豆腐块
echo "▸ 字形校验（emoji 在 Web 上不可用）"
python3 tools/check_glyphs.py

# 先跑自测，避免把坏包发上线
if [ "${SKIP_TESTS:-0}" != "1" ]; then
  echo "▸ 自测（对局 / 元系统）"
  "$GODOT" --headless --path . tests/test_runner.tscn
  "$GODOT" --headless --path . tests/meta_runner.tscn
fi

# HTML 外壳（下载阶段的进度层）以 tools/web_head_include.html 为准，
# 导出预设里的 head_include 只是它的副本，必须每次构建前同步。
echo "▸ 同步 HTML 外壳"
python3 tools/sync_web_head.py

# 外壳顶部的应用图标走独立文件（HTML 读不到 pck 里的资源），顺手缩到 256
python3 - "$TMP/icon.png" <<'PYICON'
import sys
from PIL import Image
Image.open('icon.png').convert('RGB').resize((256, 256), Image.LANCZOS).save(
    sys.argv[1], optimize=True)
PYICON

echo "▸ 导出 Web ($MODE)"
"$GODOT" --headless --path . "$MODE" "Web" "$TMP/index.html"

# 本地体验时最容易被浏览器缓存的其实是 index.pck（python http.server 不发 Cache-Control，
# 浏览器按启发式缓存，改完代码再刷还是旧包）。加一条 no-store 元信息，让每次刷新都重新取。
if ! grep -q 'http-equiv="Cache-Control"' "$TMP/index.html"; then
  python3 - "$TMP/index.html" <<'PYEOF'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
html = p.read_text()
tag = '<meta http-equiv="Cache-Control" content="no-store">\n'
html = html.replace("</head>", tag + "</head>", 1)
p.write_text(html)
PYEOF
fi

# 支付回跳轻页：/pay-return/ ——  支付窗口付完款跳到它，它只通知主窗口然后关闭，
# 绝不启动第二份游戏。漏了这页，回跳会 404，玩家付完款看到的是一个错误页。
mkdir -p "$TMP/pay-return"
cp tools/web_static/pay-return.html "$TMP/pay-return/index.html"

# Brotli 预压缩：Railway / nginx 打开 gzip_static / brotli_static 后可直接吃到
if command -v brotli >/dev/null 2>&1; then
  find "$TMP" -type f \( -name "*.wasm" -o -name "*.pck" -o -name "*.js" \) -print0 |
    xargs -0 -I{} brotli -q 11 -f "{}"
fi

# 原子替换：新版本齐了才换目录，刷新永远拿不到半成品
rm -rf "$OUT.prev"
if [ -d "$OUT" ]; then mv "$OUT" "$OUT.prev"; fi
mv "$TMP" "$OUT"
rm -rf "$OUT.prev"

echo
echo "▸ 产物："
du -sh "$OUT"/*
cat <<'TIP'

部署（沿用 Flutter 版的 Railway 流程）：
  rsync -av --delete build/web/ <railway-static-dir>/   或把 build/web 作为静态根目录
验证：curl -sI https://wscard.games/index.wasm | grep -i last-modified
注意：Web 端必须由 HTTP 服务提供（file:// 打不开），且需要 COOP/COEP 头时用线程版。
TIP