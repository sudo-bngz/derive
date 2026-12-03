extends RefCounted
## Deterministic description of the world.
##
## Everything here is a pure function of (seed, position): terrain height,
## ground colour, where trees stand, where villages are. Nothing is stored,
## so the world is as large as float precision allows and any place looks
## the same every time you come back to it.
##
## All coordinates are ABSOLUTE world metres (GDScript floats are 64-bit).
## The functions are safe to call from worker threads.

const CHUNK_SIZE := 64.0
const WATER_LEVEL := 0.0

const VILLAGE_CELL := 640.0     # one village candidate per cell (10 x 10 chunks)
const VILLAGE_CHANCE := 0.6

## Towns share the village cell grid; a cell holds a town, a village or nothing.
const TOWN_CHANCE := 0.32
const ROAD_WIDTH := 10.0        # kerb to kerb: 2 parking lanes + 2 traffic lanes
const SIDEWALK := 3.0
const CURB := 0.15
const TOWN_SINK := 0.35         # the terrain is lowered this much under a town
const TOWN_FLAT := 16.0         # flat margin around a town, then...
const TOWN_BLEND := 70.0        # ...distance over which the land returns to natural

## Cities: one candidate per city cell (6 x 6 village cells).
const CITY_CELL := 3840.0
const CITY_CHANCE := 0.3
const CITY_BLEND := 220.0
const CITY_CLEARING := 440.0    # mountains fade out this close to a city

## Country roads between towns and cities.
const ROAD_REACH := 4200.0      # longest link between two settlements
const ROAD_STEP := 32.0         # length of one stretch of road
const ROAD_HALF := 3.5          # half width of the asphalt
const ROAD_SINK := 0.3          # the terrain mesh is this much below the road
const ROAD_BANK := 22.0         # where the roadside rejoins the natural ground
const ROAD_MARGIN := 48.0

const TREE_CELLS := 12          # tree grid cells along one chunk side
const TREE_CELL := CHUNK_SIZE / TREE_CELLS
const TREELINE := 125.0
const SNOWLINE := 160.0

const PINE := 0
const BROADLEAF := 1

const STONE_CELLS := 2          # stone grid cells along one chunk side
const STONE_CELL := CHUNK_SIZE / STONE_CELLS

const BOULDER := 0
const MENHIR := 1
const COLUMN := 2
const URN := 3

const COL_GRASS := Color(0.36, 0.58, 0.22)
const COL_GRASS_DRY := Color(0.60, 0.62, 0.30)
const COL_FOREST := Color(0.20, 0.38, 0.17)
const COL_ALPINE := Color(0.47, 0.50, 0.36)
const COL_ROCK := Color(0.44, 0.42, 0.40)
const COL_SNOW := Color(0.94, 0.96, 0.98)
const COL_SAND := Color(0.80, 0.74, 0.54)
const COL_LAKEBED := Color(0.30, 0.36, 0.32)
const COL_DIRT := Color(0.56, 0.47, 0.33)

const WALL_COLORS := [
	Color(0.86, 0.80, 0.68), Color(0.78, 0.72, 0.62), Color(0.90, 0.86, 0.78),
	Color(0.70, 0.62, 0.50), Color(0.82, 0.74, 0.60),
]
const TOWN_WALLS := [
	Color(0.87, 0.83, 0.74), Color(0.80, 0.77, 0.70), Color(0.90, 0.88, 0.82),
	Color(0.83, 0.74, 0.60), Color(0.74, 0.70, 0.66), Color(0.72, 0.50, 0.40),
]
const TOWER_COLORS := [
	Color(0.42, 0.50, 0.58), Color(0.30, 0.36, 0.42), Color(0.62, 0.58, 0.52),
	Color(0.52, 0.42, 0.34), Color(0.70, 0.72, 0.74), Color(0.24, 0.34, 0.38),
	Color(0.58, 0.46, 0.40), Color(0.36, 0.42, 0.52),
]
const SHOP_COLORS := [
	Color(0.12, 0.30, 0.22), Color(0.48, 0.12, 0.16), Color(0.12, 0.20, 0.42),
	Color(0.78, 0.60, 0.16), Color(0.10, 0.40, 0.44), Color(0.20, 0.20, 0.22),
]
const ROOF_COLORS := [
	Color(0.62, 0.27, 0.18), Color(0.55, 0.24, 0.20), Color(0.36, 0.38, 0.42),
	Color(0.48, 0.30, 0.20),
]


class House:
	var pos: Vector2          # absolute x/z of the centre
	var y: float              # ground height under the house
	var yaw: float
	var size: Vector3         # width (x), wall height (y), depth (z)
	var roof: float           # roof height above the walls
	var wall_color: Color
	var roof_color: Color
	var tower: bool = false


class Village:
	var pos: Vector2
	var h: float              # height the ground is flattened to
	var radius: float
	var houses: Array[House] = []


class Building:
	var pos: Vector2          # absolute x/z of the centre
	var size: Vector3         # x extent, height, z extent (axis-aligned)
	var facing: int           # street side: 0 north (-z), 1 south, 2 west (-x), 3 east
	var floors: int
	var wall_color: Color
	var mansard: bool         # zinc roof storey on top, otherwise a flat roof
	var shop: bool
	var shop_color: Color
	var plate: bool           # carries a street name plate
	var tower: bool = false   # more than 8 floors: drawn as a high-rise
	var tiers: int = 1        # a tower steps back this many times
	var spire: bool = false


class Block:
	var id: Vector2i          # unique in the world, used for hashing
	var ix: int               # column and row in the town's grid
	var iz: int
	var core: float = 0.0     # 0 = low-rise, 1 = the heart of a city
	var fountain: bool = true # parks only
	var center: Vector2       # absolute x/z
	var half: Vector2         # half extents, sidewalks included
	var park: bool
	var trees: bool           # street trees along the long sides
	var cars: int             # cars driving around this block
	var walkers: int          # people walking around this block
	var phase: float
	var buildings: Array[Building] = []


