#!/usr/bin/env python3
"""用 v2 身份锚点体系重构 21 张英雄立绘（AAA 暗黑奇幻 concept art）。

英雄是具名历史人物，提示词不走随机身份，而按姓名 + 学派 + 国籍 + 典故
制定专属身份/道具/场景，再叠加 12 维正交锚点中的光线/构图/风格，
保证 21 张彼此可辨、且卡面与英雄选择页的深墨金 UI 同调。

用法：
  python3 tools/regen_hero_art.py --probe          # 先出 3 张样张到 /tmp/hero_probes
  python3 tools/regen_hero_art.py --all --workers 4
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import pathlib
import threading
import time

import regen_card_art as rc

ROOT = rc.ROOT
ART = rc.ART
SOURCE = rc.SOURCE
DATA = rc.DATA

# 21 位具名历史人物的专属视觉身份（英文，避免中文书法入画）
HERO_IDENTITY = {
    "H_B001": ("Sun Bin, crippled master strategist of Qi, seated in a dark war chariot",
               "bamboo war map scrolls and bronze tactical markers",
               "misty mountain pass with distant beacon fires"),
    "H_B002": ("Wu Qi, stern Wei military reformer and commander",
               "blood-stained bronze sword and a rigid wooden drill tablet",
               "frost-covered parade ground with rows of spears"),
    "H_B003": ("Lian Po, veteran Zhao general with a white-streaked beard",
               "heavy bronze halberd and a bundle of thorny bramble rods",
               "stone courtyard of a fortified Zhao gatehouse"),
    "H_D001": ("Laozi, elderly Taoist sage with long silver hair and beard",
               "a weathered ox-hide scroll and a jade disc",
               "misty cliffside above a winding river, gnarled pine"),
    "H_D002": ("Zhuangzi, free-spirited Taoist philosopher in loose robes",
               "a butterfly-shaped jade pendant and a bamboo flute",
               "autumn mountain stream under a pale moon"),
    "H_D003": ("Liezi, serene Taoist master of wind-riding",
               "a reed gourd and a flowing silk ribbon",
               "windswept ridge above clouds, swirling leaves"),
    "H_F001": ("Shang Yang, resolute Qin legalist reformer",
               "a bronze decree tablet and a rolled bamboo legal code",
               "stern stone hall with bronze ritual vessels and torchlight"),
    "H_F002": ("Han Fei, cold-eyed legalist philosopher of Han",
               "a bronze weight scale and sharp bamboo slips",
               "dim stone chamber with chained scroll racks"),
    "H_F003": ("Shen Buhai, calculating minister of statecraft",
               "an ornate bronze seal and a lacquered counting board",
               "candlelit administrative hall with dark wooden pillars"),
    "H_M001": ("Mozi, austere Mohist master in coarse hemp robes",
               "a wooden siege-defense model and a worn carpenter's square",
               "fortified city wall at dusk with scaffolding"),
    "H_M002": ("Gongshu Ban (Lu Ban), ingenious master carpenter and engineer",
               "bronze woodworking tools and a mechanical wooden bird",
               "workshop lit by furnace glow, timber and bronze gears"),
    "H_M003": ("Qin Huali, disciplined Mohist city-defense commander",
               "a heavy crossbow and a rolled siege blueprint",
               "rain-soaked battlements with burning oil cauldrons"),
    "H_R001": ("Confucius, dignified Lu scholar with a long beard",
               "a bamboo scroll of rites and a worn wooden carriage yoke",
               "ancient stone steps beneath a gnarled cypress"),
    "H_R002": ("Mencius, principled Confucian scholar",
               "a scroll of governance and a bronze ritual jade",
               "quiet courtyard with a stone well and autumn leaves"),
    "H_R003": ("Xunzi, rigorous Confucian thinker with a stern gaze",
               "a bamboo bundle of ritual texts and a bronze bell",
               "temple library lit by a single lamp, dark wooden shelves"),
    "H_Y001": ("Zou Yan, mystic scholar of the Five Phases",
               "a bronze cosmological disk and star charts",
               "night observatory on a high terrace, celestial mist"),
    "H_Y002": ("Gan De, meticulous Qi astronomer",
               "a bronze armillary sphere and a star map scroll",
               "rooftop astronomical platform under a moonlit sky"),
    "H_Y003": ("Shi Shen, Wei astronomer charting the heavens",
               "a bronze gnomon and a star catalogue tablet",
               "stone observatory amidst drifting clouds and lanterns"),
    "H_Z001": ("Su Qin, ambitious diplomat wearing six ministerial seals",
               "a bundle of silk alliance treaties and a bronze seal",
               "night council chamber with a vast map of six states"),
    "H_Z002": ("Zhang Yi, sharp-witted Qin strategist",
               "a rolled silk treaty and a bronze diplomatic token",
               "torchlit corridor of a Qin palace, dark banners"),
    "H_Z003": ("Guiguzi, enigmatic founder of the School of Diplomacy",
               "a bamboo divination staff and a weathered jade compass",
               "mist-shrouded mountain cave with a glowing bronze mirror"),
}

STYLE = (
    "Premium AAA dark-fantasy game hero portrait, vertical portrait, "
    "painterly oil-brush texture with crisp focal detail, cinematic chiaroscuro lighting, "
    "desaturated slate-blue, charcoal and antique bronze-gold palette, "
    "no text, no letters, no calligraphy, no border, no frame, no logo, no watermark, "
    "no glowing halo behind head, no generic dark armored general"
)


def build_hero_prompt(hero: dict, fn: str) -> str:
    hid = hero["id"]
    key = f"{hid}|{fn}"
    who, prop, setting = HERO_IDENTITY[hid]
    mood = rc.SCHOOL_MOOD.get(hero["class"], rc.SCHOOL_MOOD["neutral"])
    light = rc.stable_pick(rc.LIGHT, key, "hero_light")
    framing = rc.stable_pick(rc.FRAMING, key, "hero_framing")
    pose = rc.stable_pick(rc.POSE, key, "hero_pose")
    return (
        f"Hero character concept portrait: {who}. Carrying {prop}. "
        f"Pose: {pose}. Environment: {setting}; {mood}. "
        f"Hero power theme: {hero['power_desc']}. "
        f"{light}. {framing}. {STYLE}."
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--probe", action="store_true")
    ap.add_argument("--ids", nargs="*", default=[])
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--out", type=pathlib.Path, default=None)
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    heroes = json.load(open(DATA / "heroes.json", encoding="utf-8"))["heroes"]
    imgs = json.load(open(DATA / "card_images.json", encoding="utf-8"))["_heroImageMap"]
    targets = heroes
    if args.probe:
        targets = [h for h in heroes if h["id"] in ("H_B001", "H_D001", "H_Z001")]
    elif args.ids:
        targets = [h for h in heroes if h["id"] in set(args.ids)]
    elif not args.all:
        ap.error("specify --all / --probe / --ids")
    outdir = args.out or (ART / "heroes")
    state = rc.load_state()

    lock = threading.Lock()
    counter = {"n": 0}
    generated: list[dict] = []

    def process(pair):
        hero, idx = pair
        hid = hero["id"]
        fn = imgs[hid]
        dest = outdir / fn
        if dest.exists() and not args.force:
            return
        prompt = build_hero_prompt(hero, fn)
        seed = 20000 + sum(ord(ch) * (i + 1) for i, ch in enumerate(hid))
        print(f"[{idx}/{len(targets)}] {hid} {hero['name']} -> {fn}", flush=True)
        try:
            tid = rc.submit(prompt, seed)
            fid = rc.wait_task(tid)
            tmp = dest.with_suffix(".png")
            rc.download_parallel(fid, tmp)
            with lock:
                state["done"][hid] = {"fid": fid, "file": str(dest), "prompt": prompt}
                state["failed"].pop(hid, None)
                generated.append({"id": hid, "file": str(dest),
                                  "brief": f"hero {hero['name']} / {hero['class']} / {hero['kingdom']}"})
                rc.save_state(state)
            counter["n"] += 1
        except Exception as e:
            with lock:
                state["failed"][hid] = str(e)
                rc.save_state(state)
            print(f"  FAILED {hid}: {e}", flush=True)

    items = [(h, i) for i, h in enumerate(targets, 1)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
        list(ex.map(process, items))
    if generated and not args.probe:
        lines = ["", "## 英雄立绘重构（v2 身份锚点，21 位具名历史人物）", "",
                 "| 英雄 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |",
                 "|---|---|---|---|---|---|---|"]
        for e in generated:
            lines.append(f"| {e['id']} | `{e['file']}` | {rc.MODEL} | {e['brief']} | 2026-12-25 | "
                         "PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |")
        with open(SOURCE, "a", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    print(f"DONE generated={counter['n']} failed={len([k for k in state['failed'] if k.startswith('H_')])}", flush=True)


if __name__ == "__main__":
    main()
