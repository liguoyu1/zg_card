#!/usr/bin/env python3
"""程序化生成 UI 九宫格贴图（assets/ui/*.webp）。

为什么不直接用生成式大图：生成出来的铜牌图四周是白底（253,253,253），
九宫格一拉伸，按钮上下就露出白块。按钮这种需要精确边角和透明圆角的素材，
用代码画反而更稳：渐变、描边、圆角半径都能控，改一处就重跑。

九宫格友好铁律：中段与上下/左右边距区同色，只在描边内侧做 2-4px 斜面高光/暗边，
绝不在整块板面上铺竖向渐变，否则 9-slice 拉伸会露出「上下白胶布」。

用法：python3 tools/make_ui_textures.py
输出：btn_bronze / btn_ink / btn_jade / btn_danger / panel_frame / slider_grab
"""
from __future__ import annotations

import math
import pathlib
import sys

try:
    from PIL import Image, ImageDraw, ImageFilter
except ImportError:  # pragma: no cover
    sys.exit("需要 Pillow：python3 -m pip install pillow")

SIZE = 120
MARGIN = 16          # 九宫格边距，必须 >= 圆角半径
SS = 4               # 超采样倍数，画完再缩，边缘才干净

OUT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "ui"


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def _corner_marks(d: ImageDraw.ImageDraw, s: int, inset: int, color,
                  arm: int = 8, width: int = 2) -> None:
    """四角回纹 L 形铜角：只落在九宫格四角，不污染中段拉伸区。"""
    for sx in (1, -1):
        for sy in (1, -1):
            x = inset if sx == 1 else s - 1 - inset
            y = inset if sy == 1 else s - 1 - inset
            d.line([(x, y + sy * arm), (x, y), (x + sx * arm, y)],
                   fill=color, width=width)


def make_plate(name: str, *, radius: int, edge, base, top_light, bottom_dark,
               outline, corner=None, glow=None) -> None:
    """画一枚「九宫格友好」的牌子：纯平板面 + 2px 内斜面 + 1px 金边 + 四角铜角。"""
    s = SIZE * SS
    r = radius * SS
    layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    # 0) 外发光（只贴边，不铺满板面；9-slice 中段保持纯色）
    if glow is not None:
        d.rounded_rectangle([SS, SS, s - 1 - SS, s - 1 - SS],
                            radius=r - SS, outline=glow + (46,), width=3 * SS)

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

    # 5) 四角铜角：战国漆器包角细节，只落在 9-slice 角区
    if corner is not None:
        _corner_marks(d, s, int(3.4 * SS), corner + (215,), arm=int(7 * SS), width=SS)

    img = layer.resize((SIZE, SIZE), Image.LANCZOS)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{name}.webp"
    img.save(path, "WEBP", quality=95, method=6)
    print(f"{path.relative_to(OUT.parent.parent)}  {SIZE}x{SIZE}  {path.stat().st_size // 1024}KB")


