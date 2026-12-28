#!/usr/bin/env python3
"""把英雄立绘裁成圆形头像，输出到 assets/art/avatars/<立绘名>.png。

用法（在 godot_client 目录）：
    python3 tools/make_hero_avatars.py

为什么单独出一套头像而不是运行时裁：
  · 头像章只有 80~92px，运行时对 900px 的立绘做遮罩/缩放既费 GPU 又容易糊；
  · 圆形遮罩必须精确到像素才好抗锯齿，预先按 256px 出图最省事；
  · 头像选择器要一次铺 21 张，预生成后只是 21 次纹理加载。

裁切规则（默认）：取立绘顶部 20% 的 alpha 加权重心当头部中心，边长取人高的
34%。这比「bbox 居中」靠谱得多 —— 侧身/背影的人物整体重心和头的重心差很远。
少数几张头顶压着武器、飘带或坐骑的（见 OVERRIDE），重心会被拉到道具上，
所以给它们写死头部中心与边长。
"""
import glob
import os

from PIL import Image, ImageDraw

SRC_DIR = "assets/art/heroes_cut"
OUT_DIR = "assets/art/avatars"
SIZE = 256

# 手工校准：这些立绘的头部不在「顶部 alpha 重心」上（头顶压着权杖、大斧、
# 飘带或坐骑），照自动重心裁会只剩道具或半张侧脸。坐标是原图像素，
# 边长按需要给（含头 + 肩）。
OVERRIDE = {
    "guiguzi": (300, 140, 280),   # 头顶左侧是一柄权杖，右移裁掉
    "laozi": (252, 78, 285),      # 骑牛，人物在画面左半边
    "lianpo": (310, 202, 285),    # 头顶上方是长柄战斧与箭袋，头在画面中部
    "liezi": (425, 115, 260),     # 背影侧头，头贴在画面右缘
    "qinhuali": (272, 102, 250),  # 背负大弓，头紧贴上缘
    "zhuangzi": (345, 105, 270),  # 背影，头在画面偏右
    "shangyang": (298, 162, 235), # 左手举玉牌，牌挡在头左侧，脸在画面中上
    "zouyan": (378, 150, 285),    # 蹲姿低头，头在画面中右部
    "shishen": (275, 70, 230),    # 站姿，头很小且在画面最上方，肩甲压住下缘
}


def head_box(im: Image.Image):
    """默认头部框：顶部 20% 条带里 alpha 的加权重心 x + 人高的 11% 作为 y。"""
    bbox = im.getbbox()
    left, top, right, bottom = bbox
    height = bottom - top
    band = im.crop((0, top, im.width, top + max(1, int(height * 0.20)))).getchannel("A")
    px = band.load()
    total = 0
    sx = 0
    for y in range(0, band.height, 3):
        for x in range(0, band.width, 3):
            a = px[x, y]
            if a > 40:
                total += a
                sx += a * x
    cx = sx / total if total else (left + right) / 2.0
    return cx, top + height * 0.11, height * 0.34


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    files = sorted(glob.glob(os.path.join(SRC_DIR, "*.webp")))
    if not files:
        raise SystemExit("没找到立绘：%s" % SRC_DIR)
    for path in files:
        hid = os.path.splitext(os.path.basename(path))[0]
        im = Image.open(path).convert("RGBA")
        if hid in OVERRIDE:
            cx, cy, side = OVERRIDE[hid]
        else:
            cx, cy, side = head_box(im)
        side = int(side)
        cx = int(cx)
        cy = int(cy)
        # 先把画布向四周扩一个边长，再按头部中心切：侧身人物头贴边时
        # 也不用为了「不出画」而把头像压偏，扩出来的透明区由头像底盘填。
        pad = side
        canvas = Image.new("RGBA", (im.width + pad * 2, im.height + pad * 2), (0, 0, 0, 0))
        canvas.paste(im, (pad, pad))
        box = (cx + pad - side // 2, cy + pad - side // 2,
               cx + pad + side // 2, cy + pad + side // 2)
        crop = canvas.crop(box).resize((SIZE, SIZE), Image.LANCZOS)
        mask = Image.new("L", (SIZE, SIZE), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, SIZE - 1, SIZE - 1), fill=255)
        crop.putalpha(Image.composite(crop.getchannel("A"),
                                      Image.new("L", (SIZE, SIZE), 0), mask))
        out = os.path.join(OUT_DIR, "%s.png" % hid)
        crop.save(out)
        print("ok %-12s %s" % (hid, out))


if __name__ == "__main__":
    main()