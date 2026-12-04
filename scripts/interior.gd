extends RefCounted
## Floor plans for the inside of buildings.
##
## Every floor of every building is a small level generated from the
## building's position and the floor number: a corridor, rooms on both
## sides, doors, furniture, and stairs to the floors above and below.
## What a floor contains depends on the building: flats, a shop, offices or
## a shopping mall.
##
## A floor is laid out on a grid of 3 m cells. Local coordinates: x from 0
## to w * CELL (west to east), z from 0 (north, the back) to d * CELL (south,
## the street side), floor at y = 0.
##
## The result is one mesh (see props.gd for the buffer format), a list of
## rectangles the player cannot walk through, and a list of "portals":
## rectangles that take the player somewhere when stepped on.

const WorldGen := preload("res://scripts/world_gen.gd")
const Props := preload("res://scripts/props.gd")
const Town := preload("res://scripts/town.gd")

const CELL := 3.0
const WALL_H := 2.9
const WALL_T := 0.14
const DOOR_W := 1.25
const SHOPFRONT_W := 2.3       # mall shops open wide onto the concourse
const DOOR_H := 2.15
const TOWER_LIFT := 5          # floors travelled by a tower's elevator

const HOME := 0
const SHOP := 1
const OFFICE := 2
const MALL := 3
const FACTORY := 4
const KIND_NAMES := ["Flats", "Shop", "Offices", "Shopping mall", "Factory"]

const WALLS := [Color(0.90, 0.87, 0.80), Color(0.92, 0.92, 0.90), Color(0.84, 0.86, 0.88), Color(0.93, 0.90, 0.84), Color(0.72, 0.74, 0.74)]
const CORRIDOR_FLOORS := [Color(0.55, 0.42, 0.30), Color(0.72, 0.70, 0.66), Color(0.36, 0.40, 0.46), Color(0.80, 0.76, 0.68), Color(0.44, 0.45, 0.46)]
const MACHINES := [Color(0.20, 0.42, 0.34), Color(0.22, 0.34, 0.52), Color(0.80, 0.56, 0.12), Color(0.52, 0.20, 0.16)]
const CEILING := Color(0.95, 0.95, 0.93)
const DAYLIGHT := Color(0.74, 0.88, 1.0)
const LAMP := Color(1.0, 0.98, 0.88)
const SKIRTING := Color(0.30, 0.26, 0.22)
const WOOD := Color(0.52, 0.36, 0.22)
const DARK_WOOD := Color(0.32, 0.22, 0.14)
const WHITE := Color(0.93, 0.93, 0.92)
const STEEL := Color(0.60, 0.62, 0.65)
const DARK := Color(0.12, 0.13, 0.15)
const SCREEN := Color(0.25, 0.45, 0.70)
const LEAF := Color(0.22, 0.50, 0.24)
const POT := Color(0.55, 0.32, 0.22)
const UP_COLOR := Color(0.20, 0.62, 0.32)
const DOWN_COLOR := Color(0.80, 0.50, 0.14)
const FABRICS := [
	Color(0.62, 0.20, 0.20), Color(0.20, 0.36, 0.60), Color(0.26, 0.50, 0.36),
	Color(0.78, 0.62, 0.22), Color(0.48, 0.30, 0.56), Color(0.85, 0.45, 0.25),
]
const GOODS := [
	Color(0.85, 0.25, 0.20), Color(0.95, 0.80, 0.20), Color(0.25, 0.60, 0.85),
	Color(0.35, 0.72, 0.38), Color(0.90, 0.50, 0.70), Color(0.95, 0.60, 0.20),
]


class Room:
	var c0: int
	var r0: int
	var cw: int
	var rd: int
	var type: String
	var index: int


class Floor:
	var kind: int
	var level: int
	var levels: int
	var w: int
	var d: int
	var buf := Props.Buf.new()
	var solids: Array[Rect2] = []
	var portals: Array = []          # each: [Rect2, action: String]
	var labels: Array = []           # each: [Vector3, text, facing: Vector2]
	var title: String
	var entry: Vector2               # where you stand after coming in from the street
	var from_below: Vector2          # ...after coming up from the floor below
	var from_above: Vector2          # ...after coming down from the floor above
	var grid := PackedInt32Array()   # room index per cell; 0 = corridor
	var doors := {}                  # "v,c,r" / "h,c,r" -> true
	var clear: Array[Rect2] = []     # space to keep free in front of doors
	var rooms: Array[Room] = []
	var rng_x: int
	var rng_z: int
	var rng_n: int = 0


