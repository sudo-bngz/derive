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
	return smoothstep(0.10, 0.48, _n_mount.get_noise_2d(x, z))


## Terrain height before villages flatten it.
func base_height(x: float, z: float) -> float:
	var h := 7.0 + _n_cont.get_noise_2d(x, z) * 30.0
	h += _n_hills.get_noise_2d(x, z) * 13.0
	h += _n_detail.get_noise_2d(x, z) * 1.2
	var m := mountain_mask(x, z)
	if m > 0.0:
		var ridge := 1.0 - absf(_n_ridge.get_noise_2d(x, z))
		h += m * 30.0 + m * m * ridge * ridge * 190.0
	return h


## Final terrain height in metres.
func height(x: float, z: float) -> float:
	var h := base_height(x, z)
	var v := village_at(x, z)
	if v != null:
		h = _flatten(h, x, z, v)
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

## A pleasant place to start: just outside the village nearest to the world
## origin, looking at it. Returns [position: Vector2, look_at: Vector2].
func find_spawn() -> Array:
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
