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
## Above the avenues of a city, flying cars follow lanes at several
## heights, both ways; and steam rises from some of the manholes.
##
## Drawing uses MultiMesh: one draw call for all cars (tinted per car), one
## per kind of walker, one for the flying cars, one for the steam.

const WorldGen := preload("res://scripts/world_gen.gd")
const Terrain := preload("res://scripts/terrain.gd")
const Props := preload("res://scripts/props.gd")
const Town := preload("res://scripts/town.gd")
const TownPlan := preload("res://scripts/town_plan.gd")
const RealCity := preload("res://scripts/real_city.gd")
const RealTown := preload("res://scripts/real_town.gd")
const SteamShader := preload("res://shaders/steam.gdshader")

const MAX_CARS := 64
const MAX_WALKERS := 40            # per kind of walker
const CAR_RANGE := 190.0           # metres around the player with moving cars
const WALKER_RANGE := 90.0         # and with walkers
const CAR_SPEED := 7.0             # m/s, about 25 km/h
const WALK_SPEED := 1.25
const LANE := 3.5                  # lane centre, measured from the kerb
const ACTIVE_DISTANCE := 320.0     # nothing moves when the town is farther

const MAX_FINE_CARS := 10
const FINE_CAR_RANGE := 70.0       # beyond, a car is drawn as boxes

const MAX_FLYERS := 360
const FLY_LEVELS := [36.0, 72.0, 126.0, 205.0]   # metres above the avenue
const FLY_SPACING := 90.0          # between two cars of a lane
const FLY_SPEED := 23.0            # m/s, faster in the higher lanes
const FLY_RANGE := 420.0
const FLY_SIDE := 4.6              # each direction keeps to its side

const MAX_PUFFS := 150
const PUFFS := 5                   # per manhole
const STEAM_RANGE := 75.0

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
var _cars: MultiMesh             # the cars near the player, in full detail
var _cars_far: MultiMesh         # the others: the same cars as plain boxes
var _here := Vector2.ZERO
var _walkers: Array[MultiMesh] = []
var _car_i := 0
var _fine_i := 0
var _walker_i: Array = [0, 0, 0, 0]
var _flyers: MultiMesh
var _steam: MultiMesh


func setup(p_gen: WorldGen, p_terrain: Terrain) -> void:
	gen = p_gen
	terrain = p_terrain

	var mat := Terrain.make_props_material()
	mat.set_shader_parameter("detail", 0.0)      # cars and people: no texture

	# a white car body: the instance colour paints it
	_cars = _make_multimesh(Town.make_fine_car(Color(1.0, 1.0, 1.0), 0), mat, MAX_FINE_CARS, true)
	_cars_far = _make_multimesh(Town.make_car(Color(1.0, 1.0, 1.0)), mat, MAX_CARS, true)
	for i in WALKER_LOOKS.size():
		var look: Array = WALKER_LOOKS[i]
		var person := Town.make_person(look[0], look[1], look[2], look[3])
		_walkers.append(_make_multimesh(person, mat, MAX_WALKERS, false))
	_flyers = _make_multimesh(make_flyer(), mat, MAX_FLYERS, true)
	_flyers_node().custom_aabb = AABB(Vector3(-1500.0, -5.0, -1500.0), Vector3(3000.0, 320.0, 3000.0))

	var puff := QuadMesh.new()
	puff.size = Vector2(1.0, 1.0)
	var steam_mat := ShaderMaterial.new()
	steam_mat.shader = SteamShader
	puff.material = steam_mat
	_steam = MultiMesh.new()
	_steam.transform_format = MultiMesh.TRANSFORM_3D
	_steam.use_colors = true
	_steam.mesh = puff
	_steam.instance_count = MAX_PUFFS
	_steam.visible_instance_count = 0
	var steam_node := MultiMeshInstance3D.new()
	steam_node.multimesh = _steam
	steam_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	steam_node.custom_aabb = AABB(Vector3(-1500.0, -5.0, -1500.0), Vector3(3000.0, 30.0, 3000.0))
	add_child(steam_node)


func _flyers_node() -> MultiMeshInstance3D:
	return get_child(get_child_count() - 1)


