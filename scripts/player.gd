extends XROrigin3D
## The explorer.
##
## In the headset:
##   left stick ........ walk (relative to where you look)
##   left trigger ...... run
##   right stick ←/→ ... snap turn
##   A button .......... toggle flying; you fly where you look
##   right stick ↑/↓ ... up / down while flying
##   B, X or Y ......... show / hide the map (on the left hand)
##
## On a computer (no headset; handy for testing on a Mac):
##   click ............. capture the mouse, Esc releases it
##   W A S D ........... move (physical keys, so Z Q S D on AZERTY)
##   Shift ............. run
##   F ................. toggle flying; you fly where you look
##   Space / C ......... up / down while flying (also E / Q, A on AZERTY)
##   M or Tab .......... show / hide the map
##
## There is no physics engine involved: the ground height comes straight
## from the world generator, which is cheaper and can never fall through.

const WorldGen := preload("res://scripts/world_gen.gd")
const Terrain := preload("res://scripts/terrain.gd")
const TownPlan := preload("res://scripts/town_plan.gd")

const WALK_SPEED := 4.0
const RUN_SPEED := 9.0
const FLY_SPEED := 28.0
const SNAP_ANGLE := 30.0
const EYE_HEIGHT := 1.7           # desktop only; in VR your real height is used
const BODY_RADIUS := 0.35
const MOUSE_SENSITIVITY := 0.0025

var gen: WorldGen
var terrain: Terrain
var xr_active := false
var camera: Camera3D
var flying := false
## Set by interiors.gd while the player is inside a building: the floor
## plan then decides where the walls are, instead of the world generator.
var indoor = null
## The map panel (map.gd), once attached.
var map_panel: Node3D

var _left: XRController3D
var _right: XRController3D
var _snap_ready := true
var _pitch := 0.0
var _fall_speed := 0.0
var _grounded_once := false
var _fly_key_down := false
var _map_key_down := false
var _tree_cell := Vector2i(2147483647, 2147483647)
var _near_trees: Array[WorldGen.TreeSpot] = []
var _stone_cell := Vector2i(2147483647, 2147483647)
var _near_stones: Array[WorldGen.StoneSpot] = []


func setup(p_gen: WorldGen, p_terrain: Terrain, p_xr_active: bool) -> void:
	gen = p_gen
	terrain = p_terrain
	xr_active = p_xr_active

	if xr_active:
		camera = XRCamera3D.new()
		_left = _make_controller("left_hand")
		_right = _make_controller("right_hand")
		_right.button_pressed.connect(_on_right_button)
		_left.button_pressed.connect(_on_left_button)
	else:
		camera = Camera3D.new()
		camera.position = Vector3(0.0, EYE_HEIGHT, 0.0)
		camera.fov = 80.0
	camera.near = 0.08
	camera.far = 9000.0    # the sky dome and far skylines
	camera.current = true
	add_child(camera)


func _make_controller(tracker_name: String) -> XRController3D:
	var c := XRController3D.new()
	c.tracker = tracker_name
	add_child(c)
	# a small block so you can see where your hands are
	var hand := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = Vector3(0.05, 0.05, 0.12)
	hand.mesh = shape
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.90, 0.85)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hand.material_override = mat
	c.add_child(hand)
	return c


func _on_right_button(button: String) -> void:
	if button == "ax_button":
		_toggle_fly()
	elif button == "by_button":
		toggle_map()


func _on_left_button(button: String) -> void:
	if button == "by_button" or button == "ax_button":
		toggle_map()


## Gives the player a map: on the left hand in the headset, in front of the
## camera on a computer.
func attach_map(map: Node3D) -> void:
	map_panel = map
	if xr_active:
		_left.add_child(map)
		# held like a phone: above the hand, tilted toward the face
		map.position = Vector3(0.0, 0.10, -0.06)
		map.rotation_degrees = Vector3(-40.0, 0.0, 0.0)
	else:
		camera.add_child(map)
		map.position = Vector3(0.0, -0.02, -0.42)


func toggle_map() -> void:
	if map_panel != null:
		map_panel.visible = not map_panel.visible


## The controllers (null without a headset).
func left_hand() -> XRController3D:
	return _left


func right_hand() -> XRController3D:
	return _right


## Horizontal direction the player looks in.
func heading() -> Vector2:
	var view := camera.global_transform.basis
	var f := Vector2(-view.z.x, -view.z.z)
	if f.length() < 0.001:
		return Vector2(0.0, -1.0)
	return f.normalized()


## Moves the player so the head is over `target` (scene coordinates, y =
## floor height), looking toward `facing`.
func teleport(target: Vector3, facing: Vector2) -> void:
	var now := heading()
	_turn(Vector3(now.x, 0.0, now.y).signed_angle_to(Vector3(facing.x, 0.0, facing.y), Vector3.UP))
	var head := camera.global_position
	position += Vector3(target.x - head.x, 0.0, target.z - head.z)
	position.y = target.y
	_fall_speed = 0.0
	_grounded_once = true


