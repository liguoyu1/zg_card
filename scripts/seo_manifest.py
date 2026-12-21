#!/usr/bin/env python3
"""站点页面清单（单一事实来源）。

sitemap 生成、SEO 自检、IndexNow 推送都从这里取页面集合，
避免「代码里加了一页、sitemap 忘了加、Bing 报缺页」这类漂移。

约定：规范 URL 一律无 .html 后缀、无结尾斜杠，与 nginx.conf / vercel.json 一致。
"""
from __future__ import annotations

import subprocess
import datetime
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
WEB = ROOT / "web"
BASE = "https://wscard.games"

# 文件 → 规范路径
CANON = {
    "index.html": "/",
    "landing.html": "/en",
    "landing-jp.html": "/ja",
    "landing-kr.html": "/ko",
    "landing-th.html": "/th",
    "landing-vi.html": "/vi",
    "landing-de.html": "/de",
    "zh-tw.html": "/zh-tw",
    "about.html": "/about",
    "download.html": "/download",
    "promo.html": "/promo",
    "privacy.html": "/privacy",
    "terms.html": "/terms",
    "data-deletion.html": "/data-deletion",
    "blog/index.html": "/blog",
    "blog/rules-zh.html": "/blog/rules-zh",
    "blog/getting-started-guide.html": "/blog/getting-started-guide",
    "blog/seven-schools-guide.html": "/blog/seven-schools-guide",
}

# 参与 hreflang 集群的语言页（文件 → 语言码）
CLUSTER = {
    "index.html": "zh-Hans",
    "landing.html": "en",
    "landing-jp.html": "ja",
    "landing-kr.html": "ko",
    "landing-th.html": "th",
    "landing-vi.html": "vi",
    "landing-de.html": "de",
    "zh-tw.html": "zh-Hant",
}
XLANG = [("zh-Hans", "/"), ("zh-Hant", "/zh-tw"), ("en", "/en"), ("ja", "/ja"),
         ("ko", "/ko"), ("th", "/th"), ("vi", "/vi"), ("de", "/de"), ("x-default", "/en")]

# 可访问但不参与收录（noindex）
NOINDEX = {"landing-eu.html", "landing-sea.html", "promo.html"}

# sitemap priority
PRIORITY = {
    "/": "1.0",
    "/zh-tw": "0.9", "/en": "0.9", "/ja": "0.9", "/ko": "0.9",
    "/th": "0.9", "/vi": "0.9", "/de": "0.9",
    "/download": "0.8", "/blog": "0.8",
    "/about": "0.7",
    "/blog/getting-started-guide": "0.7",
    "/blog/rules-zh": "0.7",
    "/blog/seven-schools-guide": "0.7",
}
DEFAULT_PRIORITY = "0.3"


def indexable_pages() -> list[str]:
    """需要出现在 sitemap 里的规范路径（按 CANON 顺序）。"""
    return [p for rel, p in CANON.items() if rel not in NOINDEX]


def _git_date(rel: str) -> str | None:
    try:
        out = subprocess.run(
            ["git", "-C", str(ROOT), "log", "-1", "--format=%cs", "--", f"web/{rel}"],
            capture_output=True, text=True, timeout=10,
        ).stdout.strip()
        return out or None
    except Exception:
        return None


def _dirty(rel: str) -> bool:
    try:
        r = subprocess.run(
            ["git", "-C", str(ROOT), "status", "--porcelain", "--", f"web/{rel}"],
            capture_output=True, text=True, timeout=10,
        )
        return bool(r.stdout.strip())
    except Exception:
        return False


def lastmod(rel: str) -> str:
    """页面最后变更日期：只认已提交的 git 提交日。

    push 发布的是提交里的版本，工作区未提交的改动不会上线，所以不计入 lastmod。
    页面改动要先提交，再生成 sitemap。仅尚未入库的新文件回退到文件 mtime。
    """
    d = _git_date(rel)
    if d:
        return d
    path = WEB / rel
    if path.exists():
        return datetime.date.fromtimestamp(path.stat().st_mtime).isoformat()
    return datetime.date.today().isoformat()


def dirty_pages() -> list[str]:
    """有未提交改动的可索引页面（这些改动不计入 lastmod，也不会随 push 上线）。"""
    return [rel for rel in CANON if rel not in NOINDEX and _dirty(rel)]


def page_lastmods() -> dict[str, str]:
    return {p: lastmod(rel) for rel, p in CANON.items() if rel not in NOINDEX}
