#!/usr/bin/env python3
"""生成冒险章节主视觉（5 张 16:9 宽幅），供章节横幅与关卡卡背景使用。

  python3 tools/regen_chapter_art.py            # 全部缺的章节
  python3 tools/regen_chapter_art.py --ids chapter_1 chapter_3
  python3 tools/regen_chapter_art.py --force    # 已存在也重跑

产物：assets/ui/chapters/<chapter_id>.webp（1280×720，质量 88）
断点状态：/tmp/chapter_art_state.json（已成功的 file_id，避免重复排队）
凭证：~/Library/Application Support/mediaforge/env（MEDIAFORGE_API_KEY / MEDIAFORGE_BASE）
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import threading
import time
import urllib.error
import urllib.request

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "ui" / "chapters"
STATE = pathlib.Path("/tmp/chapter_art_state.json")
MODEL = "qwen-image-2.1-turbo"
SIZE = (1280, 720)

STYLE = (
    "Premium AAA historical dark-fantasy concept art, Warring States period China, "
    "painterly oil brushwork with crisp focal detail, cinematic volumetric light, "
    "desaturated slate-blue, charcoal and antique bronze-gold palette, aged silk texture, "
    "wide establishing shot, quiet negative space in the lower third for UI text, "
    "no text, no letters, no calligraphy, no watermark, no logo, no border, no frame"
)

CHAPTERS = {
    "chapter_1": (
        "A vast dawn battlefield before a misty mountain pass: massed bronze-armored armies "
        "with tattered crimson banners facing each other across a river ford, distant war chariots, "
        "cold fog rolling over reeds, faint gold sunrise breaking behind the ridge."
    ),
    "chapter_2": (
        "The courtyard of an ancient academy of the Hundred Schools: stone terraces and bronze ritual "
        "vessels, rows of bamboo scrolls and hanging silk diagrams, robed scholars in muted indigo and "
        "jade debating under old pine trees, incense smoke drifting across carved eaves, overcast light."
    ),
    "chapter_3": (
        "The final siege to unify the realm: a colossal city gate wreathed in smoke and embers, "
        "battering rams and siege ladders, thousands of banners converging, arrows in flight, "
        "storm light breaking through ash clouds, distant palace roofs beyond the wall."
    ),
    "chapter_4": (
        "A candlelit war room at night: an enormous silk campaign map spread over a bronze table, "
        "carved wooden troop markers and seals scattered across it, aged bamboo scrolls, "
        "one small Warring States bronze oil lamp with a low flame (no glass chimney, no modern lamp), "
        "shadows of strategists cast on the wall, faint blue moonlight through a lattice window."
    ),
    "chapter_5": (
        "The imperial audience hall of the first emperor: a towering bronze throne approached by long "
        "stone stairs, rows of silent terracotta-warrior silhouettes in the gloom, immense black banners "
        "with gold trim, shafts of antique-gold light falling through high narrow windows, dust motes."
    ),
}


def env() -> dict:
    path = pathlib.Path(os.path.expanduser(
        "~/Library/Application Support/mediaforge/env"))
    out = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if "=" in line and not line.strip().startswith("#"):
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip()
    return out


E = env()
BASE = E["MEDIAFORGE_BASE"]
KEY = E["MEDIAFORGE_API_KEY"]
HEAD = {"Authorization": "Bearer " + KEY}


def load_state() -> dict:
    if STATE.exists():
        try:
            return json.loads(STATE.read_text())
        except Exception:
            return {}
    return {}


def save_state(st: dict) -> None:
    STATE.write_text(json.dumps(st, indent=2))


def submit(prompt: str, seed: int) -> str:
    body = json.dumps({
        "model": MODEL, "prompt": prompt, "aspect_ratio": "16:9", "seed": seed,
    }).encode("utf-8")
    req = urllib.request.Request(
        BASE + "/mediaforge/v1/image_generation", data=body,
        headers={**HEAD, "Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(req, timeout=90) as r:
        data = json.load(r)
    tid = data.get("task_id")
    if not tid:
        raise RuntimeError(f"submit failed: {data}")
    print(f"[submit] {tid}", flush=True)
    return tid


def wait_task(tid: str, max_wait: int = 600) -> str:
    deadline = time.monotonic() + max_wait
    while time.monotonic() < deadline:
        try:
            req = urllib.request.Request(
                f"{BASE}/mediaforge/v1/image_generation/{tid}", headers=HEAD)
            with urllib.request.urlopen(req, timeout=60) as r:
                task = json.load(r).get("task", {})
            st = task.get("status")
            if st == "succeeded":
                return task["file_id"]
            if st == "failed":
                raise RuntimeError(f"task failed: {task.get('error')}")
        except urllib.error.HTTPError as e:
            if e.code not in (429, 500, 502, 503):
                raise
        time.sleep(4)
    raise TimeoutError(tid)


def download(fid: str, dest: pathlib.Path, workers: int = 24) -> None:
    """单连接限速 2–3KB/s，按 Range 分段 + 多线程并发取回整图。"""
    url = f"{BASE}/v1/files/retrieve_content?file_id={fid}"
    total = 0
    for _ in range(4):
        req = urllib.request.Request(url, headers={**HEAD, "Range": "bytes=0-0"})
        with urllib.request.urlopen(req, timeout=45) as r:
            cr = r.headers.get("Content-Range", "")
        if "/" in cr:
            total = int(cr.rsplit("/", 1)[1])
            break
        time.sleep(2)
    if total <= 0:
        req = urllib.request.Request(url, headers=HEAD)
        with urllib.request.urlopen(req, timeout=180) as r:
            dest.write_bytes(r.read())
        return

    # 单连接约 2–3KB/s，且服务端 60s 左右会掐掉闲置连接：
    # 分片要小到单段能在 30s 内读完，所以分片数直接给到 24。
    part = max(32 * 1024, total // workers + 1)
    chunks: list[bytes | None] = [None] * workers
    lock = threading.Lock()

    def fetch(i: int) -> None:
        """逐段流式取，连接被掐断就从断点续，避免整段重来。"""
        start = i * part
        if start >= total:
            chunks[i] = b""
            return
        end = min(total - 1, start + part - 1)
        buf = b""
        fails = 0
        while start + len(buf) <= end and fails < 30:
            a = start + len(buf)
            try:
                req = urllib.request.Request(url, headers={
                    **HEAD, "Range": f"bytes={a}-{end}"})
                with urllib.request.urlopen(req, timeout=60) as r:
                    while True:
                        d = r.read(4096)
                        if not d:
                            break
                        buf += d
            except Exception as e:  # noqa: BLE001
                fails += 1
                if fails in (1, 5, 15):
                    print(f"  chunk {i} resume@{len(buf)}: {e}", flush=True)
                time.sleep(1.0 + fails * 0.5)
        if len(buf) == end - start + 1:
            chunks[i] = buf
            with lock:
                print(f"  chunk {i} ok {len(buf)}", flush=True)
            return
        raise RuntimeError(f"chunk {i} failed {len(buf)}/{end-start+1}")

    threads = [threading.Thread(target=fetch, args=(i,)) for i in range(workers)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    dest.write_bytes(b"".join(c or b"" for c in chunks))
    if dest.stat().st_size != total:
        raise RuntimeError(f"size mismatch {dest.stat().st_size} != {total}")


def to_webp(src: pathlib.Path, dst: pathlib.Path) -> None:
    im = Image.open(src).convert("RGB")
    w, h = im.size
    target = SIZE[0] / SIZE[1]
    # 居中裁到 16:9 再缩放，避免模型给出的比例有偏差
    if abs(w / h - target) > 0.01:
        if w / h > target:
            nw = int(round(h * target))
            left = (w - nw) // 2
            im = im.crop((left, 0, left + nw, h))
        else:
            nh = int(round(w / target))
            top = (h - nh) // 2
            im = im.crop((0, top, w, top + nh))
    im = im.resize(SIZE, Image.LANCZOS)
    dst.parent.mkdir(parents=True, exist_ok=True)
    im.save(dst, "WEBP", quality=88, method=6)
    print(f"[webp] {dst} {dst.stat().st_size//1024}KB", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ids", nargs="*", default=list(CHAPTERS))
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--seed", type=int, default=20261228)
    ap.add_argument("--submit-only", action="store_true")
    ap.add_argument("--workers", type=int, default=32)
    args = ap.parse_args()

    OUT.mkdir(parents=True, exist_ok=True)
    state = load_state()
    tmp = pathlib.Path("/tmp/chapter_art_raw")
    tmp.mkdir(exist_ok=True)

    todo = [c for c in args.ids if c in CHAPTERS
            and (args.force or not (OUT / f"{c}.webp").exists())]
    if not todo:
        print("[done] nothing to do")
        return

    # 阶段一：先把 5 张全部排进队列（服务端单实例串行，排队比一张张等更快）
    for idx, cid in enumerate(todo):
        ent = {} if args.force else state.get(cid, {})
        if not ent.get("task_id"):
            ent["task_id"] = submit(f"{CHAPTERS[cid]} {STYLE}", args.seed + idx)
            state[cid] = ent
            save_state(state)
            print(f"[queued] {cid} {ent['task_id']}", flush=True)

    if args.submit_only:
        return

    # 阶段二：等每张出图，记下 file_id
    for cid in todo:
        ent = state.get(cid, {})
        if not ent.get("file_id") and ent.get("task_id"):
            ent["file_id"] = wait_task(str(ent["task_id"]))
            state[cid] = ent
            save_state(state)
            print(f"[ready] {cid} {ent['file_id']}", flush=True)

    # 阶段三：并行分片下载；单连接很慢，失败就重试，直到拿全
    for cid in todo:
        dst = OUT / f"{cid}.webp"
        if dst.exists() and not args.force:
            continue
        fid = str(state.get(cid, {}).get("file_id", ""))
        if fid == "":
            print(f"[skip] {cid} no file_id")
            continue
        raw = tmp / f"{cid}.png"
        for attempt in range(5):
            try:
                download(fid, raw, args.workers)
                if raw.stat().st_size > 100_000:
                    break
            except Exception as e:  # noqa: BLE001
                print(f"[retry {attempt}] {cid}: {e}", flush=True)
                time.sleep(3)
        else:
            print(f"[fail] {cid}")
            continue
        to_webp(raw, dst)

    print("[done]")


if __name__ == "__main__":
    main()