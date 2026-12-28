#!/usr/bin/env python3
"""按「欧美日韩 AAA 暗黑奇幻 concept art」风格重构卡牌立绘并批量生产。

v2 关键改进（解决第一轮「几乎全是黑甲武将 + 3 组同名卡完全相同」）：
  - 每张卡由 (card_id, name, type, owner) 派生稳定的【角色身份锚点】：
    性别/年龄/身份职业/服装与配色/武器或道具/姿态/机位/场景/天气/光线/构图，
    由 12 个正交维度做伪随机组合，同卡重跑结果一致、不同卡组合几乎不重复。
  - 同名卡（方士/刺客/谋士等）按卡牌 ID 加差异化身份后缀，绝不产出同一张图。
  - 提示词全英文（规避中文书法/题字），强约束 no text / no halo / no black-armor-clone。
  - 16 线程 HTTP Range 并发下载，断点续跑（/tmp/card_regen_state.json）。

用法：
  python3 tools/regen_card_art.py --ids B004 B017 --out /tmp/card_regen_probe
  python3 tools/regen_card_art.py --all --workers 8
  python3 tools/regen_card_art.py --retry-failed --workers 4
"""
from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import pathlib
import threading
import time
import urllib.request

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = ROOT / "assets" / "data"
ART = ROOT / "assets" / "art"
SOURCE = ART / "SOURCE.md"
BASE = "http://8.222.225.115:10015"
KEY = "mf-mO8PwspWPdWIpTYAV3H6c5aLHCyRPGf0300U0SgQD-g"
MODEL = "qwen-image-2.1-turbo"
STATE = pathlib.Path("/tmp/card_regen_state.json")

# 风格锚点：保留统一的低饱和暗黑奇幻基调（不强制黑甲、不强制光环）
STYLE = (
    "Premium AAA dark-fantasy trading card game illustration, vertical portrait, "
    "painterly oil-brush texture with crisp focal detail, cinematic lighting, "
    "desaturated slate-blue, charcoal and antique bronze-gold palette, "
    "no text, no letters, no calligraphy, no border, no frame, no logo, no watermark, "
    "no glowing halo behind head, no generic dark armored general"
)

