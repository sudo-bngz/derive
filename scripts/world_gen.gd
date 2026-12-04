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

const TownPlan := preload("res://scripts/town_plan.gd")
const RealCity := preload("res://scripts/real_city.gd")

const VILLAGE_CELL := 640.0     # one village candidate per cell (10 x 10 chunks)
const VILLAGE_CHANCE := 0.6

## Towns share the village cell grid; a cell holds a town, a village or nothing.
const TOWN_CHANCE := 0.32
const ROAD_WIDTH := 10.0        # kerb to kerb: 2 parking lanes + 2 traffic lanes
const SIDEWALK := 3.0
const CURB := 0.15
const TOWN_SINK := 0.35         # the terrain is lowered this much under a town
const TOWN_FLAT := 16.0         # flat margin around a town, then...
const TOWN_BLEND := 66.0        # ...distance over which the land returns to natural

## Cities: one candidate per city cell (7 x 7 village cells).
const CITY_CELL := 4480.0
const CITY_CHANCE := 0.4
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
	Color(0.50, 0.47, 0.42), Color(0.40, 0.40, 0.42), Color(0.56, 0.52, 0.46),
	Color(0.45, 0.38, 0.31), Color(0.34, 0.36, 0.40), Color(0.42, 0.29, 0.25),
]
## What a Building is.
const KIND_PLAIN := 0           # a house, a block of flats or a tower
const KIND_FACTORY := 1
const KIND_WAREHOUSE := 2
const KIND_TANK := 3
const KIND_SILOS := 4
const KIND_CONTAINERS := 5

## What an industrial block holds.
const PLANT_FACTORY := 0
const PLANT_WAREHOUSES := 1
const PLANT_TANKS := 2
const PLANT_YARD := 3

const PLANT_COLORS := [
	Color(0.55, 0.58, 0.60), Color(0.40, 0.48, 0.56), Color(0.62, 0.42, 0.34),
	Color(0.44, 0.52, 0.44), Color(0.66, 0.64, 0.58), Color(0.36, 0.38, 0.42),
]
const TOWER_COLORS := [
	Color(0.20, 0.24, 0.29), Color(0.13, 0.15, 0.19), Color(0.30, 0.28, 0.25),
	Color(0.25, 0.19, 0.16), Color(0.34, 0.36, 0.39), Color(0.11, 0.19, 0.21),
	Color(0.27, 0.21, 0.25), Color(0.16, 0.20, 0.28),
]
## The colours of neon signs and of the lines of light on towers.
const NEON_COLORS := [
	Color(1.00, 0.16, 0.56), Color(0.10, 0.88, 1.00), Color(1.00, 0.58, 0.10),
	Color(1.00, 0.14, 0.12), Color(0.36, 1.00, 0.46), Color(0.62, 0.34, 1.00),
	Color(1.00, 0.90, 0.30), Color(0.20, 0.45, 1.00),
]
## What a building carries on its front.
const SIGN_NONE := 0
const SIGN_BLADE := 1           # a vertical sign standing out from the wall
const SIGN_ROOF := 2            # a billboard on the roof
const SIGN_BANNER := 3          # a tower's column of giant characters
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
	var footprint := PackedVector2Array()   # its shape on the ground, from the town centre
	var origin: Vector2       # the middle of its street front
	var along: Vector2        # unit vector along the street front
	var out: Vector2          # unit vector from the front toward the street
	var width: float          # length of the street front
	var depth: float          # how far back it goes
	var center: Vector2       # for quick distance tests
	var radius: float
	var height: float
	var floors: int = 1
	var kind: int = 0         # KIND_PLAIN, or a piece of an industrial plant
	var door: bool = true     # can be entered from the street
	var chimneys: int = 0     # factories
	var wall_color: Color
	var mansard: bool = false # zinc roof storey on top, otherwise a flat roof
	var shop: bool = false
	var shop_color: Color
	var plate: bool = false   # carries a street name plate
	var tower: bool = false   # tall: drawn as a high-rise
	var tiers: int = 1        # a tower steps back this many times
	var spire: bool = false
	var mega: bool = false    # a tower that takes its whole block and reaches the clouds
	var neon: Color           # the colour of its signs and lines of light
	var sign: int = 0         # SIGN_*
	var seed: float = 0.0     # 0 to 1: tells it from its neighbours