var gen: WorldGen


func _init(p_gen: WorldGen) -> void:
	gen = p_gen


## What a given floor of a building is used for.
static func kind_of(e: WorldGen.Entrance, level: int, mall_levels: int) -> int:
	if e.factory:
		return FACTORY
	if e.tower:
		return MALL if level < mall_levels else OFFICE
	if e.shop and level == 0:
		return SHOP
	return HOME


## Floors travelled at once: one by the stairs, five by a tower's elevator,
## more in the giant towers so the top is never more than eight rides away.
static func lift_jump(e: WorldGen.Entrance) -> int:
	if not e.tower:
		return 1
	return maxi(TOWER_LIFT, e.levels / 8)


## Number of mall floors at the bottom of a tower (0 for most towers).
func mall_levels_of(e: WorldGen.Entrance) -> int:
	if not e.tower:
		return 0
	return 3 if gen.rand_at(e.seed_x, e.seed_z, 900) < 0.35 else 0


## Next random number of a floor, in [0, 1). Deterministic per floor.
func _r(f: Floor) -> float:
	f.rng_n += 1
	return gen.rand_at(f.rng_x, f.rng_z, 1000 + f.level * 512 + f.rng_n)


func _pick(f: Floor, list: Array) -> Color:
	var col: Color = list[int(_r(f) * list.size()) % list.size()]
	return col


# ------------------------------------------------------------------ build

func build(e: WorldGen.Entrance, level: int) -> Floor:
	var f := Floor.new()
	f.level = level
	f.levels = e.levels
	f.rng_x = e.seed_x
	f.rng_z = e.seed_z
	f.kind = kind_of(e, level, mall_levels_of(e))
	f.title = "%s  -  floor %d of %d" % [KIND_NAMES[f.kind], level, e.levels - 1]

	# size of the floor and position of the corridor
	var corridor_row := 0
	var corridor_rows := 1
	match f.kind:
		HOME:
			f.w = 6 + int(_r(f) * 3.0)
			f.d = 5
			corridor_row = 2
		SHOP:
			f.w = 5 + int(_r(f) * 3.0)
			f.d = 4
			corridor_row = 1
			corridor_rows = 3      # the sales floor
		OFFICE:
			f.w = 9 + int(_r(f) * 5.0)
			f.d = 7
			corridor_row = 3
		MALL:
			f.w = 14 + int(_r(f) * 5.0)
			f.d = 8
			corridor_row = 3
			corridor_rows = 2
		FACTORY:
			f.w = 12 + int(_r(f) * 6.0)
			f.d = 8
			corridor_row = 2
			corridor_rows = 6      # the shop floor
	if not e.tower and e.levels == 1 and f.kind == HOME:
		# a village house: one small flat
		f.w = 5
		f.d = 5
		f.title = "House"

	f.grid.resize(f.w * f.d)
	f.grid.fill(-1)
	for r in range(corridor_row, corridor_row + corridor_rows):
		for c in f.w:
			f.grid[r * f.w + c] = 0
	var south_first := corridor_row + corridor_rows
	var entry_col := f.w >> 1
	var has_south := south_first < f.d
	if level == 0 and has_south:
		# a hall from the street door to the corridor
		for r in range(south_first, f.d):
			f.grid[r * f.w + entry_col] = 0

	# rooms on both sides of the corridor
	_strip(f, 0, f.w, 0, corridor_row, true)
	if has_south:
		if level == 0:
			_strip(f, 0, entry_col, south_first, f.d - south_first, false)
			_strip(f, entry_col + 1, f.w, south_first, f.d - south_first, false)
		else:
			_strip(f, 0, f.w, south_first, f.d - south_first, false)

	var mid_z := (corridor_row + corridor_rows * 0.5) * CELL
	f.entry = Vector2((entry_col + 0.5) * CELL, f.d * CELL - 1.7)
	f.from_below = Vector2(2.9, mid_z)
	f.from_above = Vector2(f.w * CELL - 2.9, mid_z)

	_floors_and_ceiling(f, corridor_row, corridor_rows, entry_col, south_first, level == 0 and has_south)
	_walls(f, level == 0, entry_col)
	_stairs(f, e, mid_z)
	_furnish_corridor(f, corridor_row, corridor_rows)
	for room in f.rooms:
		_furnish(f, room)
	return f


