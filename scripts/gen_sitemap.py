#!/usr/bin/env python3
"""重新生成 web/sitemap.xml。

为什么要有生成器：sitemap 里的 lastmod 长期停在一个固定日期（2026-11-25），
而页面 12 月还在改。Bing 会把「sitemap 说没新东西」和「实际抓到了更新」
判成两张皮，控制台就会报「重要新页面不在 sitemap 里」。
lastmod 只取该页已提交的 git 提交日：push 发布的只是提交里的版本，工作区
未提交的改动不会上线，因此不计入。改了页面先提交页面，再运行本脚本生成
sitemap 并提交 sitemap；提交后 gen --check 与 seo_verify 都应通过。
新增页面只要登记进 scripts/seo_manifest.py 的 CANON 就会自动进 sitemap。

用法：python3 scripts/gen_sitemap.py [--check]
  --check  只校验 sitemap 是否与页面清单一致，不写文件（CI / 自检用）
"""
from __future__ import annotations

import sys

from seo_manifest import BASE, CANON, CLUSTER, DEFAULT_PRIORITY, NOINDEX, PRIORITY, WEB, XLANG, dirty_pages, page_lastmods

HEAD = """<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"
        xmlns:xhtml="http://www.w3.org/1999/xhtml">
  <!-- 由 scripts/gen_sitemap.py 生成，勿手改；页面清单见 scripts/seo_manifest.py -->
  <!-- 规范 URL 一律无 .html 后缀；旧 .html 地址在 nginx 层 301 到此处 -->
  <!-- 不收录：landing-eu / landing-sea / promo（noindex 广告变体）、/g/（Godot 灰度客户端，X-Robots-Tag: noindex） -->
"""


def build() -> str:
    lastmods = page_lastmods()
    pages = sorted(lastmods, key=lambda p: (-float(PRIORITY.get(p, DEFAULT_PRIORITY)), p))
    out = [HEAD]
    for path in pages:
        prio = PRIORITY.get(path, DEFAULT_PRIORITY)
        out.append(f"  <url>\n    <loc>{BASE}{path}</loc>\n"
                   f"    <lastmod>{lastmods[path]}</lastmod>\n"
                   f"    <priority>{prio}</priority>")
        rel = next(r for r, p in CANON.items() if p == path)
        if rel in CLUSTER:
            for lang, href in XLANG:
                out.append(f'    <xhtml:link rel="alternate" hreflang="{lang}" href="{BASE}{href}"/>')
        out.append("  </url>\n")
    out.append("</urlset>\n")
    return "\n".join(out)


def main() -> int:
    xml = build()
    target = WEB / "sitemap.xml"
    dirty = dirty_pages()
    if dirty:
        print("ℹ 以下页面有未提交改动，本次按已提交版本计算 lastmod（提交后再跑一次）：")
        for rel in dirty:
            print(f"   - web/{rel}")
    if "--check" in sys.argv:
        current = target.read_text(encoding="utf-8") if target.exists() else ""
        if current.strip() != xml.strip():
            print("❌ sitemap.xml 与页面清单不一致，请运行 python3 scripts/gen_sitemap.py")
            return 1
        print("✅ sitemap.xml 与页面清单一致")
        return 0
    target.write_text(xml, encoding="utf-8")
    n = xml.count("<loc>")
    print(f"✅ 已写入 web/sitemap.xml：{n} 条 URL（{len(NOINDEX)} 个 noindex 页已排除）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
