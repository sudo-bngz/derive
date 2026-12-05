extends Node3D
## Streams the world around the player.
##
## The world is cut into 64 m chunks. Chunks near the player are detailed,
## distant ones are coarse (4 levels of detail). Worker threads compute the
## geometry; the main thread only uploads finished meshes, within a small
## time budget per frame, so the frame rate stays steady while you move.
##
## Each chunk is ONE mesh: surface 0 is the ground, surface 1 holds every
## tree, house and stone of the chunk, and in a city surface 2 holds the
## faces of towers and the neon signs. Three draw calls per chunk at most.

const WorldGen := preload("res://scripts/world_gen.gd")
const Props := preload("res://scripts/props.gd")
const TownBuilder := preload("res://scripts/town.gd")
const PropsShader := preload("res://shaders/props.gdshader")
const LightsShader := preload("res://shaders/lights.gdshader")
const TEXTURES := {
	"ground": preload("res://assets/textures/ground.png"), "rock": preload("res://assets/textures/rock.png"),
	"asphalt": preload("res://assets/textures/asphalt.png"), "paving": preload("res://assets/textures/paving.png"),
	"concrete": preload("res://assets/textures/concrete.png"), "brick": preload("res://assets/textures/brick.png"),
	"foliage": preload("res://assets/textures/foliage.png"), "glass": preload("res://assets/textures/glass.png"),
}
const Glyphs := preload("res://assets/signs/glyphs.png")
const ADS := [preload("res://assets/ads/ubik.png"), preload("res://assets/ads/orbital.png")]

const LOD_QUADS := [32, 16, 8, 4]       # ground quads per chunk side, per LOD
const LOD_LIMIT := [1.5, 3.5, 6.5]      # distance (in chunks) where each LOD ends
const FAR_TREES_LOD := 2                # this LOD uses simplified trees
const STONES_LOD := 2                   # stones are drawn up to this LOD
const WORKERS := 2
const APPLY_BUDGET_USEC := 2500

## View distance in chunks (10 = 640 m). Lower it if the headset struggles.
var view_radius := 10
## Chunk that currently sits at the scene origin (see shift_origin).
var origin_chunk := Vector2i.ZERO

var gen: WorldGen
var _props: Props
var _town_builder: TownBuilder
var _terrain_mat: ShaderMaterial
var _props_mat: ShaderMaterial
var _lights_mat: ShaderMaterial

var _chunks := {}       # Vector2i -> MeshInstance3D
var _chunk_lod := {}    # Vector2i -> int
var _wanted := {}       # Vector2i -> int
const _NOWHERE := Vector2i(2147483647, 2147483647)
var _center := _NOWHERE

var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _queue: Array = []  # [distance, key, lod], farthest first
var _inflight := {}     # Vector2i -> lod being built
var _done: Array = []
var _quit := false
var _threads: Array[Thread] = []


func setup(p_gen: WorldGen, p_view_radius: int) -> void:
	gen = p_gen
	view_radius = p_view_radius
	_props = Props.new()
	_town_builder = TownBuilder.new(gen, _props)

	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = PropsShader
	_terrain_mat.set_shader_parameter("tall", 0.0)
	set_textures(_terrain_mat)
	_props_mat = make_props_material()
	_lights_mat = make_lights_material()


## The material of everything made of flat vertex colours (props.gdshader).
static func make_props_material() -> ShaderMaterial:
	# thin shapes (tree crowns seen from below) must show from both sides
	var shader := Shader.new()
	shader.code = PropsShader.code.replace("render_mode ", "render_mode cull_disabled, ")
	var mat := ShaderMaterial.new()
	mat.shader = shader
	set_textures(mat)
	return mat


## Gives a material the textures of the world (assets/textures, made with
## alea; see shaders/detail.gdshaderinc).
static func set_textures(mat: ShaderMaterial) -> void:
	for name: String in TEXTURES:
		mat.set_shader_parameter("tex_" + name, TEXTURES[name])