## Cuts the cells [c_from, c_to) x [r0, r0 + rd) into rooms side by side,
## each with a door to the corridor.
func _strip(f: Floor, c_from: int, c_to: int, r0: int, rd: int, corridor_is_south: bool) -> void:
	if rd <= 0:
		return
	var widest := 4 if f.kind == MALL else 3
	var c := c_from
	while c < c_to:
		var cw := 2 + int(_r(f) * (widest - 1))
		if c_to - (c + cw) < 2:
			cw = c_to - c
		var room := Room.new()
		room.c0 = c
		room.r0 = r0
		room.cw = cw
		room.rd = rd
		room.index = f.rooms.size() + 1
		room.type = _room_type(f, room)
		f.rooms.append(room)
		for r in range(r0, r0 + rd):
			for cc in range(c, c + cw):
				f.grid[r * f.w + cc] = room.index
		# the door, on the edge shared with the corridor
		var door_col := c + int(_r(f) * cw)
		var edge_row := r0 + rd if corridor_is_south else r0
		f.doors["h,%d,%d" % [door_col, edge_row]] = true
		var door_x := (door_col + 0.5) * CELL
		var opening := SHOPFRONT_W if f.kind == MALL else DOOR_W
		f.clear.append(Rect2(door_x - opening * 0.5 - 0.3, edge_row * CELL - 1.5, opening + 0.6, 3.0))
		if f.kind == MALL:
			# shop sign over the door, on the corridor side
			var face := Vector2(0.0, 1.0) if corridor_is_south else Vector2(0.0, -1.0)
			var at := Vector3(door_x, DOOR_H + 0.38, edge_row * CELL + face.y * (WALL_T * 0.5 + 0.02))
			Town.face_quad(f.buf, at, face, 2.4, 0.5, _pick(f, FABRICS))
		c += cw


func _room_type(f: Floor, room: Room) -> String:
	var roll := _r(f)
	match f.kind:
		HOME:
			if room.cw * room.rd <= 2:
				return "bathroom"
			var order := ["living", "bedroom", "kitchen", "bedroom", "bathroom", "living"]
			return order[(room.index + int(roll * 3.0)) % order.size()]
		SHOP:
			return "storage"
		FACTORY:
			if roll < 0.4:
				return "storage"
			return "desks" if roll < 0.7 else "break"
		OFFICE:
			if roll < 0.5:
				return "desks"
			if roll < 0.72:
				return "meeting"
			if roll < 0.87:
				return "break"
			return "storage"
		_:
			return "racks" if roll < 0.4 else "shelves"


# ---------------------------------------------------------------- surfaces

func _floors_and_ceiling(f: Floor, corridor_row: int, corridor_rows: int, entry_col: int, south_first: int, hall: bool) -> void:
	var floor_col: Color = CORRIDOR_FLOORS[f.kind]
	Town.flat_quad(f.buf, 0.0, corridor_row * CELL, f.w * CELL, (corridor_row + corridor_rows) * CELL, 0.0, floor_col)
	if hall:
		Town.flat_quad(f.buf, entry_col * CELL, south_first * CELL, (entry_col + 1) * CELL, f.d * CELL, 0.0, floor_col)
	for room in f.rooms:
		var col := Color(0.62, 0.50, 0.36)             # wooden floor
		match room.type:
			"bathroom", "kitchen", "break":
				col = Color(0.80, 0.82, 0.80)           # tiles
			"desks", "meeting":
				col = Color(0.42, 0.46, 0.52)           # carpet
			"storage":
				col = Color(0.50, 0.50, 0.50)           # concrete
			"racks", "shelves":
				col = Color(0.86, 0.84, 0.80)
		Town.flat_quad(f.buf, room.c0 * CELL, room.r0 * CELL, (room.c0 + room.cw) * CELL, (room.r0 + room.rd) * CELL, 0.0, col)
	# one ceiling for the whole floor, seen from below
	var x1 := f.w * CELL
	var z1 := f.d * CELL
	Props.quad(f.buf, Vector3(0.0, WALL_H, 0.0), Vector3(x1, WALL_H, 0.0), Vector3(x1, WALL_H, z1), Vector3(0.0, WALL_H, z1), Vector3.DOWN, CEILING)
	# ceiling lights: one per room, a row along the corridor
	for room in f.rooms:
		_ceiling_light(f, (room.c0 + room.cw * 0.5) * CELL, (room.r0 + room.rd * 0.5) * CELL, 1.3, 0.5)
	var light_z := (corridor_row + corridor_rows * 0.5) * CELL
	for c in range(0, f.w, 2):
		_ceiling_light(f, (c + 0.5) * CELL, light_z, 0.5, 1.3)
	if hall:
		_ceiling_light(f, (entry_col + 0.5) * CELL, (south_first + (f.d - south_first) * 0.5) * CELL, 0.5, 1.3)


