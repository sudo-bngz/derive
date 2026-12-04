extends RefCounted
## A real city, read from a file made from OpenStreetMap data.
##
## tools/osm/convert.py writes the file (assets/cities/<name>.city): the
## streets, the outlines of the buildings, the parks and the water of a
## city, in metres from its centre, sorted into 64 m squares that line up
## with the world's chunks. This class reads it, one square at a time, and
## answers questions about it. Everything here can be called from any
## thread.
##
## The map gives the plan; what stands on it is still invented: how tall a
## building is when the map does not say, which districts grow towers, the
## colours, the signs. See docs/real-cities.md.
##
## Data (c) OpenStreetMap contributors, Open Database License.

const CELL := 64.0
const PARK := 1
const WATER := 2
const RAIL := 3
## Street classes, as numbered by convert.py.
const MOTORWAY := 0
const PRIMARY := 1
const SECONDARY := 2
const TERTIARY := 3
const RESIDENTIAL := 4
const LIVING := 5
const PEDESTRIAN := 6

const WALLS := [
	Color(0.50, 0.47, 0.42), Color(0.44, 0.42, 0.40), Color(0.56, 0.52, 0.46),
	Color(0.47, 0.41, 0.35), Color(0.38, 0.38, 0.40), Color(0.52, 0.50, 0.47),
]
const TOWER_WALLS := [
	Color(0.20, 0.24, 0.29), Color(0.13, 0.15, 0.19), Color(0.30, 0.28, 0.25),
	Color(0.25, 0.19, 0.16), Color(0.11, 0.19, 0.21), Color(0.16, 0.20, 0.28),
]
const NEON := [
	Color(1.00, 0.16, 0.56), Color(0.10, 0.88, 1.00), Color(1.00, 0.58, 0.10),
	Color(1.00, 0.14, 0.12), Color(0.36, 1.00, 0.46), Color(0.62, 0.34, 1.00),
	Color(1.00, 0.90, 0.30), Color(0.20, 0.45, 1.00),
]


class Building:
	var ring := PackedVector2Array()   # its outline, from the city's centre; outside is on the right of each edge
	var tris := PackedByteArray()      # its roof: triangles, as indices into `ring`
	var front: int = -1                # the edge that faces a street, or -1
	var special: bool = false          # a church, a monument: left as it is
	var center: Vector2
	var radius: float
	var area: float
	var seed: float                    # 0 to 1: tells it from its neighbours
	var floors: int
	var height: float
	var tower: bool = false
	var mega: bool = false
	var wall: Color
	var neon: Color


class Cell:
	# pieces of street: from, to, width, class; and, to run traffic along
	# the whole street, a number for the street, where the piece starts on
	# it and how long the street is
	var seg_a := PackedVector2Array()
	var seg_b := PackedVector2Array()
	var seg_width := PackedFloat32Array()
	var seg_kind := PackedByteArray()
	var seg_street := PackedInt32Array()
	var seg_start := PackedFloat32Array()
	var seg_total := PackedFloat32Array()
	var buildings: Array[Building] = []
	var tri := PackedVector2Array()    # parks and water: three points per triangle
	var tri_kind := PackedByteArray()


var name := ""
var hull := PackedVector2Array()       # the city's edge (convex), from its centre
var spawn := Vector2.ZERO
var building_count := 0
var seed_value := 0

var _data: PackedByteArray
var _cx0 := 0
var _cz0 := 0
var _nx := 0
var _nz := 0
var _table := 0
var _base := 0
var _cells := {}
var _mutex := Mutex.new()
var _districts: FastNoiseLite
var _towers: Array[Building] = []
var _towers_done := false


## Reads a city file. Null if it is missing or not one.
static func open(path: String, world_seed: int) -> RefCounted:
	if not FileAccess.file_exists(path):
		return null
	var data := FileAccess.get_file_as_bytes(path)
	if data.size() < 100 or data.slice(0, 4).get_string_from_ascii() != "DRVC" or data.decode_u16(4) != 1:
		push_warning("real_city: %s is not a city file this version reads" % path)
		return null
	var city = new()
	city._data = data
	city.seed_value = world_seed
	city.name = data.slice(6, 38).get_string_from_utf8()
	var at := 6 + 32 + 16
	city._cx0 = data.decode_s32(at)
	city._cz0 = data.decode_s32(at + 4)
	city._nx = data.decode_s32(at + 8)
	city._nz = data.decode_s32(at + 12)
	at += 16
	city.spawn = Vector2(data.decode_float(at), data.decode_float(at + 4))
	city.building_count = data.decode_u32(at + 8)
	at += 8 + 12
	var count := data.decode_u16(at)
	at += 2
	for i in count:
		city.hull.push_back(Vector2(data.decode_float(at), data.decode_float(at + 4)))
		at += 8
	city._table = at
	city._base = at + city._nx * city._nz * 8
	city._districts = FastNoiseLite.new()
	city._districts.seed = world_seed + 4242
	city._districts.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	city._districts.frequency = 1.0 / 2100.0
	city._districts.fractal_octaves = 2
	return city


