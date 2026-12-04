#!/usr/bin/env python3
"""Cuts a city out of an OpenStreetMap extract (.osm.pbf, .osm) and writes
the same JSON that fetch.py writes. fetch.py --extract calls it; use it
directly on an extract you already have.

    python3 tools/osm/pbf_to_json.py ile-de-france-latest.osm.pbf paris 48.8155 2.2241 48.9022 2.4699

The four numbers are the box to keep: south, west, north, east. Needs
pyosmium:  python3 -m pip install osmium
"""
import json
import sys
from pathlib import Path

import osmium

KEYS = ("highway", "building", "leisure", "landuse", "natural", "waterway")


def wanted(tags) -> bool:
    return any(k in tags for k in KEYS)


class Relations(osmium.SimpleHandler):
    """First reading: the areas made of several ways, and which ways."""
    def __init__(self):
        super().__init__()
        self.found = []
        self.members = set()

    def relation(self, r):
        tags = dict(r.tags)
        boundary = tags.get("boundary") == "administrative" and tags.get("admin_level") in ("2", "8")
        if tags.get("type") not in ("multipolygon", "boundary") or not (wanted(tags) or boundary):
            return
        ways = [(m.ref, m.role) for m in r.members if m.type == "w"]
        self.found.append((r.id, tags, ways, boundary))
        self.members.update(ref for ref, _ in ways)


class Ways(osmium.SimpleHandler):
    """Second reading: the ways in the box, and those the areas need."""
    def __init__(self, box, members):
        super().__init__()
        self.box = box
        self.members = members
        self.ways = {}

    def way(self, w):
        keep = wanted(w.tags)
        if not keep and w.id not in self.members:
            return
        try:
            geometry = [{"lat": n.lat, "lon": n.lon} for n in w.nodes]
        except osmium.InvalidLocationError:
            return
        south, west, north, east = self.box
        if not any(south <= p["lat"] <= north and west <= p["lon"] <= east for p in geometry):
            return
        self.ways[w.id] = {"type": "way", "id": w.id, "tags": dict(w.tags), "geometry": geometry, "own": keep}


def main() -> None:
    if len(sys.argv) < 7:
        raise SystemExit(__doc__)
    source, name = sys.argv[1], sys.argv[2]
    box = [float(v) for v in sys.argv[3:7]]
    relations = Relations()
    relations.apply_file(source)
    ways = Ways(box, relations.members)
    ways.apply_file(source, locations=True)

    elements = []
    for way in ways.ways.values():
        if way.pop("own"):
            elements.append(way)
    for rid, tags, members, boundary in relations.found:
        parts = [{"type": "way", "ref": ref, "role": role, "geometry": ways.ways[ref]["geometry"]}
                 for ref, role in members if ref in ways.ways]
        if not parts:
            continue
        if boundary:
            # the city's own edge is the boundary all of whose pieces are in the box
            if len(parts) < len(members):
                continue
            tags["derive:boundary"] = "yes"
        elements.append({"type": "relation", "id": rid, "tags": tags, "members": parts})
    out = Path(__file__).parent / "cache" / f"{name}.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps({"city": name, "box": box, "elements": elements}))
    edges = sum(1 for e in elements if e.get("tags", {}).get("derive:boundary") == "yes")
    print(f"{out}: {len(elements)} elements ({edges} boundaries), {out.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
