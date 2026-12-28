#!/usr/bin/env python3
"""冒险页离线排版预览（PIL 复刻，不是引擎截图）。

用途：headless 下 `get_viewport().get_texture()` 拿不到像素，改完 UI 看不到效果。
本脚本按 scripts/ui/level_card.gd 与 scripts/ui/adventure_screen.gd 里的
真实尺寸/颜色/文案把两屏排版画一遍，用来看构图、对比度与信息密度。

    python3 tools/preview_adventure_ui.py [-o out.png]
"""
import argparse
import json
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
ART = ROOT / "assets" / "art"
UI = ROOT / "assets" / "ui"
CH = UI / "chapters"

S = 2  # 2 倍渲染，聊天里放大不糊

INK = (26, 23, 18)
BG = (20, 17, 13)
TEXT = (247, 243, 235)
TEXT_DIM = (216, 205, 184)
GOLD = (229, 191, 107)
GOLD_DIM = (203, 179, 125)
GOLD_BRIGHT = (248, 223, 164)
CRIMSON = (214, 92, 68)
JADE = (132, 198, 181)
OK_GREEN = (141, 202, 136)
HAIRLINE = (90, 76, 51)

FS_H2, FS_H3, FS_BODY, FS_SMALL, FS_TINY = 28, 20, 16, 14, 12

FONT_CANDIDATES = [
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/System/Library/Fonts/STHeiti Light.ttc",
    "/System/Library/Fonts/Supplemental/Songti.ttc",
    "/System/Library/Fonts/PingFang.ttc",
]
_font_cache: dict = {}


def font(px: int) -> ImageFont.FreeTypeFont:
    key = px
    if key not in _font_cache:
        for path in FONT_CANDIDATES:
            try:
                _font_cache[key] = ImageFont.truetype(path, px * S)
                break
            except OSError:
                continue
        else:
            sys.exit("找不到可用中文字体，预览会全是豆腐块")
    return _font_cache[key]


HERO_IMG = json.loads((ROOT / "assets" / "data" / "card_images.json").read_text(
    encoding="utf-8"))["_heroImageMap"]


def hero_cut(hero_id: str) -> Image.Image | None:
    return img(ART / "heroes_cut" / HERO_IMG.get(hero_id, ""))


def loc() -> dict:
    return json.loads((ROOT / "assets" / "l10n" / "zh.json").read_text(encoding="utf-8"))


def img(path: pathlib.Path) -> Image.Image | None:
    if not path.exists():
        return None
    return Image.open(path).convert("RGBA")


def cover(im: Image.Image, w: float, h: float, region=None) -> Image.Image:
    if region is not None:
        im = im.crop(region)
    w, h = int(w * S), int(h * S)
    scale = max(w / im.width, h / im.height)
    nw, nh = int(im.width * scale + 0.5), int(im.height * scale + 0.5)
    im = im.resize((nw, nh), Image.LANCZOS)
    left, top = (nw - w) // 2, (nh - h) // 2
    return im.crop((left, top, left + w, top + h))


def contain(im: Image.Image, w: float, h: float) -> Image.Image:
    w, h = int(w * S), int(h * S)
    scale = min(w / im.width, h / im.height)
    nw, nh = max(1, int(im.width * scale)), max(1, int(im.height * scale))
    return im.resize((nw, nh), Image.LANCZOS)


def grad(w: float, h: float, stops, vertical: bool) -> Image.Image:
    """stops: [(pos, (r,g,b,a)), ...]"""
    n = 256
    line = Image.new("RGBA", (n, 1))
    px = []
    for i in range(n):
        t = i / (n - 1)
        for k in range(len(stops) - 1):
            p0, c0 = stops[k]
            p1, c1 = stops[k + 1]
            if p0 <= t <= p1:
                f = 0 if p1 == p0 else (t - p0) / (p1 - p0)
                px.append(tuple(int(c0[j] + (c1[j] - c0[j]) * f) for j in range(4)))
                break
        else:
            px.append(stops[-1][1])
    line.putdata(px)
    size = (int(w * S), int(h * S))
    return line.resize(size if vertical else (size[1], size[0]), Image.BILINEAR).rotate(
        90 if not vertical else 0, expand=not vertical) if False else (
        line.resize(size, Image.BILINEAR) if vertical else line.transpose(
            Image.ROTATE_270).resize(size, Image.BILINEAR))