class Block:
	var index: int            # position in the town's list of blocks
	var poly := PackedVector2Array()    # the kerb line, from the town centre
	var edge_width := PackedFloat32Array()   # width of the street along each edge (0: a place)
	var walk := PackedVector2Array()    # the middle of the sidewalk
	var lot := PackedVector2Array()     # the ground left for buildings
	var center: Vector2
	var radius: float
	var core: float = 0.0     # 0 = low-rise, 1 = the heart of a tower district
	var park: bool = false
	var great_park: bool = false
	var fountain: bool = false
	var industrial: bool = false
	var plant: int = 0        # PLANT_*: what an industrial block holds
	var trees: bool = false   # street trees
	var cars: int = 0         # cars driving around this block
	var walkers: int = 0      # people walking around this block
	var phase: float = 0.0
	var buildings: Array[Building] = []
	var built: bool = false


class Town:
	var pos: Vector2          # centre
	var h: float              # road level
	var city: bool = false
	var blend: float          # distance over which the land returns to natural
	var key: Vector3i         # (0 town / 1 city, cell x, cell z)
	var seed_x: int
	var seed_z: int
	var outline := PackedVector2Array()     # the town's edge, from its centre
	var outline_n := PackedVector2Array()   # outward normal of each outline edge
	var outline_c := PackedFloat32Array()   # and its distance from the centre
	var radius: float                       # of the circle around the outline
	var blocks: Array[Block] = []
	var streets: Array = []   # each: [from, to, width]
	var places: Array = []    # each: [centre, size]
	var gates: Array = []     # each: [point on the outline, direction out]
	var grid := {}            # Vector2i cell -> indices of the blocks there
	var roads: Array[Road] = []
	var roads_ready: bool = false
	var real: RealCity = null # set for a city read from a map: see real_city.gd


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
	var factory: bool = false # a factory hall or a warehouse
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
var _real_town: Town = null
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
# (640 m). Cities live one per city cell (4480 m, 7 x 7 village cells) and
# push small towns and villages out of their surroundings.
#
# The street plan of a town (its outline, avenues, streets, blocks and
# buildings) is made by town_plan.gd, in coordinates relative to the town
# centre. Streets are straight; blocks and buildings are convex polygons.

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


## Puts a real city (assets/cities/<name>.city, made from OpenStreetMap
## by tools/osm) at the centre of the world. Call before anything else
## asks about the world. False if there is no such file.
func set_real_city(name: String) -> bool:
	var city: RealCity = RealCity.open("res://assets/cities/%s.city" % name, seed_value)
	if city == null:
		return false
	var t := Town.new()
	t.real = city
	t.city = true
	t.key = Vector3i(2, 0, 0)
	t.seed_x = 5001
	t.seed_z = 6001
	t.pos = Vector2.ZERO
	t.blend = CITY_BLEND
	t.outline = city.hull
	var total := 0.0
	for i in city.hull.size():
		var a := city.hull[i]
		var b := city.hull[(i + 1) % city.hull.size()]
		var n := TownPlan.normal(a, b)
		t.outline_n.push_back(n)
		t.outline_c.push_back(n.dot(a))
		t.radius = maxf(t.radius, a.length())
		if a.distance_to(b) > 120.0:
			t.gates.append([(a + b) * 0.5, n])
		total += lowland_height(a.x, a.y)
	if t.gates.is_empty():
		t.gates.append([city.hull[0], city.hull[0].normalized()])
	t.h = maxf(total / maxi(city.hull.size(), 1), 4.0)
	_real_town = t
	return true


## The real city, as a town, or null.
func real_town() -> Town:
	return _real_town


func _city(cell: Vector2i) -> Town:
	if _real_town != null:
		# the real city takes every cell it reaches into, with the room a
		# city needs around it; no invented city grows there
		var lo := Vector2(cell) * CITY_CELL
		var nearest := _real_town.pos.clamp(lo, lo + Vector2(CITY_CELL, CITY_CELL))
		if nearest.distance_to(_real_town.pos) < _real_town.radius + CITY_CLEARING + TOWN_FLAT + VILLAGE_CELL:
			return _real_town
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


