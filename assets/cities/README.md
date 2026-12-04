# Cities read from a map

Each `.city` file here is the plan of a real city (streets, building
outlines, parks, water), made from OpenStreetMap data by `tools/osm`.
See `docs/real-cities.md`.

Map data © OpenStreetMap contributors, available under the Open Database
License (ODbL): https://www.openstreetmap.org/copyright. These files are
derived from it and are under the same licence.

| File | City | Made with |
|------|------|-----------|
| `monaco.city` | Monaco (1 342 buildings, 2.4 km²) | `pbf_to_json.py` on a Monaco extract, then `convert.py monaco` |
