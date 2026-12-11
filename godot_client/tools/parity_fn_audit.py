#!/usr/bin/env python3
"""函数级对照：源端 domain service 的公开方法，在 Godot 侧能否找到同名实现。

方法名从 camelCase 归一成 snake_case 后在 godot_client/scripts 全库检索。
命中只是"存在同名东西"，仍需人工确认语义；未命中基本等于该能力缺失。

用法：python3 tools/parity_fn_audit.py
"""
from __future__ import annotations

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
FLUTTER = ROOT.parent
SRC = FLUTTER / "lib" / "domain" / "services"
GD = ROOT / "scripts"

METHOD_RE = re.compile(r"^\s{2}(?:static\s+)?(?:Future<[^>]*>|void|int|double|bool|String\??|[A-Z]\w*(?:<[^>]*>)?\??)\s+([a-z]\w*)\s*\(", re.M)


def snake(name: str) -> str:
    s = re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()
    return s


def gd_index() -> str:
    buf = []
    for p in GD.rglob("*.gd"):
        try:
            buf.append(p.read_text(encoding="utf-8"))
        except Exception:
            pass
    return "\n".join(buf)


def main() -> None:
    idx = gd_index()
    rows = []
    for f in sorted(SRC.glob("*.dart")):
        text = f.read_text(encoding="utf-8", errors="ignore")
        names = set(METHOD_RE.findall(text))
        # 只保留长度 > 3 的、非样板方法
        names = {n for n in names if len(n) > 3 and n not in
                 {"toString", "hashCode", "build", "create", "init", "update",
                  "dispose", "reset", "clear", "toJson", "fromJson", "copyWith"}}
        if not names:
            continue
        hit, miss = [], []
        for n in sorted(names):
            s = snake(n)
            (hit if s in idx else miss).append(n)
        rows.append({
            "file": f.name,
            "total": len(names),
            "hit": len(hit),
            "miss": miss,
            "score": len(hit) / len(names),
        })
    rows.sort(key=lambda r: r["score"])
    print(f"{'源端 service':32} {'方法':>4} {'命中':>4} {'命中率':>7}  未命中方法")
    print("-" * 110)
    for r in rows:
        flag = "  <<<" if r["score"] < 0.34 else ""
        print(f"{r['file']:32} {r['total']:4} {r['hit']:4} {r['score']*100:6.0f}%  "
              f"{', '.join(r['miss'][:6])}{flag}")
    out = ROOT / "docs" / "parity-fn.json"
    out.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"\n[fn] 明细写入 {out}")


if __name__ == "__main__":
    main()