class Town:
	var pos: Vector2          # centre
	var h: float              # road level
	var half: Vector2         # half extents of the street grid
	var nx: int               # blocks along x
	var nz: int               # blocks along z
	var block_size: Vector2
	var city: bool = false
	var blend: float          # distance over which the land returns to natural
	var key: Vector3i         # (0 town / 1 city, cell x, cell z)
	var id_base: Vector2i
	var park_from := Vector2i(-1, -1)   # cities: block range of the large park
	var park_to := Vector2i(-1, -1)
	var block_cache := {}     # j * nx + i -> Block, filled on demand
	var roads: Array[Road] = []
	var roads_ready: bool = false


class Road:
	var pts := PackedVector2Array()     # centre line
	var hs := PackedFloat32Array()      # road height at each point
	var perp := PackedVector2Array()    # unit vector across the road


## The stretches of road near one village cell, as parallel arrays.
class RoadBits:
	var a := PackedVector2Array()
	var b := PackedVector2Array()
	var ha := PackedFloat32Array()
	var hb := PackedFloat32Array()
	var pa := PackedVector2Array()
	var pb := PackedVector2Array()


## A door the player can walk through, and what is behind it.
class Entrance:
	var point: Vector2        # absolute x/z of the door, on the facade
	var out: Vector2          # unit vector pointing out of the building
	var levels: int           # number of floors
	var tower: bool
	var shop: bool            # ground floor is a shop
	var seed_x: int           # identifies the building, for its floor plans
	var seed_z: int


class TreeSpot:
	var x: float
	var y: float
	var z: float
	var kind: int
	var scale: float
	var tall: float
	var yaw: float
	var tint: int


class StoneSpot:
	var x: float
	var y: float
	var z: float
	var kind: int
	var variant: int          # which of the three models of that kind
	var scale: float
	var yaw: float
	var radius: float         # what the player bumps into, in metres


var seed_value: int

var _n_cont: FastNoiseLite
var _n_hills: FastNoiseLite
var _n_detail: FastNoiseLite
var _n_mount: FastNoiseLite
var _n_ridge: FastNoiseLite
var _n_moist: FastNoiseLite

var _villages := {}
var _towns := {}
var _cities := {}
var _roads := {}
var _road_cells := {}
var _village_mutex := Mutex.new()


func _init(p_seed: int) -> void:
	seed_value = p_seed
	_n_cont = _noise(1, 1.0 / 1700.0, 3)
	_n_hills = _noise(2, 1.0 / 260.0, 4)
	_n_detail = _noise(3, 1.0 / 38.0, 2)
	_n_mount = _noise(4, 1.0 / 2600.0, 2)
	_n_ridge = _noise(5, 1.0 / 620.0, 4)
	_n_moist = _noise(6, 1.0 / 900.0, 3)


func _noise(salt: int, frequency: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_value + salt * 1013
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = frequency
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.fractal_lacunarity = 2.0
	n.fractal_gain = 0.5
	return n


## Uniform value in [0, 1) for an integer grid cell. Own hash (not the
## engine's) so worlds stay identical across Godot versions.
func _rand(x: int, z: int, salt: int) -> float:
	var h: int = (x * 374761393 + z * 668265263 + (seed_value + salt) * 362437) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 668265263) & 0xFFFFFFFF
	h = h ^ (h >> 15)
	return float(h & 0xFFFFFF) / 16777216.0


# ---------------------------------------------------------------- terrain

## 0 in lowlands, 1 in the heart of a mountain range.
func mountain_mask(x: float, z: float) -> float:
	var m := smoothstep(0.10, 0.48, _n_mount.get_noise_2d(x, z))
	if m > 0.0:
		# Mountains make room for cities: a city is too large to wait for a
		# naturally flat site, so ranges fade out as they approach one.
		var c := _city(Vector2i(floori(x / CITY_CELL), floori(z / CITY_CELL)))
		if c != null:
			m *= smoothstep(30.0, CITY_CLEARING, town_distance(x, z, c))
	return m


## The land without its mountains: plains, hills and lake basins.
func lowland_height(x: float, z: float) -> float:
	var h := 7.0 + _n_cont.get_noise_2d(x, z) * 30.0
	h += _n_hills.get_noise_2d(x, z) * 13.0
	h += _n_detail.get_noise_2d(x, z) * 1.2
	return h


## Terrain height before villages flatten it.
func base_height(x: float, z: float) -> float:
	var h := lowland_height(x, z)
	var m := mountain_mask(x, z)
	if m > 0.0:
		var ridge := 1.0 - absf(_n_ridge.get_noise_2d(x, z))
		h += m * 30.0 + m * m * ridge * ridge * 190.0
	return h


## Height the player stands on, in metres. Inside a town this is the
## street or the sidewalk, which sit on top of the (lowered) terrain.
func height(x: float, z: float) -> float:
	return _ground(x, z, false)


## Height of the terrain mesh. Same as height() except under towns.
func mesh_height(x: float, z: float) -> float:
	return _ground(x, z, true)


func _ground(x: float, z: float, for_mesh: bool) -> float:
	var h := base_height(x, z)
	var t := town_at(x, z)
	if t != null:
		if town_distance(x, z, t) <= 0.0:
			return _town_ground(h, x, z, t, for_mesh)
		h = _town_ground(h, x, z, t, for_mesh)
	else:
		var v := village_at(x, z)
		if v != null:
			h = _flatten(h, x, z, v)
	var bits := road_bits(x, z)
	if bits != null:
		h = _road_ground(h, x, z, bits, for_mesh)
	return h


func moisture(x: float, z: float) -> float:
	return _n_moist.get_noise_2d(x, z)


## 0 = open land, 1 = dense forest.
func forest_density(x: float, z: float) -> float:
	return smoothstep(-0.05, 0.30, moisture(x, z))


