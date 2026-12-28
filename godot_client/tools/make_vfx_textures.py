#!/usr/bin/env python3
"""生成战斗表现层用的 VFX 贴图（assets/ui/vfx/*.png）。

约定：全部是「白色 + alpha」贴图，运行时用 modulate 染色；
加色发光用 CanvasItemMaterial(blend_mode = ADD) 或 shader(render_mode blend_add)。
============================================================
用法：python3 tools/make_vfx_textures.py
输出：
  glow_soft.png     柔光晕
  spark_dot.png     粒子光点（亮核 + 光晕）
  spark_star.png    四角星芒
  slash_arc.png     刀光弧（月牙形，带拖尾）
  energy_streak.png 光束拖尾
  smoke_puff.png    墨烟/烟尘（多倍频噪声）
  ink_splash.png    水墨泼溅
  rune_ring.png     八卦符阵环
  petal.png         花瓣/金箔
  yin_yang.png      太极图（备用可染色版本）
============================================================
"""
from __future__ import annotations

import math
import pathlib
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "ui" / "vfx"
OUT.mkdir(parents=True, exist_ok=True)
random.seed(20261226)


def save_rgba(alpha_img: Image.Image, name: str) -> None:
    """白色 RGB + alpha 掩膜 → PNG。"""
    w, h = alpha_img.size
    white = Image.new("RGB", (w, h), (255, 255, 255))
    out = Image.merge("RGBA", (*white.split(), alpha_img))
    out.save(OUT / name, "PNG", optimize=True)
    print(f"{name}  {w}x{h}")


def lut(img: Image.Image, fn) -> Image.Image:
    return img.point([max(0, min(255, int(round(fn(i / 255.0) * 255)))) for i in range(256)])


def radial(size: int):
    """返回 (img L, d 列表)，d 为到中心距离（画幅半宽归一化到 0..1）。"""
    img = Image.radial_gradient("L").resize((size, size), Image.LANCZOS)
    # radial_gradient: 0 中心 → 255 边缘（对角可达 255）
    return img


def make_glow_soft(size: int = 256) -> None:
    img = radial(size)
    save_rgba(lut(img, lambda d: max(0.0, 1.0 - d) ** 2.4), "glow_soft.png")


def make_spark_dot(size: int = 128) -> None:
    img = radial(size)
    # d=0 中心，d=1 边缘：亮核 + 外层柔晕
    save_rgba(lut(img, lambda d: min(1.0, math.exp(-(d / 0.16) ** 2) + 0.42 * max(0.0, 1.0 - d) ** 3)), "spark_dot.png")


def make_spark_star(size: int = 256) -> None:
    half = size / 2.0
    mask = Image.new("L", (size, size), 0)
    px = mask.load()
    for y in range(size):
        for x in range(size):
            dx = (x - half) / half
            dy = (y - half) / half
            ax, ay = abs(dx), abs(dy)
            # 十字星芒：每条射线沿轴衰减
            ray_h = math.exp(-((ay / (0.028 + 0.06 * (1 - ax))) ** 2)) * (max(0.0, 1 - ax) ** 2.2)
            ray_v = math.exp(-((ax / (0.028 + 0.06 * (1 - ay))) ** 2)) * (max(0.0, 1 - ay) ** 2.2)
            # 斜向弱芒
            r = math.hypot(dx, dy)
            d1 = (dx + dy) * 0.7071
            d2 = (dx - dy) * 0.7071
            ray_d = 0.35 * math.exp(-((abs(d1) / 0.05) ** 2)) * (max(0.0, 1 - abs(d1) * 1.1) ** 3) \
                + 0.35 * math.exp(-((abs(d2) / 0.05) ** 2)) * (max(0.0, 1 - abs(d2) * 1.1) ** 3)
            core = math.exp(-(r / 0.13) ** 2) + 0.35 * max(0.0, 1 - r) ** 2
            a = max(ray_h, ray_v, ray_d, core)
            px[x, y] = int(max(0, min(255, a * 255)))
    mask = mask.filter(ImageFilter.GaussianBlur(0.6))
    save_rgba(mask, "spark_star.png")


def make_slash_arc(w: int = 512, h: int = 256) -> None:
    """月牙刀光：外缘是一道锐利亮刃，内侧拖出薄纱尾迹，两端收尖。"""
    mask = Image.new("L", (w, h), 0)
    px = mask.load()
    cx, cy = w * 0.5, h * 1.30
    r_out = h * 1.14
    span = 0.92
    for y in range(h):
        for x in range(w):
            dx, dy = x - cx, y - cy
            r = math.hypot(dx, dy)
            ang = math.atan2(dy, dx) + math.pi / 2.0
            if abs(ang) > span:
                continue
            t = 1.0 - abs(ang) / span
            thick = (0.08 + 0.26 * t ** 1.5) * r_out
            edge = r_out - r
            if edge < 0 or edge > thick:
                continue
            k = edge / thick
            # 刃口（k 小）锐亮；尾迹按指数衰减并带细丝抖动
            rim = math.exp(-((k - 0.05) / 0.055) ** 2)
            tail = math.exp(-k * 4.2) * 0.55
            streak = 0.75 + 0.35 * math.sin((ang * 14.0) + k * 9.0)
            taper = min(1.0, t * 4.5) ** 0.8
            a = max(0.0, min(1.0, (rim * 1.0 + tail * streak) * taper))
            px[x, y] = int(a * 255)
    mask = mask.filter(ImageFilter.GaussianBlur(0.8))
    save_rgba(mask, "slash_arc.png")


