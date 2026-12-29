#!/usr/bin/env python3
"""给 Godot 导出的 index.html 补 SEO/社交分享标签。

背景：2026-12-29 起根路径直接托管 Godot 客户端，原来的 Flutter
`web/index.html`（带 description / canonical / og:* 的那份）不再上线。
Godot 导出的头只有 title + viewport，直接顶替首页会丢掉这些标签，
Bing/GSC 会当成「同一内容的两份页面」，社交分享也没有卡片。

做法：在 </title> 之后插入一段 meta，幂等——已经有 canonical 就直接跳过。
只改 index.html，不碰引擎产物本身。
"""
import sys
from pathlib import Path

CANONICAL = "https://wscard.games/"
HEAD = """	<link rel="canonical" href="%(canonical)s">
	<meta name="description" content="战国卡牌（Warring States Card）是一款免费的网页卡牌对战游戏，灵感源自战国百家争鸣：7 大学派 7 种打法、196 张卡牌、21 位传奇英雄，一局约 3 分钟。支持在线匹配对战、单人 Roguelite 冒险、英雄养成、每日任务与成就体系，浏览器即点即玩，无需下载。">
	<meta property="og:type" content="website">
	<meta property="og:site_name" content="战国卡牌">
	<meta property="og:title" content="战国卡牌 · 免费网页卡牌对战游戏">
	<meta property="og:description" content="免费网页卡牌对战：7 大学派、196 张卡牌、21 位传奇英雄，一局 3 分钟。在线匹配、单人冒险、每日任务与成就，浏览器即点即玩，无需下载。">
	<meta property="og:url" content="%(canonical)s">
	<meta property="og:image" content="https://wscard.games/screens/cover.webp">
	<meta property="og:locale" content="zh_CN">
	<meta name="twitter:card" content="summary_large_image">
	<meta name="twitter:title" content="战国卡牌 · 免费网页卡牌对战游戏">
	<meta name="twitter:description" content="免费网页卡牌对战：7 大学派、196 张卡牌、21 位传奇英雄，一局 3 分钟。浏览器即点即玩。">
	<meta name="twitter:image" content="https://wscard.games/screens/cover.webp">
""" % {"canonical": CANONICAL}


def main() -> int:
    path = Path(sys.argv[1] if len(sys.argv) > 1 else "build/web/index.html")
    html = path.read_text(encoding="utf-8")
    if 'rel="canonical"' in html:
        print("[seo] canonical 已存在，跳过")
        return 0
    marker = "</title>"
    idx = html.find(marker)
    if idx < 0:
        print("[seo] 找不到 </title>，放弃注入", file=sys.stderr)
        return 1
    idx += len(marker)
    out = html[:idx] + "\n" + HEAD + html[idx:]
    path.write_text(out, encoding="utf-8")
    print("[seo] 已注入 canonical/description/og 标签")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())