## Vertex colour of the ground. `ny` is the y of the surface normal.
func ground_color(x: float, z: float, h: float, ny: float) -> Color:
	var m := moisture(x, z)
	var col := COL_GRASS_DRY.lerp(COL_GRASS, smoothstep(-0.45, 0.0, m))
	col = col.lerp(COL_FOREST, smoothstep(-0.05, 0.30, m) * 0.85)
	col = col.lerp(COL_ALPINE, smoothstep(70.0, 120.0, h))
	var v := village_at(x, z)
	if v != null:
		col = col.lerp(COL_DIRT, _village_blend(x, z, v) * 0.85)
	col = col.lerp(COL_SAND, 1.0 - smoothstep(0.6, 2.4, h))
	if h < 0.0:
		col = col.lerp(COL_LAKEBED, 1.0 - smoothstep(-5.0, 0.0, h))
	col = col.lerp(COL_ROCK, 1.0 - smoothstep(0.62, 0.80, ny))
	var snow := smoothstep(SNOWLINE - 15.0, SNOWLINE + 20.0, h) * smoothstep(0.45, 0.70, ny)
	col = col.lerp(COL_SNOW, snow)
	var shade := 1.0 + 0.07 * _n_detail.get_noise_2d(x * 2.7 + 311.0, z * 2.7 - 173.0)
	return Color(col.r * shade, col.g * shade, col.b * shade)


# --------------------------------------------------------------- villages

## The village owning this position's cell, or null. A village's influence
## never crosses its cell border, so one lookup is always enough.
func village_at(x: float, z: float) -> Village:
	var cell := Vector2i(floori(x / VILLAGE_CELL), floori(z / VILLAGE_CELL))
	_village_mutex.lock()
	if _villages.has(cell):
		var cached: Village = _villages[cell]
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()
	var v := _make_village(cell.x, cell.y)
	_village_mutex.lock()
	_villages[cell] = v
	_village_mutex.unlock()
	return v


func _village_blend(x: float, z: float, v: Village) -> float:
	var d := Vector2(x, z).distance_to(v.pos)
	if d >= v.radius * 1.5:
		return 0.0
	return 1.0 - smoothstep(v.radius * 0.75, v.radius * 1.5, d)


func _flatten(h: float, x: float, z: float, v: Village) -> float:
	var t := _village_blend(x, z, v)
	if t <= 0.0:
		return h
	return lerpf(h, v.h, t)


func _make_village(cx: int, cz: int) -> Village:
	var cell_mid := Vector2((cx + 0.5) * VILLAGE_CELL, (cz + 0.5) * VILLAGE_CELL)
	if _small_town(Vector2i(cx, cz)) != null or _near_city(cell_mid):
		return null
	if _rand(cx, cz, 11) > VILLAGE_CHANCE:
		return null
	# Keep the centre 20 % away from the cell border: radius * 1.5 <= 127.5 m
	# of influence always fits in the 128 m margin.
	var px := (cx + 0.2 + 0.6 * _rand(cx, cz, 12)) * VILLAGE_CELL
	var pz := (cz + 0.2 + 0.6 * _rand(cx, cz, 13)) * VILLAGE_CELL
	var h := base_height(px, pz)
	if h < 3.0 or h > 60.0:
		return null
	if mountain_mask(px, pz) > 0.25:
		return null
	var radius := lerpf(55.0, 85.0, _rand(cx, cz, 14))
	for i in 6:
		var a := i * TAU / 6.0
		var hh := base_height(px + cos(a) * radius, pz + sin(a) * radius)
		if hh < 0.8 or absf(hh - h) > 10.0:
			return null

	var v := Village.new()
	v.pos = Vector2(px, pz)
	v.h = h
	v.radius = radius

	var tower := House.new()
	tower.tower = true
	tower.pos = v.pos
	tower.y = h
	tower.yaw = _rand(cx, cz, 16) * TAU
	tower.size = Vector3(4.6, 12.0 + 4.0 * _rand(cx, cz, 17), 4.6)
	tower.roof = 5.0
	tower.wall_color = WALL_COLORS[1]
	tower.roof_color = ROOF_COLORS[2]
	v.houses.append(tower)

	var count := 6 + int(_rand(cx, cz, 15) * 9.0)
	var roof_base := int(_rand(cx, cz, 18) * ROOF_COLORS.size())
	for i in count:
		var salt := 100 + i * 8
		var ang := i * 2.39996 + _rand(cx, cz, salt) * 0.6
		var dist := 13.0 + (radius * 0.8 - 13.0) * sqrt((i + 0.5) / count)
		var house := House.new()
		house.pos = v.pos + Vector2(cos(ang), sin(ang)) * dist
		house.y = _flatten(base_height(house.pos.x, house.pos.y), house.pos.x, house.pos.y, v)
		# local +z (the door side) looks toward the village centre
		var to_center := v.pos - house.pos
		house.yaw = atan2(to_center.x, to_center.y) + (_rand(cx, cz, salt + 1) - 0.5) * 0.7
		house.size = Vector3(
				lerpf(6.0, 10.0, _rand(cx, cz, salt + 2)),
				lerpf(2.8, 4.2, _rand(cx, cz, salt + 3)),
				lerpf(5.0, 7.0, _rand(cx, cz, salt + 4)))
		house.roof = lerpf(2.0, 3.2, _rand(cx, cz, salt + 5))
		var wall_i := int(_rand(cx, cz, salt + 6) * WALL_COLORS.size())
		house.wall_color = WALL_COLORS[wall_i]
		# mostly one roof colour per village, with a few exceptions
		var roof_i := roof_base
		if _rand(cx, cz, salt + 7) > 0.75:
			roof_i = (roof_base + 1) % ROOF_COLORS.size()
		house.roof_color = ROOF_COLORS[roof_i]
		v.houses.append(house)
	return v


# ------------------------------------------------------------------ towns
#
# Two sizes share the Town class. Small towns live one per village cell
# (640 m). Cities live one per city cell (3840 m, 6 x 6 village cells) and
# push small towns and villages out of their surroundings.

## Hash for other scripts that decorate the world (same as the private one).
func rand_at(x: int, z: int, salt: int) -> float:
	return _rand(x, z, salt)


## The town or city whose ground this position belongs to, or null.
func town_at(x: float, z: float) -> Town:
	var c := _city(Vector2i(floori(x / CITY_CELL), floori(z / CITY_CELL)))
	if c != null and town_distance(x, z, c) < TOWN_FLAT + c.blend + 4.0:
		return c
	return _small_town(Vector2i(floori(x / VILLAGE_CELL), floori(z / VILLAGE_CELL)))


func _small_town(cell: Vector2i) -> Town:
	_village_mutex.lock()
	if _towns.has(cell):
		var cached: Town = _towns[cell]
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()
	var t := _make_town(cell.x, cell.y)
	_village_mutex.lock()
	_towns[cell] = t
	_village_mutex.unlock()
	return t


