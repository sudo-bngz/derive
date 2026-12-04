#!/usr/bin/env python3
"""Downloads the OpenStreetMap data of a city, for convert.py.

    python3 tools/osm/fetch.py paris
    python3 tools/osm/fetch.py paris --extract

Writes tools/osm/cache/<name>.json (not kept in the repository: it is
large), by one of two routes.

Without --extract it asks the Overpass API for the streets, buildings,
parks and water of the city, a few square kilometres at a time. Needs
nothing but Python 3. The public Overpass servers are often overloaded
(errors 429, 502, 504): each part that arrives is kept, so running the
command again goes on where it stopped.

With --extract it downloads the region's extract from Geofabrik (for
Paris: Ile-de-France, about 350 MB, one plain file from a server made for
that) and cuts the city out of it. Needs pyosmium:
    python3 -m pip install osmium
This is the dependable route.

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
    # name: (south, west, north, east), boundary filter, tiles per side, Geofabrik extract
    "paris": ((48.8155, 2.2241, 48.9022, 2.4699), '["ref:INSEE"="75056"]["admin_level"="8"]', 6,
              "europe/france/ile-de-france-latest.osm.pbf"),
    "monaco": ((43.7230, 7.4080, 43.7520, 7.4400), '["ISO3166-1"="MC"]["admin_level"="2"]', 1,
               "europe/monaco-latest.osm.pbf"),
}
SERVERS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
    "https://overpass.osm.jp/api/interpreter",
]
GEOFABRIK = "https://download.geofabrik.de/"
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
    for attempt in range(9):
        server = SERVERS[attempt % len(SERVERS)]
        try:
            req = urllib.request.Request(server, data=data, headers={"User-Agent": "derive-osm-fetch/1 (github.com/sudo-bngz/derive)"})
            with urllib.request.urlopen(req, timeout=400) as answer:
                body = answer.read()
            try:
                return json.loads(body)
            except ValueError:                # an error page instead of data
                raise RuntimeError("not data: " + " ".join(body[:160].decode("utf-8", "replace").split()))
        except Exception as error:            # busy servers answer 429, 502 or 504: wait and ask another
            last = error
            wait = 10 * (attempt + 1)
            print(f"    {server.split('/')[2]}: {error}; again in {wait} s", flush=True)
            time.sleep(wait)
    raise SystemExit(f"Overpass did not answer: {last}\n"
                     "The public servers are often overloaded. Run the command again later (the parts already\n"
                     "received are kept), or take the other route:  python3 tools/osm/fetch.py <city> --extract")


def from_extract(name: str) -> None:
    """Downloads the Geofabrik extract around the city and cuts the city out."""
    import subprocess
    (south, west, north, east), _boundary, _side, extract = CITIES[name]
    cache = Path(__file__).parent / "cache"
    cache.mkdir(exist_ok=True)
    target = cache / extract.split("/")[-1]
    if not target.exists():
        print(f"  downloading {GEOFABRIK}{extract}", flush=True)
        req = urllib.request.Request(GEOFABRIK + extract, headers={"User-Agent": "derive-osm-fetch/1 (github.com/sudo-bngz/derive)"})
        part = target.with_suffix(".part")
        with urllib.request.urlopen(req, timeout=120) as answer, open(part, "wb") as out:
            total = int(answer.headers.get("Content-Length") or 0)
            done = 0
            while True:
                block = answer.read(1 << 20)
                if not block:
                    break
                out.write(block)
                done += len(block)
                if done % (20 << 20) < (1 << 20):
                    print(f"    {done >> 20} MB" + (f" of {total >> 20}" if total else ""), flush=True)
        part.rename(target)
    print("  cutting the city out of it (a few minutes)", flush=True)
    subprocess.run([sys.executable, str(Path(__file__).parent / "pbf_to_json.py"), str(target), name,
                    str(south), str(west), str(north), str(east)], check=True)


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    name = args[0] if args else "paris"
    if name not in CITIES:
        raise SystemExit(f"unknown city {name!r}; known: {', '.join(CITIES)}")
    if "--extract" in sys.argv:
        from_extract(name)
        return
    (south, west, north, east), boundary, side, _extract = CITIES[name]
    parts = Path(__file__).parent / "cache" / f"{name}-parts"
    parts.mkdir(parents=True, exist_ok=True)
    found = {}
    for row in range(side):
        for col in range(side):
            s = south + (north - south) * row / side
            n = south + (north - south) * (row + 1) / side
            w = west + (east - west) * col / side
            e = west + (east - west) * (col + 1) / side
            box = f"{s:.6f},{w:.6f},{n:.6f},{e:.6f}"
            kept = parts / f"{row}-{col}.json"
            if kept.exists():
                print(f"  part {row * side + col + 1} of {side * side}: already here", flush=True)
                answer = json.loads(kept.read_text())
            else:
                print(f"  part {row * side + col + 1} of {side * side}: {box}", flush=True)
                answer = ask(f"[out:json][timeout:180][maxsize:536870912];({WANTED.format(box=box)});out tags geom;")
                if "remark" in answer and "error" in answer["remark"]:
                    raise SystemExit(f"Overpass gave up on this part: {answer['remark']}")
                kept.write_text(json.dumps(answer))
                time.sleep(3)
            for element in answer.get("elements", []):
                found[(element["type"], element["id"])] = element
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