## Distance to the town's outline: negative inside, positive outside.
## (Outside, near a corner of the outline, it is a little under the true
## distance; every use of it is consistent with that.)
func town_distance(x: float, z: float, t: Town) -> float:
	var p := Vector2(x, z) - t.pos
	var far := p.length() - t.radius
	if far > TOWN_FLAT + CITY_CLEARING:
		return far
	var d := -INF
	for i in t.outline_n.size():
		d = maxf(d, t.outline_n[i].dot(p) - t.outline_c[i])
	return d


## The block (sidewalks included) at a position given from the town centre,
## or null on a street.
func block_at_local(t: Town, p: Vector2) -> Block:
	var key := Vector2i(floori(p.x / TownPlan.GRID), floori(p.y / TownPlan.GRID))
	if not t.grid.has(key):
		return null
	var list: PackedInt32Array = t.grid[key]
	for index in list:
		var block := t.blocks[index]
		if p.distance_squared_to(block.center) <= block.radius * block.radius and TownPlan.distance(block.poly, p) <= 0.0:
			return block
	return null


## The block containing this world position, or null when it is on a street
## or outside the town.
func block_at(x: float, z: float, t: Town) -> Block:
	return block_at_local(t, Vector2(x, z) - t.pos)


## Blocks with some part within `reach` of a position given from the centre.
func blocks_near(t: Town, p: Vector2, reach: float) -> Array[Block]:
	var out: Array[Block] = []
	var seen := {}
	var g := TownPlan.GRID
	for gz in range(floori((p.y - reach) / g), floori((p.y + reach) / g) + 1):
		for gx in range(floori((p.x - reach) / g), floori((p.x + reach) / g) + 1):
			var key := Vector2i(gx, gz)
			if not t.grid.has(key):
				continue
			var list: PackedInt32Array = t.grid[key]
			for index in list:
				if not seen.has(index):
					seen[index] = true
					out.append(t.blocks[index])
	return out


## The buildings of a block. They are made the first time they are asked
## for: a city has hundreds of blocks and most are never visited.
func buildings_of(t: Town, block: Block) -> Array[Building]:
	_village_mutex.lock()
	var ready := block.built
	_village_mutex.unlock()
	if not ready:
		var fresh := Block.new()
		fresh.index = block.index
		fresh.lot = block.lot
		fresh.park = block.park
		fresh.industrial = block.industrial
		fresh.core = block.core
		fresh.plant = block.plant
		TownPlan.fill(t, fresh, self)
		_village_mutex.lock()
		if not block.built:
			block.buildings = fresh.buildings
			block.built = true
		_village_mutex.unlock()
	return block.buildings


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
	# Centre in the middle 20 % of the cell: the widest town (120 m from its
	# centre) plus its 82 m of flattened surroundings fits in the 256 m margin.
	var px := (cx + 0.40 + 0.20 * _rand(cx, cz, 41)) * VILLAGE_CELL
	var pz := (cz + 0.40 + 0.20 * _rand(cx, cz, 42)) * VILLAGE_CELL
	if mountain_mask(px, pz) > 0.2:
		return null

	var t := Town.new()
	t.key = Vector3i(0, cx, cz)
	t.seed_x = cx * 8 + 3
	t.seed_z = cz * 8 + 5
	t.pos = Vector2(px, pz)
	t.blend = TOWN_BLEND
	TownPlan.build(t, self)

	# the site must be dry and not too uneven
	var lowest := INF
	var highest := -INF
	var total := base_height(px, pz)
	for corner in t.outline:
		var hh := base_height(px + corner.x * 1.12, pz + corner.y * 1.12)
		lowest = minf(lowest, hh)
		highest = maxf(highest, hh)
		total += hh
	if lowest < 1.5 or highest - lowest > 22.0:
		return null
	t.h = maxf(total / (t.outline.size() + 1), 3.0)
	return t


