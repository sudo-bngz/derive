#!/usr/bin/env python3
"""Turns an OpenStreetMap extract (.osm.pbf, .osm) into the same JSON that
fetch.py writes, for when the Overpass API is out of reach or the extract
is already at hand (download.geofabrik.de, download.bbbike.org).

    python3 tools/osm/pbf_to_json.py monaco-latest.osm.pbf monaco [south west north east]

Needs pyosmium:  python3 -m pip install osmium
"""
import json
import sys
from pathlib import Path

import osmium

KEYS = ("highway", "building", "leisure", "landuse", "natural", "waterway", "boundary")


class Reader(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.ways = {}
        self.relations = []

    def way(self, w):
        try:
            geometry = [{"lat": n.lat, "lon": n.lon} for n in w.nodes]
        except osmium.InvalidLocationError:
            return
        self.ways[w.id] = {"type": "way", "id": w.id, "tags": dict(w.tags), "geometry": geometry}

    def relation(self, r):
        tags = dict(r.tags)
        if tags.get("type") in ("multipolygon", "boundary"):
            self.relations.append((r.id, tags, [(m.ref, m.role) for m in r.members if m.type == "w"]))


def main() -> None:
    source, name = sys.argv[1], sys.argv[2]
    box = [float(v) for v in sys.argv[3:7]] if len(sys.argv) >= 7 else None
    reader = Reader()
    reader.apply_file(source, locations=True)
    elements = [w for w in reader.ways.values() if any(k in w["tags"] for k in KEYS)]
    for rid, tags, members in reader.relations:
        if not any(k in tags for k in KEYS):
            continue
        parts = [{"type": "way", "ref": ref, "role": role, "geometry": reader.ways[ref]["geometry"]}
                 for ref, role in members if ref in reader.ways]
        if tags.get("boundary") == "administrative" and tags.get("admin_level") in ("2", "8"):
            tags["derive:boundary"] = "yes"
        elements.append({"type": "relation", "id": rid, "tags": tags, "members": parts})
    if box is None:
        lats = [p["lat"] for e in elements if e["type"] == "way" for p in e["geometry"]]
        lons = [p["lon"] for e in elements if e["type"] == "way" for p in e["geometry"]]
        box = [min(lats), min(lons), max(lats), max(lons)]
    out = Path(__file__).parent / "cache" / f"{name}.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps({"city": name, "box": box, "elements": elements}))
    print(f"{out}: {len(elements)} elements, {out.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
