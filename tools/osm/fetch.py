#!/usr/bin/env python3
"""Downloads the OpenStreetMap data of a city, for convert.py.

    python3 tools/osm/fetch.py paris

Asks the Overpass API for the streets, buildings, parks and water of the
city, a few square kilometres at a time, and writes them to
tools/osm/cache/<name>.json (not kept in the repository: it is large).
Needs nothing but Python 3. Paris takes a few minutes.

To add a city, add it to CITIES: a box (south, west, north, east) and,
if the city should be cut along its administrative boundary, what
identifies that boundary in OpenStreetMap.

The data is (c) OpenStreetMap contributors, under the Open Database
License: https://www.openstreetmap.org/copyright
"""
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

CITIES = {
    # name: (south, west, north, east), boundary filter, tiles per side
    "paris": ((48.8155, 2.2241, 48.9022, 2.4699), '["ref:INSEE"="75056"]["admin_level"="8"]', 5),
    "monaco": ((43.7230, 7.4080, 43.7520, 7.4400), '["ISO3166-1"="MC"]["admin_level"="2"]', 1),
}
SERVERS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
]
WANTED = """
  way["highway"]({box});
  way["building"]({box});
  relation["building"]({box});
  way["leisure"~"^(park|garden|playground|pitch)$"]({box});
  relation["leisure"~"^(park|garden)$"]({box});
  way["landuse"~"^(grass|forest|cemetery|village_green|recreation_ground|basin|reservoir|railway)$"]({box});
  relation["landuse"~"^(grass|forest|cemetery)$"]({box});
  way["natural"~"^(water|wood|scrub|grassland)$"]({box});
  relation["natural"~"^(water|wood)$"]({box});
  way["waterway"="riverbank"]({box});
  relation["waterway"="riverbank"]({box});
"""


def ask(query: str) -> dict:
    data = urllib.parse.urlencode({"data": query}).encode()
    last = None
    for attempt in range(6):
        server = SERVERS[attempt % len(SERVERS)]
        try:
            req = urllib.request.Request(server, data=data, headers={"User-Agent": "derive-osm-fetch/1 (github.com/sudo-bngz/derive)"})
            with urllib.request.urlopen(req, timeout=900) as answer:
                return json.loads(answer.read())
        except Exception as error:            # busy servers answer 429 or 504: wait and ask again
            last = error
            wait = 15 * (attempt + 1)
            print(f"    {server.split('/')[2]}: {error}; again in {wait} s", flush=True)
            time.sleep(wait)
    raise SystemExit(f"Overpass did not answer: {last}")


def main() -> None:
    name = sys.argv[1] if len(sys.argv) > 1 else "paris"
    if name not in CITIES:
        raise SystemExit(f"unknown city {name!r}; known: {', '.join(CITIES)}")
    (south, west, north, east), boundary, side = CITIES[name]
    found = {}
    for row in range(side):
        for col in range(side):
            s = south + (north - south) * row / side
            n = south + (north - south) * (row + 1) / side
            w = west + (east - west) * col / side
            e = west + (east - west) * (col + 1) / side
            box = f"{s:.6f},{w:.6f},{n:.6f},{e:.6f}"
            print(f"  part {row * side + col + 1} of {side * side}: {box}", flush=True)
            answer = ask(f"[out:json][timeout:600][maxsize:1073741824];({WANTED.format(box=box)});out tags geom;")
            for element in answer.get("elements", []):
                found[(element["type"], element["id"])] = element
            time.sleep(2)
    if boundary:
        print("  boundary", flush=True)
        box = f"{south},{west},{north},{east}"
        answer = ask(f'[out:json][timeout:300];relation["boundary"="administrative"]{boundary}({box});out tags geom;')
        for element in answer.get("elements", []):
            element.setdefault("tags", {})["derive:boundary"] = "yes"
            found[(element["type"], element["id"])] = element
    out = Path(__file__).parent / "cache" / f"{name}.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps({"city": name, "box": [south, west, north, east], "elements": list(found.values())}))
    print(f"{out}: {len(found)} elements, {out.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