## A flying car, 4.6 m long, front toward +z: a wedge between two pods,
## lights fore and aft, and the glow of its lifters underneath.
static func make_flyer() -> Props.Buf:
	var b := Props.Buf.new()
	var body := Color(1.0, 1.0, 1.0)
	var jet := Color(0.25, 0.85, 1.0, Props.NEON)
	Props.box(b, Vector3(0.0, 0.0, 0.0), Vector3(1.7, 0.5, 4.6), body, true)
	Props.box(b, Vector3(0.0, 0.5, -0.3), Vector3(1.4, 0.45, 2.2), Color(0.10, 0.13, 0.17), true)
	for side in [-1.0, 1.0]:
		var x: float = side * 1.15
		Props.box(b, Vector3(x, -0.05, -0.6), Vector3(0.5, 0.4, 2.6), body.darkened(0.45), true)
		Town.face_quad(b, Vector3(x, 0.15, -1.92), Vector2(0, -1), 0.4, 0.3, jet)
		Town.face_quad(b, Vector3(side * 0.6, 0.28, 2.32), Vector2(0, 1), 0.34, 0.14, Color(1.0, 0.97, 0.85, Props.NEON))
		Town.face_quad(b, Vector3(side * 0.6, 0.30, -2.32), Vector2(0, -1), 0.40, 0.12, Color(1.0, 0.10, 0.08, Props.NEON))
		# a line of light along each pod, to be seen from above
		Props.quad(b, Vector3(x - 0.06, 0.36, -1.8), Vector3(x + 0.06, 0.36, -1.8), Vector3(x + 0.06, 0.36, 0.6), Vector3(x - 0.06, 0.36, 0.6), Vector3.UP, jet)
	Props.quad(b, Vector3(-0.6, -0.07, -1.6), Vector3(0.6, -0.07, -1.6), Vector3(0.6, -0.07, 1.6), Vector3(-0.6, -0.07, 1.6), Vector3.DOWN, jet)
	return b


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
func update(player: Vector2, night: float) -> void:
	_fine_i = 0
	var town := gen.town_at(player.x, player.y)
	if town == null or gen.town_distance(player.x, player.y, town) > ACTIVE_DISTANCE:
		_show(0, [0, 0, 0, 0])
		_flyers.visible_instance_count = 0
		_steam.visible_instance_count = 0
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
	_here = here
	if town.real != null:
		_real_life(town.real, here, now, night)
		return
	for block in gen.blocks_near(town, here, CAR_RANGE):
		_animate_block(block, now, here.distance_to(block.center) < WALKER_RANGE + block.radius)
	_show(_car_i, _walker_i)
	if town.city:
		_fly(town, here, now)
		_puff(town, here, now, night)
	else:
		_flyers.visible_instance_count = 0
		_steam.visible_instance_count = 0