func _city(cell: Vector2i) -> Town:
	_village_mutex.lock()
	if _cities.has(cell):
		var cached: Town = _cities[cell]
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()
	var t := _make_city(cell.x, cell.y)
	_village_mutex.lock()
	_cities[cell] = t
	_village_mutex.unlock()
	return t


## True when a village cell centred on p would touch a city's surroundings.
func _near_city(p: Vector2) -> bool:
	var c := _city(Vector2i(floori(p.x / CITY_CELL), floori(p.y / CITY_CELL)))
	return c != null and town_distance(p.x, p.y, c) < TOWN_FLAT + c.blend + VILLAGE_CELL * 0.75


## Distance to the town's street grid: negative inside, positive outside.
func town_distance(x: float, z: float, t: Town) -> float:
	return maxf(absf(x - t.pos.x) - t.half.x, absf(z - t.pos.y) - t.half.y)


## The block (sidewalks included) containing this position, or null when it
## is on a road or outside the town.
func block_at(x: float, z: float, t: Town) -> Block:
	var px := x - (t.pos.x - t.half.x)
	var pz := z - (t.pos.y - t.half.y)
	var period_x := t.block_size.x + ROAD_WIDTH
	var period_z := t.block_size.y + ROAD_WIDTH
	var i := floori(px / period_x)
	var j := floori(pz / period_z)
	if i < 0 or j < 0 or i >= t.nx or j >= t.nz:
		return null
	if px - i * period_x < ROAD_WIDTH or pz - j * period_z < ROAD_WIDTH:
		return null
	return get_block(t, i, j)


## Block (i, j) of a town. Blocks are made the first time they are needed:
## a city has hundreds of them and most are never visited.
func get_block(t: Town, i: int, j: int) -> Block:
	var index := j * t.nx + i
	_village_mutex.lock()
	if t.block_cache.has(index):
		var cached: Block = t.block_cache[index]
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()
	var block := _make_block(t, i, j)
	_village_mutex.lock()
	t.block_cache[index] = block
	_village_mutex.unlock()
	return block


func _town_ground(h: float, x: float, z: float, t: Town, for_mesh: bool) -> float:
	var d := town_distance(x, z, t)
	if d >= TOWN_FLAT + t.blend:
		return h
	if d <= 0.0 and not for_mesh:
		return t.h + (CURB if block_at(x, z, t) != null else 0.0)
	var ground := lerpf(h, t.h, 1.0 - smoothstep(TOWN_FLAT, TOWN_FLAT + t.blend, d))
	# Under the streets the terrain mesh is lowered, so it can never show
	# through the road surface. Just outside, the town ends in a low step.
	return ground - TOWN_SINK * (1.0 - smoothstep(6.0, 10.0, d))


func _make_town(cx: int, cz: int) -> Town:
	if _rand(cx, cz, 40) > TOWN_CHANCE:
		return null
	if _near_city(Vector2((cx + 0.5) * VILLAGE_CELL, (cz + 0.5) * VILLAGE_CELL)):
		return null
	# Centre in the middle 30 % of the cell: the largest town (125 m half
	# width) plus its 86 m of flattened surroundings fits in the 224 m margin.
	var px := (cx + 0.35 + 0.30 * _rand(cx, cz, 41)) * VILLAGE_CELL
	var pz := (cz + 0.35 + 0.30 * _rand(cx, cz, 42)) * VILLAGE_CELL
	if mountain_mask(px, pz) > 0.2:
		return null
	var nx := 3 + int(_rand(cx, cz, 43) * 2.0)
	var nz := 2 + int(_rand(cx, cz, 44) * 3.0)
	var bsize := Vector2(lerpf(42.0, 50.0, _rand(cx, cz, 45)), lerpf(36.0, 46.0, _rand(cx, cz, 46)))
	var half := Vector2(
			nx * bsize.x + (nx + 1) * ROAD_WIDTH,
			nz * bsize.y + (nz + 1) * ROAD_WIDTH) * 0.5

	# the site must be dry and not too uneven
	var lowest := INF
	var highest := -INF
	var total := 0.0
	for sz in range(-1, 2):
		for sx in range(-1, 2):
			var hh := base_height(px + sx * (half.x + TOWN_FLAT), pz + sz * (half.y + TOWN_FLAT))
			lowest = minf(lowest, hh)
			highest = maxf(highest, hh)
			total += hh
	if lowest < 1.5 or highest - lowest > 22.0:
		return null

	var t := Town.new()
	t.key = Vector3i(0, cx, cz)
	t.id_base = Vector2i(cx * 8, cz * 8)
	t.pos = Vector2(px, pz)
	t.h = maxf(total / 9.0, 3.0)
	t.half = half
	t.nx = nx
	t.nz = nz
	t.block_size = bsize
	t.blend = TOWN_BLEND
	return t


## A city: a street grid one to two kilometres across, with a core of
## towers, a second cluster downtown and a large park.
func _make_city(cx: int, cz: int) -> Town:
	if _rand(cx, cz, 70) > CITY_CHANCE:
		return null
	# Centre in the middle 28 % of the cell: the largest city (925 m half
	# width) plus the 440 m where mountains fade fits in the 1382 m margin.
	var px := (cx + 0.36 + 0.28 * _rand(cx, cz, 71)) * CITY_CELL
	var pz := (cz + 0.36 + 0.28 * _rand(cx, cz, 72)) * CITY_CELL
	var nx := 14 + int(_rand(cx, cz, 73) * 7.0)
	var nz := 22 + int(_rand(cx, cz, 74) * 13.0)
	var bsize := Vector2(80.0, 44.0)
	var half := Vector2(
			nx * bsize.x + (nx + 1) * ROAD_WIDTH,
			nz * bsize.y + (nz + 1) * ROAD_WIDTH) * 0.5

	# Street level: the average of the land without mountains (they fade out
	# around the city, see mountain_mask). Low parts are filled in, so a
	# city next to a lake gets a waterfront.
	var total := 0.0
	for sz in range(-2, 3):
		for sx in range(-2, 3):
			total += lowland_height(px + sx * half.x * 0.5, pz + sz * half.y * 0.5)

	var t := Town.new()
	t.city = true
	t.key = Vector3i(1, cx, cz)
	t.id_base = Vector2i(cx * 64 + 7001, cz * 64 + 9001)
	t.pos = Vector2(px, pz)
	t.h = maxf(total / 25.0, 4.0)
	t.half = half
	t.nx = nx
	t.nz = nz
	t.block_size = bsize
	t.blend = CITY_BLEND
	t.park_from = Vector2i((nx >> 1) - 1, int(nz * 0.18))
	t.park_to = Vector2i((nx >> 1) + 1, int(nz * 0.48))
	return t


