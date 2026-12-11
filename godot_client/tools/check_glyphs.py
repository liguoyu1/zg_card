#!/usr/bin/env python3
"""校验界面文案里的每个字符都能被随包字体渲染。

为什么需要：Web 端没有系统字体可回落（`allow_system_fallback` 只在桌面/移动端有效），
字体里没有的字符会直接渲染成豆腐块。emoji（💰💎🏆🎴）就属于这一类：
桌面端看着正常，一上 Web 全是方框。

规则：l10n 文案与 .gd 里的用户可见字符串，每个字符必须落在
ui_regular / ui_symbols / ui_thai 三个字体的 cmap 并集里。

用法：
    python3 tools/check_glyphs.py          # 报告缺失并返回非 0
    python3 tools/check_glyphs.py --warn   # 只报告，不失败
"""

import argparse
import glob
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTS = ["assets/fonts/ui_regular.ttf", "assets/fonts/ui_symbols.ttf",
         "assets/fonts/ui_thai.ttf"]


def font_codepoints() -> set:
    try:
        from fontTools.ttLib import TTFont
    except ImportError:
        print("需要 fonttools：python3 -m pip install fonttools")
        sys.exit(2)
    points = set()
    for rel in FONTS:
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            continue
        font = TTFont(path, lazy=True)
        for table in font["cmap"].tables:
            points |= set(table.cmap.keys())
    return points


def iter_strings():
    """产出 (来源, 文本)：l10n 值 + .gd 里被引号包住的字符串字面量。"""
    for path in glob.glob(os.path.join(ROOT, "assets/l10n/*.json")):
        data = json.load(open(path, encoding="utf-8"))
        for key, value in data.items():
            if isinstance(value, str):
                yield f"{os.path.relpath(path, ROOT)}:{key}", value
    for path in glob.glob(os.path.join(ROOT, "scripts/**/*.gd"), recursive=True):
        for lineno, line in enumerate(open(path, encoding="utf-8"), 1):
            if line.lstrip().startswith("#"):
                continue
            for chunk in line.split('"')[1::2]:
                yield f"{os.path.relpath(path, ROOT)}:{lineno}", chunk


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--warn", action="store_true", help="只报告不失败")
    args = parser.parse_args()

    covered = font_codepoints()
    missing = {}
    for where, text in iter_strings():
        for ch in text:
            code = ord(ch)
            if code < 0x80 or code in covered:
                continue
            if ch in "\n\t":
                continue
            missing.setdefault(f"U+{code:04X} {ch}", set()).add(where)

    if not missing:
        print("glyphs OK：所有文案字符都被随包字体覆盖")
        return 0

    print("缺字形（Web 端会显示成豆腐块）：")
    for glyph, wheres in sorted(missing.items()):
        sample = ", ".join(sorted(wheres)[:3])
        print(f"  {glyph}  ← {sample}")
    return 0 if args.warn else 1


if __name__ == "__main__":
    sys.exit(main())