func _toggle_fly() -> void:
	flying = not flying
	_fall_speed = 0.0


## Puts the player at an absolute world position, facing `look_at_xz`.
func place(pos: Vector2, look_at_xz: Vector2) -> void:
	var size := WorldGen.CHUNK_SIZE
	var dir := (look_at_xz - pos).normalized()
	rotation = Vector3(0.0, atan2(-dir.x, -dir.y), 0.0)
	position = Vector3(
			pos.x - terrain.origin_chunk.x * size,
			gen.height(pos.x, pos.y),
			pos.y - terrain.origin_chunk.y * size)
	_grounded_once = false


func head_position() -> Vector3:
	return camera.global_position


## Absolute world x/z of the player's head.
func world_position() -> Vector2:
	var size := WorldGen.CHUNK_SIZE
	var p := camera.global_position
	return Vector2(p.x + terrain.origin_chunk.x * size, p.z + terrain.origin_chunk.y * size)


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return
	if event is InputEventMouseButton:
		var click := event as InputEventMouseButton
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var motion := event as InputEventMouseMotion
			rotate_y(-motion.relative.x * MOUSE_SENSITIVITY)
			_pitch = clampf(_pitch - motion.relative.y * MOUSE_SENSITIVITY, -1.5, 1.5)
			camera.rotation = Vector3(_pitch, 0.0, 0.0)
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and key.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Called once per frame by main.gd.
func step(delta: float) -> void:
	var move := Vector2.ZERO      # x = strafe right, y = forward
	var vertical := 0.0
	var running := false

	if xr_active:
		move = _left.get_vector2("primary")
		if move.length() < 0.15:
			move = Vector2.ZERO
		running = _left.get_float("trigger") > 0.5
		var stick := _right.get_vector2("primary")
		if absf(stick.x) < 0.3:
			_snap_ready = true
		elif _snap_ready and absf(stick.x) > 0.6:
			_snap_ready = false
			_turn(-signf(stick.x) * deg_to_rad(SNAP_ANGLE))
		if absf(stick.y) > 0.25:
			vertical = stick.y
	else:
		if Input.is_physical_key_pressed(KEY_W):
			move.y += 1.0
		if Input.is_physical_key_pressed(KEY_S):
			move.y -= 1.0
		if Input.is_physical_key_pressed(KEY_D):
			move.x += 1.0
		if Input.is_physical_key_pressed(KEY_A):
			move.x -= 1.0
		if move.length() > 1.0:
			move = move.normalized()
		running = Input.is_physical_key_pressed(KEY_SHIFT)
		if Input.is_physical_key_pressed(KEY_E) or Input.is_physical_key_pressed(KEY_SPACE):
			vertical += 1.0
		if Input.is_physical_key_pressed(KEY_Q) or Input.is_physical_key_pressed(KEY_C):
			vertical -= 1.0
		var fly_key := Input.is_physical_key_pressed(KEY_F)
		if fly_key and not _fly_key_down:
			_toggle_fly()
		_fly_key_down = fly_key
		# M by the letter printed on the key: on an AZERTY keyboard it is
		# not where a QWERTY keyboard has it. Tab works on every layout.
		var map_key := Input.is_key_label_pressed(KEY_M) or Input.is_physical_key_pressed(KEY_TAB)
		if map_key and not _map_key_down:
			toggle_map()
		_map_key_down = map_key

	var speed := WALK_SPEED
	if flying:
		speed = FLY_SPEED * (2.5 if running else 1.0)
	elif running:
		speed = RUN_SPEED

	# horizontal motion, relative to where the head looks
	var view := camera.global_transform.basis
	var forward := Vector3(-view.z.x, 0.0, -view.z.z)
	var right := Vector3(view.x.x, 0.0, view.x.z)
	if forward.length() < 0.001 or right.length() < 0.001:
		forward = -global_transform.basis.z
		right = global_transform.basis.x
	forward = forward.normalized()
	right = right.normalized()
	var shift := (forward * move.y + right * move.x) * speed * delta
	if flying:
		# Flying goes where you look: look down and move forward to descend.
		# Without this, once a mountain had pushed you up there was no easy
		# way back down.
		var look := -view.z.normalized()
		shift = (look * move.y + right * move.x) * speed * delta

	if indoor != null:
		# inside a building: a flat floor, and walls from the floor plan
		flying = false
		if not running:
			shift *= 0.75
		position += Vector3(shift.x, 0.0, shift.z)
		var wanted: Vector2 = indoor.local_position()
		var allowed: Vector2 = indoor.collide(wanted, BODY_RADIUS)
		position += Vector3(allowed.x - wanted.x, 0.0, allowed.y - wanted.y)
		position.y = indoor.global_position.y
		return

	var before := world_position()
	var after := before + Vector2(shift.x, shift.z)
	var ground := _ground_at(after)
	if position.y - ground < 6.0:
		after = _push_out(after)
		ground = _ground_at(after)
	position += Vector3(after.x - before.x, 0.0, after.y - before.y)

	# vertical motion
	if not _grounded_once:
		position.y = ground
		_grounded_once = true
	elif flying:
		position.y = maxf(ground, position.y + shift.y + vertical * speed * 0.6 * delta)
	elif position.y > ground + 0.4:
		_fall_speed = minf(_fall_speed + 25.0 * delta, 60.0)
		position.y = maxf(ground, position.y - _fall_speed * delta)
	else:
		_fall_speed = 0.0
		position.y = lerpf(position.y, ground, 1.0 - exp(-14.0 * delta))


