#!/usr/bin/env python3
"""程序化生成 UI 按钮九宫格贴图（assets/ui/btn_*.webp）。

为什么不直接用生成式大图：生成出来的铜牌图四周是白底（253,253,253），
九宫格一拉伸，按钮上下就露出白块。按钮这种需要精确边角和透明圆角的素材，
用代码画反而更稳：渐变、描边、圆角半径都能控，改一处就重跑。

用法：python3 tools/make_ui_textures.py
输出：assets/ui/btn_bronze.webp（主行动按钮）、assets/ui/btn_ink.webp（普通按钮）
两者都是 120x120、圆角内缩 16px，对应 ui_kit 里 <30,16> 的九宫格边距。
"""
from __future__ import annotations

import pathlib
import sys

try:
    from PIL import Image, ImageDraw
except ImportError:  # pragma: no cover
    sys.exit("需要 Pillow：python3 -m pip install pillow")

SIZE = 120
MARGIN = 16          # 九宫格边距，必须 >= 圆角半径
SS = 4               # 超采样倍数，画完再缩，边缘才干净

OUT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "ui"


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def vgrad(img: Image.Image, box, top, bottom):
    """在 box 内填一层竖向渐变。"""
    x0, y0, x1, y1 = box
    h = max(1, y1 - y0)
    d = ImageDraw.Draw(img)
    for i in range(h):
        d.line([(x0, y0 + i), (x1 - 1, y0 + i)], fill=lerp(top, bottom, i / (h - 1)))


def rounded_mask(size: int, radius: int) -> Image.Image:
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return m


def make_plate(name: str, *, radius: int, edge, base, top_light, bottom_dark,
               outline) -> None:
    """画一枚「九宫格友好」的牌子：纯平板面 + 2px 内斜面 + 1px 金边。

    血泪教训（用户连着两轮说「开始对战上下是白色块」）：
    素材本身如果是一整条竖向渐变，或者把高光铺成板面 1/3 高的宽带，
    九宫格只拉伸中间那一段 —— 结果就是按钮顶部 16px 永远浅、底部永远深，
    中间却突然变平，看起来像上下各贴了一条白胶布。
    正确做法：中段与上下边距区同色，只在描边内侧做 2-3px 的斜面高光/暗边。
    """
    s = SIZE * SS
    r = radius * SS
    layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    # 1) 板面：整块纯色，靠圆角裁剪，不留任何竖向渐变
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=r, fill=base + (255,))

    # 2) 1px 外描边，深色面板上才看得见轮廓
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=r, outline=outline, width=SS)

    # 3) 金边：描边内侧 1.6px
    b = int(1.2 * SS)
    d.rounded_rectangle([b, b, s - 1 - b, s - 1 - b], radius=r - b,
                        outline=edge, width=int(1.4 * SS))

    # 4) 2px 内斜面：顶部提亮、底部压暗，都贴着金边内侧
    inner = b + int(1.4 * SS)
    for i in range(int(2 * SS)):
        a = int(120 * (1 - i / (2 * SS)))
        d.line([(inner + SS, inner + i), (s - inner - 1 - SS, inner + i)],
               fill=top_light + (a,))
        d.line([(inner + SS, s - 1 - inner - i), (s - inner - 1 - SS, s - 1 - inner - i)],
               fill=bottom_dark + (a,))

    img = layer.resize((SIZE, SIZE), Image.LANCZOS)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{name}.webp"
    img.save(path, "WEBP", quality=95, method=6)
    print(f"{path.relative_to(OUT.parent.parent)}  {SIZE}x{SIZE}  {path.stat().st_size // 1024}KB")


def make_grabber() -> None:
    """滑杆把手：青铜圆片 + 深色外圈，32x32，透明底。"""
    s = 32 * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pad = 3 * SS
    d.ellipse([pad, pad, s - pad, s - pad], fill=(24, 18, 10, 255))
    ring = 2 * SS
    d.ellipse([pad + ring, pad + ring, s - pad - ring, s - pad - ring], fill=(198, 160, 96, 255))
    # 内芯做一点点径向明暗，避免像一枚扁平贴纸
    inner = int(pad + ring * 2.4)
    d.ellipse([inner, inner, s - inner, s - inner], fill=(146, 112, 60, 255))
    d.ellipse([inner + 2 * SS, inner + 2 * SS, int(s * 0.58), int(s * 0.40)], fill=(226, 198, 148, 90))
    img = img.resize((32, 32), Image.LANCZOS)
    path = OUT / "slider_grab.webp"
    img.save(path, "WEBP", quality=95, method=6)
    print(f"{path.relative_to(OUT.parent.parent)}  32x32  {path.stat().st_size // 1024}KB")


def main() -> None:
    # 主行动按钮：青铜牌
    make_plate("btn_bronze", radius=14, edge=(206, 166, 96),
               base=(150, 115, 63), top_light=(208, 174, 116),
               bottom_dark=(78, 57, 30), outline=(26, 17, 8, 215))
    # 普通按钮：墨黑漆木牌 + 细金边
    make_plate("btn_ink", radius=12, edge=(148, 118, 66),
               base=(35, 42, 54), top_light=(66, 76, 94),
               bottom_dark=(16, 20, 27), outline=(8, 10, 14, 215))
    make_grabber()


if __name__ == "__main__":
    main()