#!/usr/bin/env python3
"""生成 scripts/app/audio_manifest.gd。

为什么要静态表：导出包里源 `.wav/.ogg` 不会被打进 pck（只打导入产物
`.sample/.oggvorbisstr`），web/安卓/ios 包里 `DirAccess.open("res://assets/audio/…")`
拿到的是空目录 —— 于是素材全在、游戏全静音。用固定表 + 显式 load() 才可靠。

用法（改完音频素材后必须重跑）：
    python3 tools/gen_audio_manifest.py
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIO = ROOT / "assets/audio"
OUT = ROOT / "scripts/app/audio_manifest.gd"

EXTS = {".ogg", ".wav", ".mp3"}


def collect(sub):
    d = AUDIO / sub
    if not d.exists():
        return {}
    out = {}
    for p in sorted(d.iterdir()):
        if p.suffix.lower() in EXTS:
            out[p.stem] = f"res://assets/audio/{sub}/{p.name}"
    return out


def emit(name, table):
    lines = [f"const {name} := {{"]
    for k, v in table.items():
        lines.append(f'\t"{k}": "{v}",')
    lines.append("}")
    return "\n".join(lines)


def main():
    sfx, music, voice = collect("sfx"), collect("music"), collect("voice")
    body = [
        "# 由 tools/gen_audio_manifest.py 生成，勿手改。",
        "# 用途：导出包里的音频资源表。DirAccess 在导出包里扫不到源音频，" ,
        "# 只能靠这张静态表 + 显式 load()（见 scripts/app/audio_bus.gd 顶部说明）。",
        "extends RefCounted",
        "",
        "# 界面/战斗音效：name -> res:// 路径",
        emit("SFX", sfx),
        "",
        "# 背景音乐与小段落（victory/defeat）",
        emit("MUSIC", music),
        "",
        "# 英雄台词 + 旁白：<hero_id>_intro / <hero_id>_power / N_*",
        emit("VOICE", voice),
        "",
    ]
    OUT.write_text("\n".join(body), encoding="utf-8")
    print(f"{OUT.relative_to(ROOT)}: sfx={len(sfx)} music={len(music)} voice={len(voice)}")


if __name__ == "__main__":
    main()
