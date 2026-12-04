#!/usr/bin/env python3
"""Draws a .city file as a picture, to check a conversion at a glance.

    python3 tools/osm/preview.py paris [pixels per metre, default 0.5]

Writes tools/osm/cache/<name>.png. Needs Pillow.
"""
import struct
import sys
from pathlib import Path

from PIL import Image, ImageDraw

name = sys.argv[1] if len(sys.argv) > 1 else "paris"
scale = float(sys.argv[2]) if len(sys.argv) > 2 else 0.5
root = Path(__file__).parent
data = (root.parent.parent / "assets" / "cities" / f"{name}.city").read_bytes()
assert data[:4] == b"DRVC"
at = 4 + 2 + 32 + 16
cx0, cz0, nx, nz = struct.unpack_from("<4i", data, at); at += 16
spawn = struct.unpack_from("<2f", data, at); at += 8 + 12
(hull_n,) = struct.unpack_from("<H", data, at); at += 2
hull = [struct.unpack_from("<2f", data, at + 8 * i) for i in range(hull_n)]; at += 8 * hull_n
table, base = at, at + nx * nz * 8
img = Image.new("RGB", (int(nx * 64 * scale), int(nz * 64 * scale)), (58, 58, 60))
draw = ImageDraw.Draw(img)
px = lambda x, z: ((x - cx0 * 64) * scale, (z - cz0 * 64) * scale)
layers = {"tri": [], "seg": [], "bld": []}
for iz in range(nz):
    for ix in range(nx):
        offset, size = struct.unpack_from("<2I", data, table + (iz * nx + ix) * 8)
        if size == 0:
            continue
        p = base + offset
        ox, oz = (cx0 + ix) * 64, (cz0 + iz) * 64
        (n,) = struct.unpack_from("<H", data, p); p += 2
        for _ in range(n):
            x0, z0, x1, z1, width, kind, seed, s0, total = struct.unpack_from("<4hBB3H", data, p); p += 16
            layers["seg"].append((px(ox + x0 / 10, oz + z0 / 10), px(ox + x1 / 10, oz + z1 / 10), width / 10, kind))
        (n,) = struct.unpack_from("<H", data, p); p += 2
        for _ in range(n):
            count, floors, front, kind, tris = struct.unpack_from("<5B", data, p); p += 5
            ring = [px(ox + v[0] / 10, oz + v[1] / 10) for v in struct.iter_unpack("<2h", data[p:p + 4 * count])]; p += 4 * count + 3 * tris
            layers["bld"].append((ring, floors, front))
        (n,) = struct.unpack_from("<H", data, p); p += 2
        for _ in range(n):
            v = struct.unpack_from("<B6h", data, p); p += 13
            layers["tri"].append((v[0], [px(ox + v[1 + 2 * k] / 10, oz + v[2 + 2 * k] / 10) for k in range(3)]))
for kind, tri in layers["tri"]:
    draw.polygon(tri, fill={1: (52, 92, 52), 2: (30, 52, 84), 3: (70, 62, 58)}[kind])
for a, b, width, kind in layers["seg"]:
    draw.line([a, b], fill=(22, 22, 24), width=max(1, int(width * scale)))
for ring, floors, front in layers["bld"]:
    shade = 120 + min(floors, 12) * 9 if floors else 105
    draw.polygon(ring, fill=(shade, shade - 6, shade - 16))
    if front != 255:
        draw.line([ring[front], ring[(front + 1) % len(ring)]], fill=(255, 60, 160), width=1)
draw.line([px(*p) for p in hull] + [px(*hull[0])], fill=(255, 200, 0), width=1)
sx, sz = px(*spawn)
draw.ellipse([sx - 4, sz - 4, sx + 4, sz + 4], outline=(0, 255, 255))
out = root / "cache" / f"{name}.png"
img.save(out)
print(out, img.size, f"{len(layers['bld'])} buildings, {len(layers['seg'])} street pieces")
