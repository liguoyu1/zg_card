#!/usr/bin/env python3
"""把 Flutter 工程的卡图 / 英雄头像 / 卡框搬进 Godot 工程。

映射来源就是 Flutter 在用的那张表（lib/data/card_image_service.dart），所以两边
显示的是同一张图，不存在「重构后画风变了」的问题。

用法：
    python3 tools/export_assets.py
    python3 tools/export_assets.py --check     # 只校验覆盖率
"""
import json
import re
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
GODOT = HERE.parent
FLUTTER = GODOT.parent

SERVICE = FLUTTER / "lib/data/card_image_service.dart"
ART_SRC = FLUTTER / "assets/fantasy_rpg"
FRAME_SRC = FLUTTER / "assets/frame/card_frame.png"
ART_DST = GODOT / "assets/art"
DATA_DST = GODOT / "assets/data/card_images.json"

GROUPS = {
    "_minionImageMap": ("minions", "minions"),
    "_spellImageMap": ("spells", "spells"),
    "_weaponImageMap": ("weapons", "weapons"),
    "_heroImageMap": ("heroes", "heroes"),
}


def parse_maps(src: str) -> dict:
    out = {}
    for var, (_key, _folder) in GROUPS.items():
        m = re.search(r"static const Map<String, String> %s = \{(.*?)\n  \};" % var, src, re.S)
        if not m:
            raise SystemExit(f"找不到 {var}，Dart 结构可能变了")
        body = m.group(1)
        pairs = re.findall(r"'([A-Za-z0-9_]+)':\s*'([^']+)'", body)
        out[var] = {cid: fname for cid, fname in pairs}
    return out


def main() -> int:
    check_only = "--check" in sys.argv
    maps = parse_maps(SERVICE.read_text(encoding="utf-8"))

    copied, missing = 0, []
    for var, (_key, folder) in GROUPS.items():
        for cid, fname in maps[var].items():
            src = ART_SRC / folder / fname
            if not src.exists():
                missing.append(f"{folder}/{cid} → {fname}")
                continue
            if check_only:
                continue
            dst_dir = ART_DST / folder
            dst_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst_dir / fname)
            copied += 1

    if missing:
        print(f"⚠ {len(missing)} 张图在 assets/ 里找不到：")
        for m in missing[:10]:
            print("   ", m)
    if check_only:
        print(f"覆盖情况：随从 {len(maps['_minionImageMap'])} / 法术 {len(maps['_spellImageMap'])} / "
              f"武器 {len(maps['_weaponImageMap'])} / 英雄 {len(maps['_heroImageMap'])}")
        return 0 if not missing else 1

    if FRAME_SRC.exists():
        shutil.copy2(FRAME_SRC, ART_DST / "card_frame.png")
        copied += 1

    DATA_DST.parent.mkdir(parents=True, exist_ok=True)
    DATA_DST.write_text(json.dumps(maps, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"✓ 复制 {copied} 个文件到 {ART_DST}")
    print(f"✓ 映射写入 {DATA_DST}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())