## How much of a tower district a place is: 0 in the old city, 1 at the
## heart of one. Districts are about a kilometre across.
func district(p: Vector2) -> float:
	return smoothstep(0.22, 0.60, _districts.get_noise_2d(p.x, p.y))


## The square of the city with these coordinates (the one from 0 to 64 m
## east and south of the centre is 0, 0). Never null: empty outside.
func cell(ix: int, iz: int) -> Cell:
	var key := Vector2i(ix, iz)
	_mutex.lock()
	var found: Cell = _cells.get(key)
	if found == null and _cells.size() > 1600:
		_cells.clear()          # squares far behind the player: start over
	_mutex.unlock()
	if found != null:
		return found
	found = _read(ix, iz, true)
	_mutex.lock()
	_cells[key] = found
	_mutex.unlock()
	return found


func _read(ix: int, iz: int, everything: bool) -> Cell:
	var out := Cell.new()
	var gx := ix - _cx0
	var gz := iz - _cz0
	if gx < 0 or gz < 0 or gx >= _nx or gz >= _nz:
		return out
	var entry := _table + (gz * _nx + gx) * 8
	var size := _data.decode_u32(entry + 4)
	if size == 0:
		return out
	var p := _base + _data.decode_u32(entry)
	var origin := Vector2(ix * CELL, iz * CELL)
	var count := _data.decode_u16(p)
	p += 2
	if everything:
		for i in count:
			var q := p + i * 16
			out.seg_a.push_back(origin + Vector2(_data.decode_s16(q), _data.decode_s16(q + 2)) * 0.1)
			out.seg_b.push_back(origin + Vector2(_data.decode_s16(q + 4), _data.decode_s16(q + 6)) * 0.1)
			out.seg_width.push_back(_data.decode_u8(q + 8) * 0.1)
			out.seg_kind.push_back(_data.decode_u8(q + 9))
			out.seg_street.push_back(_data.decode_u16(q + 10))
			out.seg_start.push_back(_data.decode_u16(q + 12))
			out.seg_total.push_back(_data.decode_u16(q + 14))
	p += count * 16
	count = _data.decode_u16(p)
	p += 2
	for i in count:
		var b := Building.new()
		var points := _data.decode_u8(p)
		var floors := _data.decode_u8(p + 1)
		var front := _data.decode_u8(p + 2)
		b.front = -1 if front == 255 else front
		b.special = _data.decode_u8(p + 3) == 1
		var tris := _data.decode_u8(p + 4)
		p += 5
		for k in points:
			b.ring.push_back(origin + Vector2(_data.decode_s16(p), _data.decode_s16(p + 2)) * 0.1)
			p += 4
		b.tris = _data.slice(p, p + tris * 3)
		p += tris * 3
		_dress(b, floors)
		out.buildings.push_back(b)
	if not everything:
		return out
	count = _data.decode_u16(p)
	p += 2
	for i in count:
		out.tri_kind.push_back(_data.decode_u8(p))
		for k in 3:
			out.tri.push_back(origin + Vector2(_data.decode_s16(p + 1 + k * 4), _data.decode_s16(p + 3 + k * 4)) * 0.1)
		p += 13
	return out


