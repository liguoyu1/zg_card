#!/usr/bin/env python3
"""把思源字体裁成「只保留游戏里真正用到的字」的中文可再分发字体。

为什么要有这一步：
  - Flutter 版靠系统字体兜底，Web 端一进浏览器就可能变成方块；
  - 完整思源黑体 8MB，直接把 web 包撑爆；
  - 只留用到的字 + 允许系统兜底，既能离线显示，又几乎不增加包体。

输入：/tmp 下已下载的 NotoSansSC-Regular / NotoSerifSC-Regular（工具内自带下载）
输出：assets/fonts/ui_regular.ttf（正文）、assets/fonts/ui_title.ttf（标题）

用法：python3 tools/subset_font.py [--py <装了fonttools的python>]
"""
from __future__ import annotations

import argparse
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FONT_DIR = ROOT / "assets" / "fonts"
CACHE = pathlib.Path("/tmp")

SOURCES = {
    "sans": ("NotoSansSC-Regular.otf",
             "https://cdn.jsdelivr.net/gh/googlefonts/noto-cjk@main/Sans/SubsetOTF/SC/NotoSansSC-Regular.otf",
             "ui_regular.ttf"),
    "serif": ("NotoSerifSC-Regular.otf",
              "https://cdn.jsdelivr.net/gh/googlefonts/noto-cjk@main/Serif/SubsetOTF/SC/NotoSerifSC-Regular.otf",
              "ui_title.ttf"),
}

# 标点与符号兜底（界面里会用到的全角、破折号、省略号、乘法号等）
EXTRA = (
    "　、。，．·；：？！…—～‖（）〔〕【】《》〈〉「」『』［］｛｝"
    "±×÷≠≤≥∞√∑∏√°′″℃％‰＃＆＊＠§¶†‡•‥"
    "①②③④⑤⑥⑦⑧⑨⑩★☆♦♠♥♣←→↑↓⇒⇔✓✔✕✗☠"
    # 界面装饰符号（主菜单货币/账号/设置按钮、返回箭头等）
    "◆◇❖✦✧●○▲△▼▽■□▪▫‹›«»⚔⚙☗⛨⚜⌛⏏✉☰"
    "０１２３４５６７８９ＡＢＣＤＥＦＧＨＩＪＫＬＭＮＯＰＱＲＳＴＵＶＷＸＹＺ"
)


def collect_chars() -> str:
    chars: set[str] = set()
    # 1) 所有本地化文案
    for f in sorted((ROOT / "assets" / "l10n").glob("*.json")):
        chars.update(_chars_of_json(f))
    # 2) 卡牌 / 英雄数据
    for name in ["cards.json", "heroes.json"]:
        p = ROOT / "assets" / "data" / name
        if p.exists():
            chars.update(_chars_of_json(p))
    # 3) 源码里的中文兜底串（Locale.t 的默认值就写在 .gd 里）
    for f in list(ROOT.glob("scripts/**/*.gd")) + list(ROOT.glob("tests/**/*.gd")):
        chars.update(_chars_of_text(f.read_text(errors="ignore")))
    # 4) ASCII 与标点
    chars.update(chr(c) for c in range(0x20, 0x7F))
    chars.update(EXTRA)
    return "".join(sorted(chars))


def _chars_of_text(text: str) -> set[str]:
    return {ch for ch in text if ord(ch) >= 0x20 and ch not in "\x7f"}


def _chars_of_json(path: pathlib.Path) -> set[str]:
    data = json.loads(path.read_text())
    out: set[str] = set()

    def walk(node):
        if isinstance(node, str):
            out.update(_chars_of_text(node))
        elif isinstance(node, dict):
            for k, v in node.items():
                out.update(_chars_of_text(k))
                walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)

    walk(data)
    return out


def ensure_source(url: str, name: str) -> pathlib.Path:
    path = CACHE / name
    if path.exists() and path.stat().st_size > 1_000_000:
        return path
    print(f"  · 下载 {name}")
    subprocess.run(["curl", "-sL", "--max-time", "300", "-o", str(path), url], check=True)
    if path.stat().st_size < 1_000_000:
        sys.exit(f"下载失败：{name}（{path.stat().st_size} 字节）")
    return path


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--py", default=None, help="装有 fonttools 的 python 解释器")
    args = ap.parse_args()
    py = args.py or sys.executable

    FONT_DIR.mkdir(parents=True, exist_ok=True)
    text = collect_chars()
    text_file = CACHE / "ws_charset.txt"
    text_file.write_text(text)
    print(f"  · 字符集 {len(text)} 个字形")

    for key, (name, url, out_name) in SOURCES.items():
        src = ensure_source(url, name)
        out = FONT_DIR / out_name
        cmd = [
            py, "-m", "fontTools.subset", str(src),
            f"--text-file={text_file}",
            "--layout-features=*",
            "--no-hinting",
            f"--output-file={out}",
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            print(res.stdout[-800:], res.stderr[-800:])
            sys.exit(f"子集化失败：{key}")
        print(f"  ✓ {out_name}  {out.stat().st_size / 1024:.0f} KB")

    license_path = FONT_DIR / "OFL.txt"
    if not license_path.exists():
        license_path.write_text(
            "本目录字体为思源黑体 / 思源宋体（Noto Sans SC / Noto Serif SC）子集，\n"
            "版权归 Google / Adobe 所有，遵循 SIL Open Font License 1.1：\n"
            "https://openfontlicense.org/open-font-license-official-text/\n"
            "允许随应用再分发，不得单独售卖字体本身。\n"
        )
    print("  · 完成，字体可随包分发（SIL OFL 1.1）")


if __name__ == "__main__":
    main()