# 12 个正交维度：每张卡按 ID 稳定派生一套独特组合
PERSONA = [
    "young female scout", "weathered veteran commander", "scholar in layered robes",
    "stoic helmeted infantry soldier", "mystic Taoist priestess", "nomad horse archer",
    "elderly strategist with white beard", "hooded assassin", "bronze-armored duke",
    "scroll-bearing diplomat", "battle-scarred standard bearer", "ritual drummer",
    "night-watch sentinel", "wandering swordsman", "temple guardian monk",
    "alchemist with jade vials", "war cart driver", "royal banner maiden",
]
ATTIRE = [
    "crimson-dyed leather lamellar armor", "deep indigo silk robe with bronze trim",
    "weathered bronze scale cuirass over hemp tunic", "ash-grey woven cloak and straw hat",
    "layered emerald scholar robes with jade pendants", "fur-lined northern frontier coat",
    "lacquered black leather brigandine with red sash", "off-white mourning linen and bamboo crown",
    "ornate bronze ceremonial plate with tiger pauldrons", "travel-worn darkgreen tunic and straw sandals",
]
PROP = [
    "curved bronze dao saber", "long halberd with red tassel", "bamboo scroll tube",
    "ornate crossbow", "pair of twin short swords", "bronze ritual bell",
    "weathered war banner", "jade talisman fan", "iron-bound war drum",
    "bronze mirror disk", "wicker quiver of arrows", "lacquered command token",
    "heavy two-handed ji halberd", "silk map of battle routes", "bronze dagger and whetstone",
]
POSE = [
    "three-quarter standing, weight on one leg, looking off-frame",
    "low heroic angle, cloak swept by wind, mid-stride",
    "seated beside a war map, one hand resting on a scroll",
    "crouched behind a stone parapet, weapon ready",
    "side profile, walking through mist toward camera",
    "dynamic forward lunge, weapon raised, motion blur in background",
    "front-facing calm portrait at waist height, hands clasped",
    "back turned slightly over shoulder, banner streaming behind",
    "kneeling beside a brazier, inspecting a talisman",
    "mounted silhouette on a dark warhorse, reins drawn taut",
]
SETTING = [
    "misty bamboo grove at dawn", "rain-slick palace courtyard at dusk",
    "snowy northern mountain pass", "burning watchtower against overcast sky",
    "flooded rice paddies with distant torches", "ancient bronze ritual altar in cavern",
    "war camp at night with dying embers", "collapsed city gate in grey fog",
    "cliffside monastery above clouds", "moonlit river bank with reed boats",
    "dusty cavalry road at sunset", "map room lit by a single oil lamp",
    "ruined acropolis with tattered banners", "stormy battlefield before clash",
]
LIGHT = [
    "cold blue moonlight with warm torch rim", "overcast diffused daylight, muted tones",
    "single amber lantern glow from below", "silver dawn backlight through fog",
    "dramatic side-light from a burning brazier", "high-contrast storm lightning in distance",
    "cool moonlit rim with faint gold reflection", "soft golden hour haze through dust",
]
FRAMING = [
    "subject centered upper two thirds, generous dark lower vignette",
    "subject slightly left of center, negative space on right, dark lower fade",
    "subject slightly right of center, diagonal composition, dark lower fade",
    "close waist-up portrait, lower third fades into deep shadow",
    "full-body figure from low angle, lower third fades into deep shadow",
]
SCHOOL_MOOD = {
    "bingjia": "northern war frontier, steel and frost, tattered crimson banners",
    "fajia": "stern stone halls, bronze ritual vessels, ink-black decrees",
    "rujia": "aged parchment, ceremonial jade, solemn temple courtyards",
    "daojia": "misty mountain cliffs, flowing robes, faint talisman glow",
    "mojia": "shadowed war camp, dark iron, smoky braziers",
    "yinyangjia": "moonlit celestial charts, bronze mirrors, arcane mist",
    "zonghengjia": "strategist maps and silk banners, candlelit war room",
    "neutral": "warring states ruins, overcast sky, dust and embers",
}
RARITY_ACCENT = {
    "common": "restrained grounded palette, no supernatural effects",
    "rare": "subtle cool-blue rim light, slight atmospheric magic",
    "epic": "violet arcane wisps, god rays through clouds",
    "legendary": "radiant antique-gold light shafts, heroic composition",
}


def stable_pick(pool: list[str], key: str, salt: str) -> str:
    h = hashlib.sha256(f"{key}|{salt}".encode("utf-8")).digest()
    return pool[int.from_bytes(h[:4], "big") % len(pool)]


def api_headers() -> dict:
    return {"Authorization": "Bearer " + KEY, "Content-Type": "application/json"}


def get_json(url: str, timeout: int = 40) -> dict:
    last = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"Authorization": "Bearer " + KEY})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return json.load(r)
        except Exception as e:
            last = e
            time.sleep(1.5 * (attempt + 1))
    raise last