## What the map does not say: the look of a building, its height when
## unknown, and whether it has grown into a tower.
func _dress(b: Building, mapped_floors: int) -> void:
	var sum := Vector2.ZERO
	var twice := 0.0
	var n := b.ring.size()
	for i in n:
		sum += b.ring[i]
		twice += b.ring[i].cross(b.ring[(i + 1) % n])
	b.center = sum / n
	b.area = absf(twice) * 0.5
	for p in b.ring:
		b.radius = maxf(b.radius, p.distance_to(b.center))
	var h := hash(Vector3i(roundi(b.center.x * 4.0), roundi(b.center.y * 4.0), seed_value))
	b.seed = (h & 0xFFFF) / 65536.0
	var roll := ((h >> 16) & 0xFF) / 256.0
	var pick := ((h >> 24) & 0xFF) / 256.0
	b.neon = NEON[int(pick * NEON.size()) % NEON.size()]
	b.floors = mapped_floors if mapped_floors > 0 else 3 + int(b.seed * 4.99)
	if b.area < 40.0 and mapped_floors == 0:
		b.floors = 1 + int(b.seed * 1.99)       # a shed, a kiosk
	if not b.special:
		# in a tower district, what has room to grows
		var core := district(b.center)
		if core > 0.0 and b.area > 180.0:
			if core > 0.45 and b.area > 1100.0 and roll < 0.55:
				b.mega = true
				b.floors = int((340.0 + 700.0 * core * b.seed) / 3.8)
			else:
				b.floors += int(core * core * (10.0 + 100.0 * roll * roll) * clampf(b.area / 500.0, 0.3, 1.0))
	b.tower = b.mega or b.floors > 11
	b.height = 3.6 + (b.floors - 1) * (3.8 if b.tower else 3.0)
	b.wall = (TOWER_WALLS[int(roll * 97.0) % TOWER_WALLS.size()] if b.tower else WALLS[int(roll * 97.0) % WALLS.size()])


## The street door of a building: [where it is on the wall, the direction
## out of the building, whether the ground floor is a shop]; empty when the
## building has no wall on a street, or is a monument or a shed.
func door_of(b: Building) -> Array:
	if b.front < 0 or b.special or b.area < 40.0:
		return []
	var p := b.ring[b.front]
	var q := b.ring[(b.front + 1) % b.ring.size()]
	var w := p.distance_to(q)
	var along := (q - p) / w
	var shop := b.seed < 0.55 and w >= 5.0
	return [(p + q) * 0.5 + along * (w * 0.5 - 1.2 if shop else 0.0), Vector2(along.y, -along.x), shop]


## Buildings whose centre is in the squares within `reach` of a place.
func buildings_near(p: Vector2, reach: float) -> Array[Building]:
	var out: Array[Building] = []
	var x0 := floori((p.x - reach) / CELL)
	var x1 := floori((p.x + reach) / CELL)
	var z0 := floori((p.y - reach) / CELL)
	var z1 := floori((p.y + reach) / CELL)
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			out.append_array(cell(ix, iz).buildings)
	return out


## The building a place is inside of, or null.
func building_at(p: Vector2) -> Building:
	for b in buildings_near(p, 70.0):
		if p.distance_to(b.center) <= b.radius and Geometry2D.is_point_in_polygon(p, b.ring):
			return b
	return null


## What is on the ground at a place, for the map: 0 open ground, 1 park,
## 2 water, 3 rails, 4 a street, 5 a building, 6 a tower.
func ground_at(p: Vector2) -> int:
	var here := cell(floori(p.x / CELL), floori(p.y / CELL))
	for b in here.buildings:
		if p.distance_to(b.center) <= b.radius and Geometry2D.is_point_in_polygon(p, b.ring):
			return 6 if b.tower else 5
	for i in here.seg_a.size():
		if Geometry2D.get_closest_point_to_segment(p, here.seg_a[i], here.seg_b[i]).distance_to(p) < maxf(here.seg_width[i] * 0.5, 5.0):
			return 4
	for i in here.tri_kind.size():
		if Geometry2D.point_is_inside_triangle(p, here.tri[i * 3], here.tri[i * 3 + 1], here.tri[i * 3 + 2]):
			return here.tri_kind[i]
	return 0


## Every building over 150 m tall, for the far skyline. Slow the first
## time (it reads the whole city): call it from a worker thread.
func towers() -> Array[Building]:
	_mutex.lock()
	var done := _towers_done
	_mutex.unlock()
	if done:
		return _towers
	var found: Array[Building] = []
	for gz in _nz:
		for gx in _nx:
			if _data.decode_u32(_table + (gz * _nx + gx) * 8 + 4) == 0:
				continue
			for b in _read(gx + _cx0, gz + _cz0, false).buildings:
				if b.height >= 150.0:
					found.push_back(b)
	_mutex.lock()
	_towers = found
	_towers_done = true
	_mutex.unlock()
	return found
