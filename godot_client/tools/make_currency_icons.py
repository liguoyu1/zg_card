#!/usr/bin/env python3
"""生成商店 / 顶栏共用的两枚货币剪影：铜钱（金币）与宝石（钻石）。

用法（在 godot_client 目录）：
    python3 tools/make_currency_icons.py

为什么要重画：旧版 cur_gem 画成了「圆盘 + 圆孔」，和 cur_coin 的「圆环 + 方孔」
在 26px 上就是两个圆块，玩家分不出哪个是钻石；商店里钻石档又把图标染成金色，
和顶栏的玉青色钻石对不上。

约定：
  · 纯白 RGB + alpha，由 SilkIcon.draw 统一染色（高光/暗影也在那边叠）；
  · 金币 = 正圆 + 方孔（识别点是"方"），钻石 = 上宽下尖的多面体 + 冠部刻面
    （识别点是"尖"）。两者外轮廓一个圆一个尖，20px 也不会混；
  · 4 倍超采样后缩小，保证边缘干净。
"""
import os

from PIL import Image, ImageDraw

OUT_DIR = "assets/ui/icons/silk"
SS = 4  # 超采样倍数
SIZES = [(512, "cur_coin.png"), (256, "cur_coin@2x.png")]


def _canvas(w: int) -> Image.Image:
    im = Image.new("L", (w, w), 0)
    return im


def _poly(draw: ImageDraw.ImageDraw, pts, fill=255):
    draw.polygon([(x, y) for x, y in pts], fill=fill)


def gem(width: int) -> Image.Image:
    """钻石：台面 → 腰线 → 尖底，内部镂出冠部与亭部刻面。"""
    w = width
    m = _canvas(w)
    d = ImageDraw.Draw(m)
    # 关键点（相对画布，留边约 8%）
    tl = (w * 0.315, w * 0.235)   # 台面左角
    tr = (w * 0.685, w * 0.235)   # 台面右角
    wl = (w * 0.075, w * 0.455)   # 腰线左端
    wr = (w * 0.925, w * 0.455)   # 腰线右端
    tip = (w * 0.5, w * 0.905)    # 尖底
    _poly(d, [tl, tr, wr, tip, wl])
    # 刻面：透明线把实心块切出结构，缩到 20px 也还剩"尖底宝石"的读法
    cut = max(2, int(w * 0.021))
    half = cut // 2
    # 腰线
    d.line([wl, wr], fill=0, width=cut)
    # 冠部两条（台面角 → 腰线内侧）
    il = (w * 0.43, w * 0.455)
    ir = (w * 0.57, w * 0.455)
    d.line([tl, il], fill=0, width=cut)
    d.line([tr, ir], fill=0, width=cut)
    # 亭部两条（腰线内侧 → 尖底上方收口，避免在尖端叠成粗块）
    top = (w * 0.5, w * 0.845)
    d.line([il, top], fill=0, width=cut)
    d.line([ir, top], fill=0, width=cut)
    # 线端补圆头，免得刻面口在缩图后变成毛刺
    for p in (il, ir):
        d.ellipse([p[0] - half, p[1] - half, p[0] + half, p[1] + half], fill=0)
    return m


def coin(width: int) -> Image.Image:
    """铜钱：正圆 + 一道内凹环 + 方孔。"""
    w = width
    m = _canvas(w)
    d = ImageDraw.Draw(m)
    r = w * 0.455
    c = w * 0.5
    d.ellipse([c - r, c - r, c + r, c + r], fill=255)
    # 内凹环：钱缘与钱肉之间的一圈细缝
    ring = w * 0.032
    rr = w * 0.372
    d.ellipse([c - rr - ring / 2, c - rr - ring / 2,
               c + rr + ring / 2, c + rr + ring / 2], outline=0, width=int(ring))
    # 方孔（识别点：方）
    s = w * 0.118
    d.rectangle([c - s, c - s, c + s, c + s], fill=0)
    return m


def save(mask: Image.Image, path: str, size: int) -> None:
    small = mask.resize((size, size), Image.LANCZOS)
    alpha = small.point(lambda v: v)
    im = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    im.putalpha(alpha)
    im.save(path)
    print("ok %-28s %dx%d" % (path, size, size))


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    for size, name in SIZES:
        save(coin(size * SS), os.path.join(OUT_DIR, name), size)
        save(gem(size * SS), os.path.join(OUT_DIR, name.replace("cur_coin", "cur_gem")), size)


if __name__ == "__main__":
    main()