def build_prompt(card: dict, art_key: str = "") -> str:
    cid = card["id"]
    # 同名卡（D007/N011 方士、Z003/N016 刺客）共用文件名与中文名，
    # 必须把卡牌 ID 混入身份锚点的 salt，否则两张卡会抽到同一组人物/场景/光线。
    key = f"{cid}|{art_key}"
    name = card["name"]
    ctype = card["type"]
    cls = card.get("owner", "neutral")
    rarity = card.get("rarity", "common")
    desc = (card.get("description") or "").replace("\n", " ").strip()
    # 全英文描述：避免模型把中文说明画成竖排书法
    identity = (
        f"{stable_pick(PERSONA, key, 'persona')}, "
        f"wearing {stable_pick(ATTIRE, key, 'attire')}, "
        f"carrying {stable_pick(PROP, key, 'prop')}"
    )
    pose = stable_pick(POSE, key, "pose")
    setting = stable_pick(SETTING, key, "setting")
    light = stable_pick(LIGHT, key, "light")
    framing = stable_pick(FRAMING, key, "framing")
    mood = SCHOOL_MOOD.get(cls, SCHOOL_MOOD["neutral"])
    accent = RARITY_ACCENT.get(rarity, "")
    # 同名卡额外强制差异化
    variant = ""
    if cid in ("D007", "N011", "Z003", "N016", "Z005", "N006"):
        variant = f" Unique character design for card serial {cid}, distinct from any other character with the same title."
    if ctype == "minion":
        subject = (
            f"Character concept: '{name}' ({cls} school), {identity}. "
            f"Pose: {pose}. Environment: {setting}; {mood}. "
            f"Combat role hint: {desc}."
        )
    elif ctype == "spell":
        # 法术不画人：改为纯法术景象/器物/能量构图，和随从彻底拉开
        spell_visual = stable_pick([
            "a swirling bronze talisman array over a battlefield",
            "a shattered war banner engulfed in cold blue flame",
            "an ancient stone formation glowing with runic light",
            "a rain of bronze arrows frozen mid-air above a fortress",
            "a spectral cavalry charge emerging from mist",
            "a glowing strategist's silk map floating over smoke",
            "a massive bronze bell radiating sonic shockwaves",
            "a crimson activation sigil etched into a battlefield",
        ], key, "spell")
        subject = (
            f"Spell effect illustration for '{name}': {spell_visual}. "
            f"Visual metaphor for: {desc}. Setting: {setting}; {mood}. No human portrait."
        )
    else:
        weapon_visual = stable_pick([
            "resting diagonally across a weathered stone plinth",
            "planted upright in muddy battlefield ground",
            "suspended above an ancient bronze altar with smoke",
            "held in a gloved hand against a dark draped cloth",
            "lying beside a torn war banner and scattered scrolls",
        ], key, "weapon")
        subject = (
            f"Heroic weapon still-life: the '{name}', {identity if False else 'ornate Warring States bronze and steel craftsmanship'}, "
            f"{weapon_visual}. Setting: {setting}; {mood}. "
            f"Effect hint: {desc}."
        )
    return f"{subject} {light}. {framing}. {STYLE}. {accent}.{variant}"


def submit(prompt: str, seed: int) -> str:
    req = urllib.request.Request(
        BASE + "/mediaforge/v1/image_generation",
        data=json.dumps({
            "model": MODEL, "prompt": prompt, "aspect_ratio": "2:3", "seed": seed,
        }).encode("utf-8"),
        headers=api_headers(), method="POST",
    )
    last = None
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                body = json.load(r)
            tid = body.get("task_id")
            if tid:
                return tid
            last = RuntimeError(f"submit failed: {body}")
        except Exception as e:
            last = e
        time.sleep(1.5 * (attempt + 1))
    raise last


def wait_task(tid: str, max_wait: int = 360) -> str:
    deadline = time.monotonic() + max_wait
    while time.monotonic() < deadline:
        try:
            t = get_json(f"{BASE}/mediaforge/v1/image_generation/{tid}")
            task = t.get("task", {})
            st = task.get("status")
            if st == "succeeded":
                return task["file_id"]
            if st == "failed":
                raise RuntimeError(f"task failed: {task.get('error')}")
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503):
                time.sleep(4)
                continue
            raise
        time.sleep(3)
    raise TimeoutError(tid)