func _ceiling_light(f: Floor, x: float, z: float, sx: float, sz: float) -> void:
	var y := WALL_H - 0.03
	Props.quad(f.buf, Vector3(x - sx, y, z - sz), Vector3(x + sx, y, z - sz), Vector3(x + sx, y, z + sz), Vector3(x - sx, y, z + sz), Vector3.DOWN, LAMP)


func _cell(f: Floor, c: int, r: int) -> int:
	if c < 0 or r < 0 or c >= f.w or r >= f.d:
		return -2
	return f.grid[r * f.w + c]


## A wall on every cell edge that separates two different rooms (or a room
## from the outside), with a gap where there is a door.
func _walls(f: Floor, street_door: bool, entry_col: int) -> void:
	var col: Color = WALLS[f.kind]
	# edges running east-west ("h"): between cell (c, r - 1) and (c, r)
	for r in f.d + 1:
		for c in f.w:
			var north := _cell(f, c, r - 1)
			var south := _cell(f, c, r)
			if north == south:
				continue
			var x0 := c * CELL
			var z := r * CELL
			var outside := north == -2 or south == -2
			if f.doors.has("h,%d,%d" % [c, r]):
				_wall_with_door(f, Vector2(x0, z), true, col, SHOPFRONT_W if f.kind == MALL else DOOR_W)
			elif outside and street_door and r == f.d and c == entry_col:
				_wall_with_door(f, Vector2(x0, z), true, col, DOOR_W)
				# daylight in the doorway, and the way out
				Town.face_quad(f.buf, Vector3(x0 + CELL * 0.5, DOOR_H * 0.5, z + 0.05), Vector2(0, -1), DOOR_W, DOOR_H, DAYLIGHT)
				f.portals.append([Rect2(x0 + CELL * 0.5 - DOOR_W * 0.5, z - 0.75, DOOR_W, 0.75), "exit"])
				f.labels.append([Vector3(x0 + CELL * 0.5, DOOR_H + 0.35, z - WALL_T), "EXIT", Vector2(0, -1)])
			else:
				_wall(f, Vector2(x0, z), true, CELL, col)
				if outside and (c + r) % 2 == 0:
					var inward := Vector2(0, 1) if north == -2 else Vector2(0, -1)
					Town.face_quad(f.buf, Vector3(x0 + CELL * 0.5, 1.65, z + inward.y * (WALL_T * 0.5 + 0.02)), inward, 1.6, 1.3, DAYLIGHT)
	# edges running north-south ("v"): between cell (c - 1, r) and (c, r)
	for r in f.d:
		for c in f.w + 1:
			var west := _cell(f, c - 1, r)
			var east := _cell(f, c, r)
			if west == east:
				continue
			var x := c * CELL
			var z0 := r * CELL
			_wall(f, Vector2(x, z0), false, CELL, col)
			if (west == -2 or east == -2) and (c + r) % 2 == 1 and west != 0 and east != 0:
				var inward := Vector2(1, 0) if west == -2 else Vector2(-1, 0)
				Town.face_quad(f.buf, Vector3(x + inward.x * (WALL_T * 0.5 + 0.02), 1.65, z0 + CELL * 0.5), inward, 1.6, 1.3, DAYLIGHT)


## A straight piece of wall starting at `from`, running east (along_x) or
## south, `length` metres long.
func _wall(f: Floor, from: Vector2, along_x: bool, length: float, col: Color) -> void:
	var half_t := WALL_T * 0.5
	var skirt := WALL_T + 0.04
	if along_x:
		Props.box(f.buf, Vector3(from.x + length * 0.5, 0.0, from.y), Vector3(length + WALL_T, WALL_H, WALL_T), col, false)
		Props.box(f.buf, Vector3(from.x + length * 0.5, 0.0, from.y), Vector3(length + skirt, 0.12, skirt), SKIRTING, true)
		f.solids.append(Rect2(from.x - half_t, from.y - half_t, length + WALL_T, WALL_T))
	else:
		Props.box(f.buf, Vector3(from.x, 0.0, from.y + length * 0.5), Vector3(WALL_T, WALL_H, length + WALL_T), col, false)
		Props.box(f.buf, Vector3(from.x, 0.0, from.y + length * 0.5), Vector3(skirt, 0.12, length + skirt), SKIRTING, true)
		f.solids.append(Rect2(from.x - half_t, from.y - half_t, WALL_T, length + WALL_T))