def make_energy_streak(w: int = 256, h: int = 48) -> None:
    mask = Image.new("L", (w, h), 0)
    px = mask.load()
    for y in range(h):
        t = (y - h / 2.0) / (h / 2.0)
        for x in range(w):
            u = x / (w - 1.0)
            core = math.exp(-((t / 0.16) ** 2))
            halo = 0.5 * math.exp(-((t / 0.5) ** 2))
            taper = math.sin(math.pi * min(1.0, u * 1.05)) ** 0.8
            a = (core + halo) * taper
            px[x, y] = int(max(0, min(255, a * 255)))
    save_rgba(mask, "energy_streak.png")


def _fbm(n: int, seed: int, octaves: int = 4) -> list:
    out = [[0.0] * n for _ in range(n)]
    amp, total = 1.0, 0.0
    for o in range(octaves):
        res = 2 << o
        rnd = random.Random(seed + o * 77)
        grid = [[rnd.random() for _ in range(res)] for _ in range(res)]
        for y in range(n):
            fy = y / n * res
            y0 = int(fy) % res
            y1 = (y0 + 1) % res
            ty = fy - int(fy)
            ty = ty * ty * (3 - 2 * ty)
            for x in range(n):
                fx = x / n * res
                x0 = int(fx) % res
                x1 = (x0 + 1) % res
                tx = fx - int(fx)
                tx = tx * tx * (3 - 2 * tx)
                a_ = grid[y0][x0] * (1 - tx) + grid[y0][x1] * tx
                b_ = grid[y1][x0] * (1 - tx) + grid[y1][x1] * tx
                out[y][x] += amp * (a_ * (1 - ty) + b_ * ty)
        total += amp
        amp *= 0.5
    return [[v / total for v in row] for row in out]


def make_smoke_puff(size: int = 256) -> None:
    """烟团/墨晕：多倍频值噪声 × 圆形衰减，边缘不规则但内部平滑（无方块感）。"""
    n = 128
    f = _fbm(n, 20261226, 4)
    img = Image.new("L", (n, n), 0)
    px = img.load()
    for y in range(n):
        for x in range(n):
            dx = (x - n / 2 + 0.5) / (n / 2)
            dy = (y - n / 2 + 0.5) / (n / 2)
            d = math.hypot(dx, dy)
            fall = max(0.0, 1.0 - d)
            # 噪声整流：让稀疏处透明、密集处成团，外圈又柔和消散
            v = f[y][x]
            lump = max(0.0, min(1.0, (v - 0.30) * 2.6))
            a = lump * (fall ** 1.25) * 1.25
            px[x, y] = int(max(0.0, min(1.0, a)) * 240)
    img = img.resize((size, size), Image.BICUBIC).filter(ImageFilter.GaussianBlur(2.0))
    save_rgba(img, "smoke_puff.png")


def make_ink_splash(size: int = 256) -> None:
    """水墨泼溅：不规则多频边界 + 甩墨丝 + 飞溅墨点。"""
    S = size * 2
    mask = Image.new("L", (S, S), 0)
    px = mask.load()
    cx = cy = S * 0.5
    R = S * 0.32
    rnd = random.Random(99)
    harm = [(rnd.randint(3, 6), rnd.uniform(-0.10, 0.10), rnd.uniform(0, math.tau)) for _ in range(4)]
    harm2 = [(rnd.randint(7, 13), rnd.uniform(-0.055, 0.055), rnd.uniform(0, math.tau)) for _ in range(4)]
    harm3 = [(rnd.randint(14, 24), rnd.uniform(-0.03, 0.03), rnd.uniform(0, math.tau)) for _ in range(3)]
    for y in range(S):
        for x in range(S):
            dx, dy = x - cx, y - cy
            r = math.hypot(dx, dy) / R
            th = math.atan2(dy, dx)
            edge = 1.0
            for k, a, ph in harm + harm2 + harm3:
                edge += a * math.sin(k * th + ph)
            v = (edge - r) / 0.07
            if v <= 0:
                continue
            # 中心的「水积」更实，外缘薄
            px[x, y] = int(min(1.0, v) * 225)
    d = ImageDraw.Draw(mask)
    for _ in range(22):
        ang = rnd.uniform(0, math.tau)
        dist = R * rnd.uniform(1.0, 1.55)
        rr = rnd.uniform(1.5, 5.0) * 2
        ex, ey = cx + math.cos(ang) * dist, cy + math.sin(ang) * dist
        # 甩墨丝：沿径向的细长椭圆
        st = rnd.uniform(1.0, 3.2)
        p0 = (cx + math.cos(ang) * (dist - rr * st), cy + math.sin(ang) * (dist - rr * st))
        p1 = (ex + math.cos(ang) * rr * st, ey + math.sin(ang) * rr * st)
        d.line([p0, p1], fill=rnd.randint(120, 205), width=max(1, int(rr * 0.9)))
        d.ellipse([ex - rr, ey - rr, ex + rr, ey + rr], fill=rnd.randint(150, 225))
    mask = mask.resize((size, size), Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.9))
    save_rgba(mask, "ink_splash.png")


