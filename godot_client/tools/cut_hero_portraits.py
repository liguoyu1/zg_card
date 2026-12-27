#!/usr/bin/env python3
"""批量把人像立绘抠成透明底 webp，输出到 assets/art/heroes_cut/<id>.webp。

用法（在 godot_client 目录）：
    python3 tools/cut_hero_portraits.py

依赖：mediakit-cli（Cloud 抠图）+ Pillow。已存在的文件默认跳过，--force 重跑。
"""
import json
import os
import subprocess
import sys
import time
import urllib.request

SRC_DIR = "assets/art/heroes"
OUT_DIR = "assets/art/heroes_cut"
DATA = "assets/data/heroes.json"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"


def cut_one(src: str) -> str:
    out = subprocess.run(
        ["mediakit-cli", "image", "remove-image-background",
         "--image-url", src, "--scene", "general", "--output-format", "png"],
        capture_output=True, text=True, timeout=300)
    if out.returncode != 0:
        raise RuntimeError(out.stderr.strip() or out.stdout.strip())
    text = out.stdout.strip()
    start = text.find("{")
    meta = json.loads(text[start:]) if start >= 0 else {}
    if not meta.get("image_url"):
        raise RuntimeError("no image_url: " + out.stdout[:200])
    return meta["image_url"]


def download(url: str, dst: str) -> None:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    tmp = dst + ".png.tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    from PIL import Image
    im = Image.open(tmp).convert("RGBA")
    im.save(dst, "WEBP", quality=88, method=4)
    os.remove(tmp)


def main() -> int:
    force = "--force" in sys.argv
    os.makedirs(OUT_DIR, exist_ok=True)
    heroes = json.load(open(DATA, encoding="utf-8"))["heroes"]
    # id -> 现有 webp 文件名（按 art 路径去掉目录与扩展名）
    todo = []
    for h in heroes:
        stem = os.path.splitext(os.path.basename(h["art"]))[0]
        # heroes.json 的 art 是美术交付名（bingjia_sunbin.png），仓库里统一裁成纯 id 名
        stem = stem.split("_")[-1] if not os.path.exists(os.path.join(SRC_DIR, stem + ".webp")) else stem
        src = os.path.join(SRC_DIR, stem + ".webp")
        if not os.path.exists(src):
            print(f"[skip] 缺立绘 {src}")
            continue
        dst = os.path.join(OUT_DIR, stem + ".webp")
        if os.path.exists(dst) and not force:
            continue
        todo.append((h["id"], stem, src, dst))
    print(f"待处理 {len(todo)} 张")
    for i, (hid, stem, src, dst) in enumerate(todo, 1):
        t0 = time.time()
        try:
            url = cut_one(src)
            download(url, dst)
            print(f"[{i}/{len(todo)}] {hid} {stem} ok {time.time()-t0:.1f}s -> {dst}")
        except Exception as e:  # noqa: BLE001
            print(f"[{i}/{len(todo)}] {hid} {stem} FAILED: {e}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
