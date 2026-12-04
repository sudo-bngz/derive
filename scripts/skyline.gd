extends Node3D
## The towers of nearby cities, seen from far away.
##
## Chunks stop 640 m from the player, but a city's giant towers should
## show from the countryside: a faint outline by day, columns of lights at
## night. For each city within reach this builds one small mesh holding
## only the towers taller than 150 m, drawn by the same shader as the real
## ones (shaders/lights.gdshader), which lets tall things show through the
## haze. Each tower here is slightly thinner than the real one, so once the
## real one is loaded it simply hides this one.

const WorldGen := preload("res://scripts/world_gen.gd")
const Terrain := preload("res://scripts/terrain.gd")
const Props := preload("res://scripts/props.gd")
const Town := preload("res://scripts/town.gd")
const TownPlan := preload("res://scripts/town_plan.gd")

const REACH := 6500.0            # cities farther than this are not drawn
const MIN_HEIGHT := 150.0        # towers lower than this are left out
const FROM := 20.0               # the rest is behind the horizon, or the real thing
const THINNER := 0.8
const CHECK_EVERY := 1.5         # seconds

var gen: WorldGen
var terrain: Terrain
var _material: ShaderMaterial
var _nodes := {}                 # city key -> MeshInstance3D
var _pending := {}               # city key -> true while its mesh is being made
var _done: Array = []            # [key, city, buf] from the worker threads
var _mutex := Mutex.new()
var _wait := 0.0


func setup(p_gen: WorldGen, p_terrain: Terrain) -> void:
	gen = p_gen
	terrain = p_terrain
	_material = Terrain.make_lights_material()


## Call every frame with the player's absolute position.
func update(player: Vector2) -> void:
	var size := WorldGen.CHUNK_SIZE
	for key in _nodes:
		var node: MeshInstance3D = _nodes[key]
		var at: Vector2 = node.get_meta("at")
		node.position = Vector3(at.x - terrain.origin_chunk.x * size, 0.0, at.y - terrain.origin_chunk.y * size)

	_mutex.lock()
	var ready := _done
	_done = []
	_mutex.unlock()
	for item: Array in ready:
		_install(item[0], item[1], item[2])

	_wait -= get_process_delta_time()
	if _wait > 0.0:
		return
	_wait = CHECK_EVERY
	var wanted := {}
	for town in gen.settlements_near(player, REACH):
		if not town.city:
			continue
		wanted[town.key] = true
		if not _nodes.has(town.key) and not _pending.has(town.key):
			_pending[town.key] = true
			WorkerThreadPool.add_task(_build.bind(town))
	for key in _nodes.keys():
		if not wanted.has(key):
			var node: MeshInstance3D = _nodes[key]
			node.queue_free()
			_nodes.erase(key)


## Runs on a worker thread.
func _build(city: WorldGen.Town) -> void:
	var builder := terrain.town_builder()
	var buf := Props.Buf.new()
	var ground := city.h + WorldGen.CURB
	if city.real != null:
		# a city read from a map: its towers are plain shapes pulled up
		for bld in city.real.towers():
			var count: int = bld.ring.size()
			var middle: Vector2 = bld.center
			var top: float = city.h + bld.height
			var thin := PackedVector2Array()
			for p: Vector2 in bld.ring:
				thin.push_back(p + (middle - p).normalized() * THINNER)
			for i in count:
				Town.lit_wall(buf, thin[i], thin[(i + 1) % count], city.h + FROM, top, bld.wall, bld.seed, Town.is_glass(bld.seed, true))
			for t in range(0, bld.tris.size(), 3):
				Town.lit_tri(buf, Town._v3(thin[bld.tris[t]], top), Town._v3(thin[bld.tris[t + 1]], top), Town._v3(thin[bld.tris[t + 2]], top),
						Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector3.UP, bld.wall.darkened(0.3), Vector2.ZERO)
	for block in city.blocks:
		if block.core < 0.2 or block.park or block.industrial:
			continue
		for bld in gen.buildings_of(city, block):
			if not bld.tower or bld.height < MIN_HEIGHT:
				continue
			var part := Props.Buf.new()
			var pts := builder.local_shape(bld)
			var y0 := FROM
			var lowest := PackedVector2Array()
			for k in bld.tiers:
				var tier := TownPlan.inset(Town.tier_shape(bld, pts, k), THINNER)
				if tier.size() < 3:
					break
				if k == 0:
					lowest = tier
				var y1 := bld.height * Town.tier_top(bld.tiers, k)
				if y1 > y0:
					for i in tier.size():
						Town.lit_wall(part, tier[i], tier[(i + 1) % tier.size()], y0, y1, bld.wall_color, bld.seed, Town.is_glass(bld.seed, true))
					# a lid: no windows on it (its UV never leaves one corner of a pane)
					for i in range(1, tier.size() - 1):
						Town.lit_tri(part, Town._v3(tier[0], y1), Town._v3(tier[i], y1), Town._v3(tier[i + 1], y1),
								Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector3.UP, bld.wall_color.darkened(0.3), Vector2.ZERO)
					y0 = y1
			if bld.sign == WorldGen.SIGN_BANNER and lowest.size() >= 3:
				builder.banners(part, bld, lowest)
			builder.put(buf, part, builder.frame(bld.origin, bld.along, bld.out, ground, Vector2.ZERO))
	_mutex.lock()
	_done.append([city.key, city, buf])
	_mutex.unlock()


func _install(key: Vector3i, city: WorldGen.Town, buf: Props.Buf) -> void:
	_pending.erase(key)
	var node := MeshInstance3D.new()
	node.set_meta("at", city.pos)
	if not buf.lit_v.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = buf.lit_v
		arrays[Mesh.ARRAY_NORMAL] = buf.lit_n
		arrays[Mesh.ARRAY_COLOR] = buf.lit_c
		arrays[Mesh.ARRAY_TEX_UV] = buf.lit_uv
		arrays[Mesh.ARRAY_TEX_UV2] = buf.lit_uv2
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _material)
		node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var size := WorldGen.CHUNK_SIZE
	node.position = Vector3(city.pos.x - terrain.origin_chunk.x * size, 0.0, city.pos.y - terrain.origin_chunk.y * size)
	add_child(node)
	_nodes[key] = node
