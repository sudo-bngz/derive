#!/usr/bin/env python3
"""Draws glyphs.png, the atlas of characters used by the neon signs.

128 places on a 16 x 8 grid, white on black; lights.gdshader reads the
red channel. The first 64 are Japanese characters, which signs string
together by chance; then come the capitals, the digits and a few marks, for
signs in English. Run it again after changing them (keep the order:
town.gd picks characters by their place in the grid).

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
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    "0123456789"
    "&-!+*/.'"
)
CELL = 128
FONT = "/usr/share/fonts/opentype/noto/NotoSansCJK-Black.ttc"

assert len(GLYPHS) <= 128, len(GLYPHS)
font = ImageFont.truetype(FONT, 100, index=0)   # index 0: the Japanese forms
img = Image.new("L", (CELL * 16, CELL * 8), 0)
draw = ImageDraw.Draw(img)
for i, ch in enumerate(GLYPHS):
    cx = (i % 16) * CELL + CELL // 2
    cy = (i // 16) * CELL + CELL // 2
    draw.text((cx, cy), ch, font=font, fill=255, anchor="mm")
img.convert("RGB").save("glyphs.png", optimize=True)
print("glyphs.png", img.size)