## The material of tower faces and neon signs (lights.gdshader).
static func make_lights_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = LightsShader
	mat.set_shader_parameter("glyphs", Glyphs)
	set_textures(mat)
	for i in ADS.size():
		mat.set_shader_parameter("ad_%d" % i, ADS[i])
	return mat


func _ready() -> void:
	for i in WORKERS:
		var t := Thread.new()
		t.start(_worker)
		_threads.append(t)


func _exit_tree() -> void:
	_mutex.lock()
	_quit = true
	_mutex.unlock()
	for t in _threads:
		_sem.post()
	for t in _threads:
		t.wait_to_finish()
	_threads.clear()


func town_builder() -> TownBuilder:
	return _town_builder


## Changes how far the world is drawn, in chunks; nearer chunks are kept.
func set_view_radius(radius: int) -> void:
	if radius == view_radius:
		return
	view_radius = radius
	# before the first update the terrain does not know where the player is
	if _center != _NOWHERE:
		_retarget()


## Number of chunks currently displayed (for debugging / tuning).
func chunk_count() -> int:
	return _chunks.size()


## Call every frame with the player's head position in scene coordinates.
func update(head: Vector3) -> void:
	var size := WorldGen.CHUNK_SIZE
	var c := Vector2i(floori(head.x / size), floori(head.z / size)) + origin_chunk
	if c != _center:
		_center = c
		_retarget()
	_apply_finished()


## Moves the scene origin by `delta` chunks. The caller moves the player by
## the same amount, so nothing changes visually; it only keeps coordinates
## small, which keeps rendering precise however far you travel.
func shift_origin(delta: Vector2i) -> void:
	origin_chunk += delta
	for key: Vector2i in _chunks:
		var node: MeshInstance3D = _chunks[key]
		node.position = _chunk_position(key)


func _chunk_position(key: Vector2i) -> Vector3:
	var size := WorldGen.CHUNK_SIZE
	return Vector3((key.x - origin_chunk.x) * size, 0.0, (key.y - origin_chunk.y) * size)


func _lod_for(distance: float) -> int:
	for i in LOD_LIMIT.size():
		var limit: float = LOD_LIMIT[i]
		if distance <= limit:
			return i
	return LOD_LIMIT.size()


func _retarget() -> void:
	_wanted.clear()
	var jobs: Array = []
	var r := view_radius
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d := sqrt(float(dx * dx + dz * dz))
			if d > r + 0.5:
				continue
			var lod := _lod_for(d)
			var key := _center + Vector2i(dx, dz)
			_wanted[key] = lod
			var current: int = _chunk_lod.get(key, -1)
			if current != lod:
				jobs.append([d, key, lod])

	for key: Vector2i in _chunks.keys():
		if not _wanted.has(key):
			var node: MeshInstance3D = _chunks[key]
			node.queue_free()
			_chunks.erase(key)
			_chunk_lod.erase(key)

	# farthest first, so workers pop the nearest job from the back
	jobs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	_mutex.lock()
	_queue.clear()
	for job: Array in jobs:
		var building: int = _inflight.get(job[1], -1)
		if building != job[2]:
			_queue.append(job)
	_mutex.unlock()
	for i in WORKERS:
		_sem.post()


func _worker() -> void:
	while true:
		_sem.wait()
		while true:
			_mutex.lock()
			if _quit:
				_mutex.unlock()
				return
			if _queue.is_empty():
				_mutex.unlock()
				break
			var job: Array = _queue.pop_back()
			var key: Vector2i = job[1]
			var lod: int = job[2]
			_inflight[key] = lod
			_mutex.unlock()

			var result := build_chunk(key, lod)

			_mutex.lock()
			_done.append(result)
			_mutex.unlock()


func _apply_finished() -> void:
	var t0 := Time.get_ticks_usec()
	while true:
		var result: Dictionary = {}
		_mutex.lock()
		if not _done.is_empty():
			result = _done.pop_front()
			var key: Vector2i = result["key"]
			var lod: int = result["lod"]
			var building: int = _inflight.get(key, -1)
			if building == lod:
				_inflight.erase(key)
		_mutex.unlock()
		if result.is_empty():
			return
		_install(result)
		if Time.get_ticks_usec() - t0 > APPLY_BUDGET_USEC:
			return