def make_panel_frame() -> None:
    """仪式性弹窗描金木框：512×512，有效花纹边宽 46px。

    配合 ui_kit.framed_style() 的 46px 九宫格边距，用作对话框的 PanelContainer
    底板：内部必须是**不透明**的深墨底，否则弹窗文字直接压在底层页面上看不清
    （中心纯透明时 dialog_panel 只剩描边和半透明漆纹，实测详情浮层透出卡面）。
    底色取与 ui_kit.PANEL 同色系的纯色平板，9-slice 拉伸中段颜色一致不出条纹。
    """
    S = 512
    ss = 2
    s = S * ss
    margin = 46 * ss
    layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    # 0) 不透明深墨底：圆角贴合外框，整块纯色（中段拉伸不出条纹）
    d.rounded_rectangle([2 * ss, 2 * ss, s - 1 - 2 * ss, s - 1 - 2 * ss],
                        radius=18 * ss, fill=(19, 25, 36, 255))

    # 外轮廓 + 内框，全部贴边，中心透明
    d.rounded_rectangle([2 * ss, 2 * ss, s - 1 - 2 * ss, s - 1 - 2 * ss],
                        radius=18 * ss, outline=(18, 14, 9, 255), width=3 * ss)
    d.rounded_rectangle([5 * ss, 5 * ss, s - 1 - 5 * ss, s - 1 - 5 * ss],
                        radius=16 * ss, outline=(176, 140, 82, 255), width=2 * ss)
    d.rounded_rectangle([11 * ss, 11 * ss, s - 1 - 11 * ss, s - 1 - 11 * ss],
                        radius=13 * ss, outline=(92, 72, 42, 220), width=ss)
    # 边中段的回纹（只在 9-slice 边区，不进入中心）
    for k in range(3):
        off = (18 + k * 7) * ss
        d.rounded_rectangle([off, off, s - 1 - off, s - 1 - off],
                            radius=10 * ss, outline=(198, 160, 96, 90 - k * 22), width=ss)
    # 四角铜角 + 回纹折线
    _corner_marks(d, s, 8 * ss, (214, 176, 108, 255), arm=34 * ss, width=3 * ss)
    _corner_marks(d, s, 15 * ss, (144, 112, 62, 220), arm=20 * ss, width=ss)
    # 四边中点菱形钉
    for cx, cy in [(s // 2, 7 * ss), (s // 2, s - 1 - 7 * ss),
                   (7 * ss, s // 2), (s - 1 - 7 * ss, s // 2)]:
        r = 4 * ss
        d.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)],
                  fill=(214, 176, 108, 235))

    img = layer.resize((S, S), Image.LANCZOS)
    path = OUT / "panel_frame.webp"
    img.save(path, "WEBP", quality=95, method=6)
    print(f"{path.relative_to(OUT.parent.parent)}  {S}x{S}  {path.stat().st_size // 1024}KB  margin=46")


def make_grabber() -> None:
    """滑杆把手：青铜圆片 + 深色外圈，32x32，透明底。"""
    s = 32 * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pad = 3 * SS
    d.ellipse([pad, pad, s - pad, s - pad], fill=(24, 18, 10, 255))
    ring = 2 * SS
    d.ellipse([pad + ring, pad + ring, s - pad - ring, s - pad - ring], fill=(198, 160, 96, 255))
    inner = int(pad + ring * 2.4)
    d.ellipse([inner, inner, s - inner, s - inner], fill=(146, 112, 60, 255))
    d.ellipse([inner + 2 * SS, inner + 2 * SS, int(s * 0.58), int(s * 0.40)], fill=(226, 198, 148, 90))
    img = img.resize((32, 32), Image.LANCZOS)
    path = OUT / "slider_grab.webp"
    img.save(path, "WEBP", quality=95, method=6)
    print(f"{path.relative_to(OUT.parent.parent)}  32x32  {path.stat().st_size // 1024}KB")


def main() -> None:
    # 主行动按钮：青铜牌，四角包铜，暖金细边
    make_plate("btn_bronze", radius=14, edge=(224, 184, 112),
               base=(156, 120, 66), top_light=(232, 200, 140),
               bottom_dark=(70, 50, 26), outline=(26, 17, 8, 225),
               corner=(244, 214, 156), glow=(224, 184, 112))
    # 普通按钮：墨黑漆木牌 + 细金边 + 铜角
    make_plate("btn_ink", radius=12, edge=(166, 134, 78),
               base=(36, 44, 57), top_light=(82, 96, 118),
               bottom_dark=(15, 19, 26), outline=(8, 10, 14, 225),
               corner=(204, 168, 104))
    # 玉色强调按钮：用于确认/开始/进入对战等次级主行动
    make_plate("btn_jade", radius=12, edge=(128, 190, 172),
               base=(44, 78, 74), top_light=(130, 196, 178),
               bottom_dark=(20, 40, 38), outline=(8, 18, 16, 225),
               corner=(168, 224, 206))
    # 危险按钮：朱砂漆牌
    make_plate("btn_danger", radius=12, edge=(214, 118, 96),
               base=(104, 44, 38), top_light=(224, 140, 118),
               bottom_dark=(50, 18, 16), outline=(24, 8, 8, 225),
               corner=(238, 158, 132))
    make_panel_frame()
    make_grabber()


if __name__ == "__main__":
    main()