## Height the feet stand on: the terrain, or just under the surface of a
## lake so the head always stays above water.
func _ground_at(p: Vector2) -> float:
	return maxf(gen.height(p.x, p.y), WorldGen.WATER_LEVEL - 1.2)


## Rotates the rig around the head, so the view turns on the spot.
func _turn(angle: float) -> void:
	var pivot := camera.global_position
	var t := global_transform
	t.origin -= pivot
	t = t.rotated(Vector3.UP, angle)
	t.origin += pivot
	global_transform = t


## Keeps the player out of house walls, tree trunks and stones.
func _push_out(p: Vector2) -> Vector2:
	var town := gen.town_at(p.x, p.y)
	if town != null and gen.town_distance(p.x, p.y, town) < 0.0:
		# buildings are convex shapes: step back out of the nearest wall
		var local := p - town.pos
		var block := gen.block_at_local(town, local)
		if block != null:
			for bld in gen.buildings_of(town, block):
				if local.distance_to(bld.center) > bld.radius + BODY_RADIUS:
					continue
				var deepest := -INF
				var wall := Vector2.ZERO
				var shape := bld.footprint
				for i in shape.size():
					var n := TownPlan.normal(shape[i], shape[(i + 1) % shape.size()])
					var d := n.dot(local - shape[i])
					if d > deepest:
						deepest = d
						wall = n
				if deepest < -0.6:
					# well inside (never by walking): out through the street front
					local += bld.out * (BODY_RADIUS - bld.out.dot(local - bld.origin))
				elif deepest < BODY_RADIUS:
					local += wall * (BODY_RADIUS - deepest)
			p = town.pos + local
		elif town.real != null:
			# any shape: out through the nearest wall
			for bld in town.real.buildings_near(local, 40.0):
				if local.distance_to(bld.center) > bld.radius + BODY_RADIUS:
					continue
				var nearest := Vector2.ZERO
				var gap := INF
				for i in bld.ring.size():
					var on := Geometry2D.get_closest_point_to_segment(local, bld.ring[i], bld.ring[(i + 1) % bld.ring.size()])
					if on.distance_to(local) < gap:
						gap = on.distance_to(local)
						nearest = on
				var inside := Geometry2D.is_point_in_polygon(local, bld.ring)
				if inside:
					local = nearest + (nearest - local).normalized() * BODY_RADIUS if gap > 0.001 else nearest
				elif gap < BODY_RADIUS:
					local = nearest + (local - nearest).normalized() * BODY_RADIUS
			p = town.pos + local

	var village := gen.village_at(p.x, p.y)
	if village != null:
		for house in village.houses:
			var rel := p - house.pos
			var c := cos(house.yaw)
			var s := sin(house.yaw)
			# world -> house-local (x = width axis, y = depth axis)
			var lx := rel.x * c - rel.y * s
			var lz := rel.x * s + rel.y * c
			var hx := house.size.x * 0.5 + BODY_RADIUS
			var hz := house.size.z * 0.5 + BODY_RADIUS
			if absf(lx) < hx and absf(lz) < hz:
				if hx - absf(lx) < hz - absf(lz):
					lx = hx if lx >= 0.0 else -hx
				else:
					lz = hz if lz >= 0.0 else -hz
				p = house.pos + Vector2(lx * c + lz * s, -lx * s + lz * c)

	var cell := Vector2i(floori(p.x / WorldGen.TREE_CELL), floori(p.y / WorldGen.TREE_CELL))
	if cell != _tree_cell:
		_tree_cell = cell
		_near_trees.clear()
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var spot := gen.tree_at(cell.x + dx, cell.y + dz)
				if spot != null:
					_near_trees.append(spot)
	for spot in _near_trees:
		var trunk := Vector2(spot.x, spot.z)
		var reach := 0.3 * spot.scale + BODY_RADIUS
		var rel := p - trunk
		var dist := rel.length()
		if dist < reach and dist > 0.0001:
			p = trunk + rel / dist * reach

	var scell := Vector2i(floori(p.x / WorldGen.STONE_CELL), floori(p.y / WorldGen.STONE_CELL))
	if scell != _stone_cell:
		_stone_cell = scell
		_near_stones.clear()
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var stone := gen.stone_at(scell.x + dx, scell.y + dz)
				if stone != null:
					_near_stones.append(stone)
	for stone in _near_stones:
		var centre := Vector2(stone.x, stone.z)
		var reach := stone.radius + BODY_RADIUS
		var rel := p - centre
		var dist := rel.length()
		if dist < reach and dist > 0.0001:
			p = centre + rel / dist * reach
	return p