## A city read from a map: traffic runs along its streets. A street is cut
## in pieces, each of which knows where it starts on the street and how
## long the street is, so a car's place on the whole street is a function
## of the clock and each piece draws the cars that are on it just then.
func _real_life(city: RealCity, here: Vector2, now: float, night: float) -> void:
	var flyers := 0
	var puffs := 0
	var grey := Color(0.74, 0.74, 0.76).lerp(Color(0.30, 0.29, 0.36), night)
	var cx := floori(here.x / RealCity.CELL)
	var cz := floori(here.y / RealCity.CELL)
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var ring := maxi(absi(dx), absi(dz))
			var cell := city.cell(cx + dx, cz + dz)
			for i in cell.seg_a.size():
				var a := cell.seg_a[i]
				var d := cell.seg_b[i] - a
				var length := d.length()
				if length < 0.5:
					continue
				d /= length
				var side := Vector2(-d.y, d.x)
				var kind := cell.seg_kind[i]
				var start := cell.seg_start[i]
				var total := cell.seg_total[i]
				var street := cell.seg_street[i]
				var half := cell.seg_width[i] * 0.5
				if ring <= 3 and kind <= RealCity.LIVING and total > 30.0:
					# cars: one every 70 m or so, both ways on streets wide enough
					var count := maxi(1, int(total / 70.0))
					var lap := total
					for way in (2 if half >= 3.5 and kind != RealCity.MOTORWAY else 1):
						for k in count:
							var s := fposmod(k * lap / count + now * CAR_SPEED * (1.0 if kind > RealCity.SECONDARY else 1.5) + street * 0.37, lap)
							if way == 1:
								s = lap - s
							if s < start or s >= start + length:
								continue
							var pos := a + d * (s - start) + side * ((half * 0.45) * (-1.0 if way == 0 else 1.0))
							var dir := d if way == 0 else -d
							var where := Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3(pos.x, 0.09, pos.y))
							var tint: Color = CAR_TINTS[posmod(street + k * 5 + way * 3, CAR_TINTS.size())]
							if _fine_i < MAX_FINE_CARS and pos.distance_to(here) < FINE_CAR_RANGE:
								_cars.set_instance_transform(_fine_i, where)
								_cars.set_instance_color(_fine_i, tint)
								_fine_i += 1
							elif _car_i < MAX_CARS:
								_cars_far.set_instance_transform(_car_i, where)
								_cars_far.set_instance_color(_car_i, tint)
								_car_i += 1
				if ring <= 1 and kind >= RealCity.PRIMARY and total > 20.0:
					# walkers on both sides, one every 40 m or so
					var count := maxi(1, int(total / 40.0))
					for way in 2:
						for k in count:
							var style := posmod(street + k * 3 + way, _walkers.size())
							if _walker_i[style] >= MAX_WALKERS:
								continue
							var s := fposmod(k * total / count + now * WALK_SPEED * (0.8 + 0.1 * (k % 4)) + street * 0.91 + way * 13.0, total)
							if way == 1:
								s = total - s
							if s < start or s >= start + length:
								continue
							var pos := a + d * (s - start) + side * ((half + 1.1) * (-1.0 if way == 0 else 1.0))
							var dir := d if way == 0 else -d
							var bob := absf(sin(now * 6.0 + k * 1.7 + street)) * 0.04
							var mm: MultiMesh = _walkers[style]
							mm.set_instance_transform(_walker_i[style], Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3(pos.x, bob, pos.y)))
							_walker_i[style] += 1
				if kind <= RealCity.SECONDARY and total > 150.0:
					# flying cars above the main streets, at three heights
					var count := maxi(1, int(total / 110.0))
					for level in 3:
						var y: float = FLY_LEVELS[level] + (street % 5) * 5.0
						for way in 2:
							for k in count:
								if flyers >= MAX_FLYERS:
									break
								var s := fposmod(k * total / count + now * FLY_SPEED * (0.8 + 0.18 * level) + street * 0.53 + level * 31.0, total)
								if way == 1:
									s = total - s
								if s < start or s >= start + length:
									continue
								var pos := a + d * (s - start) + side * (FLY_SIDE * (-1.0 if way == 0 else 1.0))
								var dir := d if way == 0 else -d
								var grow := clampf(minf(s, total - s) / 45.0, 0.02, 1.0)
								_flyers.set_instance_transform(flyers, Transform3D(
										Basis(Vector3.UP, atan2(dir.x, dir.y)).scaled(Vector3(grow, grow, grow)),
										Vector3(pos.x, y + sin(now * 0.9 + street + k) * 0.5, pos.y)))
								_flyers.set_instance_color(flyers, CAR_TINTS[posmod(street + k * 5 + level, CAR_TINTS.size())])
								flyers += 1
				if ring <= 1 and kind >= RealCity.PRIMARY and kind <= RealCity.LIVING:
					var hole := RealTown.manhole(a, cell.seg_b[i], street)
					if hole.z > 0.5:
						var phase := fposmod(hole.x * 0.37 + hole.y * 0.61, 1.0)
						for j in PUFFS:
							if puffs >= MAX_PUFFS:
								break
							var age := fposmod(now * 0.21 + float(j) / PUFFS + phase, 1.0)
							var size := 0.6 + age * 2.6
							_steam.set_instance_transform(puffs, Transform3D(Basis.IDENTITY.scaled(Vector3(size, size, size)),
									Vector3(hole.x + sin(now * 0.6 + j * 2.1 + phase * 20.0) * age * 0.5 + age * 0.9, 0.3 + age * 5.5,
											hole.y + cos(now * 0.5 + j * 1.3) * age * 0.5)))
							_steam.set_instance_color(puffs, Color(grey.r, grey.g, grey.b, sin(age * PI) * 0.34))
							puffs += 1
	_show(_car_i, _walker_i)
	_flyers.visible_instance_count = flyers
	_steam.visible_instance_count = puffs