func _make_block(t: Town, i: int, j: int) -> Block:
	var block := Block.new()
	block.ix = i
	block.iz = j
	block.id = t.id_base + Vector2i(i, j)
	var bi := block.id.x
	var bj := block.id.y
	block.half = t.block_size * 0.5
	block.center = Vector2(
			t.pos.x - t.half.x + ROAD_WIDTH + block.half.x + i * (t.block_size.x + ROAD_WIDTH),
			t.pos.y - t.half.y + ROAD_WIDTH + block.half.y + j * (t.block_size.y + ROAD_WIDTH))
	block.trees = _rand(bi, bj, 51) < 0.6
	block.phase = _rand(bi, bj, 54)

	var tall := 0
	if t.city:
		# two clusters of towers: one below the park, one near the south end
		var rel := (block.center - t.pos) / t.half
		var midtown := Vector2(rel.x * 0.9, rel.y - 0.12).length()
		var downtown := Vector2(rel.x * 1.2, rel.y - 0.72).length()
		block.core = maxf(1.0 - smoothstep(0.0, 0.5, midtown), 0.8 * (1.0 - smoothstep(0.0, 0.3, downtown)))
		var in_park := i >= t.park_from.x and i <= t.park_to.x and j >= t.park_from.y and j <= t.park_to.y
		block.park = in_park or _rand(bi, bj, 50) < 0.03
		block.fountain = (i + j) % 4 == 0 if in_park else true
		block.cars = int(_rand(bi, bj, 52) * 2.7)
		block.walkers = 1 + int(_rand(bi, bj, 53) * (3.0 + 4.0 * block.core))
	else:
		var central := i == (t.nx >> 1) and j == (t.nz >> 1)
		block.park = central or _rand(bi, bj, 50) < 0.08
		block.fountain = true
		block.cars = int(_rand(bi, bj, 52) * 2.4)
		block.walkers = 1 + int(_rand(bi, bj, 53) * 4.0)
		tall = 1 if absi(i - (t.nx >> 1)) <= 1 and absi(j - (t.nz >> 1)) <= 1 else 0
	if block.park:
		return block

	# Rows of buildings on the north and south streets. In a town the rows
	# leave a courtyard, closed by one building at each end. In a city core
	# the lots are wide and the two rows stand back to back.
	var inner := block.half - Vector2(SIDEWALK, SIDEWALK)
	var dense := block.core > 0.3
	var depth := inner.y if dense else minf(12.0, inner.y * 0.8)
	var lot_min := 16.0 if dense else 8.0
	var lot_max := 28.0 if dense else 14.0
	for side in 2:
		var x := -inner.x
		var k := 0
		while x < inner.x - 0.01:
			var salt := 200 + side * 100 + k * 8
			var w := lerpf(lot_min, lot_max, _rand(bi, bj, salt))
			if inner.x - (x + w) < lot_min - 1.0:
				w = inner.x - x
			var row_z := -inner.y + depth * 0.5 if side == 0 else inner.y - depth * 0.5
			var b := _make_building(bi, bj, salt, tall, t.city, block.core)
			b.pos = block.center + Vector2(x + w * 0.5, row_z)
			b.size = Vector3(w, b.size.y, depth)
			b.facing = side
			b.plate = k == 0
			block.buildings.append(b)
			x += w
			k += 1
	var gap := 2.0 * (inner.y - depth)
	if gap > 4.0:
		for side in 2:
			var end_depth := minf(10.0, inner.x * 0.4)
			var end_x := -inner.x + end_depth * 0.5 if side == 0 else inner.x - end_depth * 0.5
			var b := _make_building(bi, bj, 400 + side * 8, tall, t.city, block.core)
			b.pos = block.center + Vector2(end_x, 0.0)
			b.size = Vector3(end_depth, b.size.y, gap)
			b.facing = 2 + side
			b.shop = false
			block.buildings.append(b)
	return block


func _make_building(bi: int, bj: int, salt: int, tall: int, in_city: bool, core: float) -> Building:
	var b := Building.new()
	if in_city:
		var boost := core * core * (8.0 + 46.0 * _rand(bi, bj, salt + 6))
		b.floors = 3 + int(_rand(bi, bj, salt + 1) * 4.0) + int(boost)
	else:
		b.floors = 2 + int(_rand(bi, bj, salt + 1) * 3.0) + tall
	b.tower = b.floors > 8
	b.size = Vector3(0.0, 3.6 + (b.floors - 1) * (3.4 if b.tower else 3.0), 0.0)
	b.mansard = _rand(bi, bj, salt + 3) < 0.55
	b.shop = not b.tower and _rand(bi, bj, salt + 4) < 0.5
	b.shop_color = SHOP_COLORS[int(_rand(bi, bj, salt + 5) * SHOP_COLORS.size())]
	b.plate = false
	if b.tower:
		b.wall_color = TOWER_COLORS[int(_rand(bi, bj, salt + 2) * TOWER_COLORS.size())]
		b.tiers = 1 if b.floors < 14 else (2 if b.floors < 26 else 3)
		b.spire = b.floors >= 30 and _rand(bi, bj, salt + 7) < 0.4
	else:
		b.wall_color = TOWN_WALLS[int(_rand(bi, bj, salt + 2) * TOWN_WALLS.size())]
	return b


# -------------------------------------------------------------- entrances

