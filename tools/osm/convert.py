#!/usr/bin/env python3
"""Turns the OpenStreetMap data of a city into the file the game reads.

    python3 tools/osm/convert.py paris

Reads tools/osm/cache/<name>.json (written by fetch.py or pbf_to_json.py)
and writes assets/cities/<name>.city: the streets, the outlines of the
buildings, the parks and the water of the city, in metres around its
centre, sorted into the 64 m squares the game's world is made of.

Needs:  python3 -m pip install shapely mapbox-earcut numpy

What is kept, and how:
  streets    drivable ones and pedestrian streets, not tunnels. Their width
             comes from the tags `width` or `lanes`, else from their class.
             Ways that follow each other under one name become one street.
  buildings  their outer outline, simplified to 40 cm; the number of floors
             if OpenStreetMap has it (`building:levels`, else `height`);
             which wall faces the nearest street.
  parks      parks, gardens, woods, lawns, cemeteries; and water. Cut into
             the squares of the grid and into triangles.
  the edge   the city's administrative boundary when the data has it;
             everything outside is left out.

The format is described in docs/real-cities.md. The data is (c)
OpenStreetMap contributors, under the Open Database License.
"""
import json
import math
import struct
import sys
import time
from collections import defaultdict
from pathlib import Path

import mapbox_earcut
import numpy as np
import shapely
from shapely import make_valid
from shapely.geometry import MultiPolygon, Polygon, box
from shapely.ops import unary_union
from shapely.prepared import prep

CELL = 64.0
EARTH = 6378137.0

# class number, default width in metres
STREETS = {
    "motorway": (0, 15.0), "trunk": (0, 15.0), "primary": (1, 14.0), "secondary": (2, 12.0),
    "tertiary": (3, 10.0), "unclassified": (4, 8.0), "residential": (4, 8.0),
    "living_street": (5, 6.0), "pedestrian": (6, 6.0),
    "motorway_link": (0, 7.0), "trunk_link": (0, 7.0), "primary_link": (1, 7.0),
    "secondary_link": (2, 7.0), "tertiary_link": (3, 7.0),
}
PARK, WATER, RAIL = 1, 2, 3
NAMES = {PARK: "parks", WATER: "water", RAIL: "railway land"}
STARTED = time.monotonic()


def say(text: str) -> None:
    """Progress, with the time since the start: Paris takes a few minutes."""
    print(f"  [{time.monotonic() - STARTED:5.0f} s] {text}", flush=True)


def area_kind(tags: dict) -> int:
    if tags.get("natural") == "water" or tags.get("waterway") == "riverbank" or tags.get("landuse") in ("basin", "reservoir"):
        return WATER
    if tags.get("leisure") in ("park", "garden", "playground", "pitch"):
        return PARK
    if tags.get("landuse") in ("grass", "forest", "cemetery", "village_green", "recreation_ground"):
        return PARK
    if tags.get("natural") in ("wood", "scrub", "grassland"):
        return PARK
    if tags.get("landuse") == "railway":
        return RAIL
    return 0


def number(text, fallback=0.0) -> float:
    try:
        return float(str(text).replace(",", ".").split()[0].rstrip("m"))
    except (ValueError, IndexError):
        return fallback


def simplify(points, tolerance, closed):
    """Douglas-Peucker. A closed outline keeps at least three points."""
    def run(pts):
        if len(pts) < 3:
            return pts
        (ax, ay), (bx, by) = pts[0], pts[-1]
        dx, dy = bx - ax, by - ay
        norm = math.hypot(dx, dy) or 1e-9
        worst, at = 0.0, 0
        for i in range(1, len(pts) - 1):
            d = abs((pts[i][0] - ax) * dy - (pts[i][1] - ay) * dx) / norm
            if d > worst:
                worst, at = d, i
        if worst <= tolerance:
            return [pts[0], pts[-1]]
        return run(pts[:at + 1])[:-1] + run(pts[at:])
    if not closed:
        return run(points)
    if len(points) < 4:
        return points
    # cut the ring at its two farthest points so both halves have a chord
    far = max(range(len(points)), key=lambda i: (points[i][0] - points[0][0]) ** 2 + (points[i][1] - points[0][1]) ** 2)
    out = run(points[:far + 1])[:-1] + run(points[far:] + [points[0]])[:-1]
    return out if len(out) >= 3 else points