## Flying cars: lanes above each avenue, at several heights, both ways.
## Like everything here, where a car is depends only on the clock.
func _fly(town: WorldGen.Town, here: Vector2, now: float) -> void:
	var slot := 0
	for index in town.streets.size():
		var street: Array = town.streets[index]
		var width: float = street[2]
		if width < 18.0:
			continue
		var a: Vector2 = street[0]
		var b: Vector2 = street[1]
		var length := a.distance_to(b)
		if length < FLY_SPACING * 2.0:
			continue
		var d := (b - a) / length
		var along := (here - a).dot(d)
		var nearest := a + d * clampf(along, 0.0, length)
		if here.distance_to(nearest) > FLY_RANGE:
			continue
		var side := Vector2(-d.y, d.x)
		var count := int(length / FLY_SPACING)
		for level in FLY_LEVELS.size():
			# avenues cross over a place at different heights
			var y: float = FLY_LEVELS[level] + (index % 5) * 5.0
			var speed := FLY_SPEED * (0.8 + 0.18 * level)
			for way in 2:
				var lane := index * 8 + level * 2 + way
				var shift := now * speed + fposmod(lane * 37.7, FLY_SPACING)
				for k in count:
					if slot >= MAX_FLYERS:
						break
					var s := fposmod(k * FLY_SPACING + shift, count * FLY_SPACING)
					if s > length:
						continue
					var at := s if way == 0 else length - s
					if absf(at - along) > FLY_RANGE:
						continue
					var pos := a + d * at + side * (FLY_SIDE if way == 0 else -FLY_SIDE)
					var dir := d if way == 0 else -d
					# they slip in and out of sight at the ends of the avenue
					var grow := clampf(minf(s, length - s) / 45.0, 0.02, 1.0)
					var bob := sin(now * 0.9 + lane + k * 1.3) * 0.5
					_flyers.set_instance_transform(slot, Transform3D(
							Basis(Vector3.UP, atan2(dir.x, dir.y)).scaled(Vector3(grow, grow, grow)),
							Vector3(pos.x, y + bob, pos.y)))
					_flyers.set_instance_color(slot, CAR_TINTS[posmod(lane * 3 + k * 5, CAR_TINTS.size())])
					slot += 1
	_flyers.visible_instance_count = slot


## Steam from the manholes near the player: a few puffs each, rising,
## spreading and thinning.
func _puff(town: WorldGen.Town, here: Vector2, now: float, night: float) -> void:
	var slot := 0
	var grey := Color(0.74, 0.74, 0.76).lerp(Color(0.30, 0.29, 0.36), night)
	for index in town.streets.size():
		var street: Array = town.streets[index]
		var a: Vector2 = street[0]
		var b: Vector2 = street[1]
		var length := a.distance_to(b)
		if length < 20.0:
			continue
		var d := (b - a) / length
		var along := clampf((here - a).dot(d), 0.0, length)
		if here.distance_to(a + d * along) > STEAM_RANGE:
			continue
		var across := Vector2(-d.y, d.x)
		var mid := (a + b) * 0.5
		var width: float = street[2]
		for hole in TownPlan.manholes(index, length, width):
			if hole.z < 0.5:
				continue
			var spot := mid + d * hole.x + across * hole.y
			if spot.distance_to(here) > STEAM_RANGE:
				continue
			var phase := fposmod(hole.x * 0.37 + index * 0.61, 1.0)
			for j in PUFFS:
				if slot >= MAX_PUFFS:
					break
				var age := fposmod(now * 0.21 + float(j) / PUFFS + phase, 1.0)
				var sway := Vector2(sin(now * 0.6 + j * 2.1 + phase * 20.0), cos(now * 0.5 + j * 1.3)) * (age * 0.5)
				var size := 0.6 + age * 2.6
				_steam.set_instance_transform(slot, Transform3D(
						Basis.IDENTITY.scaled(Vector3(size, size, size)),
						Vector3(spot.x + sway.x + age * 0.9, 0.25 + age * 5.5, spot.y + sway.y)))
				_steam.set_instance_color(slot, Color(grey.r, grey.g, grey.b, sin(age * PI) * 0.34))
				slot += 1
	_steam.visible_instance_count = slot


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
			var where := Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3(pos.x, 0.0, pos.y))
			var tint: Color = CAR_TINTS[posmod(block.index * 7 + k * 5, CAR_TINTS.size())]
			if _fine_i < MAX_FINE_CARS and pos.distance_to(_here) < FINE_CAR_RANGE:
				_cars.set_instance_transform(_fine_i, where)
				_cars.set_instance_color(_fine_i, tint)
				_fine_i += 1
			else:
				_cars_far.set_instance_transform(_car_i, where)
				_cars_far.set_instance_color(_car_i, tint)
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
	_cars.visible_instance_count = _fine_i
	_cars_far.visible_instance_count = cars
	for i in _walkers.size():
		var count: int = walkers[i]
		_walkers[i].visible_instance_count = count