## One cell of wall with an opening `width` metres wide in the middle.
func _wall_with_door(f: Floor, from: Vector2, along_x: bool, col: Color, width: float) -> void:
	var side := (CELL - width) * 0.5
	_wall(f, from, along_x, side, col)
	var mid := Vector2(CELL * 0.5, 0.0) if along_x else Vector2(0.0, CELL * 0.5)
	var far := Vector2(side + width, 0.0) if along_x else Vector2(0.0, side + width)
	_wall(f, from + far, along_x, side, col)
	# lintel over the opening, a threshold, and a dark frame on both jambs
	var lintel := Vector3(width, WALL_H - DOOR_H, WALL_T) if along_x else Vector3(WALL_T, WALL_H - DOOR_H, width)
	Props.box(f.buf, Vector3(from.x + mid.x, DOOR_H, from.y + mid.y), lintel, col.darkened(0.12), false)
	var under := Vector3(width, 0.02, WALL_T + 0.02) if along_x else Vector3(WALL_T + 0.02, 0.02, width)
	Props.box(f.buf, Vector3(from.x + mid.x, 0.0, from.y + mid.y), under, DARK_WOOD, true)
	for jamb in [-1.0, 1.0]:
		var shift: float = jamb * (width * 0.5 + 0.03)
		var at := Vector3(from.x + mid.x + shift, 0.0, from.y) if along_x else Vector3(from.x, 0.0, from.y + mid.y + shift)
		Props.box(f.buf, at, Vector3(0.07, DOOR_H + 0.05, WALL_T + 0.06) if along_x else Vector3(WALL_T + 0.06, DOOR_H + 0.05, 0.07), DARK_WOOD, true)


## Stairs (or an elevator in a tower) at both ends of the corridor: the
## east end goes up, the west end goes down.
func _stairs(f: Floor, e: WorldGen.Entrance, mid_z: float) -> void:
	var jump := lift_jump(e)
	var word := "ELEVATOR" if e.tower else "STAIRS"
	if f.level < f.levels - 1:
		var x := f.w * CELL - 1.0
		var target := mini(f.level + jump, f.levels - 1)
		_pad(f, Vector2(x, mid_z), UP_COLOR, "up")
		f.labels.append([Vector3(f.w * CELL - WALL_T, 2.3, mid_z), "%s UP\nto floor %d" % [word, target], Vector2(-1, 0)])
		if not e.tower:
			for k in 4:
				Props.box(f.buf, Vector3(x + 0.45, 0.0, mid_z - 0.9 + k * 0.45), Vector3(0.9, 0.2 * (k + 1), 0.45), STEEL, true)
	if f.level > 0:
		var target := maxi(f.level - jump, 0)
		_pad(f, Vector2(1.0, mid_z), DOWN_COLOR, "down")
		f.labels.append([Vector3(WALL_T, 2.3, mid_z), "%s DOWN\nto floor %d" % [word, target], Vector2(1, 0)])
	f.labels.append([Vector3(f.entry.x, 2.55, mid_z - 0.2), f.title, Vector2(0, 1)])


func _pad(f: Floor, at: Vector2, col: Color, action: String) -> void:
	Town.flat_quad(f.buf, at.x - 0.8, at.y - 0.8, at.x + 0.8, at.y + 0.8, 0.02, col)
	Town.flat_quad(f.buf, at.x - 0.55, at.y - 0.55, at.x + 0.55, at.y + 0.55, 0.03, col.lightened(0.35))
	f.portals.append([Rect2(at.x - 0.7, at.y - 0.7, 1.4, 1.4), action])
	f.clear.append(Rect2(at.x - 1.6, at.y - 1.5, 3.2, 3.0))


# -------------------------------------------------------------- furniture

## Adds a box-shaped piece of furniture centred on (x, z) if the place is
## free of doors. Returns false when it was skipped.
func _item(f: Floor, x: float, z: float, sx: float, sz: float, y0: float, h: float, col: Color, solid: bool) -> bool:
	var rect := Rect2(x - sx * 0.5, z - sz * 0.5, sx, sz)
	for zone in f.clear:
		if zone.intersects(rect):
			return false
	Props.box(f.buf, Vector3(x, y0, z), Vector3(sx, h, sz), col, true)
	if solid:
		f.solids.append(rect)
	return true