def shoelace(ring) -> float:
    return 0.5 * sum(ring[i][0] * ring[(i + 1) % len(ring)][1] - ring[(i + 1) % len(ring)][0] * ring[i][1] for i in range(len(ring)))


def stitch(parts):
    """Joins pieces of outline end to end into closed rings."""
    rings, open_parts = [], [list(p) for p in parts if len(p) >= 2]
    key = lambda p: (round(p[0], 2), round(p[1], 2))
    while open_parts:
        ring = open_parts.pop()
        grown = True
        while key(ring[0]) != key(ring[-1]) and grown:
            grown = False
            for i, other in enumerate(open_parts):
                if key(other[0]) == key(ring[-1]):
                    ring += other[1:]
                elif key(other[-1]) == key(ring[-1]):
                    ring += other[-2::-1]
                elif key(other[-1]) == key(ring[0]):
                    ring = other[:-1] + ring
                elif key(other[0]) == key(ring[0]):
                    ring = other[:0:-1] + ring
                else:
                    continue
                open_parts.pop(i)
                grown = True
                break
        if key(ring[0]) == key(ring[-1]) and len(ring) >= 4:
            rings.append(ring[:-1])
    return rings


def main() -> None:
    name = sys.argv[1] if len(sys.argv) > 1 else "paris"
    here = Path(__file__).parent
    say(f"reading tools/osm/cache/{name}.json")
    source = json.loads((here / "cache" / f"{name}.json").read_text())
    south, west, north, east = source["box"]
    lat0, lon0 = (south + north) / 2, (west + east) / 2
    kx = math.cos(math.radians(lat0)) * EARTH * math.pi / 180
    kz = EARTH * math.pi / 180

    def project(geometry):
        # x east, z south (north is -z, as on the game's map)
        return [((p["lon"] - lon0) * kx, -(p["lat"] - lat0) * kz) for p in geometry]

    def polygons_of(element):
        """The outer rings of a way or a multipolygon, with their holes."""
        if element["type"] == "way":
            pts = project(element.get("geometry", []))
            if len(pts) >= 4 and pts[0] == pts[-1]:
                return [(pts[:-1], [])]
            return []
        outers = stitch([project(m["geometry"]) for m in element.get("members", []) if m.get("role") != "inner" and m.get("geometry")])
        inners = stitch([project(m["geometry"]) for m in element.get("members", []) if m.get("role") == "inner" and m.get("geometry")])
        found = []
        for outer in outers:
            shape = Polygon(outer)
            mine = [hole for hole in inners if shape.is_valid and shape.contains(Polygon(hole).representative_point())] if len(outers) > 1 else inners
            found.append((outer, mine))
        return found

    elements = source["elements"]

    # ---------------------------------------------------------- the edge
    edge = None
    for element in elements:
        if element.get("tags", {}).get("derive:boundary") == "yes":
            shapes = [make_valid(Polygon(outer)) for outer, _ in polygons_of(element)]
            # an extract can hold several whole boundaries (small towns
            # next to the city): the city's is the largest
            if shapes and (edge is None or unary_union(shapes).area > edge.area):
                edge = unary_union(shapes)
    if edge is None or edge.is_empty:
        edge = box((west - lon0) * kx, -(north - lat0) * kz, (east - lon0) * kx, -(south - lat0) * kz)
        print("no boundary in the data: the city is the whole box")
    edge = edge.intersection(box((west - lon0) * kx, -(north - lat0) * kz, (east - lon0) * kx, -(south - lat0) * kz))
    inside = prep(edge.buffer(20.0))
    hull = list(edge.convex_hull.simplify(12.0).exterior.coords)[:-1]
    if shoelace(hull) < 0:
        hull.reverse()
    from shapely.geometry import Point

    # ----------------------------------------------------------- streets
    say(f"{len(elements)} elements; streets")
    raw = []
    for element in elements:
        tags = element.get("tags", {})
        if element["type"] != "way" or tags.get("highway") not in STREETS:
            continue
        if tags.get("tunnel") in ("yes", "building_passage") or number(tags.get("layer"), 0) < 0 or tags.get("area") == "yes":
            continue
        pts = project(element.get("geometry", []))
        if len(pts) < 2:
            continue
        kind, width = STREETS[tags["highway"]]
        if "width" in tags and 2.5 <= number(tags["width"]) <= 40:
            width = number(tags["width"])
        elif "lanes" in tags and 1 <= number(tags["lanes"]) <= 8:
            width = max(width if number(tags["lanes"]) >= 2 else 5.0, number(tags["lanes"]) * 3.2 + 1.0) if number(tags["lanes"]) != 1 else min(width, 6.0)
        raw.append({"pts": pts, "kind": kind, "width": min(width, 25.0), "name": tags.get("name", "")})

    # ways that follow each other under one name and class are one street
    key = lambda p: (round(p[0], 1), round(p[1], 1))
    ends = defaultdict(list)
    for i, way in enumerate(raw):
        ends[key(way["pts"][0])].append(i)
        ends[key(way["pts"][-1])].append(i)
    used, streets = set(), []
    for i, way in enumerate(raw):
        if i in used:
            continue
        used.add(i)
        pts = list(way["pts"])
        for at_end in (True, False):
            while True:
                tip = key(pts[-1] if at_end else pts[0])
                nxt = [j for j in ends[tip] if j not in used and raw[j]["name"] == way["name"] and raw[j]["kind"] == way["kind"] and way["name"]]
                if len(nxt) != 1:
                    break
                other = raw[nxt[0]]["pts"]
                used.add(nxt[0])
                if key(other[0]) != tip:
                    other = other[::-1]
                pts = pts + other[1:] if at_end else other[::-1][:-1] + pts
        streets.append({"pts": simplify(pts, 0.5, False), "kind": way["kind"], "width": way["width"]})

    cells = defaultdict(lambda: {"seg": [], "bld": [], "tri": []})
    seg_grid = defaultdict(list)           # 32 m squares -> segments, to find the street a building faces
    segments = 0
    spawn, spawn_d = (0.0, 0.0), 1e18
    for index, street in enumerate(streets):
        pts = street["pts"]
        lengths = [math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1)]
        total = sum(lengths)
        if total < 4.0:
            continue
        seed = (index * 2654435761) & 0xFFFF
        along = 0.0
        for i, length in enumerate(lengths):
            pieces = max(1, math.ceil(length / 48.0))
            for k in range(pieces):
                a = (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * k / pieces, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * k / pieces)
                b = (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * (k + 1) / pieces, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * (k + 1) / pieces)
                mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
                s0 = along + length * k / pieces
                if not inside.contains(Point(mid)):
                    continue
                cell = (math.floor(mid[0] / CELL), math.floor(mid[1] / CELL))
                cells[cell]["seg"].append((a, b, street["width"], street["kind"], seed, min(s0, 65535), min(total, 65535)))
                seg_grid[(math.floor(mid[0] / 32), math.floor(mid[1] / 32))].append((a, b, street["width"]))
                segments += 1
                if street["kind"] in (1, 2) and mid[0] ** 2 + mid[1] ** 2 < spawn_d:
                    spawn, spawn_d = mid, mid[0] ** 2 + mid[1] ** 2
            along += length

    def street_distance(p, n):
        """Distance from p to the nearest street lying on the side n points to."""
        best = 1e9
        gx, gz = math.floor(p[0] / 32), math.floor(p[1] / 32)
        for ix in range(gx - 1, gx + 2):
            for iz in range(gz - 1, gz + 2):
                for a, b, width in seg_grid.get((ix, iz), ()):
                    dx, dz = b[0] - a[0], b[1] - a[1]
                    t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / (dx * dx + dz * dz + 1e-9)))
                    qx, qz = a[0] + dx * t - p[0], a[1] + dz * t - p[1]
                    if qx * n[0] + qz * n[1] > 0:
                        best = min(best, math.hypot(qx, qz))
        return best

    # --------------------------------------------------------- buildings
    say(f"{len(streets)} streets in {segments} pieces; buildings")
    buildings = with_floors = 0
    for element in elements:
        if buildings and buildings % 20000 == 0 and element.get("tags", {}).get("building"):
            say(f"  {buildings} buildings")
        tags = element.get("tags", {})
        if "building" not in tags or tags.get("location") == "underground" or number(tags.get("layer"), 0) < 0:
            continue
        floors = int(round(number(tags.get("building:levels"), 0))) or int(round(number(tags.get("height"), 0) / 3.0))
        for outer, _holes in polygons_of(element):
            ring = simplify(outer, 0.4, True)
            for tolerance in (0.8, 1.6, 3.2):
                if len(ring) <= 96:
                    break
                ring = simplify(outer, tolerance, True)
            if len(ring) < 3 or len(ring) > 96:
                continue
            if shoelace(ring) < 0:
                ring.reverse()
            if shoelace(ring) < 14.0:
                continue
            cx = sum(p[0] for p in ring) / len(ring)
            cz = sum(p[1] for p in ring) / len(ring)
            if not inside.contains(Point(cx, cz)):
                continue
            tris = mapbox_earcut.triangulate_float32(np.array(ring, dtype=np.float32), np.array([len(ring)], dtype=np.uint32))
            if len(tris) < 3 or len(tris) > 255 * 3:
                continue
            # the wall that faces a street: near it, and long
            front, best = 255, 30.0
            for i in range(len(ring)):
                a, b = ring[i], ring[(i + 1) % len(ring)]
                length = math.dist(a, b)
                if length < 3.0:
                    continue
                n = ((b[1] - a[1]) / length, -(b[0] - a[0]) / length)
                score = street_distance(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), n) - 0.2 * min(length, 30.0)
                if score < best:
                    front, best = i, score
            kind = 1 if tags["building"] in ("church", "cathedral", "chapel", "temple", "mosque", "synagogue") or tags.get("historic") else 0
            cells[(math.floor(cx / CELL), math.floor(cz / CELL))]["bld"].append((ring, min(max(floors, 0), 255), front, kind, [int(t) for t in tris]))
            buildings += 1
            with_floors += 1 if floors > 0 else 0

    # --------------------------------------------------- parks and water
    triangles = 0
    by_kind = defaultdict(list)
    for element in elements:
        kind = area_kind(element.get("tags", {}))
        if not kind or "building" in element.get("tags", {}):
            continue
        for outer, holes in polygons_of(element):
            shape = make_valid(Polygon(outer, holes))
            if not shape.is_empty and shape.area > 30.0:
                by_kind[kind].append(shape)
    # Each piece of park or water is cut by the squares it covers, one piece
    # at a time: cutting the whole of a city's green space by each of its
    # tens of thousands of squares took hours for Paris.
    water = unary_union(by_kind[WATER]) if WATER in by_kind else None
    for kind, shapes in by_kind.items():
        say(f"{NAMES[kind]}: joining {len(shapes)} areas")
        whole = unary_union(shapes).intersection(edge)
        if kind != WATER and water is not None:
            whole = whole.difference(water)
        parts = [g for g in shapely.get_parts(whole) if isinstance(g, Polygon) and g.area >= 1.0]
        say(f"{NAMES[kind]}: cutting {len(parts)} pieces into squares")
        for part in parts:
            x0, z0, x1, z1 = part.bounds
            for ix in range(math.floor(x0 / CELL), math.floor(x1 / CELL) + 1):
                for iz in range(math.floor(z0 / CELL), math.floor(z1 / CELL) + 1):
                    piece = shapely.clip_by_rect(part, ix * CELL, iz * CELL, (ix + 1) * CELL, (iz + 1) * CELL)
                    for bit in shapely.get_parts(piece):
                        if not isinstance(bit, Polygon) or bit.is_empty or bit.area < 1.0:
                            continue
                        rings = [list(bit.exterior.coords)[:-1]] + [list(r.coords)[:-1] for r in bit.interiors]
                        rings = [ring for ring in rings if len(ring) >= 3]
                        if not rings:
                            continue
                        flat = np.array([p for ring in rings for p in ring], dtype=np.float32)
                        stops = np.cumsum([len(ring) for ring in rings]).astype(np.uint32)
                        tris = mapbox_earcut.triangulate_float32(flat, stops)
                        for t in range(0, len(tris), 3):
                            cells[(ix, iz)]["tri"].append((kind, [tuple(flat[tris[t + k]]) for k in range(3)]))
                            triangles += 1

    # ---------------------------------------------------------- the file
    say(f"{triangles} park and water triangles; writing the file")
    xs = [c[0] for c in cells]
    zs = [c[1] for c in cells]
    cx0, cz0 = min(xs), min(zs)
    nx, nz = max(xs) - cx0 + 1, max(zs) - cz0 + 1

    def dm(value, origin):          # decimetres from the cell's corner
        return max(-32767, min(32767, int(round((value - origin) * 10))))

    blobs, index = [], []
    offset = 0
    for iz in range(nz):
        for ix in range(nx):
            cell = cells.get((cx0 + ix, cz0 + iz))
            if cell is None:
                index.append((0, 0))
                continue
            ox, oz = (cx0 + ix) * CELL, (cz0 + iz) * CELL
            out = bytearray()
            out += struct.pack("<H", len(cell["seg"]))
            for a, b, width, kind, seed, s0, total in cell["seg"]:
                out += struct.pack("<4hBB3H", dm(a[0], ox), dm(a[1], oz), dm(b[0], ox), dm(b[1], oz),
                                   int(round(width * 10)), kind, seed, int(s0), int(total))
            out += struct.pack("<H", len(cell["bld"]))
            for ring, floors, front, kind, tris in cell["bld"]:
                out += struct.pack("<5B", len(ring), floors, front, kind, len(tris) // 3)
                for p in ring:
                    out += struct.pack("<2h", dm(p[0], ox), dm(p[1], oz))
                out += bytes(tris)
            out += struct.pack("<H", len(cell["tri"]))
            for kind, pts in cell["tri"]:
                out += struct.pack("<B6h", kind, *[dm(v, o) for p in pts for v, o in ((p[0], ox), (p[1], oz))])
            index.append((offset, len(out)))
            blobs.append(bytes(out))
            offset += len(out)

    head = bytearray()
    head += b"DRVC" + struct.pack("<H", 1) + name.encode()[:32].ljust(32, b"\0")
    head += struct.pack("<2d", lat0, lon0)
    head += struct.pack("<4i", cx0, cz0, nx, nz)
    head += struct.pack("<2f", *spawn)
    head += struct.pack("<3I", buildings, segments, triangles)
    head += struct.pack("<H", len(hull))
    for p in hull:
        head += struct.pack("<2f", p[0], p[1])
    table = b"".join(struct.pack("<2I", o, n) for o, n in index)
    out = here.parent.parent / "assets" / "cities" / f"{name}.city"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(bytes(head) + table + b"".join(blobs))

    x0, z0, x1, z1 = edge.bounds
    print(f"{out.name}: {(x1 - x0) / 1000:.1f} x {(z1 - z0) / 1000:.1f} km, {edge.area / 1e6:.1f} km2")
    print(f"  streets {len(streets)} in {segments} pieces; buildings {buildings} ({with_floors} with a known height); "
          f"park and water triangles {triangles}")
    print(f"  grid {nx} x {nz} squares, {len(blobs)} used; file {out.stat().st_size / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
