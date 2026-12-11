#!/usr/bin/env python3
"""把 Flutter 客户端里的卡牌 / 英雄定义导出为 Godot 用的 JSON。

数据源头仍然是 `lib/data/cards/*.dart` 与 `lib/data/heroes/heroes_data.dart`，
本脚本只做解析，不改写原文。这样在 Flutter 客户端还在发版期间，两边数值不会漂。

用法：
    python3 tools/export_data.py            # 写入 assets/data/
    python3 tools/export_data.py --check    # 只校验，不写文件（CI 用）
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

CLIENT = Path(__file__).resolve().parents[2]          # zg_card/
GODOT = Path(__file__).resolve().parents[1]           # zg_card/godot_client
CARD_SOURCES = [
    CLIENT / "lib/data/cards/bingjia_fajia.dart",
    CLIENT / "lib/data/cards/rujia_daojia.dart",
    CLIENT / "lib/data/cards/mojia_yinyangjia_zonghengjia.dart",
    CLIENT / "lib/data/cards/neutral_cards.dart",
]
HERO_SOURCE = CLIENT / "lib/data/heroes/heroes_data.dart"
L10N = CLIENT / "assets/l10n"


def split_top_level(body: str) -> list[str]:
    """按顶层逗号切分构造参数，忽略字符串 / 列表 / 括号内部的逗号。"""
    parts, buf, depth, quote = [], [], 0, None
    i = 0
    while i < len(body):
        ch = body[i]
        if quote:
            buf.append(ch)
            if ch == "\\":
                i += 1
                if i < len(body):
                    buf.append(body[i])
            elif ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
            buf.append(ch)
        elif ch in "([{":
            depth += 1
            buf.append(ch)
        elif ch in ")]}":
            depth -= 1
            buf.append(ch)
        elif ch == "," and depth == 0:
            parts.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
        i += 1
    if "".join(buf).strip():
        parts.append("".join(buf).strip())
    return parts


def iter_constructors(text: str, name: str):
    """依次产出 `Name( ... )` 的参数体。"""
    pattern = re.compile(r"\b" + name + r"\(")
    pos = 0
    while True:
        m = pattern.search(text, pos)
        if not m:
            return
        start = m.end()
        depth, quote, i = 0, None, start
        while i < len(text):
            ch = text[i]
            if quote:
                if ch == "\\":
                    i += 1
                elif ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                if depth == 0:
                    break
                depth -= 1
            i += 1
        yield text[start:i]
        pos = i + 1


def parse_value(raw: str):
    raw = raw.strip()
    if not raw:
        return None
    if raw[0] in "'\"":
        body = raw[1:-1]
        return body.replace("\\'", "'").replace('\\"', '"').replace("\\n", "\n")
    if raw.startswith("["):
        inner = raw[1:-1].strip()
        if not inner:
            return []
        out = []
        for item in split_top_level(inner):
            v = parse_value(item)
            if isinstance(v, str) and "." in v:
                v = v.split(".")[-1]
            out.append(v)
        return out
    if re.fullmatch(r"-?\d+", raw):
        return int(raw)
    if raw in ("true", "false"):
        return raw == "true"
    if "." in raw:
        # 枚举字面量，如 CardType.minion / Keyword.divineShield
        return raw.split(".")[-1]
    return raw


def parse_block(body: str) -> dict:
    out = {}
    for part in split_top_level(body):
        if ":" not in part:
            continue
        key, _, value = part.partition(":")
        out[key.strip()] = parse_value(value)
    return out


def snake(word: str) -> str:
    return re.sub(r"(?<!^)(?=[A-Z])", "_", word).lower()


def load_cards() -> list[dict]:
    cards, seen = [], set()
    for src in CARD_SOURCES:
        text = src.read_text(encoding="utf-8")
        # 只取顶层 const List<Card> 里的条目：去掉函数体里的临时 Card(
        for body in iter_constructors(text, "Card"):
            raw = parse_block(body)
            cid = raw.get("id")
            if not cid or cid in seen:
                continue
            seen.add(cid)
            card = {
                "id": cid,
                "name": raw.get("name", cid),
                "type": snake(raw.get("type", "minion")),
                "cost": int(raw.get("cost", 0)),
                "attack": int(raw.get("attack", 0)),
                "health": int(raw.get("health", 0)),
                "description": raw.get("description", ""),
                "keywords": [snake(k) for k in (raw.get("keywords") or [])],
                "owner": snake(raw.get("owner", "neutral")),
                "rarity": snake(raw.get("rarity", "common")),
                "flavor": raw.get("flavor", ""),
                "image": raw.get("imageAsset", ""),
            }
            if card["type"] == "minion" and card["health"] > 0:
                card["max_health"] = int(raw.get("maxHealth") or card["health"])
            cards.append(card)
    cards.sort(key=lambda c: (c["owner"], c["cost"], c["id"]))
    return cards


def load_heroes() -> list[dict]:
    text = HERO_SOURCE.read_text(encoding="utf-8")
    heroes, seen = [], set()
    for body in iter_constructors(text, "Hero"):
        raw = parse_block(body)
        hid = raw.get("id")
        if not hid or hid in seen:
            continue
        seen.add(hid)
        heroes.append({
            "id": hid,
            "name": raw.get("name", hid),
            "class": raw.get("className", "neutral"),
            "kingdom": raw.get("kingdom", ""),
            "health": int(raw.get("health", 30)),
            "power_name": raw.get("heroPowerName", ""),
            "power_desc": raw.get("heroPowerDescription", ""),
            "skill": snake(raw.get("skillType", "defensive")),
            "flavor": raw.get("flavor", ""),
            "art": raw.get("artAsset", ""),
        })
    heroes.sort(key=lambda h: (h["class"], h["id"]))
    return heroes


def warn_mismatch(cards: list[dict], heroes: list[dict]) -> list[str]:
    """数据层自检：解析结果必须和 l10n 里的条目对得上，否则说明解析漏了字段。"""
    problems = []
    en = json.loads((L10N / "en.json").read_text(encoding="utf-8"))
    card_keys = {k.split(".")[1] for k in en if k.startswith("card.") and k.endswith(".name")}
    hero_keys = {k.split(".")[1] for k in en if k.startswith("hero.") and k.endswith(".name")}
    ids = {c["id"] for c in cards}
    for cid in sorted(card_keys - ids):
        problems.append(f"l10n 有卡牌 {cid}，导出数据没有")
    for cid in sorted(ids - card_keys):
        problems.append(f"导出数据有卡牌 {cid}，l10n 没有（会退回中文名）")
    hids = {h["id"] for h in heroes}
    for hid in sorted(hero_keys - hids):
        problems.append(f"l10n 有英雄 {hid}，导出数据没有")
    for hid in sorted(hids - hero_keys):
        problems.append(f"导出数据有英雄 {hid}，l10n 没有")
    for c in cards:
        if c["type"] == "minion" and c["attack"] <= 0 and c["cost"] > 0:
            problems.append(f"{c['id']} 是随从但攻击力为 0，疑似解析漏字段")
        if c["type"] not in ("minion", "spell", "weapon"):
            problems.append(f"{c['id']} 类型异常: {c['type']}")
    return problems


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只校验不写文件")
    args = ap.parse_args()

    cards = load_cards()
    heroes = load_heroes()
    problems = warn_mismatch(cards, heroes)

    by_type, by_owner = {}, {}
    for c in cards:
        by_type[c["type"]] = by_type.get(c["type"], 0) + 1
        by_owner[c["owner"]] = by_owner.get(c["owner"], 0) + 1
    print(f"卡牌 {len(cards)} 张  {by_type}")
    print(f"英雄 {len(heroes)} 位  按职业 {by_owner}")
    for p in problems[:20]:
        print("  ! " + p)
    if len(problems) > 20:
        print(f"  ... 另有 {len(problems) - 20} 条")

    if args.check:
        return 1 if problems else 0

    out = GODOT / "assets/data"
    out.mkdir(parents=True, exist_ok=True)
    (out / "cards.json").write_text(
        json.dumps({"version": 1, "cards": cards}, ensure_ascii=False, indent=1),
        encoding="utf-8")
    (out / "heroes.json").write_text(
        json.dumps({"version": 1, "heroes": heroes}, ensure_ascii=False, indent=1),
        encoding="utf-8")
    print(f"写入 {out/'cards.json'} / {out/'heroes.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())