func _install(result: Dictionary) -> void:
	var key: Vector2i = result["key"]
	var lod: int = result["lod"]
	var wanted: int = _wanted.get(key, -1)
	if wanted != lod:
		return  # the player moved on while this was being built

	var mesh := ArrayMesh.new()
	var ground := []
	ground.resize(Mesh.ARRAY_MAX)
	ground[Mesh.ARRAY_VERTEX] = result["verts"]
	ground[Mesh.ARRAY_NORMAL] = result["normals"]
	ground[Mesh.ARRAY_COLOR] = result["colors"]
	ground[Mesh.ARRAY_INDEX] = result["indices"]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ground)
	mesh.surface_set_material(0, _terrain_mat)

	var prop_verts: PackedVector3Array = result["prop_verts"]
	if prop_verts.size() > 0:
		var props := []
		props.resize(Mesh.ARRAY_MAX)
		props[Mesh.ARRAY_VERTEX] = prop_verts
		props[Mesh.ARRAY_NORMAL] = result["prop_normals"]
		props[Mesh.ARRAY_COLOR] = result["prop_colors"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, props)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _props_mat)

	var lit_verts: PackedVector3Array = result["lit_verts"]
	if lit_verts.size() > 0:
		var lit := []
		lit.resize(Mesh.ARRAY_MAX)
		lit[Mesh.ARRAY_VERTEX] = lit_verts
		lit[Mesh.ARRAY_NORMAL] = result["lit_normals"]
		lit[Mesh.ARRAY_COLOR] = result["lit_colors"]
		lit[Mesh.ARRAY_TEX_UV] = result["lit_uv"]
		lit[Mesh.ARRAY_TEX_UV2] = result["lit_uv2"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lit)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _lights_mat)

	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = _chunk_position(key)
	add_child(node)

	if _chunks.has(key):
		var old: MeshInstance3D = _chunks[key]
		old.queue_free()
	_chunks[key] = node
	_chunk_lod[key] = lod


# ------------------------------------------------------------ chunk build
# Runs on worker threads: only touches `gen`, `_props` and `_town_builder`
# (all read-only here) and local data.