## A city: one to two kilometres of streets around a great place, with a
## cluster of towers, a large park and an industrial district.
func _make_city(cx: int, cz: int) -> Town:
	if _rand(cx, cz, 70) > CITY_CHANCE:
		return null
	# Centre in the middle 20 % of the cell: the widest city (880 m from its
	# centre) plus the 440 m where mountains fade fits in the 1792 m margin.
	var px := (cx + 0.40 + 0.20 * _rand(cx, cz, 71)) * CITY_CELL
	var pz := (cz + 0.40 + 0.20 * _rand(cx, cz, 72)) * CITY_CELL

	var t := Town.new()
	t.city = true
	t.key = Vector3i(1, cx, cz)
	t.seed_x = cx * 64 + 7001
	t.seed_z = cz * 64 + 9001
	t.pos = Vector2(px, pz)
	t.blend = CITY_BLEND
	TownPlan.build(t, self)

	# Street level: the average of the land without mountains (they fade out
	# around the city, see mountain_mask). Low parts are filled in, so a
	# city next to a lake gets a waterfront.
	var total := lowland_height(px, pz)
	var count := 1
	for corner in t.outline:
		for k in [0.5, 1.0]:
			var f: float = k
			total += lowland_height(px + corner.x * f, pz + corner.y * f)
			count += 1
	t.h = maxf(total / count, 4.0)
	return t


# ---- called by town_plan.gd

func new_block() -> Block:
	return Block.new()


func new_building() -> Building:
	return Building.new()


## Decides what a building on a street looks like: height, walls, shop.
func dress_building(b: Building, t: Town, block: Block, dice, first: bool) -> void:
	b.seed = dice.roll()
	b.neon = NEON_COLORS[int(dice.roll() * NEON_COLORS.size()) % NEON_COLORS.size()]
	if b.mega:
		# from 340 m to about a kilometre: the tallest are lost in the clouds
		var reach: float = dice.roll()
		b.floors = int((340.0 + 700.0 * block.core * reach) / 3.8)
	elif t.city:
		var roll: float = dice.roll()
		var boost: float = block.core * block.core * (12.0 + 110.0 * roll * roll)
		b.floors = 4 + int(dice.roll() * 4.0) + int(boost)
	else:
		b.floors = 2 + int(dice.roll() * 3.0)
	b.tower = b.mega or (b.floors > 9 and b.depth > 9.0)
	b.height = 3.6 + (b.floors - 1) * (3.8 if b.tower else 3.0)
	if t.city:
		var pick: float = dice.roll()
		if b.tower:
			b.sign = SIGN_BANNER if (b.mega or (b.floors >= 16 and pick < 0.6)) else SIGN_NONE
		elif pick < 0.34:
			b.sign = SIGN_BLADE
		elif pick < 0.34 + 0.16 * block.core + 0.05:
			b.sign = SIGN_ROOF
	b.mansard = dice.roll() < (0.8 if t.city else 0.5)
	b.shop = not b.tower and b.width > 5.0 and dice.roll() < 0.5
	b.shop_color = SHOP_COLORS[int(dice.roll() * SHOP_COLORS.size()) % SHOP_COLORS.size()]
	b.plate = first
	if b.tower:
		b.wall_color = TOWER_COLORS[int(dice.roll() * TOWER_COLORS.size()) % TOWER_COLORS.size()]
		b.tiers = 1 if b.floors < 14 else (2 if b.floors < 34 else 3)
		if b.mega:
			b.tiers = 3 + int(dice.roll() * 2.99)
		b.spire = b.floors >= 30 and dice.roll() < 0.4
	else:
		b.wall_color = TOWN_WALLS[int(dice.roll() * TOWN_WALLS.size()) % TOWN_WALLS.size()]


## Decides what a piece of an industrial plant looks like.
func dress_plant(b: Building, kind: int, dice) -> void:
	b.kind = kind
	b.shop = false
	b.mansard = false
	b.plate = false
	b.floors = 1
	b.door = kind == KIND_PLAIN or kind == KIND_FACTORY or kind == KIND_WAREHOUSE
	b.wall_color = PLANT_COLORS[int(dice.roll() * PLANT_COLORS.size()) % PLANT_COLORS.size()]
	match kind:
		KIND_PLAIN:
			b.floors = 2
			b.height = 6.6
			b.wall_color = Color(0.78, 0.77, 0.73)
		KIND_FACTORY:
			b.height = lerpf(12.0, 19.0, dice.roll())
			b.chimneys = 1 + int(dice.roll() * 3.0)
		KIND_WAREHOUSE:
			b.height = lerpf(8.0, 12.0, dice.roll())
		KIND_TANK, KIND_SILOS:
			b.height = lerpf(9.0, 20.0, dice.roll())
			b.wall_color = Color(0.87, 0.87, 0.85)
		KIND_CONTAINERS:
			b.floors = 1 + int(dice.roll() * 4.0)
			b.height = b.floors * 2.6