func _plant(f: Floor, x: float, z: float) -> void:
	if _item(f, x, z, 0.4, 0.4, 0.0, 0.4, POT, true):
		Props.cone(f.buf, Vector3(x, 0.4, z), 0.42, 1.1, 5, 0.3, LEAF)


func _chair(f: Floor, x: float, z: float, back: Vector2, col: Color) -> void:
	if _item(f, x, z, 0.45, 0.45, 0.0, 0.45, col, false):
		Props.box(f.buf, Vector3(x + back.x * 0.2, 0.45, z + back.y * 0.2),
				Vector3(0.45 if absf(back.y) > 0.5 else 0.07, 0.45, 0.07 if absf(back.y) > 0.5 else 0.45), col.darkened(0.15), true)


func _furnish_corridor(f: Floor, corridor_row: int, corridor_rows: int) -> void:
	var z0 := corridor_row * CELL
	var z1 := (corridor_row + corridor_rows) * CELL
	var width := f.w * CELL
	match f.kind:
		SHOP:
			# rows of shelves across the sales floor, and the till by the door
			var x := 1.6
			while x < width - 3.0:
				_shelf(f, x, z0 + 1.3, z1 - 3.4, true)
				x += 2.3
			_item(f, f.entry.x + 2.4, z1 - 1.3, 1.8, 0.6, 0.0, 0.95, WOOD, true)
			_item(f, f.entry.x + 2.4, z1 - 1.3, 0.35, 0.3, 0.95, 0.25, DARK, false)
		MALL:
			var x := 5.0
			while x < width - 5.0:
				_item(f, x, (z0 + z1) * 0.5, 1.8, 0.5, 0.0, 0.45, WOOD, true)
				_plant(f, x + 1.6, (z0 + z1) * 0.5)
				x += 9.0
		FACTORY:
			# lines of machines along the hall, a conveyor between them
			var line_z := z0 + 2.6
			while line_z < z1 - 3.5:
				var x := 3.2
				while x < width - 4.5:
					var col := _pick(f, MACHINES)
					if _item(f, x, line_z, 2.4, 1.5, 0.0, 1.5 + _r(f) * 1.2, col, true):
						Props.box(f.buf, Vector3(x + 0.6, 1.5, line_z), Vector3(0.7, 1.3, 0.7), STEEL, true)
						Town.face_quad(f.buf, Vector3(x - 0.5, 1.1, line_z + 0.76), Vector2(0, 1), 0.7, 0.45, SCREEN)
					x += 4.6
				if _item(f, width * 0.5, line_z + 2.0, width - 9.0, 0.8, 0.0, 0.8, STEEL, true):
					var bx := 5.5
					while bx < width - 5.5:
						Props.box(f.buf, Vector3(bx, 0.8, line_z + 2.0), Vector3(0.5, 0.4, 0.5), Color(0.70, 0.56, 0.38), true)
						bx += 1.7
				line_z += 5.2
		OFFICE:
			var x := 4.5
			while x < width - 4.0:
				_plant(f, x, z0 + 0.45)
				x += 7.5
			if f.level == 0:
				# reception desk facing the entrance
				_item(f, f.entry.x - 2.6, z0 + 1.0, 2.4, 0.7, 0.0, 1.05, DARK_WOOD, true)
		_:
			_plant(f, width * 0.5 + 2.0, z0 + 0.45)


## A shelf unit running north-south between z_from and z_to, with goods.
func _shelf(f: Floor, x: float, z_from: float, z_to: float, goods: bool) -> void:
	var length := z_to - z_from
	if length < 1.0:
		return
	var mid := (z_from + z_to) * 0.5
	if not _item(f, x, mid, 0.5, length, 0.0, 1.7, STEEL, true):
		return
	if goods:
		for level in 3:
			var y := 0.35 + level * 0.5
			var col := _pick(f, GOODS)
			Props.box(f.buf, Vector3(x, y, mid), Vector3(0.62, 0.3, length - 0.2), col, true)