func build_chunk(key: Vector2i, lod: int) -> Dictionary:
	var size := WorldGen.CHUNK_SIZE
	var n: int = LOD_QUADS[lod]
	var step := size / n
	var ox := key.x * size       # absolute position of the chunk corner
	var oz := key.y * size

	# heights on a grid one cell larger than the chunk, for seamless normals
	var w := n + 3
	var hs := PackedFloat32Array()
	hs.resize(w * w)
	for j in w:
		var az := oz + (j - 1) * step
		for i in w:
			hs[j * w + i] = gen.mesh_height(ox + (i - 1) * step, az)

	var vw := n + 1
	var grid_count := vw * vw
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(grid_count + 4 * vw)
	normals.resize(grid_count + 4 * vw)
	colors.resize(grid_count + 4 * vw)

	for j in vw:
		for i in vw:
			var c := (j + 1) * w + (i + 1)
			var h := hs[c]
			var nrm := Vector3(hs[c - 1] - hs[c + 1], 2.0 * step, hs[c - w] - hs[c + w]).normalized()
			var idx := j * vw + i
			verts[idx] = Vector3(i * step, h, j * step)
			normals[idx] = nrm
			colors[idx] = gen.ground_color(ox + i * step, oz + j * step, h, nrm.y)

	var indices := PackedInt32Array()
	for j in n:
		for i in n:
			var a := j * vw + i
			var b := a + 1
			var c := a + vw
			var d := c + 1
			indices.push_back(a)
			indices.push_back(b)
			indices.push_back(c)
			indices.push_back(b)
			indices.push_back(d)
			indices.push_back(c)

	# Skirts: a short wall hanging from each border. It hides the hairline
	# gaps that appear where chunks of different detail levels meet.
	var drop := Vector3(0.0, step * 1.5 + 2.0, 0.0)
	var hints := [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)]
	for e in 4:
		var hint: Vector3 = hints[e]
		for k in vw:
			var top := k
			if e == 1:
				top = n * vw + k
			elif e == 2:
				top = k * vw
			elif e == 3:
				top = k * vw + n
			var bottom := grid_count + e * vw + k
			verts[bottom] = verts[top] - drop
			normals[bottom] = normals[top]
			colors[bottom] = colors[top]
		for k in n:
			var stride := 1 if e < 2 else vw
			var first := 0
			if e == 1:
				first = n * vw
			elif e == 3:
				first = n
			var t0 := first + k * stride
			var t1 := t0 + stride
			var b0 := grid_count + e * vw + k
			var b1 := b0 + 1
			_tri(indices, verts, t0, t1, b0, hint)
			_tri(indices, verts, t1, b1, b0, hint)

	var pb := Props.Buf.new()
	if lod <= FAR_TREES_LOD:
		var far := lod == FAR_TREES_LOD
		var tx0 := key.x * WorldGen.TREE_CELLS
		var tz0 := key.y * WorldGen.TREE_CELLS
		for tz in WorldGen.TREE_CELLS:
			for tx in WorldGen.TREE_CELLS:
				var spot := gen.tree_at(tx0 + tx, tz0 + tz)
				if spot != null:
					_props.add_tree(pb, spot, Vector3(spot.x - ox, spot.y, spot.z - oz), far)

	if lod <= STONES_LOD:
		var sx0 := key.x * WorldGen.STONE_CELLS
		var sz0 := key.y * WorldGen.STONE_CELLS
		for sz in WorldGen.STONE_CELLS:
			for sx in WorldGen.STONE_CELLS:
				var stone := gen.stone_at(sx0 + sx, sz0 + sz)
				if stone != null:
					_props.add_stone(pb, stone, Vector3(stone.x - ox, stone.y, stone.z - oz))

	# a chunk always lies inside a single village cell
	var village := gen.village_at(ox + size * 0.5, oz + size * 0.5)
	if village != null:
		for house in village.houses:
			var lx := house.pos.x - ox
			var lz := house.pos.y - oz
			if lx >= 0.0 and lx < size and lz >= 0.0 and lz < size:
				_props.add_house(pb, house, Vector3(lx, house.y, lz))

	# ...and inside a single town cell (same grid)
	var town := gen.town_at(ox + size * 0.5, oz + size * 0.5)
	if town != null:
		_town_builder.add_chunk(pb, town, Vector2(ox, oz), size, lod)

	# country roads (indexed by the same cells as villages)
	var road_bits := gen.road_bits(ox + size * 0.5, oz + size * 0.5)
	if road_bits != null:
		_town_builder.add_roads(pb, road_bits, Vector2(ox, oz), size, lod)

	return {
		"key": key,
		"lod": lod,
		"verts": verts,
		"normals": normals,
		"colors": colors,
		"indices": indices,
		"prop_verts": pb.v,
		"prop_normals": pb.n,
		"prop_colors": pb.c,
		"lit_verts": pb.lit_v,
		"lit_normals": pb.lit_n,
		"lit_colors": pb.lit_c,
		"lit_uv": pb.lit_uv,
		"lit_uv2": pb.lit_uv2,
	}


## Appends an indexed triangle whose front face looks toward `hint`.
func _tri(indices: PackedInt32Array, verts: PackedVector3Array, a: int, b: int, c: int, hint: Vector3) -> void:
	var nn := (verts[c] - verts[a]).cross(verts[b] - verts[a])
	indices.push_back(a)
	if nn.dot(hint) < 0.0:
		indices.push_back(c)
		indices.push_back(b)
	else:
		indices.push_back(b)
		indices.push_back(c)