## Where a building's street door is. town.gd draws the door at the same
## place, so keep the two in step. Returns [point, outward direction].
func door_of(b: Building) -> Array:
	var n := Vector2(0.0, -1.0)
	var facade_w := b.size.x
	var reach := b.size.z * 0.5
	if b.tower:
		# towers have their lobby on the north or south street
		if b.facing != 0:
			n = Vector2(0.0, 1.0)
		return [b.pos + n * reach, n]
	if b.facing == 1:
		n = Vector2(0.0, 1.0)
	elif b.facing == 2:
		n = Vector2(-1.0, 0.0)
		facade_w = b.size.z
		reach = b.size.x * 0.5
	elif b.facing == 3:
		n = Vector2(1.0, 0.0)
		facade_w = b.size.z
		reach = b.size.x * 0.5
	var along := Vector2(-n.y, n.x)
	var offset := facade_w * 0.5 - 1.3
	if not b.shop:
		var bays := maxi(1, int(facade_w / 2.8))
		offset = -facade_w * 0.5 + 0.5 * facade_w / bays
	return [b.pos + n * reach + along * offset, n]


## The door the player is standing at, if any: a building of a town or
## city, or a village house.
func entrance_near(x: float, z: float) -> Entrance:
	var p := Vector2(x, z)
	var town := town_at(x, z)
	if town != null:
		var block := block_at(x, z, town)
		if block == null:
			return null
		for b in block.buildings:
			var door := door_of(b)
			var point: Vector2 = door[0]
			var n: Vector2 = door[1]
			if p.distance_to(point + n * 0.45) < 0.75:
				var e := Entrance.new()
				e.point = point
				e.out = n
				e.levels = b.floors
				e.tower = b.tower
				e.shop = b.shop
				e.seed_x = roundi(b.pos.x)
				e.seed_z = roundi(b.pos.y)
				return e
		return null
	var village := village_at(x, z)
	if village != null:
		for house in village.houses:
			if house.tower:
				continue
			var n := Vector2(sin(house.yaw), cos(house.yaw))
			var point := house.pos + n * (house.size.z * 0.5)
			if p.distance_to(point + n * 0.45) < 0.75:
				var e := Entrance.new()
				e.point = point
				e.out = n
				e.levels = 1
				e.tower = false
				e.shop = false
				e.seed_x = roundi(house.pos.x)
				e.seed_z = roundi(house.pos.y)
				return e
	return null


# ------------------------------------------------------------------ roads
#
# Country roads link towns and cities. Two settlements are joined when they
# are within ROAD_REACH of each other and no third one is closer to both
# (a "relative neighbourhood graph"): every place is connected to its natural
# neighbours and roads do not cross.

## Every town and city whose centre is within `radius` of p.
func settlements_near(p: Vector2, radius: float) -> Array[Town]:
	var out: Array[Town] = []
	var r := int(ceil(radius / VILLAGE_CELL))
	var c := Vector2i(floori(p.x / VILLAGE_CELL), floori(p.y / VILLAGE_CELL))
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var t := _small_town(c + Vector2i(dx, dz))
			if t != null and t.pos.distance_to(p) <= radius:
				out.append(t)
	var rc := int(ceil(radius / CITY_CELL))
	var cc := Vector2i(floori(p.x / CITY_CELL), floori(p.y / CITY_CELL))
	for dz in range(-rc, rc + 1):
		for dx in range(-rc, rc + 1):
			var t := _city(cc + Vector2i(dx, dz))
			if t != null and t.pos.distance_to(p) <= radius:
				out.append(t)
	return out


## Roads leaving a settlement (each is shared with the settlement at its
## other end).
func roads_from(t: Town) -> Array[Road]:
	_village_mutex.lock()
	if t.roads_ready:
		var cached := t.roads
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()

	var result: Array[Road] = []
	var near := settlements_near(t.pos, ROAD_REACH)
	for other in near:
		if other == t:
			continue
		var d := t.pos.distance_to(other.pos)
		var blocked := false
		for third in near:
			if third == t or third == other:
				continue
			if t.pos.distance_to(third.pos) < d and other.pos.distance_to(third.pos) < d:
				blocked = true
				break
		if blocked:
			continue
		var road := _road_between(t, other)
		if road != null:
			result.append(road)

	_village_mutex.lock()
	t.roads = result
	t.roads_ready = true
	_village_mutex.unlock()
	return result


func _road_between(a: Town, b: Town) -> Road:
	# always build from the same end, so both ends get the same road
	if b.key < a.key:
		var swap := a
		a = b
		b = swap
	var id := "%s|%s" % [a.key, b.key]
	_village_mutex.lock()
	if _roads.has(id):
		var cached: Road = _roads[id]
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()
	var road := _make_road(a, b)
	_village_mutex.lock()
	_roads[id] = road
	_village_mutex.unlock()
	return road


## Where a road toward `target` leaves the town: the end of the street that
## points best at it. Returns [point on the town's edge, outward direction].
func _town_exit(t: Town, target: Vector2) -> Array:
	var d := target - t.pos
	if absf(d.x) - t.half.x > absf(d.y) - t.half.y:
		var side_x := 1.0 if d.x > 0.0 else -1.0
		var period_z := t.block_size.y + ROAD_WIDTH
		var north := t.pos.y - t.half.y
		var row := clampi(roundi((target.y - north - ROAD_WIDTH * 0.5) / period_z), 0, t.nz)
		return [Vector2(t.pos.x + side_x * t.half.x, north + ROAD_WIDTH * 0.5 + row * period_z), Vector2(side_x, 0.0)]
	var side := 1.0 if d.y > 0.0 else -1.0
	var period := t.block_size.x + ROAD_WIDTH
	var west := t.pos.x - t.half.x
	var k := clampi(roundi((target.x - west - ROAD_WIDTH * 0.5) / period), 0, t.nx)
	return [Vector2(west + ROAD_WIDTH * 0.5 + k * period, t.pos.y + side * t.half.y), Vector2(0.0, side)]


