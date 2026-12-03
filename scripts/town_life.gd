extends Node3D
## What moves in a town: cars driving and people walking.
##
## Nothing is simulated. Every car and walker loops around one block, and
## its position is a pure function of the clock, so there is no state to
## keep and the cost is a handful of transforms per frame.
##
## Cars follow the lane next to their block's kerb (town_plan.gd's
## `around`), with the block on their right. With right-hand traffic that is always the correct lane, every
## turn is a right turn around the block's corner, and the paths of cars
## from different blocks never cross.
##
## Drawing uses MultiMesh: one draw call for all cars (tinted per car), one
## per kind of walker.

const WorldGen := preload("res://scripts/world_gen.gd")
const Terrain := preload("res://scripts/terrain.gd")
const Props := preload("res://scripts/props.gd")
const Town := preload("res://scripts/town.gd")
const TownPlan := preload("res://scripts/town_plan.gd")

const MAX_CARS := 64
const MAX_WALKERS := 40            # per kind of walker
const CAR_RANGE := 190.0           # metres around the player with moving cars
const WALKER_RANGE := 90.0         # and with walkers
const CAR_SPEED := 7.0             # m/s, about 25 km/h
const WALK_SPEED := 1.25
const LANE := 3.5                  # lane centre, measured from the kerb
const ACTIVE_DISTANCE := 320.0     # nothing moves when the town is farther

const CAR_TINTS := [
	Color(0.85, 0.85, 0.87), Color(0.20, 0.21, 0.24), Color(0.60, 0.62, 0.65),
	Color(0.70, 0.14, 0.14), Color(0.16, 0.30, 0.58), Color(0.95, 0.80, 0.25),
	Color(0.22, 0.45, 0.34),
]
# shirt, trousers, skin, hair
const WALKER_LOOKS := [
	[Color(0.70, 0.20, 0.20), Color(0.18, 0.20, 0.28), Color(0.86, 0.68, 0.55), Color(0.15, 0.10, 0.08)],
	[Color(0.20, 0.38, 0.62), Color(0.30, 0.28, 0.25), Color(0.55, 0.38, 0.28), Color(0.05, 0.05, 0.05)],
	[Color(0.90, 0.86, 0.74), Color(0.20, 0.30, 0.22), Color(0.93, 0.78, 0.66), Color(0.55, 0.35, 0.15)],
	[Color(0.25, 0.25, 0.27), Color(0.10, 0.10, 0.12), Color(0.72, 0.52, 0.40), Color(0.60, 0.60, 0.60)],
]

var gen: WorldGen
var terrain: Terrain
var _cars: MultiMesh
var _walkers: Array[MultiMesh] = []
var _car_i := 0
var _walker_i: Array = [0, 0, 0, 0]


func setup(p_gen: WorldGen, p_terrain: Terrain) -> void:
	gen = p_gen
	terrain = p_terrain

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# a white car body: the instance colour paints it
	_cars = _make_multimesh(Town.make_car(Color(1.0, 1.0, 1.0)), mat, MAX_CARS, true)
	for i in WALKER_LOOKS.size():
		var look: Array = WALKER_LOOKS[i]
		var person := Town.make_person(look[0], look[1], look[2], look[3])
		_walkers.append(_make_multimesh(person, mat, MAX_WALKERS, false))


func _make_multimesh(buf: Props.Buf, mat: Material, count: int, tinted: bool) -> MultiMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = buf.v
	arrays[Mesh.ARRAY_NORMAL] = buf.n
	arrays[Mesh.ARRAY_COLOR] = buf.c
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = tinted
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0

	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# instances move every frame: use a fixed, generous culling box instead
	node.custom_aabb = AABB(Vector3(-1500.0, -5.0, -1500.0), Vector3(3000.0, 20.0, 3000.0))
	add_child(node)
	return mm


## Call every frame with the player's absolute world position.
func update(player: Vector2) -> void:
	var town := gen.town_at(player.x, player.y)
	if town == null or gen.town_distance(player.x, player.y, town) > ACTIVE_DISTANCE:
		_show(0, [0, 0, 0, 0])
		return

	# this node sits at the town centre, at road level: the plan's own frame
	var size := WorldGen.CHUNK_SIZE
	position = Vector3(
			town.pos.x - terrain.origin_chunk.x * size,
			town.h,
			town.pos.y - terrain.origin_chunk.y * size)

	var now := Time.get_ticks_msec() / 1000.0
	_car_i = 0
	_walker_i = [0, 0, 0, 0]
	# only the blocks around the player are alive
	var here := player - town.pos
	for block in gen.blocks_near(town, here, CAR_RANGE):
		_animate_block(block, now, here.distance_to(block.center) < WALKER_RANGE + block.radius)
	_show(_car_i, _walker_i)


func _animate_block(block: WorldGen.Block, now: float, with_walkers: bool) -> void:
	# cars go around the block, in the lane next to its kerb
	if block.cars > 0:
		var lap := TownPlan.around_length(block.poly, LANE)
		for k in block.cars:
			if _car_i >= MAX_CARS:
				break
			var s := fposmod((block.phase + float(k) / block.cars) * lap + now * CAR_SPEED, lap)
			var at := TownPlan.around(block.poly, LANE, s)
			var pos: Vector2 = at[0]
			var dir: Vector2 = at[1]
			_cars.set_instance_transform(_car_i, Transform3D(
					Basis(Vector3.UP, atan2(dir.x, dir.y)),
					Vector3(pos.x, 0.0, pos.y)))
			var tint: Color = CAR_TINTS[posmod(block.index * 7 + k * 5, CAR_TINTS.size())]
			_cars.set_instance_color(_car_i, tint)
			_car_i += 1
	if not with_walkers or block.walk.size() < 3:
		return

	# walkers keep to the middle of the sidewalk
	var walk_lap := TownPlan.perimeter(block.walk)
	for k in block.walkers:
		var kind := posmod(block.index + k, _walkers.size())
		var slot: int = _walker_i[kind]
		if slot >= MAX_WALKERS:
			continue
		var speed := WALK_SPEED * (0.85 + 0.1 * k)
		var s := fposmod((block.phase * 3.0 + k * 0.37) * walk_lap + now * speed, walk_lap)
		var backward := k % 2 == 1
		if backward:
			s = walk_lap - s
		var at := TownPlan.around(block.walk, 0.0, s)
		var pos: Vector2 = at[0]
		var dir: Vector2 = at[1]
		if backward:
			dir = -dir
		var bob := absf(sin(now * 6.5 + k * 1.7 + block.phase * 9.0)) * 0.05
		_walkers[kind].set_instance_transform(slot, Transform3D(
				Basis(Vector3.UP, atan2(dir.x, dir.y)),
				Vector3(pos.x, WorldGen.CURB + bob, pos.y)))
		_walker_i[kind] = slot + 1


func _show(cars: int, walkers: Array) -> void:
	_cars.visible_instance_count = cars
	for i in _walkers.size():
		var count: int = walkers[i]
		_walkers[i].visible_instance_count = count