def round_mask(w: float, h: float, r: float) -> Image.Image:
    m = Image.new("L", (int(w * S), int(h * S)), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        [0, 0, int(w * S) - 1, int(h * S) - 1], radius=int(r * S), fill=255)
    return m


def paste(canvas: Image.Image, layer: Image.Image, x: float, y: float):
    canvas.alpha_composite(layer, (int(x * S), int(y * S)))


def text(d: ImageDraw.ImageDraw, x: float, y: float, s: str, px: int, color,
         outline: int = 0, align: str = "la"):
    kw = {}
    if outline:
        kw["stroke_width"] = int(outline * S * 0.6)
        kw["stroke_fill"] = (0, 0, 0, 210)
    d.text((x * S, y * S), s, font=font(px), fill=color + (255,) if len(color) == 3 else color,
           anchor=align, **kw)


def tw(d: ImageDraw.ImageDraw, s: str, px: int) -> float:
    return d.textlength(s, font=font(px)) / S


def diamond(d: ImageDraw.ImageDraw, cx: float, cy: float, r: float, color, filled=True):
    pts = [(cx * S, (cy - r) * S), ((cx + r) * S, cy * S),
           ((cx) * S, (cy + r) * S), ((cx - r) * S, cy * S)]
    if filled:
        d.polygon(pts, fill=color + (255,))
    else:
        d.line(pts + [pts[0]], fill=color + (140,), width=max(1, S // 2))


def chip(d: ImageDraw.ImageDraw, x: float, y: float, icon: str, label: str,
         color, px: int = FS_TINY) -> float:
    """画一枚 chip，返回占用宽度。icon 用 12px 剪影近似 SilkIcon。"""
    box = 12.0
    c = color + (255,) if len(color) == 3 else color
    cy = y + 7.0
    if icon == "sword":
        d.line([((x + 3) * S, (cy + 5) * S), ((x + 9) * S, (cy - 5) * S)], fill=c, width=max(1, S))
        d.line([((x + 2) * S, (cy + 2) * S), ((x + 6) * S, (cy + 6) * S)], fill=c, width=max(1, S))
    elif icon == "coin":
        d.ellipse([(x + 2) * S, (cy - 4) * S, (x + 10) * S, (cy + 4) * S], outline=c,
                  width=max(1, S))
        d.ellipse([(x + 5) * S, (cy - 1) * S, (x + 7) * S, (cy + 1) * S], fill=c)
    elif icon == "star":
        diamond(d, x + 6, cy, 4.2, color)
    elif icon == "lock":
        d.rectangle([(x + 3) * S, (cy - 1) * S, (x + 9) * S, (cy + 5) * S], outline=c,
                    width=max(1, S))
        d.arc([(x + 4) * S, (cy - 6) * S, (x + 8) * S, (cy + 1) * S], 180, 360, fill=c,
              width=max(1, S))
    elif icon == "hp":
        d.ellipse([(x + 3) * S, (cy - 4) * S, (x + 9) * S, (cy + 2) * S], fill=c)
        d.rectangle([(x + 4) * S, (cy + 1) * S, (x + 8) * S, (cy + 5) * S], fill=c)
    text(d, x + box + 4, y + 1, label, px, color, outline=3)
    return box + 4 + tw(d, label, px)


def level_card(cv: Image.Image, x: float, y: float, w: float, h: float, *,
               art: Image.Image, focus: float, figure: Image.Image | None,
               badge: str, title: str, desc: str, chips, level: int,
               state: str, boss: bool, action: str, compact: bool = False):
    rad = 10.0
    card = Image.new("RGBA", (int(w * S), int(h * S)), (0, 0, 0, 0))
    art_w = art.width * 0.7
    art_x = max(0.0, min(1.0, focus)) * (art.width - art_w)
    layer = cover(art, w, h, region=(int(art_x), 0, int(art_x + art_w), art.height))
    card.alpha_composite(layer, (0, 0))
    tint_a = 140 if state == "locked" else (118 if state == "cleared" else 97)
    card.alpha_composite(Image.new("RGBA", card.size, (15, 13, 10, tint_a)))
    card.alpha_composite(grad(w, h, [(0.0, (14, 11, 8, 228)), (0.55, (14, 11, 8, 92)),
                                     (1.0, (14, 11, 8, 0))], vertical=False))
    card.alpha_composite(grad(w, h, [(0.0, (0, 0, 0, 0)), (0.5, (10, 8, 5, 184)),
                                     (1.0, (10, 8, 5, 0))], vertical=True))

    fig_w = 58.0 if compact else 132.0
    if figure is not None:
        fh = h + (14 if compact else 18)
        f = contain(figure, fig_w + 6, fh)
        if state != "locked" and not boss:
            f = Image.alpha_composite(
                Image.new("RGBA", f.size, (0, 0, 0, 0)),
                Image.eval(f, lambda v: v)) if False else f
            alpha = f.split()[3].point(lambda v: int(v * 0.93))
            f.putalpha(alpha)
        paste(card, f, w - fig_w - 8, -(6 if compact else 10))

    d = ImageDraw.Draw(card)
    pad_l = 16 if compact else 20
    pad_t = 10 if compact else 14
    right = fig_w + (24 if compact else 34)
    txt_w = w - pad_l - right

    badge_px = FS_TINY
    text(d, pad_l, pad_t - 1, badge, badge_px, GOLD_BRIGHT if boss else GOLD_DIM, outline=3)
    bx = pad_l + tw(d, badge, badge_px) + 8
    title_px = FS_SMALL if compact else FS_H3
    text(d, bx, pad_t - (2 if compact else 3), title, title_px, GOLD_BRIGHT, outline=4)
    if boss:
        tag_w = tw(d, "BOSS", 10) + 8
        tx = bx + tw(d, title, title_px) + 8
        d.rounded_rectangle([tx * S, (pad_t + 2) * S, (tx + tag_w) * S,
                             (pad_t + 18) * S], radius=3 * S, fill=CRIMSON + (255,))
        text(d, tx + 4, pad_t + 4, "BOSS", 10, (26, 16, 16))

    desc_px = FS_TINY if compact else FS_SMALL
    dy = pad_t + (22 if compact else 30)
    # 逐字折行，1 行（compact）/ 2 行（standard）
    max_lines = 1 if compact else 2
    line, lines = "", []
    for ch in desc:
        if tw(d, line + ch, desc_px) > txt_w - 2:
            lines.append(line)
            line = ch
            if len(lines) >= max_lines:
                break
        else:
            line += ch
    if len(lines) < max_lines and line:
        lines.append(line)
    for i, ln in enumerate(lines):
        text(d, pad_l, dy + i * (desc_px + 5), ln, desc_px, TEXT_DIM, outline=2)

    # chips 贴底
    cy = y + h - (30 if compact else 34)
    cx = x + pad_l
    sep = 9 if compact else 13
    for c in chips:
        used = chip(d, cx - x, cy - y, c["icon"], c["text"], c["color"])
        cx += used + sep
        if cx - x > txt_w:
            break
    px0 = cx - x
    for i in range(4):
        diamond(d, px0 + 5 + i * 9, cy - y + 7, 4.0,
                (GOLD_BRIGHT if level >= 2 else GOLD) if i <= level else TEXT_DIM,
                filled=i <= level)
        if i > level:
            diamond(d, px0 + 5 + i * 9, cy - y + 7, 4.0, TEXT_DIM, filled=False)

    # 状态胶囊
    pill_col, ink = {"cleared": (JADE, (18, 32, 28)), "current": (GOLD_BRIGHT, INK),
                     "locked": ((107, 101, 96), (19, 17, 16))}.get(state, (GOLD, INK))
    if action:
        label = action
        lw = tw(d, label, FS_TINY)
        ph = 17.0 if compact else 18.0
        pw = lw + (12 if compact else 16) + (15 if state in ("locked", "cleared") else 0)
        px1 = w - (10 if compact else 14)
        py1 = h - (8 if compact else 12)
        d.rounded_rectangle([(px1 - pw) * S, (py1 - ph) * S, px1 * S, py1 * S],
                            radius=(ph / 2) * S, fill=pill_col + (255,))
        tx = px1 - pw + (6 if compact else 8)
        if state == "locked":
            lbl_x = tx + 14
        elif state == "cleared":
            lbl_x = tx + 14
        else:
            lbl_x = tx
        text(d, lbl_x - x + x, y + 0, "", 1, ink)  # noop keep signature
        d.text(((x + lbl_x) * S, (y + py1 - ph / 2) * S), label, font=font(FS_TINY),
               fill=ink + (255,), anchor="lm")
        if state in ("locked", "cleared"):
            ic = x + tx + 3
            icy = y + py1 - ph / 2
            if state == "locked":
                d.rectangle([(ic) * S, (icy - 1) * S, (ic + 7) * S, (icy + 5) * S],
                            outline=ink + (255,), width=max(1, S))
                d.arc([(ic + 1) * S, (icy - 6) * S, (ic + 5) * S, (icy + 1) * S], 180, 360,
                      fill=ink + (255,), width=max(1, S))
            else:
                d.line([(ic) * S, (icy) * S, (ic + 3) * S, (icy + 3) * S], fill=ink + (255,),
                       width=max(2, S))
                d.line([(ic + 3) * S, (icy + 3) * S, (ic + 8) * S, (icy - 3) * S],
                       fill=ink + (255,), width=max(2, S))

    # 描边（压在画面上）
    border, bw = ColorFor = (UI_BORDER := (GOLD_DIM, .62)), 1
    m = {"current": (GOLD + (255,), 2), "cleared": (JADE + (140,), 1),
         "locked": ((107, 110, 115, 128), 1)}.get(state, (GOLD_DIM + (158,), 1))
    d.rounded_rectangle([1, 1, int(w * S) - 1, int(h * S) - 1], radius=int(rad * S),
                        outline=m[0], width=bw * S)

    card.putalpha(Image.composite(card.split()[3], Image.new("L", card.size, 0),
                                  round_mask(w, h, rad)))
    paste(cv, card, x, y)


def panel_overview(L: dict) -> Image.Image:
    W, H = 390, 844
    cv = Image.new("RGBA", (W * S, H * S), BG + (255,))
    d = ImageDraw.Draw(cv)

    # topbar
    text(d, 16, 13, "<", 20, GOLD_BRIGHT)
    text(d, 40, 14, L["adventure.title"], FS_H3, GOLD_BRIGHT, outline=4)
    for i in range(3):
        d.line([((W - 34) * S, (17 + i * 5) * S), ((W - 18) * S, (17 + i * 5) * S)],
               fill=GOLD_DIM + (220,), width=max(1, S))

    # 章节 tabs
    x, y = 16, 50
    for i in range(5):
        name = L["adventure.chapter_%d.name" % (i + 1)]
        cw = tw(d, name, FS_TINY) + 22
        if x + cw > W - 16:
            x, y = 16, y + 40
        if i == 0:
            d.rounded_rectangle([x * S, y * S, (x + cw) * S, (y + 32) * S],
                                radius=16 * S, fill=GOLD + (255,))
            text(d, x + 11, y + 8, name, FS_TINY, INK)
        else:
            d.rounded_rectangle([x * S, y * S, (x + cw) * S, (y + 32) * S], radius=16 * S,
                                outline=GOLD_DIM + (150,), width=max(1, S))
            text(d, x + 11, y + 8, name, FS_TINY, GOLD_DIM)
        x += cw + 8
    top = y + 32 + 12

    # 章节横幅
    bw, bh = W - 32, 232
    art = img(CH / "chapter_1.webp")
    b = Image.new("RGBA", (int(bw * S), int(bh * S)), (0, 0, 0, 0))
    b.alpha_composite(cover(art, bw, bh), (0, 0))
    b.alpha_composite(Image.new("RGBA", b.size, (13, 10, 8, 77)))
    b.alpha_composite(grad(bw, bh, [(0.0, (0, 0, 0, 0)), (0.52, (9, 7, 5, 230)),
                                    (1.0, (9, 7, 5, 230))], vertical=True))
    b.putalpha(Image.composite(b.split()[3], Image.new("L", b.size, 0), round_mask(bw, bh, 14)))
    paste(cv, b, 16, top)
    d.rounded_rectangle([16 * S, top * S, (16 + bw) * S, (top + bh) * S], radius=14 * S,
                        outline=GOLD_DIM + (115,), width=max(1, S))

    text(d, 36, top + 18, "01", FS_H3, GOLD_BRIGHT, outline=5)
    text(d, 36 + 30, top + 24, L["adventure.chapter_label"].replace("{index}", "1"),
         FS_TINY, GOLD_DIM, outline=4)
    text(d, 36, top + 48, L["adventure.chapter_1.name"], FS_H2, GOLD_BRIGHT, outline=6)
    text(d, 36, top + 86, L["adventure.chapter_1.desc"], FS_SMALL, TEXT_DIM, outline=3)
    text(d, 36, top + bh - 62, L["roguelite.missions_total"].replace("{cleared}", "1")
         .replace("{total}", "10"), FS_TINY, TEXT_DIM)
    d.rounded_rectangle([36 * S, (top + bh - 45) * S, (36 + 124) * S, (top + bh - 36) * S],
                        radius=4 * S, fill=(46, 38, 26, 235))
    d.rounded_rectangle([36 * S, (top + bh - 45) * S, (36 + 12) * S, (top + bh - 36) * S],
                        radius=4 * S, fill=GOLD + (255,))
    # 开始征途
    btx, bty, btw, bth = 16 + bw - 20 - 168, top + bh - 20 - 46, 168, 46
    d.rounded_rectangle([btx * S, bty * S, (btx + btw) * S, (bty + bth) * S],
                        radius=8 * S, fill=GOLD + (255,))
    d.text(((btx + btw / 2) * S, (bty + bth / 2) * S), L["roguelite.start_run"],
           font=font(FS_BODY), fill=INK + (255,), anchor="mm")

    # 关卡区标题
    ly = top + bh + 14
    text(d, 16, ly, L["adventure.levels_title"], FS_H3, GOLD, outline=4)
    text(d, W - 16 - tw(d, "1 / 10", FS_SMALL), ly + 4, "1 / 10", FS_SMALL, TEXT_DIM)

    ys = ly + 32
    cw = W - 32
    cards = [
        dict(badge="1-1", title=L["adventure.mission.1-1.name"],
             desc=L["adventure.mission.1-1.desc"], chips=[
                 {"icon": "sword", "text": L["hero.H_B001.name"], "color": TEXT_DIM},
                 {"icon": "coin", "text": "+30", "color": GOLD}],
             level=0, state="cleared", boss=False, action=L["adventure.replay"],
             hero="H_B001", focus=0.0),
        dict(badge="1-2", title=L["adventure.mission.1-2.name"],
             desc=L["adventure.mission.1-2.desc"], chips=[
                 {"icon": "sword", "text": L["hero.H_B002.name"], "color": TEXT_DIM},
                 {"icon": "coin", "text": "+30", "color": GOLD}],
             level=0, state="available", boss=False, action=L["adventure.challenge"],
             hero="H_B002", focus=0.333),
        dict(badge="1-3", title=L["adventure.mission.1-3.name"],
             desc=L["adventure.mission.1-3.desc"], chips=[
                 {"icon": "lock", "text": "1-2", "color": TEXT_DIM},
                 {"icon": "sword", "text": L["hero.H_F001.name"], "color": TEXT_DIM}],
             level=1, state="locked", boss=False, action=L["adventure.locked"],
             hero="H_F001", focus=0.667),
    ]
    for c in cards:
        fig = hero_cut(c["hero"])
        level_card(cv, 16, ys, cw, 156, art=art, focus=c["focus"], figure=fig,
                   badge=c["badge"], title=c["title"], desc=c["desc"], chips=c["chips"],
                   level=c["level"], state=c["state"], boss=c["boss"], action=c["action"])
        ys += 156 + 12
    return cv


def panel_run(L: dict) -> Image.Image:
    W, H = 390, 844
    cv = Image.new("RGBA", (W * S, H * S), BG + (255,))
    d = ImageDraw.Draw(cv)

    text(d, 16, 13, "<", 20, GOLD_BRIGHT)
    text(d, 40, 14, L["adventure.title"], FS_H3, GOLD_BRIGHT, outline=4)

    # 状态条
    y = 52
    text(d, 16, y, "+ 92/100", FS_SMALL, OK_GREEN)
    bx = 16 + 82
    d.rounded_rectangle([bx * S, (y + 4) * S, (bx + 120) * S, (y + 14) * S], radius=4 * S,
                        fill=(20, 16, 13, 255))
    d.rounded_rectangle([bx * S, (y + 4) * S, (bx + 110) * S, (y + 14) * S], radius=4 * S,
                        fill=OK_GREEN + (255,))
    text(d, bx + 128, y, "◆ 40", FS_SMALL, GOLD)
    text(d, bx + 176, y + 2, "层 1/6", FS_TINY, TEXT_DIM)
    eb = (bx + 176 + 44, y - 2, 74, 28)
    d.rounded_rectangle([eb[0] * S, eb[1] * S, (eb[0] + eb[2]) * S, (eb[1] + eb[3]) * S],
                        radius=14 * S, outline=GOLD_DIM + (150,), width=max(1, S))
    d.text(((eb[0] + eb[2] / 2) * S, (eb[1] + eb[3] / 2) * S), "结束征途", font=font(FS_TINY),
           fill=GOLD_DIM + (255,), anchor="mm")

    hy = y + 36
    text(d, 16, hy, "地图 · " + L["adventure.chapter_1.name"], FS_H3, GOLD, outline=4)
    text(d, W - 16 - tw(d, "孙膑", FS_SMALL), hy + 4, "孙膑", FS_SMALL, TEXT_DIM)
    text(d, 16, hy + 28, L["adventure.chapter_1.desc"], FS_TINY, (216, 205, 184, 204))

    art = img(CH / "chapter_1.webp")
    layers = [
        [dict(badge="1-1", title=L["adventure.mission.1-1.name"],
              desc=L["adventure.mission.1-1.desc"], hero="H_B001", state="current",
              action=L["roguelite.current"], level=0)],
        [dict(badge="1-2", title=L["adventure.mission.1-2.name"],
              desc=L["adventure.mission.1-2.desc"], hero="H_B002", state="available",
              action=L["adventure.enter"], level=0),
         dict(badge="", title=L["roguelite.rest_title"], desc=L["roguelite.rest_desc"],
              hero=None, state="available", action=L["adventure.enter"], level=-1)],
        [dict(badge="1-3", title=L["adventure.mission.1-3.name"],
              desc=L["adventure.mission.1-3.desc"], hero="H_F001", state="locked",
              action=L["adventure.locked"], level=1)],
    ]

    ys = hy + 50
    rail_x = 16
    col_x = rail_x + 28 + 8
    cw = W - col_x - 16
    for li, layer in enumerate(layers):
        row_h = 104 * len(layer) + 8 * (len(layer) - 1)
        active = li == 0
        # 轨道
        top_y = ys + (30 if li == 0 else 0)
        d.line([((rail_x + 14) * S, top_y * S), ((rail_x + 14) * S, (ys + row_h) * S)],
               fill=GOLD_DIM + (71,), width=max(1, S))
        if active:
            d.ellipse([(rail_x + 4.5) * S, (ys + 20.5) * S, (rail_x + 23.5) * S,
                       (ys + 39.5) * S], fill=GOLD + (255,))
        else:
            d.ellipse([(rail_x + 4.5) * S, (ys + 20.5) * S, (rail_x + 23.5) * S,
                       (ys + 39.5) * S], fill=(22, 18, 13, 242))
            d.arc([(rail_x + 4.5) * S, (ys + 20.5) * S, (rail_x + 23.5) * S,
                   (ys + 39.5) * S], 0, 360, fill=GOLD_DIM + (128,), width=max(1, S))
        d.text(((rail_x + 14) * S, (ys + 30) * S), str(li + 1), font=font(10),
               fill=(INK if active else TEXT_DIM) + (255,), anchor="mm")

        cy = ys
        for n in layer:
            chips = []
            if n["hero"]:
                chips.append({"icon": "sword", "text": L["hero.%s.name" % n["hero"]],
                              "color": TEXT_DIM})
                chips.append({"icon": "coin", "text": "+30", "color": GOLD})
            else:
                chips.append({"icon": "hp", "text": L["roguelite.rest_desc"], "color": JADE})
            level_card(cv, col_x, cy, cw, 104, art=art, focus=li / 3.0,
                       figure=hero_cut(n["hero"]) if n["hero"] else None,
                       badge=n["badge"], title=n["title"], desc=n["desc"], chips=chips,
                       level=n["level"], state=n["state"], boss=False, action=n["action"],
                       compact=True)
            cy += 104 + 8
        ys += row_h
    return cv


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("-o", "--out", default="/tmp/preview_adventure.png")
    args = ap.parse_args()

    if not (CH / "chapter_1.webp").exists():
        sys.exit("缺少 assets/ui/chapters/chapter_1.webp，先跑 tools/regen_chapter_art.py")
    L = loc()
    a = panel_overview(L)
    b = panel_run(L)
    gap, cap = 28, 26
    W = a.width + gap + b.width
    canvas = Image.new("RGBA", (W, a.height + cap * S), (12, 10, 8, 255))
    d = ImageDraw.Draw(canvas)
    d.text((6 * S, 4 * S), "章节总览 / 关卡列表", font=font(13), fill=GOLD_DIM + (255,))
    d.text(((a.width + gap + 6) * S, 4 * S), "征途路径（层号轨道）", font=font(13),
           fill=GOLD_DIM + (255,))
    canvas.alpha_composite(a, (0, cap * S))
    canvas.alpha_composite(b, (a.width + gap, cap * S))
    out = pathlib.Path(args.out)
    canvas.convert("RGB").save(out, quality=92)
    print(out, canvas.size)


if __name__ == "__main__":
    main()