func _make_road(a: Town, b: Town) -> Road:
	var exit_a := _town_exit(a, b.pos)
	var exit_b := _town_exit(b, a.pos)
	var p0: Vector2 = exit_a[0]
	var n0: Vector2 = exit_a[1]
	var p3: Vector2 = exit_b[0]
	var n3: Vector2 = exit_b[1]
	var dist := p0.distance_to(p3)
	if dist < 40.0:
		return null
	# a smooth curve that leaves both towns straight out of a street
	var reach := clampf(dist * 0.35, 40.0, 700.0)
	var p1 := p0 + n0 * reach
	var p2 := p3 + n3 * reach
	var count := maxi(4, int(ceil(dist * 1.15 / ROAD_STEP)))
	# plus a gentle wander, so long roads are not perfectly regular
	var wander := minf(dist * 0.04, 70.0)
	var waves := 1.0 + floorf(_rand(a.key.y * 31 + b.key.y, a.key.z * 31 + b.key.z, 80) * 2.0)
	var phase := _rand(a.key.y * 31 + b.key.y, a.key.z * 31 + b.key.z, 81)
	var across := (p3 - p0).normalized().orthogonal()

	var road := Road.new()
	for i in count + 1:
		var u := float(i) / count
		var p := p0.bezier_interpolate(p1, p2, p3, u)
		var envelope := sin(PI * u)
		p += across * (wander * envelope * envelope * sin(TAU * (u * waves + phase)))
		if mountain_mask(p.x, p.y) > 0.45:
			return null
		road.pts.append(p)
		# over a lake the road becomes a causeway
		road.hs.append(maxf(base_height(p.x, p.y), WATER_LEVEL + 1.8))

	# even out the height profile; both ends stay at street level
	var last := count
	road.hs[0] = a.h
	road.hs[last] = b.h
	for step in 12:
		var smooth := road.hs.duplicate()
		for i in range(1, last):
			smooth[i] = (road.hs[i - 1] + 2.0 * road.hs[i] + road.hs[i + 1]) * 0.25
		road.hs = smooth

	for i in count + 1:
		var dir := (road.pts[mini(i + 1, last)] - road.pts[maxi(i - 1, 0)]).normalized()
		road.perp.append(dir.orthogonal())
	return road


## The stretches of road in and around the village cell containing (x, z),
## or null when there are none. Cached per cell.
func road_bits(x: float, z: float) -> RoadBits:
	var cell := Vector2i(floori(x / VILLAGE_CELL), floori(z / VILLAGE_CELL))
	_village_mutex.lock()
	if _road_cells.has(cell):
		var cached: RoadBits = _road_cells[cell]
		_village_mutex.unlock()
		return cached
	_village_mutex.unlock()
	var bits := _make_road_bits(cell)
	_village_mutex.lock()
	_road_cells[cell] = bits
	_village_mutex.unlock()
	return bits


func _make_road_bits(cell: Vector2i) -> RoadBits:
	var lo := Vector2(cell.x, cell.y) * VILLAGE_CELL - Vector2(ROAD_MARGIN, ROAD_MARGIN)
	var hi := Vector2(cell.x + 1, cell.y + 1) * VILLAGE_CELL + Vector2(ROAD_MARGIN, ROAD_MARGIN)
	var mid := Vector2(cell.x + 0.5, cell.y + 0.5) * VILLAGE_CELL
	var bits := RoadBits.new()
	var seen := {}
	for town in settlements_near(mid, ROAD_REACH + VILLAGE_CELL):
		for road in roads_from(town):
			if seen.has(road):
				continue
			seen[road] = true
			for i in road.pts.size() - 1:
				var p := road.pts[i]
				var q := road.pts[i + 1]
				if maxf(p.x, q.x) < lo.x or minf(p.x, q.x) > hi.x:
					continue
				if maxf(p.y, q.y) < lo.y or minf(p.y, q.y) > hi.y:
					continue
				bits.a.append(p)
				bits.b.append(q)
				bits.ha.append(road.hs[i])
				bits.hb.append(road.hs[i + 1])
				bits.pa.append(road.perp[i])
				bits.pb.append(road.perp[i + 1])
	if bits.a.is_empty():
		return null
	return bits


## Distance to the nearest country road's centre line (INF when none near).
func road_distance(x: float, z: float) -> float:
	var bits := road_bits(x, z)
	if bits == null:
		return INF
	var p := Vector2(x, z)
	var best := INF
	for i in bits.a.size():
		var a := bits.a[i]
		var ab := bits.b[i] - a
		var u := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_squared_to(a + ab * u))
	return sqrt(best)


## Shapes the ground around a road: a flat bed under it, slightly lower than
## the road surface, then a bank that joins the natural terrain.
func _road_ground(h: float, x: float, z: float, bits: RoadBits, for_mesh: bool) -> float:
	var p := Vector2(x, z)
	var best := ROAD_BANK * ROAD_BANK
	var road_h := 0.0
	for i in bits.a.size():
		var a := bits.a[i]
		var ab := bits.b[i] - a
		var u := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := p.distance_squared_to(a + ab * u)
		if d < best:
			best = d
			road_h = lerpf(bits.ha[i], bits.hb[i], u)
	if best >= ROAD_BANK * ROAD_BANK:
		return h
	var dist := sqrt(best)
	if not for_mesh and dist <= ROAD_HALF:
		return road_h
	return lerpf(road_h - ROAD_SINK, h, smoothstep(ROAD_HALF + 2.0, ROAD_BANK, dist))


# ------------------------------------------------------------------ trees

## The tree standing in tree-grid cell (ix, iz), or null. Used both by the
## chunk builder and by the player's collision, so they always agree.
func tree_at(ix: int, iz: int) -> TreeSpot:
	var x := (ix + 0.15 + 0.7 * _rand(ix, iz, 22)) * TREE_CELL
	var z := (iz + 0.15 + 0.7 * _rand(ix, iz, 23)) * TREE_CELL
	var roll := _rand(ix, iz, 21)
	if roll > 0.03 + 0.72 * forest_density(x, z):
		return null
	var v := village_at(x, z)
	if v != null and Vector2(x, z).distance_to(v.pos) < v.radius * 1.05:
		return null
	var town := town_at(x, z)
	if town != null and town_distance(x, z, town) < 14.0:
		return null
	if road_distance(x, z) < 7.5:
		return null
	var y := height(x, z)
	if y < 1.8 or y > TREELINE:
		return null
	# trees thin out toward the treeline
	if roll > 0.75 * (1.0 - smoothstep(TREELINE - 45.0, TREELINE, y)):
		return null
	# no trees on slopes steeper than ~40 degrees
	var sx := height(x + 1.5, z) - y
	var sz := height(x, z + 1.5) - y
	if sx * sx + sz * sz > 1.6:
		return null

	var t := TreeSpot.new()
	t.x = x
	t.y = y - 0.15
	t.z = z
	var pine_chance := 0.08 + 0.88 * smoothstep(25.0, 80.0, y)
	t.kind = PINE if _rand(ix, iz, 24) < pine_chance else BROADLEAF
	t.scale = lerpf(0.8, 1.6, _rand(ix, iz, 25))
	t.tall = lerpf(0.9, 1.3, _rand(ix, iz, 26))
	t.yaw = _rand(ix, iz, 27) * TAU
	t.tint = int(_rand(ix, iz, 28) * 3.0)
	return t