# -------------------------------------------------------------- entrances

## Where a building's street door is, from the town centre: on its street
## front, in the middle (to one side for a shop). town.gd draws the door at
## the same place, so keep the two in step.
func door_of(b: Building) -> Vector2:
	var offset := 0.0
	if b.kind == KIND_PLAIN and not b.tower:
		offset = b.width * 0.5 - 1.3 if b.shop else -b.width * 0.5 + minf(1.4, b.width * 0.5)
	return b.origin + b.along * offset


## The door the player is standing at, if any: a building of a town or
## city, or a village house.
func entrance_near(x: float, z: float) -> Entrance:
	var p := Vector2(x, z)
	var town := town_at(x, z)
	if town != null:
		var local := p - town.pos
		if town.real != null:
			for b in town.real.buildings_near(local, 40.0):
				var door: Array = town.real.door_of(b)
				if door.is_empty():
					continue
				var at: Vector2 = door[0]
				var facing: Vector2 = door[1]
				if local.distance_to(at + facing * 0.45) < 0.75:
					var e := Entrance.new()
					e.point = town.pos + at
					e.out = facing
					e.levels = b.floors
					e.tower = b.tower
					e.shop = door[2]
					e.seed_x = roundi(b.center.x * 2.0)
					e.seed_z = roundi(b.center.y * 2.0)
					return e
			return null
		var block := block_at_local(town, local)
		if block == null:
			return null
		var buildings := buildings_of(town, block)
		for k in buildings.size():
			var b := buildings[k]
			if not b.door:
				continue
			var point := door_of(b)
			if local.distance_to(point + b.out * 0.45) < 0.75:
				var e := Entrance.new()
				e.point = town.pos + point
				e.out = b.out
				e.levels = b.floors
				e.tower = b.tower
				e.shop = b.shop
				e.factory = b.kind == KIND_FACTORY or b.kind == KIND_WAREHOUSE
				e.seed_x = town.seed_x * 131 + block.index
				e.seed_z = town.seed_z * 17 + k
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
			if t != null and t.pos.distance_to(p) - (t.radius if t.real != null else 0.0) <= radius and not out.has(t):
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


## Where a road toward `target` leaves the town: the gate (the end of an
## avenue) that faces it best. Returns [point, outward direction].
func _town_exit(t: Town, target: Vector2) -> Array:
	var want := (target - t.pos).normalized()
	var best := 0
	var best_dot := -INF
	for k in t.gates.size():
		var gate: Array = t.gates[k]
		var point: Vector2 = gate[0]
		var facing := point.normalized().dot(want)
		if facing > best_dot:
			best_dot = facing
			best = k
	var chosen: Array = t.gates[best]
	var at: Vector2 = chosen[0]
	return [t.pos + at, chosen[1]]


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
	if _real_town != null:
		# on a main street near the centre, looking north
		var at := _real_town.pos + _real_town.real.spawn
		return [at, at + Vector2(0.0, -30.0)]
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
		# on the first avenue, 150 m from the great place, looking at it
		var place: Array = best_city.places[0]
		var gate: Array = best_city.gates[0]
		var centre: Vector2 = place[0]
		var way: Vector2 = gate[1]
		return [best_city.pos + centre + way * 150.0, best_city.pos + centre]

	var best_town: Town = null
	var best_town_d := INF
	for cz in range(-6, 7):
		for cx in range(-6, 7):
			var t := _small_town(Vector2i(cx, cz))
			if t != null and t.pos.length() < best_town_d:
				best_town = t
				best_town_d = t.pos.length()
	if best_town != null:
		# on the natural ground just outside a gate, looking up the street
		var gate: Array = best_town.gates[0]
		var point: Vector2 = gate[0]
		var way: Vector2 = gate[1]
		return [best_town.pos + point + way * 22.0, best_town.pos + point]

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
