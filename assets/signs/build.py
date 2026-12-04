#!/usr/bin/env python3
"""Draws glyphs.png, the atlas of characters used by the neon signs.

64 characters on an 8 x 8 grid, white on black; lights.gdshader reads the
red channel. Run it again after changing GLYPHS (keep 64 of them: town.gd
picks characters by their position in the grid).

Needs Pillow and a font with Japanese characters; Noto Sans CJK is used
here (SIL Open Font License). Only the rendered image is in the repo.
"""
from PIL import Image, ImageDraw, ImageFont

GLYPHS = (
    "光星空夢電脳未来"
    "都市雲海月風花龍"
    "虎金銀茶酒麺薬店"
    "堂屋社新東京天地"
    "山川雨雪火水木鉄"
    "機械時計音楽映画"
    "旅宿湯魚米肉珈琲"
    "ネオンサイバカフ"
)
CELL = 128
FONT = "/usr/share/fonts/opentype/noto/NotoSansCJK-Black.ttc"

assert len(GLYPHS) == 64, len(GLYPHS)
font = ImageFont.truetype(FONT, 100, index=0)   # index 0: the Japanese forms
img = Image.new("L", (CELL * 8, CELL * 8), 0)
draw = ImageDraw.Draw(img)
for i, ch in enumerate(GLYPHS):
    cx = (i % 8) * CELL + CELL // 2
    cy = (i // 8) * CELL + CELL // 2
    draw.text((cx, cy), ch, font=font, fill=255, anchor="mm")
img.convert("RGB").save("glyphs.png", optimize=True)
print("glyphs.png", img.size)