# ----------------------------------------------------------------- stones

## The stone standing in stone-grid cell (ix, iz), or null: a boulder, a
## standing stone, a broken column or an urn. Like trees, the same function
## serves the chunk builder and the player's collision.
##
## Boulders belong to the heights and to rough ground; the three others are
## rare finds in open lowland.
func stone_at(ix: int, iz: int) -> StoneSpot:
	var x := (ix + 0.2 + 0.6 * _rand(ix, iz, 41)) * STONE_CELL
	var z := (iz + 0.2 + 0.6 * _rand(ix, iz, 42)) * STONE_CELL
	var v := village_at(x, z)
	if v != null and Vector2(x, z).distance_to(v.pos) < v.radius * 1.1:
		return null
	var town := town_at(x, z)
	if town != null and town_distance(x, z, town) < 12.0:
		return null
	if road_distance(x, z) < 7.5:
		return null
	var y := height(x, z)
	if y < 1.2:
		return null
	var sx := height(x + 1.5, z) - y
	var sz := height(x, z + 1.5) - y
	var slope := sx * sx + sz * sz

	var roll := _rand(ix, iz, 43)
	var kind := -1
	# boulders: more of them with altitude, and wherever the ground is uneven
	var rocky := 0.05 + 0.45 * smoothstep(60.0, TREELINE, y) + 0.2 * smoothstep(0.3, 1.6, slope)
	if roll < rocky:
		kind = BOULDER
	elif slope < 0.25 and y < 70.0 and forest_density(x, z) < 0.4:
		# what people left behind, on gentle open ground
		var find := _rand(ix, iz, 44)
		if find < 0.02:
			kind = MENHIR
		elif find < 0.03:
			kind = COLUMN
		elif find < 0.036:
			kind = URN
	if kind < 0:
		return null

	var s := StoneSpot.new()
	s.x = x
	s.z = z
	s.kind = kind
	s.variant = int(_rand(ix, iz, 45) * 3.0)
	s.yaw = _rand(ix, iz, 46) * TAU
	var size := _rand(ix, iz, 47)
	match kind:
		BOULDER:
			s.scale = lerpf(0.6, 2.2, size * size)
			s.radius = 0.85 * s.scale
			s.y = y - 0.45 * s.scale      # half buried
		MENHIR:
			s.scale = lerpf(0.9, 1.5, size)
			s.radius = 0.6 * s.scale
			s.y = y - 0.25
		COLUMN:
			s.scale = lerpf(0.9, 1.2, size)
			s.radius = 0.5 * s.scale
			s.y = y - 0.15
		_:
			s.scale = lerpf(0.9, 1.3, size)
			s.radius = 0.38 * s.scale
			s.y = y - 0.05
	return s


# ------------------------------------------------------------------ spawn

## A pleasant place to start: at the edge of the town nearest to the world
## origin, or failing that just outside the nearest village, looking at it. Returns [position: Vector2, look_at: Vector2].
func find_spawn() -> Array:
	# a city within reach: start on an avenue among the towers, facing north
	var best_city: Town = null
	var best_city_d := INF
	for cz in range(-2, 2):
		for cx in range(-2, 2):
			var c := _city(Vector2i(cx, cz))
			if c != null and c.pos.length() < best_city_d:
				best_city = c
				best_city_d = c.pos.length()
	if best_city != null:
		var avenue_x := best_city.pos.x - best_city.half.x + ROAD_WIDTH * 0.5
		avenue_x += (best_city.nx >> 1) * (best_city.block_size.x + ROAD_WIDTH)
		var start := Vector2(avenue_x, best_city.pos.y + best_city.half.y * 0.42)
		return [start, Vector2(avenue_x, best_city.pos.y)]

	var best_town: Town = null
	var best_town_d := INF
	for cz in range(-6, 7):
		for cx in range(-6, 7):
			var t := _small_town(Vector2i(cx, cz))
			if t != null and t.pos.length() < best_town_d:
				best_town = t
				best_town_d = t.pos.length()
	if best_town != null:
		# on the natural ground just south of the town, looking up a street
		var street_x := best_town.pos.x - best_town.half.x + ROAD_WIDTH * 0.5
		street_x += (best_town.nx >> 1) * (best_town.block_size.x + ROAD_WIDTH)
		var start := Vector2(street_x, best_town.pos.y + best_town.half.y + 22.0)
		return [start, Vector2(street_x, best_town.pos.y)]

	var best: Village = null
	var best_d := INF
	for cz in range(-4, 5):
		for cx in range(-4, 5):
			var v := village_at((cx + 0.5) * VILLAGE_CELL, (cz + 0.5) * VILLAGE_CELL)
			if v != null and v.pos.length() < best_d:
				best = v
				best_d = v.pos.length()
	if best != null:
		for i in 8:
			var a := i * TAU / 8.0
			var p := best.pos + Vector2(cos(a), sin(a)) * (best.radius * 1.5 + 25.0)
			if height(p.x, p.y) > 1.5:
				return [p, best.pos]
	# no village nearby: first dry, gentle spot on a spiral
	for i in 4000:
		var r := 20.0 * sqrt(float(i))
		var a := i * 2.39996
		var p := Vector2(cos(a), sin(a)) * r
		var h := height(p.x, p.y)
		if h > 2.0 and h < 60.0:
			return [p, p + Vector2(0.0, -1.0)]
	return [Vector2.ZERO, Vector2(0.0, -1.0)]