def download_parallel(fid: str, dest: pathlib.Path, workers: int = 16) -> None:
    url = f"{BASE}/v1/files/retrieve_content?file_id={fid}"
    total = 0
    for _ in range(3):
        try:
            req = urllib.request.Request(url, headers={
                "Authorization": "Bearer " + KEY, "Range": "bytes=0-0"})
            with urllib.request.urlopen(req, timeout=30) as r:
                cr = r.headers.get("Content-Range", "")
                if "/" in cr:
                    total = int(cr.split("/")[-1])
                    break
                cl = r.headers.get("Content-Length", "")
                if cl.isdigit() and int(cl) > 1000:
                    total = int(cl)
                    break
        except Exception:
            pass
        time.sleep(1)
    if total <= 0:
        raise RuntimeError(f"cannot determine size for {fid}")
    chunk = (total + workers - 1) // workers

    def fetch(i: int) -> bytes:
        a, b = i * chunk, min(total - 1, (i + 1) * chunk - 1)
        for _ in range(8):
            try:
                req = urllib.request.Request(url, headers={
                    "Authorization": "Bearer " + KEY, "Range": f"bytes={a}-{b}"})
                with urllib.request.urlopen(req, timeout=30) as r:
                    d = r.read()
                if len(d) == b - a + 1:
                    return d
            except Exception:
                pass
            time.sleep(0.5)
        return b""

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
        parts = list(ex.map(fetch, range(workers)))
    if not all(parts):
        raise RuntimeError(f"incomplete download for {fid}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    with open(dest, "wb") as f:
        for p in parts:
            f.write(p)
    with Image.open(dest) as im:
        im.load()
        im = im.convert("RGB").resize((341, 512), Image.LANCZOS)
        tmp = dest.with_suffix(".webp.tmp")
        im.save(tmp, "WEBP", quality=88, method=6)
        tmp.replace(dest.with_suffix(".webp"))


def load_state() -> dict:
    if STATE.exists():
        try:
            return json.loads(STATE.read_text("utf-8"))
        except Exception:
            pass
    return {"done": {}, "failed": {}}


def save_state(st: dict) -> None:
    STATE.write_text(json.dumps(st, ensure_ascii=False, indent=1), "utf-8")


def append_source(entries: list[dict]) -> None:
    if not entries:
        return
    lines = ["", "## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）", "",
             "| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |",
             "|---|---|---|---|---|---|---|"]
    for e in entries:
        lines.append(
            f"| {e['id']} | `{e['file']}` | {MODEL} | {e['brief']} | 2026-12-25 | "
            f"PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |")
    with open(SOURCE, "a", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--ids", nargs="*", default=[])
    ap.add_argument("--retry-failed", action="store_true")
    ap.add_argument("--out", type=pathlib.Path, default=None)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--force", action="store_true", help="overwrite even if state says done")
    args = ap.parse_args()

    cards = json.load(open(DATA / "cards.json", encoding="utf-8"))["cards"]
    imgs = json.load(open(DATA / "card_images.json", encoding="utf-8"))
    image_map = {}
    for k, folder in [("_minionImageMap", "minions"), ("_spellImageMap", "spells"),
                      ("_weaponImageMap", "weapons")]:
        for cid, fn in imgs[k].items():
            image_map[cid] = (folder, fn)

    st = load_state()
    if args.retry_failed:
        ids = list(st["failed"].keys())
    elif args.ids:
        ids = args.ids
    elif args.all:
        ids = [c["id"] for c in cards]
    else:
        ap.error("specify --all / --ids / --retry-failed")
    targets = [c for c in cards if c["id"] in set(ids)]
    if args.limit:
        targets = targets[:args.limit]
    outdir = args.out or ART

    lock = threading.Lock()
    generated: list[dict] = []
    counter = {"n": 0}

    def process(pair):
        card, idx = pair
        cid = card["id"]
        folder, fn = image_map.get(cid, ("minions", f"{cid}.webp"))
        dest = outdir / folder / fn
        if dest.exists() and not args.force and cid in st["done"]:
            return
        prompt = build_prompt(card, fn)
        seed = 9000 + sum(ord(ch) * (i + 1) for i, ch in enumerate(cid))
        print(f"[{idx}/{len(targets)}] {cid} {card['name']} ({card['type']}) -> {dest.name}", flush=True)
        try:
            tid = submit(prompt, seed)
            fid = wait_task(tid)
            target = dest.with_suffix(".png")
            download_parallel(fid, target)
            with lock:
                st["done"][cid] = {"fid": fid, "file": str(dest), "prompt": prompt}
                st["failed"].pop(cid, None)
                generated.append({"id": cid, "file": str(dest),
                                  "brief": f"{card['type']} {card['name']} / {card['owner']} / {card['rarity']}"})
                save_state(st)
            counter["n"] += 1
            if counter["n"] % 10 == 0 or counter["n"] == len(targets):
                append_source(generated[:])
                generated.clear()
        except Exception as e:
            with lock:
                st["failed"][cid] = str(e)
                save_state(st)
            print(f"  FAILED {cid}: {e}", flush=True)

    items = [(c, i) for i, c in enumerate(targets, 1)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
        list(ex.map(process, items))
    if generated:
        append_source(generated)
    print(f"DONE generated={counter['n']} failed={len(st['failed'])}", flush=True)


if __name__ == "__main__":
    main()
