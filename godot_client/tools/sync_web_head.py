#!/usr/bin/env python3
"""把 tools/web_head_include.html 同步进 export_presets.cfg 的 html/head_include。

为什么需要这步：Godot 的导出预设把 head_include 存成一段内联字符串，
改了 tools/web_head_include.html 并不会影响导出。之前就吃过这个亏 ——
外壳脚本改好了，打包出来的 index.html 还是旧的那段，问题是照样复现。
所以构建前统一从这里刷一遍，保证单一真相源。
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "tools" / "web_head_include.html"
CFG = ROOT / "export_presets.cfg"


def escape(text: str) -> str:
    return (text.replace("\\", "\\\\")
                .replace('"', '\\"')
                .replace("\n", "\\n")
                .replace("\t", "\\t"))


def main() -> None:
    head = SRC.read_text(encoding="utf-8").strip()
    text = CFG.read_text(encoding="utf-8")
    line = 'html/head_include="%s"' % escape(head)
    new, n = re.subn(r"^html/head_include=.*$", lambda _m: line, text, flags=re.M)
    if n != 1:
        raise SystemExit("export_presets.cfg 里没找到唯一的 html/head_include 行，改动未应用")
    if new == text:
        print("▸ head_include 已是最新")
        return
    CFG.write_text(new, encoding="utf-8")
    print("▸ head_include 已同步（%d 字符）" % len(head))


if __name__ == "__main__":
    main()