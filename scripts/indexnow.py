#!/usr/bin/env python3
"""IndexNow 推送（Bing / Yandex / Seznam / Naver 等共享协议）。

Bing 控制台那条「Some of your recently published pages were not submitted via
IndexNow」= 站点已挂 Key（Bing 认得出），但页面更新后没人调 IndexNow 接口。
改代码不会修好它，只有「每次发布都真的推一次」才会消。

本脚本做四件事：
  1. 自动识别 Key（web/<32位hex>.txt，文件名即 Key）
  2. 校验 Key 线上可访问且内容与文件名一致（不一致时 IndexNow 一律 403，白推）
  3. 只推「本次真正变了」的 URL（比对 .seo/indexnow-state.json 里的 lastmod），
     避免每次全量推送被引擎当噪音
  4. 推成功才落状态文件；失败原样返回 HTTP 状态与响应体

用法：
  python3 scripts/indexnow.py                # 推 sitemap 全部 URL（首次/重建索引用）
  python3 scripts/indexnow.py --changed      # 只推变更过的（日常发布用这个）
  python3 scripts/indexnow.py --urls https://wscard.games/blog/xxx
  python3 scripts/indexnow.py --dry-run      # 只打印将要推送的 URL
"""
from __future__ import annotations

import json
import pathlib
import re
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
WEB = ROOT / "web"
STATE = ROOT / ".seo" / "indexnow-state.json"
HOST = "wscard.games"
ENDPOINTS = ["https://api.indexnow.org/indexnow", "https://www.bing.com/indexnow"]
UA = "zgcard-seo/1.0 (+https://wscard.games)"


def find_key() -> str:
    cands = [p for p in WEB.glob("*.txt") if re.fullmatch(r"[0-9a-fA-F]{8,128}", p.stem) and p.read_text().strip() == p.stem]
    if len(cands) != 1:
        sys.exit(f"✗ 期望恰好 1 个 IndexNow Key 文件（web/<key>.txt），实际 {len(cands)} 个：{[p.name for p in cands]}")
    return cands[0].stem


def sitemap_urls() -> list[str]:
    sm = (WEB / "sitemap.xml").read_text(encoding="utf-8")
    return re.findall(r"<loc>([^<]+)</loc>", sm)


def sitemap_lastmods() -> dict[str, str]:
    sm = (WEB / "sitemap.xml").read_text(encoding="utf-8")
    return {u: d for u, d in re.findall(r"<loc>([^<]+)</loc>\s*<lastmod>([^<]+)</lastmod>", sm)}


def http(url: str, timeout: int = 20) -> tuple[int, str]:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Cache-Control": "no-cache"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read(400_000).decode("utf-8", "ignore")
    except urllib.error.HTTPError as e:
        return e.code, e.read(2000).decode("utf-8", "ignore")
    except Exception as e:  # 网络错误
        return 0, str(e)


def main() -> int:
    args = sys.argv[1:]
    dry = "--dry-run" in args
    key = find_key()
    key_loc = f"https://{HOST}/{key}.txt"

    # 1. Key 必须先能访问，否则推了也是 403
    code, body = http(key_loc)
    if code != 200 or body.strip() != key:
        print(f"✗ Key 校验失败：{key_loc} HTTP {code}，内容{'匹配' if body.strip() == key else '不匹配'}")
        print("  先部署（web/*.txt 需随镜像上线），再推 IndexNow。")
        return 2
    print(f"✓ Key 可访问：{key_loc}")

    all_urls = sitemap_urls()
    lastmods = sitemap_lastmods()
    state = json.loads(STATE.read_text()) if STATE.exists() else {}

    if "--urls" in args:
        targets = args[args.index("--urls") + 1:]
    elif "--changed" in args:
        targets = [u for u in all_urls if state.get(u) != lastmods.get(u)]
    else:
        targets = all_urls

    if not targets:
        print("✓ 没有变更的 URL，无需推送")
        return 0

    # 2. 预检：只推线上 200 且没有 noindex 的页（推 404/noindex 会被引擎判无效）
    ok, bad = [], []
    for u in targets:
        c, html = http(u)
        if c != 200:
            bad.append((u, f"HTTP {c}"))
        elif re.search(r'name=["\']robots["\'][^>]*content=["\'][^"\']*noindex', html, re.I):
            bad.append((u, "页面带 noindex"))
        else:
            ok.append(u)
    for u, why in bad:
        print(f"  ! 跳过 {u}：{why}")

    if not ok:
        print("✗ 没有可推送的 URL")
        return 1

    print(f"→ 推送 {len(ok)} 条 URL 到 IndexNow（共 {len(all_urls)} 条在 sitemap 中）")
    for u in ok:
        print(f"   {u}")

    if dry:
        print("（--dry-run，未实际提交）")
        return 0

    payload = json.dumps({
        "host": HOST,
        "key": key,
        "keyLocation": key_loc,
        "urlList": ok,
    }).encode()
    accepted = False
    for endpoint in ENDPOINTS:
        req = urllib.request.Request(endpoint, data=payload, method="POST",
                                     headers={"Content-Type": "application/json; charset=utf-8",
                                              "User-Agent": UA})
        try:
            with urllib.request.urlopen(req, timeout=25) as r:
                print(f"✓ {endpoint} → HTTP {r.status}（200/202 表示已接收）")
                accepted = True
                break
        except urllib.error.HTTPError as e:
            print(f"✗ {endpoint} → HTTP {e.code} {e.read(500).decode('utf-8', 'ignore')}")
        except Exception as e:
            print(f"✗ {endpoint} → {e}")

    if not accepted:
        return 1

    STATE.parent.mkdir(exist_ok=True)
    for u in ok:
        state[u] = lastmods.get(u, time.strftime("%Y-%m-%d"))
    STATE.write_text(json.dumps(state, indent=2, ensure_ascii=False, sort_keys=True) + "\n")
    print(f"✓ 已记录到 {STATE.relative_to(ROOT)}（下次 --changed 只推新变的页）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