def make_rune_ring(size: int = 512) -> None:
    ss = 2
    s = size * ss
    img = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(img)
    c = s / 2
    # 外双环
    for rr, w, v in [(0.47, 3, 210), (0.30, 2, 170), (0.14, 2, 120)]:
        r = s * rr
        d.ellipse([c - r, c - r, c + r, c + r], outline=v, width=w * ss)
    # 8 卦：每卦三爻（实/断）
    gua = ["111", "110", "101", "100", "011", "010", "001", "000"]
    random.shuffle(gua)
    for i in range(8):
        base = i * math.pi / 4.0
        for j in range(3):
            rad = s * (0.355 + j * 0.036)
            half = s * 0.058
            if gua[i][j] == "1":
                segs = [(-half, half)]
            else:
                gap = half * 0.22
                segs = [(-half, -gap), (gap, half)]
            for a, b in segs:
                x0, x1 = c + a, c + b
                y0 = y1 = c - rad
                # 旋转到 base 角
                ca, sa = math.cos(base), math.sin(base)
                p0 = (c + (x0 - c) * ca - (y0 - c) * sa, c + (x0 - c) * sa + (y0 - c) * ca)
                p1 = (c + (x1 - c) * ca - (y1 - c) * sa, c + (x1 - c) * sa + (y1 - c) * ca)
                d.line([p0, p1], fill=220, width=3 * ss)
    # 四向菱形钉
    for i in range(4):
        a = i * math.pi / 2.0 + math.pi / 4.0
        px_, py_ = c + math.cos(a) * s * 0.47, c + math.sin(a) * s * 0.47
        r = 5 * ss
        d.polygon([(px_, py_ - r), (px_ + r, py_), (px_, py_ + r), (px_ - r, py_)], fill=240)
    # 细小刻度
    for i in range(48):
        a = i * math.tau / 48.0
        r0, r1 = s * 0.305, s * 0.33
        d.line([(c + math.cos(a) * r0, c + math.sin(a) * r0), (c + math.cos(a) * r1, c + math.sin(a) * r1)], fill=150, width=ss)
    img = img.resize((size, size), Image.LANCZOS)
    img = img.filter(ImageFilter.GaussianBlur(0.5))
    save_rgba(img, "rune_ring.png")


def make_petal(size: int = 64) -> None:
    img = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(img)
    d.ellipse([size * 0.28, size * 0.08, size * 0.72, size * 0.92], fill=235)
    # 一侧略亮形成立体感
    img2 = Image.new("L", (size, size), 0)
    ImageDraw.Draw(img2).ellipse([size * 0.34, size * 0.16, size * 0.56, size * 0.84], fill=120)
    img = ImageChops.add(img, img2)
    img = img.filter(ImageFilter.GaussianBlur(1.0))
    save_rgba(img, "petal.png")


def make_yin_yang(size: int = 256) -> None:
    """白色发光版太极图：阴阳两半用不同 alpha 表达（亮=阳，暗=阴），可 modulate。"""
    ss = 2
    s = size * ss
    a = Image.new("L", (s, s), 0)
    d = ImageDraw.Draw(a)
    c = s / 2
    R = s * 0.46
    # 外圆底（阴 = 低亮度）
    d.ellipse([c - R, c - R, c + R, c + R], fill=70)
    # 左半亮（阳）
    d.pieslice([c - R, c - R, c + R, c + R], 90, 270, fill=240)
    # 上小圆（阴）
    d.ellipse([c - R / 2, c - R, c + R / 2, c], fill=70)
    # 下小圆（阳）
    d.ellipse([c - R / 2, c, c + R / 2, c + R], fill=240)
    # 鱼眼
    rr = R * 0.14
    d.ellipse([c - rr, c - R * 0.5 - rr, c + rr, c - R * 0.5 + rr], fill=240)
    d.ellipse([c - rr, c + R * 0.5 - rr, c + rr, c + R * 0.5 + rr], fill=70)
    # 外环
    d.ellipse([c - R, c - R, c + R, c + R], outline=250, width=4 * ss)
    img = a.resize((size, size), Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.6))
    save_rgba(img, "yin_yang.png")


def main() -> None:
    make_glow_soft()
    make_spark_dot()
    make_spark_star()
    make_slash_arc()
    make_energy_streak()
    make_smoke_puff()
    make_ink_splash()
    make_rune_ring()
    make_petal()
    make_yin_yang()


if __name__ == "__main__":
    main()