func _furnish(f: Floor, room: Room) -> void:
	# usable rectangle, a little inside the walls
	var x0 := room.c0 * CELL + 0.25
	var z0 := room.r0 * CELL + 0.25
	var x1 := (room.c0 + room.cw) * CELL - 0.25
	var z1 := (room.r0 + room.rd) * CELL - 0.25
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var fabric := _pick(f, FABRICS)
	match room.type:
		"living":
			# sofa on the west wall, low table, television opposite, a rug
			if _item(f, x0 + 0.45, cz, 0.9, 2.0, 0.0, 0.45, fabric, true):
				Props.box(f.buf, Vector3(x0 + 0.12, 0.45, cz), Vector3(0.24, 0.45, 2.0), fabric.darkened(0.2), true)
			_item(f, cx, cz, 1.9, 2.6, 0.0, 0.015, fabric.lightened(0.45), false)
			_item(f, cx - 0.2, cz, 0.6, 1.0, 0.0, 0.4, WOOD, true)
			if _item(f, x1 - 0.25, cz, 0.45, 1.5, 0.0, 0.5, DARK_WOOD, true):
				Props.box(f.buf, Vector3(x1 - 0.2, 0.55, cz), Vector3(0.07, 0.65, 1.15), DARK, true)
			_plant(f, x1 - 0.4, z0 + 0.4)
			_item(f, cx, z0 + 0.2, 1.4, 0.35, 0.0, 1.8, WOOD, true)        # bookcase
		"bedroom":
			# bed with its head on the north wall, wardrobe, bedside table
			if _item(f, cx, z0 + 1.05, 1.6, 2.1, 0.0, 0.32, DARK_WOOD, true):
				Props.box(f.buf, Vector3(cx, 0.32, z0 + 1.1), Vector3(1.5, 0.2, 1.95), WHITE, true)
				Props.box(f.buf, Vector3(cx, 0.52, z0 + 1.45), Vector3(1.52, 0.05, 1.3), fabric, true)
				Props.box(f.buf, Vector3(cx, 0.52, z0 + 0.4), Vector3(1.1, 0.12, 0.4), WHITE.darkened(0.06), true)
				Props.box(f.buf, Vector3(cx, 0.32, z0 + 0.05), Vector3(1.6, 0.6, 0.08), DARK_WOOD, true)
			_item(f, cx + 1.15, z0 + 0.3, 0.45, 0.45, 0.0, 0.5, WOOD, true)
			_item(f, x1 - 0.32, cz + 0.8, 0.6, 1.7, 0.0, 2.0, WOOD, true)
			_item(f, x0 + 0.35, z1 - 0.9, 0.55, 1.1, 0.0, 0.75, WOOD, true)     # desk
		"kitchen":
			# worktop along the north wall, fridge, table and chairs
			if _item(f, cx - 0.4, z0 + 0.32, (x1 - x0) - 1.2, 0.62, 0.0, 0.88, WHITE, true):
				Props.box(f.buf, Vector3(cx - 0.4, 0.88, z0 + 0.32), Vector3((x1 - x0) - 1.2, 0.04, 0.66), DARK, true)
			_item(f, x1 - 0.4, z0 + 0.38, 0.7, 0.7, 0.0, 1.9, STEEL, true)
			if _item(f, cx, cz + 0.6, 1.3, 0.85, 0.70, 0.05, WOOD, true):
				Props.box(f.buf, Vector3(cx, 0.0, cz + 0.6), Vector3(0.9, 0.70, 0.5), WOOD.darkened(0.2), false)
			_chair(f, cx - 0.35, cz + 1.3, Vector2(0, 1), fabric)
			_chair(f, cx + 0.35, cz + 1.3, Vector2(0, 1), fabric)
			_chair(f, cx - 0.35, cz - 0.1, Vector2(0, -1), fabric)
			_chair(f, cx + 0.35, cz - 0.1, Vector2(0, -1), fabric)
		"bathroom":
			if _item(f, x0 + 0.42, z0 + 0.9, 0.78, 1.7, 0.0, 0.55, WHITE, true):
				Town.flat_quad(f.buf, x0 + 0.12, z0 + 0.15, x0 + 0.72, z0 + 1.65, 0.50, Color(0.55, 0.78, 0.86))
			if _item(f, x1 - 0.3, z0 + 0.4, 0.42, 0.62, 0.0, 0.42, WHITE, true):
				Props.box(f.buf, Vector3(x1 - 0.14, 0.42, z0 + 0.4), Vector3(0.18, 0.4, 0.5), WHITE, true)
			_item(f, x1 - 0.28, cz + 0.6, 0.45, 0.6, 0.0, 0.85, WHITE, true)
		"desks":
			# rows of desks with a screen and a chair
			var z := z0 + 1.2
			while z < z1 - 0.9:
				var x := x0 + 1.0
				while x < x1 - 0.7:
					if _item(f, x, z, 1.4, 0.7, 0.70, 0.05, WOOD.lightened(0.25), true):
						Props.box(f.buf, Vector3(x - 0.62, 0.0, z), Vector3(0.05, 0.70, 0.66), STEEL, false)
						Props.box(f.buf, Vector3(x + 0.62, 0.0, z), Vector3(0.05, 0.70, 0.66), STEEL, false)
						Props.box(f.buf, Vector3(x, 0.78, z - 0.2), Vector3(0.52, 0.32, 0.04), DARK, true)
						Town.face_quad(f.buf, Vector3(x, 0.94, z - 0.17), Vector2(0, 1), 0.46, 0.26, SCREEN)
						_chair(f, x, z + 0.62, Vector2(0, 1), DARK)
					x += 1.9
				z += 2.1
		"meeting":
			if _item(f, cx, cz, 2.4, 1.1, 0.70, 0.06, DARK_WOOD, true):
				Props.box(f.buf, Vector3(cx, 0.0, cz), Vector3(1.6, 0.70, 0.4), DARK_WOOD.darkened(0.2), false)
			for k in 3:
				_chair(f, cx - 0.8 + k * 0.8, cz - 0.9, Vector2(0, -1), fabric)
				_chair(f, cx - 0.8 + k * 0.8, cz + 0.9, Vector2(0, 1), fabric)
			Town.face_quad(f.buf, Vector3(x0 - 0.15, 1.6, cz), Vector2(1, 0), 1.8, 1.0, SCREEN)
		"break":
			if _item(f, cx, z0 + 0.32, (x1 - x0) - 2.0, 0.62, 0.0, 0.88, WHITE, true):
				Props.box(f.buf, Vector3(cx, 0.88, z0 + 0.32), Vector3((x1 - x0) - 2.0, 0.04, 0.66), DARK, true)
			if _item(f, x1 - 0.42, z0 + 0.4, 0.8, 0.7, 0.0, 1.9, fabric, true):
				Town.face_quad(f.buf, Vector3(x1 - 0.42, 1.1, z0 + 0.76), Vector2(0, 1), 0.6, 1.2, SCREEN.lightened(0.3))
			if _item(f, cx, cz + 0.7, 0.9, 0.9, 0.72, 0.05, WHITE, true):
				Props.box(f.buf, Vector3(cx, 0.0, cz + 0.7), Vector3(0.12, 0.72, 0.12), STEEL, false)
			_chair(f, cx - 0.75, cz + 0.7, Vector2(-1, 0), fabric)
			_chair(f, cx + 0.75, cz + 0.7, Vector2(1, 0), fabric)
			_plant(f, x0 + 0.4, z1 - 0.4)
		"storage":
			var x := x0 + 0.5
			while x < x1 - 0.3:
				_shelf(f, x, z0 + 0.3, z1 - 1.6, false)
				for k in 2:
					_item(f, x, z0 + 0.6 + k * 0.9, 0.56, 0.6, 1.7, 0.4, Color(0.70, 0.56, 0.38), false)
				x += 1.9
		"shelves":
			var x := x0 + 0.9
			while x < x1 - 0.6:
				_shelf(f, x, z0 + 0.4, z1 - 2.0, true)
				x += 2.2
			_item(f, x1 - 1.2, z1 - 0.6, 1.6, 0.55, 0.0, 0.95, WOOD, true)
		"racks":
			# clothes rails with hanging clothes, a counter and a mirror
			var x := x0 + 1.0
			while x < x1 - 0.8:
				if _item(f, x, cz - 0.3, 0.06, (z1 - z0) - 3.2, 1.5, 0.05, STEEL, false):
					var z := z0 + 1.5
					while z < z1 - 2.1:
						Props.box(f.buf, Vector3(x, 0.75, z), Vector3(0.5, 0.75, 0.08), _pick(f, FABRICS), true)
						z += 0.32
					f.solids.append(Rect2(x - 0.25, z0 + 1.4, 0.5, (z1 - z0) - 3.4))
				x += 2.0
			_item(f, x1 - 1.2, z1 - 0.6, 1.6, 0.55, 0.0, 0.95, WHITE, true)
			Town.face_quad(f.buf, Vector3(x0 - 0.15, 1.3, cz), Vector2(1, 0), 0.9, 1.9, Color(0.78, 0.86, 0.90))
